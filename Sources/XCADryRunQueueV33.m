#import "XCADryRunQueueV33.h"
#import "XCABoundedDryRunPolicyV33.h"

static const NSUInteger XCAV33DryRunMaxJobs = 4096;
static const NSUInteger XCAV33DryRunExportJobs = 128;

static NSString *XCAV33DryRunID(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length] > 192) return @"";
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-:."];
    return [value rangeOfCharacterFromSet:allowed.invertedSet].location == NSNotFound ? value : @"";
}

static NSString *XCAV33DryRunStageName(XCAV33DryRunStage stage) {
    switch (stage) {
        case XCAV33DryRunFollow: return @"follow";
        case XCAV33DryRunChat: return @"private_chat";
        case XCAV33DryRunCard: return @"comment_card";
        case XCAV33DryRunText: return @"template_text";
        case XCAV33DryRunCompleted: return @"simulated_completed";
        case XCAV33DryRunFailed: return @"simulated_failed";
        default: return @"queued";
    }
}

@interface XCADryRunQueueV33 ()
- (void)publish;
- (void)drain;
- (void)advanceJob:(NSMutableDictionary *)job generation:(NSUInteger)generation;
@end

@implementation XCADryRunQueueV33 {
    dispatch_queue_t _queue;
    NSMutableDictionary<NSString *, NSMutableDictionary *> *_jobs;
    NSMutableArray<NSString *> *_order;
    NSMutableSet<NSString *> *_users;
    NSArray<NSString *> *_templates;
    NSString *_accountID, *_runID;
    NSNumber *_enableEpoch;
    BOOL _enabled;
    NSUInteger _generation, _limit, _active, _peakActive, _completed, _failed;
    NSUInteger _userDuplicates, _commentDuplicates, _rejected, _capacityRejected, _failureStage;
    NSDictionary *_published;
}

+ (instancetype)shared {
    static XCADryRunQueueV33 *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [[self alloc] init]; });
    return shared;
}
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _queue = dispatch_queue_create("xyz.xhs-comment-assistant.dry-run-v33", DISPATCH_QUEUE_SERIAL);
    _jobs = [NSMutableDictionary dictionary]; _order = [NSMutableArray array];
    _users = [NSMutableSet set]; _templates = @[]; _limit = 20;
    [self publish];
    return self;
}
- (void)emit:(NSString *)kind job:(NSDictionary *)job extra:(NSDictionary *)extra {
    NSMutableDictionary *detail = [@{ @"dryRunOnly":@YES, @"simulated":@YES,
        @"actionsInvoked":@NO, @"followOrSendInvoked":@NO, @"recipientDeliveryProven":@NO,
        @"accountID":_accountID ?: @"", @"runID":_runID ?: @"", @"enableEpoch":_enableEpoch ?: @0,
        @"activeUsers":@(_active), @"concurrencyLimit":@(_limit) } mutableCopy];
    for (NSString *key in @[@"jobID", @"commentID", @"noteID", @"userID", @"stage", @"status",
            @"templateIndex", @"templateLength", @"sequenceIndex"])
        if (job[key]) detail[key] = job[key];
    [detail addEntriesFromDictionary:extra ?: @{}];
    XCAV33DryRunEventObserver observer = self.eventObserver;
    if (observer) observer(kind, detail);
}
- (BOOL)startWithAccountID:(NSString *)accountID runID:(NSString *)runID
              enableEpoch:(NSNumber *)enableEpoch batchSize:(NSInteger)batchSize {
    if (!XCAV33DryRunID(accountID).length || !XCAV33DryRunID(runID).length ||
        ![enableEpoch isKindOfClass:NSNumber.class] || [enableEpoch doubleValue] < 1 ||
        !isfinite([enableEpoch doubleValue]) || floor([enableEpoch doubleValue]) != [enableEpoch doubleValue] ||
        !XCAV33DryRunLimitValid(batchSize, 0)) return NO;
    dispatch_async(_queue, ^{
        BOOL sameScope = [self->_accountID isEqual:accountID] && [self->_runID isEqual:runID] &&
            [self->_enableEpoch isEqual:enableEpoch];
        if (!sameScope) {
            self->_generation++; self->_active = 0; self->_peakActive = 0;
            self->_completed = 0; self->_failed = 0; self->_userDuplicates = 0;
            self->_commentDuplicates = 0; self->_rejected = 0; self->_capacityRejected = 0;
            [self->_jobs removeAllObjects]; [self->_order removeAllObjects]; [self->_users removeAllObjects];
        }
        self->_accountID = [accountID copy]; self->_runID = [runID copy];
        self->_enableEpoch = [enableEpoch copy]; self->_limit = batchSize; self->_enabled = YES;
        [self emit:@"dry_run_queue_started_v33" job:@{} extra:@{ @"queueStatePersisted":@NO }];
        [self drain]; [self publish];
    });
    return YES;
}
- (void)stop {
    dispatch_async(_queue, ^{
        self->_enabled = NO; self->_generation++; self->_active = 0;
        for (NSMutableDictionary *job in self->_jobs.allValues) {
            if ([job[@"status"] isEqual:@"simulating"]) { job[@"status"] = @"queued"; job[@"stage"] = @0; }
        }
        [self emit:@"dry_run_queue_stopped_v33" job:@{} extra:@{}]; [self publish];
    });
}
- (BOOL)setBatchSize:(NSInteger)batchSize {
    if (!XCAV33DryRunLimitValid(batchSize, 0)) return NO;
    dispatch_async(_queue, ^{ self->_limit = batchSize; [self drain]; [self publish]; });
    return YES;
}
- (void)setTemplates:(NSArray<NSString *> *)templates {
    NSMutableArray *safe = [NSMutableArray array];
    for (id value in templates)
        if ([value isKindOfClass:NSString.class] && [value length] && [value length] <= 4096)
            [safe addObject:[value copy]];
    NSArray *copy = [safe copy];
    dispatch_async(_queue, ^{ self->_templates = copy; [self publish]; });
}
- (BOOL)setSimulatedFailureStage:(NSInteger)stage {
    if (stage < 0 || stage > 4) return NO;
    dispatch_async(_queue, ^{ self->_failureStage = stage; [self publish]; });
    return YES;
}
- (void)observeCommittedRecords:(NSArray<NSDictionary *> *)records
                      accountID:(NSString *)accountID enableEpoch:(NSNumber *)enableEpoch {
    if (![records isKindOfClass:NSArray.class]) return;
    NSArray *copy = [records copy];
    dispatch_async(_queue, ^{
        for (id raw in copy) {
            if (![raw isKindOfClass:NSDictionary.class]) { self->_rejected++; continue; }
            NSDictionary *record = raw, *identity = record[@"identity"];
            if (![identity isKindOfClass:NSDictionary.class]) { self->_rejected++; continue; }
            NSString *user = XCAV33DryRunID(identity[@"userID"]), *comment = XCAV33DryRunID(identity[@"commentID"]);
            NSString *note = XCAV33DryRunID(identity[@"noteID"]);
            BOOL ownRoot = [identity[@"ownRootStructuralCandidate"] boolValue] &&
                [identity[@"ownerID"] isEqual:accountID] && ![identity[@"referencePresent"] boolValue] &&
                [identity[@"referenceFieldPresenceVerified"] boolValue] &&
                [identity[@"type"] doubleValue] == 166 && [identity[@"referenceRelationState"] integerValue] == 0 &&
                ![identity[@"noteIdentityConflict"] boolValue] && ![identity[@"titleCategoryContradiction"] boolValue];
            if (!XCAV33DryRunCandidateAllowed(self->_enabled,
                [accountID isEqual:self->_accountID] && [record[@"accountID"] isEqual:accountID],
                [enableEpoch isEqual:self->_enableEpoch] && [record[@"enableEpoch"] isEqual:enableEpoch],
                [record[@"status"] isEqual:@"pending_analysis"], [record[@"eligibleAfterCutoff"] boolValue],
                user.length && comment.length && note.length, ownRoot,
                [user isEqual:accountID], [record[@"actionsInvoked"] boolValue])) {
                self->_rejected++; continue;
            }
            NSString *key = [NSString stringWithFormat:@"%@/%@", accountID, comment];
            if (self->_jobs[key]) { self->_commentDuplicates++; continue; }
            if (self->_jobs.count >= XCAV33DryRunMaxJobs) {
                self->_capacityRejected++;
                [self emit:@"dry_run_queue_rejected_v33" job:@{ @"commentID":comment, @"userID":user, @"noteID":note }
                    extra:@{ @"reason":@"rehearsal_capacity_full_durable_candidate_unchanged" }];
                continue;
            }
            NSMutableDictionary *job = [@{ @"jobID":key, @"commentID":comment, @"userID":user,
                @"noteID":note, @"stage":@0, @"status":@"queued", @"sequenceIndex":@(self->_order.count),
                @"admittedAt":@(NSDate.date.timeIntervalSince1970), @"steps":[NSMutableArray array],
                @"actionsInvoked":@NO, @"simulated":@YES } mutableCopy];
            if ([self->_users containsObject:user]) {
                job[@"status"] = @"skipped_duplicate_user"; self->_userDuplicates++;
                [self emit:@"dry_run_queue_user_skipped_v33" job:job extra:@{ @"reason":@"same_user_already_in_rehearsal" }];
            } else [self->_users addObject:user];
            self->_jobs[key] = job; [self->_order addObject:key];
            [self emit:@"dry_run_queue_enqueued_v33" job:job extra:@{}];
        }
        [self drain]; [self publish];
    });
}
- (void)drain {
    if (!XCAV33DryRunAvailableSlots(_active, _limit, _enabled)) return;
    for (NSString *key in _order) {
        if (!XCAV33DryRunAvailableSlots(_active, _limit, _enabled)) break;
        NSMutableDictionary *job = _jobs[key];
        if (![job[@"status"] isEqual:@"queued"]) continue;
        job[@"status"] = @"simulating"; job[@"stage"] = @(XCAV33DryRunFollow);
        job[@"startedAt"] = @(NSDate.date.timeIntervalSince1970);
        if (_templates.count) {
            NSUInteger index = arc4random_uniform((uint32_t)_templates.count);
            job[@"templateIndex"] = @(index); job[@"templateLength"] = @([_templates[index] length]);
        }
        _active++; _peakActive = MAX(_peakActive, _active);
        [self emit:@"dry_run_queue_job_started_v33" job:job extra:@{}];
        [self advanceJob:job generation:_generation];
    }
}
- (void)advanceJob:(NSMutableDictionary *)job generation:(NSUInteger)generation {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), _queue, ^{
        if (!self->_enabled || self->_generation != generation || ![job[@"status"] isEqual:@"simulating"]) return;
        XCAV33DryRunStage stage = (XCAV33DryRunStage)[job[@"stage"] integerValue];
        BOOL missingTemplate = stage == XCAV33DryRunText && !job[@"templateIndex"];
        BOOL failure = missingTemplate || self->_failureStage == (NSUInteger)stage;
        NSString *reason = missingTemplate ? @"missing_template" : failure ? @"injected_simulation_failure" : @"simulated_dependency_only";
        NSDictionary *step = @{ @"stage":XCAV33DryRunStageName(stage), @"stageIndex":@(stage),
            @"result":failure ? @"simulated_failed" : @"simulated_completed", @"reason":reason,
            @"at":@(NSDate.date.timeIntervalSince1970), @"actionsInvoked":@NO, @"networkResultObserved":@NO };
        [job[@"steps"] addObject:step];
        [self emit:@"dry_run_queue_step_v33" job:job extra:step];
        XCAV33DryRunStage next = XCAV33DryRunNextStage(stage, failure);
        job[@"stage"] = @(next);
        if (next == XCAV33DryRunCompleted || next == XCAV33DryRunFailed) {
            job[@"status"] = XCAV33DryRunStageName(next); job[@"finishedAt"] = @(NSDate.date.timeIntervalSince1970);
            if (self->_active) self->_active--;
            if (next == XCAV33DryRunCompleted) self->_completed++; else self->_failed++;
            [self emit:@"dry_run_queue_job_finished_v33" job:job extra:@{ @"reason":reason }];
            [self drain];
        } else [self advanceJob:job generation:generation];
        [self publish];
    });
}
- (void)publish {
    NSMutableArray *exported = [NSMutableArray array]; NSUInteger queued = 0;
    for (NSString *key in _order) {
        NSDictionary *job = _jobs[key];
        if ([job[@"status"] isEqual:@"queued"]) queued++;
        if (exported.count < XCAV33DryRunExportJobs) {
            NSMutableDictionary *copy = [job mutableCopy]; copy[@"steps"] = [job[@"steps"] copy];
            [exported addObject:copy];
        }
    }
    NSDictionary *value = @{ @"enabled":@(_enabled), @"mode":@"execution_rehearsal_no_send_v33",
        @"accountID":_accountID ?: @"", @"runID":_runID ?: @"", @"enableEpoch":_enableEpoch ?: @0,
        @"concurrencyLimit":@(_limit), @"activeUsers":@(_active), @"peakActiveUsers":@(_peakActive),
        @"queuedUsers":@(queued), @"acceptedCommentCount":@(_jobs.count), @"simulatedCompleted":@(_completed),
        @"simulatedFailed":@(_failed), @"userDeduplicated":@(_userDuplicates), @"commentDeduplicated":@(_commentDuplicates),
        @"candidateRejected":@(_rejected), @"capacityRejected":@(_capacityRejected), @"maxRehearsalJobs":@(XCAV33DryRunMaxJobs),
        @"templateCount":@(_templates.count), @"failureInjectionStage":@(_failureStage), @"jobs":exported,
        @"exportedJobCount":@(exported.count), @"jobExportTruncated":_jobs.count > exported.count ? @YES : @NO,
        @"actionsInvoked":@NO, @"followOrSendInvoked":@NO, @"recipientDeliveryProven":@NO,
        @"queueStatePersisted":@NO, @"durableIntakeModified":@NO, @"executionCompletenessProven":@NO,
        @"schedulingMode":@"fill_available_slots_fifo_independent_user_flows" };
    @synchronized (self) { _published = value; }
}
- (NSDictionary *)snapshot {
    @synchronized (self) { return _published ?: @{}; }
}
@end
