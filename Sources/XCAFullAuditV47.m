#import "XCAFullAuditV47.h"
#import <CoreFoundation/CoreFoundation.h>
#import <math.h>

static char F47QueueKey;
static NSUInteger const F47MaximumEventBytes = 1024U * 1024U;

static NSError *F47Error(NSInteger code, NSString *reason) {
    return [NSError errorWithDomain:@"XCAFullAuditV47" code:code
        userInfo:@{NSLocalizedDescriptionKey:reason}];
}

static NSDictionary *F47Dictionary(id value) {
    return [value isKindOfClass:NSDictionary.class] ? value : @{};
}

static NSString *F47ID(id value) {
    return [value isKindOfClass:NSString.class] && [value length] && [value length] <= 192 ? value : @"";
}

static BOOL F47Number(id value) {
    return [value isKindOfClass:NSNumber.class] &&
        CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID() && isfinite([value doubleValue]);
}

static BOOL F47EventValid(id value, BOOL stored) {
    if (![value isKindOfClass:NSDictionary.class] || !F47ID(value[@"kind"]).length ||
        !F47Number(value[@"at"]) || [value[@"at"] doubleValue] <= 0 ||
        ![value[@"detail"] isKindOfClass:NSDictionary.class] ||
        ![NSJSONSerialization isValidJSONObject:value]) return NO;
    if (stored && (![value[@"auditSchemaVersion"] isEqual:@1] ||
        ![value[@"auditEventID"] isKindOfClass:NSString.class] ||
        ![[NSUUID alloc] initWithUUIDString:value[@"auditEventID"]])) return NO;
    return YES;
}

static NSString *F47IdentityValue(NSDictionary *value, NSString *field) {
    NSString *identifier = F47ID(value[field]);
    for (NSString *container in @[@"identity", @"candidate", @"verification"]) {
        NSString *nested = F47ID(F47Dictionary(value[container])[field]);
        if (!nested.length) continue;
        if (identifier.length && ![identifier isEqual:nested]) return @"";
        identifier = nested;
    }
    return identifier;
}

static NSMutableDictionary *F47Timeline(NSMutableDictionary *groups, NSMutableArray *order,
                                       NSString *account, NSString *comment) {
    // A structured key cannot alias account/comment pairs containing separators.
    NSArray *key = @[account, comment];
    NSMutableDictionary *timeline = groups[key];
    if (!timeline) {
        timeline = [@{ @"accountID":account, @"commentID":comment, @"events":[NSMutableArray array],
            @"receipts":[NSMutableArray array], @"receiptScopes":[NSMutableArray array],
            @"eventScopes":[NSMutableArray array], @"identityConflicts":[NSMutableArray array] } mutableCopy];
        groups[key] = timeline;
        [order addObject:key];
    }
    return timeline;
}

static void F47TimelineIdentity(NSMutableDictionary *timeline, NSDictionary *value) {
    for (NSString *field in @[@"userID", @"noteID"]) {
        NSString *identifier = F47IdentityValue(value, field);
        if (!identifier.length) continue;
        if (!timeline[field]) timeline[field] = identifier;
        else if (![timeline[field] isEqual:identifier]) {
            NSDictionary *conflict = @{ @"field":field, @"observedID":identifier };
            if (![timeline[@"identityConflicts"] containsObject:conflict])
                [timeline[@"identityConflicts"] addObject:conflict];
        }
    }
}

static NSDictionary *F47Scope(NSDictionary *value) {
    NSMutableDictionary *scope = [NSMutableDictionary dictionary];
    for (NSString *field in @[@"runID", @"enableEpoch", @"cutoffAt"]) {
        id item = value[field];
        if (!item) item = F47Dictionary(value[@"verification"])[field];
        if (([field isEqual:@"runID"] && F47ID(item).length) ||
            (![field isEqual:@"runID"] && F47Number(item))) scope[field] = item;
    }
    return scope.copy;
}

@interface XCAFullAuditV47 ()
@property(nonatomic) dispatch_queue_t queue;
@property(nonatomic, strong) NSURL *directoryURL;
@property(nonatomic, strong) NSURL *journalURL;
@property(nonatomic, strong) NSFileHandle *writer;
@property(nonatomic) BOOL prepared;
@property(nonatomic) BOOL readOnlyBlocked;
@property(nonatomic) unsigned long long knownBytes;
@property(nonatomic) NSUInteger appendedCount;
@property(nonatomic) NSUInteger writeFailureCount;
@property(nonatomic) NSUInteger loadFailureCount;
@property(nonatomic, strong) NSError *lastError;
@end

@implementation XCAFullAuditV47
+ (instancetype)shared {
    static XCAFullAuditV47 *audit;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ audit = [self new]; });
    return audit;
}

- (instancetype)init {
    NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory
        inDomains:NSUserDomainMask].firstObject;
    return [self initWithDirectoryURL:[support URLByAppendingPathComponent:@"XHSAutomationV47Audit" isDirectory:YES]];
}

- (instancetype)initWithDirectoryURL:(NSURL *)directoryURL {
    if ((self = [super init])) {
        _queue = dispatch_queue_create("xyz.xhs-comment-assistant.full-audit-v47", DISPATCH_QUEUE_SERIAL);
        dispatch_queue_set_specific(_queue, &F47QueueKey, (__bridge void *)self, NULL);
        _directoryURL = directoryURL;
        _journalURL = [directoryURL URLByAppendingPathComponent:@"phase-events.jsonl"];
    }
    return self;
}

- (void)dealloc {
    @try { [_writer closeFile]; } @catch (__unused NSException *exception) { }
}

- (void)sync:(dispatch_block_t)block {
    if (dispatch_get_specific(&F47QueueKey) == (__bridge void *)self) block();
    else dispatch_sync(self.queue, block);
}

- (void)blockWithError:(NSError *)error writeFailure:(BOOL)writeFailure {
    self.readOnlyBlocked = YES;
    self.lastError = error ?: F47Error(1, @"full_audit_io_failure");
    if (writeFailure) self.writeFailureCount++;
    else self.loadFailureCount++;
    @try { [self.writer closeFile]; } @catch (__unused NSException *exception) { }
    self.writer = nil;
}

- (BOOL)prepareDirectory:(NSError **)error {
    if (!self.directoryURL.isFileURL || !self.journalURL.isFileURL) {
        if (error) *error = F47Error(2, @"full_audit_directory_unavailable");
        return NO;
    }
    NSFileManager *manager = NSFileManager.defaultManager;
    return [manager createDirectoryAtURL:self.directoryURL withIntermediateDirectories:YES
        attributes:@{NSFileProtectionKey:NSFileProtectionCompleteUntilFirstUserAuthentication} error:error] &&
        [manager setAttributes:@{NSFileProtectionKey:NSFileProtectionCompleteUntilFirstUserAuthentication}
            ofItemAtPath:self.directoryURL.path error:error] &&
        [self.directoryURL setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:error];
}

- (BOOL)scanJournalCollecting:(NSMutableArray * _Nullable)events error:(NSError **)error {
    if (!self.journalURL.isFileURL) {
        if (error) *error = F47Error(2, @"full_audit_directory_unavailable"); return NO;
    }
    NSError *attributesError = nil;
    NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:self.journalURL.path error:&attributesError];
    if (!attributes) {
        BOOL absent = [attributesError.domain isEqual:NSCocoaErrorDomain] &&
            (attributesError.code == NSFileNoSuchFileError || attributesError.code == NSFileReadNoSuchFileError);
        if (!absent) { if (error) *error = attributesError ?: F47Error(6, @"full_audit_read_exception"); return NO; }
        if (self.prepared && self.knownBytes) {
            if (error) *error = F47Error(10, @"full_audit_file_changed_requires_review"); return NO;
        }
        return YES;
    }
    if (![attributes[NSFileType] isEqual:NSFileTypeRegular]) {
        if (error) *error = F47Error(4, @"full_audit_journal_not_regular_file"); return NO;
    }
    NSError *failure = nil;
    NSFileHandle *reader = [NSFileHandle fileHandleForReadingFromURL:self.journalURL error:&failure];
    if (!reader) { if (error) *error = failure; return NO; }
    NSMutableData *pending = [NSMutableData data];
    BOOL success = YES;
    @try {
        for (;;) {
            NSData *chunk = [reader readDataOfLength:65536];
            if (!chunk.length) break;
            [pending appendData:chunk];
            NSUInteger consumed = 0;
            const unsigned char *bytes = pending.bytes;
            for (NSUInteger i = 0; i < pending.length; i++) {
                if (bytes[i] != '\n') continue;
                NSUInteger length = i - consumed;
                if (!length || length > F47MaximumEventBytes) {
                    success = NO; failure = F47Error(3, @"full_audit_invalid_or_oversized_line"); break;
                }
                NSData *line = [pending subdataWithRange:NSMakeRange(consumed, length)];
                id event = [NSJSONSerialization JSONObjectWithData:line options:0 error:&failure];
                if (!F47EventValid(event, YES)) {
                    success = NO; failure = F47Error(4, @"full_audit_event_schema_invalid"); break;
                }
                if (events) [events addObject:event];
                consumed = i + 1;
            }
            if (!success) break;
            if (consumed) [pending replaceBytesInRange:NSMakeRange(0, consumed) withBytes:NULL length:0];
            if (pending.length > F47MaximumEventBytes) {
                success = NO; failure = F47Error(3, @"full_audit_invalid_or_oversized_line"); break;
            }
        }
        if (success && pending.length) {
            success = NO; failure = F47Error(5, @"full_audit_partial_tail_preserved");
        }
        [reader closeFile];
    } @catch (__unused NSException *exception) {
        success = NO; failure = F47Error(6, @"full_audit_read_exception");
        @try { [reader closeFile]; } @catch (__unused NSException *closeException) { }
    }
    if (!success && error) *error = failure;
    return success;
}

- (BOOL)prepareWriter:(NSError **)error {
    if (self.readOnlyBlocked) { if (error) *error = self.lastError; return NO; }
    if (self.prepared) return YES;
    NSError *failure = nil;
    if (![self prepareDirectory:&failure] || ![self scanJournalCollecting:nil error:&failure]) {
        [self blockWithError:failure writeFailure:NO]; if (error) *error = self.lastError; return NO;
    }
    if (![NSFileManager.defaultManager fileExistsAtPath:self.journalURL.path] &&
        ![[NSData data] writeToURL:self.journalURL options:NSDataWritingAtomic |
            NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:&failure]) {
        [self blockWithError:failure writeFailure:YES]; if (error) *error = self.lastError; return NO;
    }
    self.writer = [NSFileHandle fileHandleForWritingToURL:self.journalURL error:&failure];
    if (!self.writer) {
        [self blockWithError:failure writeFailure:YES]; if (error) *error = self.lastError; return NO;
    }
    @try {
        self.knownBytes = [self.writer seekToEndOfFile];
        self.prepared = YES;
    } @catch (__unused NSException *exception) {
        [self blockWithError:F47Error(7, @"full_audit_seek_exception") writeFailure:YES];
        if (error) *error = self.lastError; return NO;
    }
    return YES;
}

- (NSDictionary *)appendEvent:(NSDictionary *)event error:(NSError **)error {
    if (!F47EventValid(event, NO)) { if (error) *error = F47Error(8, @"full_audit_input_event_invalid"); return nil; }
    NSMutableDictionary *stored = event.mutableCopy;
    stored[@"auditEventID"] = NSUUID.UUID.UUIDString;
    stored[@"auditSchemaVersion"] = @1;
    NSError *serializationError = nil;
    NSData *json = [NSJSONSerialization dataWithJSONObject:stored options:0 error:&serializationError];
    if (!json || json.length > F47MaximumEventBytes) {
        if (error) *error = serializationError ?: F47Error(9, @"full_audit_event_size_limit_not_truncated");
        return nil;
    }
    NSMutableData *line = json.mutableCopy;
    NSDictionary *storedSnapshot = [NSJSONSerialization JSONObjectWithData:json options:0 error:&serializationError];
    if (!storedSnapshot) { if (error) *error = serializationError; return nil; }
    const unsigned char newline = '\n';
    [line appendBytes:&newline length:1];
    __block NSDictionary *result = nil;
    __block NSError *failure = nil;
    [self sync:^{
        if (![self prepareWriter:&failure]) return;
        @try {
            if ([self.writer seekToEndOfFile] != self.knownBytes) {
                [self blockWithError:F47Error(10, @"full_audit_file_changed_requires_review") writeFailure:YES];
                failure = self.lastError; return;
            }
            [self.writer writeData:line];
            [self.writer synchronizeFile];
            self.knownBytes += line.length;
            self.appendedCount++;
            result = storedSnapshot;
        } @catch (__unused NSException *exception) {
            [self blockWithError:F47Error(11, @"full_audit_append_or_sync_exception") writeFailure:YES];
            failure = self.lastError;
        }
    }];
    if (!result && error) *error = failure ?: F47Error(1, @"full_audit_io_failure");
    return result;
}

- (NSArray<NSDictionary *> *)loadAllEventsWithError:(NSError **)error {
    __block NSArray *result = nil;
    __block NSError *failure = nil;
    [self sync:^{
        NSMutableArray *events = [NSMutableArray array];
        if (![self scanJournalCollecting:events error:&failure]) {
            [self blockWithError:failure writeFailure:NO]; return;
        }
        result = events.copy;
    }];
    if (!result && error) *error = failure ?: F47Error(1, @"full_audit_io_failure");
    return result;
}

- (BOOL)clearWithError:(NSError **)error {
    __block BOOL success = NO;
    __block NSError *failure = nil;
    [self sync:^{
        @try { [self.writer closeFile]; } @catch (__unused NSException *exception) { }
        self.writer = nil; self.prepared = NO;
        if (![self prepareDirectory:&failure] || ![[NSData data] writeToURL:self.journalURL
            options:NSDataWritingAtomic | NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:&failure]) {
            [self blockWithError:failure writeFailure:YES]; return;
        }
        self.readOnlyBlocked = NO; self.lastError = nil;
        self.knownBytes = 0; self.appendedCount = 0;
        success = [self prepareWriter:&failure];
        if (success) {
            @try { [self.writer synchronizeFile]; }
            @catch (__unused NSException *exception) {
                success = NO;
                [self blockWithError:F47Error(11, @"full_audit_append_or_sync_exception") writeFailure:YES];
                failure = self.lastError;
            }
        }
    }];
    if (!success && error) *error = failure ?: self.lastError ?: F47Error(1, @"full_audit_io_failure");
    return success;
}

- (NSDictionary *)diagnostics {
    __block NSDictionary *result = nil;
    [self sync:^{
        NSDictionary *attributes = self.journalURL.isFileURL ?
            [NSFileManager.defaultManager attributesOfItemAtPath:self.journalURL.path error:nil] : @{};
        result = @{ @"feature":@"XCA_FULL_AUDIT_V47", @"format":@"append_only_jsonl",
            @"fileBytes":attributes[NSFileSize] ?: @0, @"appendedEventsThisProcess":@(self.appendedCount),
            @"writeFailureCount":@(self.writeFailureCount), @"loadFailureCount":@(self.loadFailureCount),
            @"readOnlyBlocked":@(self.readOnlyBlocked), @"lastErrorDomain":self.lastError.domain ?: @"",
            @"lastErrorCode":@(self.lastError.code), @"maximumEventBytes":@(F47MaximumEventBytes),
            @"eventSizeFailureTruncatesEvent":@NO, @"eventCountLimit":@0, @"agePruningEnabled":@NO,
            @"rawContentCaptured":@NO, @"credentialsCaptured":@NO, @"ledgerModified":@NO };
    }];
    return result;
}

+ (NSArray<NSDictionary *> *)commentTimelinesForEvents:(NSArray<NSDictionary *> *)events
                                              receipts:(NSArray<NSDictionary *> *)receipts {
    NSMutableDictionary *groups = [NSMutableDictionary dictionary];
    NSMutableArray *order = [NSMutableArray array];
    NSUInteger eventIndex = 0;
    for (id input in events) {
        NSDictionary *event = F47Dictionary(input), *detail = F47Dictionary(event[@"detail"]);
        NSString *account = F47IdentityValue(detail, @"accountID");
        NSString *comment = F47IdentityValue(detail, @"commentID");
        if (account.length && comment.length) {
            NSMutableDictionary *timeline = F47Timeline(groups, order, account, comment);
            NSMutableDictionary *indexed = event.mutableCopy;
            indexed[@"auditEventIndex"] = @(eventIndex);
            [timeline[@"events"] addObject:indexed.copy];
            F47TimelineIdentity(timeline, detail);
            NSDictionary *scope = F47Scope(detail);
            if (scope.count && ![timeline[@"eventScopes"] containsObject:scope])
                [timeline[@"eventScopes"] addObject:scope];
        }
        eventIndex++;
    }
    for (id input in receipts) {
        NSDictionary *receipt = F47Dictionary(input);
        NSString *account = F47IdentityValue(receipt, @"accountID");
        NSString *comment = F47IdentityValue(receipt, @"commentID");
        if (!account.length || !comment.length) continue;
        NSMutableDictionary *timeline = F47Timeline(groups, order, account, comment);
        [timeline[@"receipts"] addObject:receipt];
        F47TimelineIdentity(timeline, receipt);
        NSDictionary *scope = F47Scope(receipt);
        if (scope.count && ![timeline[@"receiptScopes"] containsObject:scope])
            [timeline[@"receiptScopes"] addObject:scope];
    }
    NSMutableArray *result = [NSMutableArray arrayWithCapacity:order.count];
    for (NSArray *key in order) {
        NSMutableDictionary *timeline = groups[key];
        NSArray *timelineEvents = timeline[@"events"], *timelineReceipts = timeline[@"receipts"];
        NSMutableArray *summaries = [NSMutableArray array];
        for (NSDictionary *receipt in timelineReceipts) {
            NSMutableDictionary *summary = [NSMutableDictionary dictionary];
            for (NSString *field in @[@"phase", @"status", @"result", @"finalStatus", @"reason", @"failureReason",
                @"updatedAt", @"finishedAt", @"lastJournalPhase", @"executionComplete", @"needsReview",
                @"pendingContinuation", @"followConfirmed", @"cardTransportVerified", @"textTransportVerified",
                @"cardUUID", @"textUUID", @"cardServerMessageID", @"textServerMessageID"]) {
                if (receipt[field]) summary[field] = receipt[field];
            }
            summary[@"receiptScope"] = F47Scope(receipt);
            summary[@"verification"] = F47Dictionary(receipt[@"verification"]);
            summary[@"recipientDeliveryProven"] = @NO;
            [summaries addObject:summary.copy];
        }
        timeline[@"eventCount"] = @(timelineEvents.count);
        timeline[@"receiptCount"] = @(timelineReceipts.count);
        timeline[@"receiptPresent"] = @(timelineReceipts.count > 0);
        timeline[@"receiptSummaries"] = summaries.copy;
        timeline[@"order"] = @"journal_append_order_with_original_global_event_index";
        timeline[@"currentScopeInferred"] = @NO;
        timeline[@"olderEpochEventsIncluded"] = @YES;
        timeline[@"recipientDeliveryProven"] = @NO;
        [result addObject:timeline.copy];
    }
    return result.copy;
}
@end
