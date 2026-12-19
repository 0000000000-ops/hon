#import "XCANativeTestQueueV33.h"
#import "XCASingleVerification.h"
#import "XCASingleVerificationPolicyV19.h"
#import "XCADurableInboxV33.h"
#import "XCAFreshFollowStateV33.h"
#import "XCABoundedNativeTestPolicyV33.h"
#import "XCACardNicknamePolicyV33.h"
#import "XCAVersion.h"
#import "XCANativeChatPreparationV36.h"
#import "XCAExecutionLedgerV36.h"
#import "XCASerialWorkflowPolicyV44.h"
#import "XCAWorkflowRecoveryPolicyV44.h"
#import "XCATimingSettingsV48.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <float.h>

static const NSUInteger XCATestQueueExportJobs = 64;
static const NSUInteger XCAV41AckReceiptMapLimit = 512;
static const NSUInteger XCAV41AckHistoryPerUUID = 12;
static const NSTimeInterval XCAV41AckReceiptRetention = 600.0;
static XCARecoveryDecisionV44 XCAV44RecoveryForEntry(NSDictionary *entry);

@interface XCASingleVerification (XCAV33Protected)
@property(nonatomic, copy) NSDictionary *context;
@property(nonatomic, copy) NSDictionary *candidate;
@property(nonatomic, strong) NSMutableDictionary *latest;
@property(nonatomic) NSUInteger generation;
- (BOOL)writeJournal:(NSString *)phase result:(NSString *)result;
- (BOOL)contextCurrent;
- (BOOL)rowCurrent;
@end

@interface XCAV33NativeVerification : XCASingleVerification
@property(nonatomic, weak) XCANativeTestQueueV33 *queue;
@property(nonatomic, copy) NSString *freshFollowState;
@property(nonatomic, copy) NSDictionary *freshFollowIdentity;
@property(nonatomic, strong) id preparedChat;
@end
@interface XCANativeTestQueueV33 (XCAV33Journal)
- (BOOL)persistVerification:(XCASingleVerification *)verification phase:(NSString *)phase result:(NSString *)result;
- (BOOL)deferScheduledFollowRead:(XCASingleVerification *)verification evidence:(NSDictionary *)evidence reason:(NSString *)reason;
@end
@implementation XCAV33NativeVerification
- (BOOL)contextCurrent { return [self.queue executionContextCurrent:self.context]; }
- (BOOL)receiptContextCurrentV44 { return [self.queue receiptContextCurrentV44:self.context]; }
- (BOOL)rowCurrent {
    return [self contextCurrent] && [self.candidate[@"committedRawOwnRootValidated"] boolValue] &&
        [self.candidate[@"accountID"] isEqual:self.context[@"accountID"]] &&
        [self.candidate[@"runID"] isEqual:self.context[@"runID"]] &&
        [self.candidate[@"timestamp"] doubleValue] > [self.context[@"runStart"] doubleValue];
}
- (BOOL)writeJournal:(NSString *)phase result:(NSString *)result {
    return [self.queue persistVerification:self phase:phase result:result];
}
- (BOOL)commentAlreadyJournaled:(NSString *)identity {
    NSDictionary *entry = [XCAExecutionLedgerV36.shared entryForKey:identity];
    XCARecoveryDecisionV44 decision = entry ? XCAV44RecoveryForEntry(entry) : XCARecoveryStartV44;
    return !XCAExecutionLedgerV36.shared.ready || decision == XCARecoveryCompleteV44 ||
        decision == XCARecoveryNeedsReviewV44;
}
- (id)verifiedCachedChat {
    id verified = [XCANativeChatPreparationV36.shared verifiedChatForUserID:self.candidate[@"userID"]
        accountID:self.context[@"accountID"]];
    return verified;
}
- (NSString *)validatedFollowStateBeforeMutation {
    NSDictionary *identity = self.freshFollowIdentity;
    return [self contextCurrent] &&
        [identity[@"accountID"] isEqual:self.context[@"accountID"]] &&
        [identity[@"runID"] isEqual:self.context[@"runID"]] &&
        [identity[@"commentID"] isEqual:self.candidate[@"commentID"]] &&
        [identity[@"userID"] isEqual:self.candidate[@"userID"]] &&
        [identity[@"noteID"] isEqual:self.candidate[@"noteID"]] ? self.freshFollowState ?: @"" : @"";
}
- (void)refreshFollowStateForScheduledMutation:(void (^)(void))ready {
    NSDictionary *context = self.context.copy, *candidate = self.candidate.copy;
    NSUInteger generation = self.generation;
    self.freshFollowState = @"";
    [XCAFreshFollowStateV33.shared readUserID:candidate[@"userID"] completion:^(NSString *state, NSDictionary *evidence, NSError *error) {
        if (self.busy && generation == self.generation && [self receiptContextCurrentV44] &&
            [self.candidate[@"committedRawOwnRootValidated"] boolValue] &&
            [self.candidate[@"accountID"] isEqual:self.context[@"accountID"]] &&
            [self.candidate[@"runID"] isEqual:self.context[@"runID"]] &&
            [self.candidate[@"timestamp"] doubleValue] > [self.context[@"runStart"] doubleValue] &&
            [self.context isEqual:context] && [self.candidate[@"commentID"] isEqual:candidate[@"commentID"]] &&
            [self.candidate[@"userID"] isEqual:candidate[@"userID"]]) {
            if (!error && ([state isEqual:@"none"] || [state isEqual:@"follows"])) self.freshFollowState = state;
            else [self.queue deferScheduledFollowRead:self evidence:evidence ?: @{}
                reason:error ? @"scheduled_follow_read_transient_error" : @"scheduled_follow_state_pending"];
        }
        ready();
    }];
}
@end

typedef id (*XCAV33InitIMP)(id __attribute__((ns_consumed)), SEL) __attribute__((ns_returns_retained));
static BOOL XCAV33ABI(id object, NSString *name, const char *expected) {
    Method method = object ? class_getInstanceMethod(object_getClass(object), NSSelectorFromString(name)) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    return actual && strcmp(actual, expected) == 0;
}
static id XCAV33Object(id object, NSString *name) {
    if (!XCAV33ABI(object, name, "@16@0:8")) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(name)); }
    @catch (__unused NSException *exception) { return nil; }
}
static NSString *XCAV33ID(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length] > 192) return @"";
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-:."];
    return [value rangeOfCharacterFromSet:allowed.invertedSet].location == NSNotFound ? value : @"";
}
static NSDictionary *XCAV33Dictionary(id value) {
    if ([value isKindOfClass:NSDictionary.class]) return value;
    if ([value isKindOfClass:NSString.class] && [value length] <= 16384) {
        id json = [NSJSONSerialization JSONObjectWithData:[value dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
        if ([json isKindOfClass:NSDictionary.class]) return json;
    }
    return @{};
}
static NSString *XCAV33Text(id value, NSUInteger limit) {
    return [value isKindOfClass:NSString.class] && [value length] <= limit ? value : @"";
}

static NSDictionary *XCAV44Checkpoint(NSDictionary *entry) {
    NSMutableDictionary *value = [XCAV33Dictionary(entry[@"verification"]) mutableCopy];
    for (NSString *field in @[@"accountID", @"commentID", @"userID", @"noteID", @"followConfirmed",
        @"followAttempted", @"followOrSendInvoked", @"cardIntentPersisted", @"cardAttempted", @"cardSubmitted",
        @"cardTransportVerified", @"cardUUID", @"cardServerMessageID", @"textIntentPersisted", @"textAttempted",
        @"textSubmitted", @"textTransportVerified", @"textUUID", @"textServerMessageID"])
        if (!value[field] && entry[field]) value[field] = entry[field];
    value[@"resumePhase"] = entry[@"lastJournalPhase"] ?: entry[@"phase"] ?: @"";
    return value.copy;
}

static NSDictionary *XCAV44MergeCheckpoint(NSDictionary *durable, NSDictionary *checkpoint, NSDictionary *current) {
    NSMutableDictionary *value = [durable mutableCopy] ?: [NSMutableDictionary dictionary];
    [value addEntriesFromDictionary:checkpoint ?: @{}];
    [value addEntriesFromDictionary:current ?: @{}];
    // Confirmations and uncertain intents are monotonic. A fresh verifier's
    // default NO values must not erase stages saved by a previous process.
    for (NSString *field in @[@"followConfirmed", @"followAttempted", @"followSubmitted", @"followOrSendInvoked",
        @"cardIntentPersisted", @"cardAttempted", @"cardSubmitted", @"cardTransportVerified",
        @"textIntentPersisted", @"textAttempted", @"textSubmitted", @"textTransportVerified",
        @"receiptIdentityConflict"])
        value[field] = @([durable[field] boolValue] || [checkpoint[field] boolValue] || [current[field] boolValue]);
    for (NSString *field in @[@"cardUUID", @"cardServerMessageID", @"textUUID", @"textServerMessageID"]) {
        NSString *kept = XCAV33ID(durable[field]);
        for (NSDictionary *source in @[checkpoint ?: @{}, current ?: @{}]) {
            NSString *incoming = XCAV33ID(source[field]);
            if (kept.length && incoming.length && ![kept isEqual:incoming]) value[@"receiptIdentityConflict"] = @YES;
            if (!kept.length) kept = incoming;
        }
        value[field] = kept;
    }
    return value.copy;
}

static BOOL XCAV44RecoveryPayloadComplete(NSDictionary *entry) {
    NSDictionary *candidate = XCAV33Dictionary(entry[@"candidate"]), *raw = XCAV33Dictionary(entry[@"rawCardRow"]);
    NSDictionary *user = XCAV33Dictionary(raw[@"user_info"]), *content = XCAV33Dictionary(raw[@"main_content_info"]);
    NSDictionary *background = XCAV33Dictionary(raw[@"background_info"]), *extra = XCAV33Dictionary(raw[@"extra_info"]);
    for (NSString *field in @[@"accountID", @"commentID", @"userID", @"noteID"])
        if (!XCAV33ID(entry[field]).length || ![candidate[field] isEqual:entry[field]]) return NO;
    return [XCAV33ID(user[@"user_id"]) isEqual:entry[@"userID"]] &&
        [XCAV33ID(content[@"biz_id"]) isEqual:entry[@"commentID"]] &&
        [XCAV33ID(background[@"biz_id"]) isEqual:entry[@"noteID"]] &&
        [XCAV33ID(extra[@"noteUserId"]) isEqual:entry[@"accountID"]] &&
        [XCAV33ID(extra[@"noteId"]) isEqual:entry[@"noteID"]] &&
        [raw[@"type"] isKindOfClass:NSNumber.class] && [raw[@"type"] doubleValue] == 166 &&
        (!raw[@"reference_info"] || raw[@"reference_info"] == NSNull.null) &&
        XCAV33Text(entry[@"messageText"], 4096).length > 0;
}

static XCARecoveryDecisionV44 XCAV44RecoveryForEntry(NSDictionary *entry) {
    NSDictionary *v = XCAV44Checkpoint(entry);
    XCARecoveryInputV44 input = { .phase = [v[@"resumePhase"] UTF8String],
        .payloadComplete = XCAV44RecoveryPayloadComplete(entry),
        .followConfirmed = [v[@"followConfirmed"] boolValue], .followAttempted = [v[@"followAttempted"] boolValue],
        .cardIntent = [v[@"cardIntentPersisted"] boolValue], .cardAttempted = [v[@"cardAttempted"] boolValue],
        .cardSubmitted = [v[@"cardSubmitted"] boolValue], .cardVerified = [v[@"cardTransportVerified"] boolValue],
        .textIntent = [v[@"textIntentPersisted"] boolValue], .textAttempted = [v[@"textAttempted"] boolValue],
        .textSubmitted = [v[@"textSubmitted"] boolValue], .textVerified = [v[@"textTransportVerified"] boolValue] };
    XCARecoveryDecisionV44 decision = XCAWorkflowRecoveryV44(input);
    if ([v[@"receiptIdentityConflict"] boolValue]) return XCARecoveryNeedsReviewV44;
    return decision != XCARecoveryCompleteV44 && [entry[@"manualReviewRequired"] boolValue] ?
        XCARecoveryNeedsReviewV44 : decision;
}

static NSString *XCAV41Identity(id object, NSString *selector) {
    if (!object || ![selector length] || !XCAV33ABI(object, selector, "@16@0:8")) return @"";
    id value = nil;
    @try { value = ((id (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(selector)); }
    @catch (__unused NSException *exception) { return @""; }
    return [XCAV33ID(value) copy];
}

static NSDictionary *XCAV41MessageIdentity(id message) {
    if (!message || !NSClassFromString(@"XYPMMessageMessageModel") ||
        ![message isKindOfClass:NSClassFromString(@"XYPMMessageMessageModel")]) return @{};
    return @{@"uuid":XCAV41Identity(message,@"uuid"),
        @"senderID":XCAV41Identity(message,@"sender_id"),
        @"receiverID":XCAV41Identity(message,@"receiver_id")};
}

static NSString *XCAV41CallbackSource(id source) {
    NSString *value = [source isKindOfClass:NSString.class] ? source : @"";
    return [@[@"native_ack", @"native_failure"] containsObject:value] ? value : @"native_ack";
}

static NSNumber *XCAV41Integer(id object, NSString *selector) {
    if (!XCAV33ABI(object, selector, "q16@0:8")) return nil;
    @try { return @(((int64_t (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(selector))); }
    @catch (__unused NSException *exception) { return nil; }
}

static NSDictionary *XCAV41SanitizedReceipt(id receipt) {
    if (![receipt isKindOfClass:NSDictionary.class]) return @{};
    NSMutableDictionary *value = [NSMutableDictionary dictionary];
    for (NSString *key in @[@"uuid", @"senderID", @"receiverID", @"serverMessageID", @"nativeErrorDomain"])
        value[key] = [XCAV33ID(receipt[key]) copy];
    if (![value[@"uuid"] length] || ![value[@"senderID"] length] || ![value[@"receiverID"] length] ||
        ![receipt[@"success"] isKindOfClass:NSNumber.class] || ![receipt[@"errorPresent"] isKindOfClass:NSNumber.class]) return @{};
    value[@"callbackSource"] = XCAV41CallbackSource(receipt[@"callbackSource"]);
    value[@"rawSuccess"] = @([receipt[@"rawSuccess"] isKindOfClass:NSNumber.class] ?
        [receipt[@"rawSuccess"] boolValue] : [receipt[@"success"] boolValue]);
    value[@"success"] = @([receipt[@"success"] boolValue] && ![value[@"callbackSource"] isEqual:@"native_failure"]);
    value[@"errorPresent"] = @([receipt[@"errorPresent"] boolValue]);
    for (NSString *key in @[@"nativeErrorCode", @"sendStatus", @"extraStatus"]) {
        id number = receipt[key];
        if ([number isKindOfClass:NSNumber.class] && isfinite([number doubleValue])) value[key] = @([number longLongValue]);
    }
    if (!value[@"nativeErrorCode"]) value[@"nativeErrorCode"] = @0;
    NSString *shape = [receipt[@"errorShape"] isKindOfClass:NSString.class] ? receipt[@"errorShape"] : @"";
    value[@"errorShape"] = [@[@"none", @"ns_error", @"non_ns_error"] containsObject:shape] ? shape : @"unknown";
    value[@"antiSpanReasonPresent"] = @([receipt[@"antiSpanReasonPresent"] isKindOfClass:NSNumber.class] &&
        [receipt[@"antiSpanReasonPresent"] boolValue]);
    value[@"antiSpanReasonValueRecorded"] = @NO;
    return value.copy;
}

static NSDictionary *XCAV41NativeReceiptSnapshot(id message, BOOL success, id error,
        NSString *serverID, NSString *callbackSource) {
    NSMutableDictionary *value = [XCAV41MessageIdentity(message) mutableCopy];
    BOOL hasError = error != nil && error != NSNull.null;
    value[@"callbackSource"] = XCAV41CallbackSource(callbackSource);
    value[@"success"] = @(success); value[@"errorPresent"] = @(hasError);
    value[@"serverMessageID"] = [XCAV33ID(serverID) copy];
    value[@"nativeErrorDomain"] = @""; value[@"nativeErrorCode"] = @0;
    value[@"errorShape"] = hasError ? @"non_ns_error" : @"none";
    if ([error isKindOfClass:NSError.class]) {
        value[@"nativeErrorDomain"] = [XCAV33ID([error domain]) copy];
        value[@"nativeErrorCode"] = @([error code]); value[@"errorShape"] = @"ns_error";
    }
    NSNumber *sendStatus = XCAV41Integer(message,@"sendStatus"), *extraStatus = XCAV41Integer(message,@"extraStatus");
    if (sendStatus) value[@"sendStatus"] = sendStatus;
    if (extraStatus) value[@"extraStatus"] = extraStatus;
    id antiSpam = XCAV33Object(message,@"antiSpanReason");
    value[@"antiSpanReasonPresent"] = @([antiSpam isKindOfClass:NSString.class] && [antiSpam length] > 0);
    return XCAV41SanitizedReceipt(value.copy);
}

// Begin portable V41 ACK policy.
static int XCAV41AckMatches(int known, int conflict, const char *account, const char *currentAccount,
        const char *sender, const char *receiver, const char *target) {
    return known && !conflict && account && *account && currentAccount && sender && receiver && target &&
        strcmp(account,currentAccount) == 0 && strcmp(account,sender) == 0 && strcmp(target,receiver) == 0;
}
static int XCAV41AckBindingMayExpire(int active, double terminalAt, double now) {
    return !active && terminalAt > 0 && now - terminalAt >= 600.0;
}
static int XCAV41AckTerminalBindingsOverLimit(unsigned long count) {
    return count > 512;
}
// End portable V41 ACK policy.
static NSString *XCAV33LinkNote(NSString *link) {
    NSURLComponents *parts = link.length ? [NSURLComponents componentsWithString:link] : nil;
    if (link.length > 512 || ![parts.scheme.lowercaseString isEqual:@"xhsdiscover"] ||
        ![parts.host.lowercaseString isEqual:@"item"] || parts.user.length || parts.password.length ||
        parts.port || parts.fragment.length || ![parts.percentEncodedPath isEqual:parts.path] ||
        ![parts.path hasPrefix:@"/discovery."]) return @"";
    NSString *note = [parts.path substringFromIndex:[@"/discovery." length]];
    return note.length == 24 && [note rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet].location == NSNotFound ? note.lowercaseString : @"";
}

@interface XCAV33NativeJob : NSObject
@property(nonatomic, copy) NSString *key;
@property(nonatomic, copy) NSDictionary *candidate;
@property(nonatomic, copy) NSDictionary *context;
@property(nonatomic, strong) XCASingleVerification *verification;
@property(nonatomic) NSUInteger sequence;
@property(nonatomic) NSTimeInterval acceptedAt;
@property(nonatomic) NSTimeInterval startedAt;
@property(nonatomic) NSTimeInterval finishedAt;
@property(nonatomic, copy) NSString *status;
@property(nonatomic, copy) NSString *reason;
@property(nonatomic, copy) NSDictionary *latest;
@property(nonatomic, copy) NSDictionary *facts;
@property(nonatomic, strong) id card;
@property(nonatomic, copy) NSString *text;
@property(nonatomic, copy) NSDictionary *raw;
@property(nonatomic) BOOL followReadPending;
@property(nonatomic) BOOL queuedIntentPersisted;
@property(nonatomic) NSUInteger readRetryCount;
@property(nonatomic) NSTimeInterval nextAttemptAt;
@property(nonatomic) NSTimeInterval followReadAt;
@property(nonatomic) NSTimeInterval lastPendingFailureAt;
@property(nonatomic, copy) NSDictionary *pendingFailureEvidence;
@property(nonatomic, copy) NSDictionary *resumeCheckpoint;
@property(nonatomic, copy) NSString *lastJournalPhase;
@property(nonatomic) BOOL mutationIntentThisAttempt;
@end
@implementation XCAV33NativeJob @end

@interface XCANativeTestQueueV33 ()
- (void)emit:(NSString *)kind job:(XCAV33NativeJob *)job extra:(NSDictionary *)extra;
- (void)drain;
- (void)poll;
- (void)publish;
- (void)schedulePoll;
- (BOOL)rawMatches:(NSDictionary *)candidate raw:(NSDictionary *)raw reason:(NSString **)reason;
- (BOOL)persistVerification:(XCASingleVerification *)verification phase:(NSString *)phase result:(NSString *)result;
- (void)preflightAndStart:(XCAV33NativeJob *)job;
- (BOOL)persistJob:(XCAV33NativeJob *)job phase:(NSString *)phase result:(NSString *)result;
- (void)restoreQueuedJobs;
- (void)finishPreflight:(XCAV33NativeJob *)job reason:(NSString *)reason;
- (void)scheduleFreshReadRetry:(XCAV33NativeJob *)job reason:(NSString *)reason;
- (void)prepareDependenciesAndStart:(XCAV33NativeJob *)job state:(NSString *)state;
- (void)startPreparedJob:(XCAV33NativeJob *)job state:(NSString *)state;
- (void)compactTerminalJobs;
- (void)registerAckReceiptsForJob:(XCAV33NativeJob *)job entry:(NSDictionary *)entry terminal:(BOOL)terminal;
- (void)updateAckReceiptStateForJob:(XCAV33NativeJob *)job terminal:(BOOL)terminal;
- (void)pruneAckReceipts;
- (void)recordAckReceipt:(NSDictionary *)receipt;
- (void)detachPendingJobsV44:(NSString *)reason;
@end

@implementation XCANativeTestQueueV33 {
    NSMutableArray<XCAV33NativeJob *> *_jobs;
    NSMutableDictionary<NSString *, XCAV33NativeJob *> *_byKey;
    NSMutableSet<NSString *> *_users;
    NSArray<NSString *> *_templates;
    NSDictionary *_context;
    BOOL _enabled;
    NSUInteger _active, _peakActive, _sequence;
    NSUInteger _receivedRecordOffers, _accepted, _started, _completed, _failed, _duplicateComments, _rejected;
    NSUInteger _skipped;
    NSUInteger _missingRaw, _identityConflicts, _missingCard, _missingText, _ambiguous;
    BOOL _pollScheduled;
    NSDictionary *_published;
    XCAExecutionLedgerV36 *_ledger;
    BOOL _journalBlocked;
    NSMutableDictionary<NSString *, NSMutableDictionary *> *_ackBindings;
    NSMutableDictionary<NSString *, NSMutableArray<NSDictionary *> *> *_ackHistory;
    NSUInteger _ackReceiptCount;
    NSTimeInterval _nextJobNotBeforeUptime;
    NSTimeInterval _lastJobCooldownOriginUptimeV48;
    NSTimeInterval _lastJobFinishedAt;
    BOOL _restoring;
}

+ (instancetype)shared {
    static XCANativeTestQueueV33 *shared; static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [self new]; }); return shared;
}

- (instancetype)init {
    if ((self = [super init])) {
        _jobs = [NSMutableArray array]; _byKey = [NSMutableDictionary dictionary];
        _users = [NSMutableSet set]; _templates = @[]; _context = @{};
        _ackBindings = [NSMutableDictionary dictionary]; _ackHistory = [NSMutableDictionary dictionary];
        id stored = [NSUserDefaults.standardUserDefaults objectForKey:@"XCANativeTestQueueJournalV32"];
        _journalBlocked = stored && ![stored isKindOfClass:NSDictionary.class];
        NSDictionary *legacyQueue = [stored isKindOfClass:NSDictionary.class] ? stored : @{};
        if (!_journalBlocked) for (id key in legacyQueue.allKeys) {
            id entry = legacyQueue[key];
            if (![key isKindOfClass:NSString.class] || ![entry isKindOfClass:NSDictionary.class] ||
                ![entry[@"phase"] isKindOfClass:NSString.class] || ![entry[@"accountID"] isKindOfClass:NSString.class] ||
                ![entry[@"userID"] isKindOfClass:NSString.class] || ![entry[@"commentID"] isKindOfClass:NSString.class] ||
                ![entry[@"noteID"] isKindOfClass:NSString.class] || ![entry[@"enableEpoch"] isKindOfClass:NSNumber.class] ||
                ![entry[@"cutoffAt"] isKindOfClass:NSNumber.class] || !isfinite([entry[@"cutoffAt"] doubleValue])) {
                _journalBlocked = YES; break;
            }
            if ([entry[@"phase"] isEqual:@"queued"]) {
                NSDictionary *candidate = entry[@"candidate"];
                NSDictionary *raw = entry[@"rawCardRow"];
                if (![candidate isKindOfClass:NSDictionary.class] || ![raw isKindOfClass:NSDictionary.class] ||
                    ![candidate[@"timestamp"] isKindOfClass:NSNumber.class] ||
                    ![entry[@"messageText"] isKindOfClass:NSString.class] ||
                    ![raw[@"type"] isKindOfClass:NSNumber.class]) { _journalBlocked = YES; break; }
                for (NSString *field in @[@"accountID", @"commentID", @"noteID", @"userID"])
                    if (![candidate[field] isKindOfClass:NSString.class]) _journalBlocked = YES;
                for (NSString *field in @[@"readRetryCount", @"nextAttemptAt"]) {
                    id value = entry[field];
                    if (value && (![value isKindOfClass:NSNumber.class] || !isfinite([value doubleValue]) ||
                        [value doubleValue] < 0 || ([field isEqual:@"readRetryCount"] &&
                        floor([value doubleValue]) != [value doubleValue]))) _journalBlocked = YES;
                }
            }
        }
        id legacyVerification = [NSUserDefaults.standardUserDefaults objectForKey:@"XCASingleVerificationJournalV19"];
        if (legacyVerification && ![legacyVerification isKindOfClass:NSDictionary.class]) _journalBlocked = YES;
        _ledger = XCAExecutionLedgerV36.shared;
        if (!_journalBlocked) _journalBlocked = ![_ledger migrateLegacyQueue:legacyQueue verification:legacyVerification ?: @{}];
        [self publish];
    }
    return self;
}

- (void)emit:(NSString *)kind job:(XCAV33NativeJob *)job extra:(NSDictionary *)extra {
    NSMutableDictionary *detail = [@{
        @"queueVersion":XCAPluginVersion, @"executionMode":@"native_automation",
        @"actualActionsEnabled":@YES, @"actionsInvoked":@NO,
        @"followOrSendInvoked":@NO, @"recipientDeliveryProven":@NO,
        @"testAccountOnly":@NO, @"dispatchFeature":@"XCA_SERIAL_COMMENT_WORKFLOW_V44",
        @"concurrencyLimitConfigured":@YES, @"concurrencyLimit":@1,
        @"interJobDelaySeconds":@(XCATimingSettingsV48.shared.workflowIntervalSeconds), @"activeJobs":@(_active),
        @"accountID":_context[@"accountID"] ?: @"", @"runID":_context[@"runID"] ?: @"",
        @"enableEpoch":_context[@"enableEpoch"] ?: @0
    } mutableCopy];
    if (job) {
        detail[@"jobKey"] = job.key ?: @""; detail[@"sequence"] = @(job.sequence);
        detail[@"commentID"] = job.candidate[@"commentID"] ?: @"";
        detail[@"noteID"] = job.candidate[@"noteID"] ?: @"";
        detail[@"userID"] = job.candidate[@"userID"] ?: @"";
        detail[@"status"] = job.status ?: @""; detail[@"reason"] = job.reason ?: @"";
    }
    [detail addEntriesFromDictionary:extra ?: @{}];
    XCAV33ExecutionEventObserver observer = self.eventObserver;
    if (observer) observer(kind, detail.copy);
}

- (BOOL)validContext:(NSDictionary *)context {
    if (![context isKindOfClass:NSDictionary.class]) return NO;
    NSString *account = context[@"accountID"], *run = context[@"runID"];
    NSNumber *epoch = context[@"enableEpoch"], *cutoff = context[@"cutoffAt"];
    if (![account isKindOfClass:NSString.class] || account.length != 24 ||
        ![run isKindOfClass:NSString.class] || !run.length ||
        ![epoch isKindOfClass:NSNumber.class] || [epoch integerValue] < 1 ||
        ![cutoff isKindOfClass:NSNumber.class] || !isfinite([cutoff doubleValue]) ||
        [cutoff doubleValue] <= 0) return NO;
    return XCASingleUserIdentityValid(account.UTF8String);
}
- (BOOL)startWithContext:(NSDictionary *)context {
    if (![self validContext:context] || _journalBlocked || !_ledger.ready) return NO;
    void (^work)(void) = ^{
        if (self->_enabled && [self->_context[@"runID"] isEqual:context[@"runID"]] &&
            [self->_context[@"accountID"] isEqual:context[@"accountID"]] &&
            [self->_context[@"enableEpoch"] isEqual:context[@"enableEpoch"]] &&
            [self->_context[@"cutoffAt"] isEqual:context[@"cutoffAt"]]) {
            [self drain]; [self publish]; return;
        }
        [self stop];
        NSMutableDictionary *adjusted = [context mutableCopy];
        adjusted[@"runStart"] = context[@"cutoffAt"];
        self->_enabled = YES; self->_context = adjusted.copy;
        // Also covers a process restart between native completion and queue poll.
        self->_lastJobCooldownOriginUptimeV48 = NSProcessInfo.processInfo.systemUptime;
        self->_nextJobNotBeforeUptime = XCASerialWorkflowAfterTerminalWithIntervalV48(
            self->_lastJobCooldownOriginUptimeV48,XCATimingSettingsV48.shared.workflowIntervalSeconds);
        for (XCAV33NativeJob *job in self->_jobs) if ([job.status isEqual:@"running"]) {
            job.status = @"stopped_context_changed"; job.reason = @"new_execution_epoch_no_retry";
        }
        self->_active = 0;
        [self->_users removeAllObjects];
        [self emit:@"native_test_queue_started_v33" job:nil extra:@{
            @"queueStatePersisted":@YES, @"foregroundOnly":@YES, @"dynamicAllPageArrival":@YES }];
        [self restoreQueuedJobs];
        [self drain]; [self publish];
    };
    if (NSThread.isMainThread) work(); else dispatch_async(dispatch_get_main_queue(), work);
    return YES;
}

- (void)stop {
    void (^work)(void) = ^{
        [self detachPendingJobsV44:@"queue_disabled_checkpoint_retained"];
        [self emit:@"native_test_queue_stopped_v33" job:nil extra:@{}]; [self publish];
    };
    if (NSThread.isMainThread) work(); else dispatch_async(dispatch_get_main_queue(), work);
}
- (void)pause {
    void (^work)(void) = ^{
        [self detachPendingJobsV44:@"foreground_paused_checkpoint_retained"];
        [self emit:@"automation_foreground_paused_v36" job:nil extra:@{ @"queuedIntentsRetained":@YES,
            @"confirmedStageContinuationAllowed":@YES, @"mutationReplayAllowed":@NO,
            @"ledgerWriteBlocked":@(self->_journalBlocked) }];
        [self publish];
    };
    if (NSThread.isMainThread) work(); else dispatch_async(dispatch_get_main_queue(),work);
}

- (void)detachPendingJobsV44:(NSString *)reason {
    _enabled = NO; _active = 0; [_users removeAllObjects];
    for (XCAV33NativeJob *job in _jobs) {
        if (![job.status isEqual:@"running"] && ![job.status isEqual:@"queued"]) continue;
        if ([job.status isEqual:@"running"]) {
            _lastJobCooldownOriginUptimeV48 = NSProcessInfo.processInfo.systemUptime;
            _nextJobNotBeforeUptime = XCASerialWorkflowAfterTerminalWithIntervalV48(
                _lastJobCooldownOriginUptimeV48,XCATimingSettingsV48.shared.workflowIntervalSeconds);
        }
        // Capture the confirmed stages before reset invalidates callbacks. The
        // durable lastJournalPhase keeps every uncertain intent visible.
        NSDictionary *current = job.verification.diagnostics;
        NSDictionary *checkpoint = [current[@"commentID"] isEqual:job.candidate[@"commentID"]] ?
            current : job.latest ?: @{};
        job.latest = checkpoint; job.followReadPending = NO;
        job.status = @"pending_resume"; job.reason = reason;
        if (![self persistJob:job phase:@"suspended" result:reason]) _journalBlocked = YES;
        [job.verification resetForRun:nil];
        job.latest = checkpoint;
        if (![self persistJob:job phase:@"suspended" result:reason]) _journalBlocked = YES;
        XCARecoveryDecisionV44 decision = XCAV44RecoveryForEntry([_ledger entryForKey:job.key] ?: @{});
        [self emit:@"automation_workflow_checkpoint_retained_v44" job:job extra:@{
            @"recoveryDecision":@(decision), @"needsReview":@(decision == XCARecoveryNeedsReviewV44),
            @"unknownSubmissionMayReplay":@NO, @"pendingIntentRetained":@YES }];
        [XCANativeChatPreparationV36.shared releaseUserID:job.candidate[@"userID"] accountID:job.context[@"accountID"]];
        job.status = @"paused_detached"; job.card = nil; job.text = nil; job.facts = nil; job.raw = nil;
    }
    [_jobs removeAllObjects]; [_byKey removeAllObjects];
}

- (void)setTemplates:(NSArray<NSString *> *)templates {
    NSMutableArray *safe = [NSMutableArray array];
    for (id value in templates) if ([value isKindOfClass:NSString.class] && [value length] <= 4096 && [value length])
        [safe addObject:value];
    NSArray *copy = safe.copy;
    void (^work)(void) = ^{ self->_templates = copy; [self publish]; };
    if (NSThread.isMainThread) work(); else dispatch_async(dispatch_get_main_queue(), work);
}

- (BOOL)executionContextCurrent:(NSDictionary *)context {
    return UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
        [self receiptContextCurrentV44:context] && self.contextValidator && self.contextValidator(_context);
}
- (BOOL)receiptContextCurrentV44:(NSDictionary *)context {
    NSDictionary *monitoring = XCADurableInboxV33.shared.monitoringContext;
    if (!NSThread.isMainThread || !_enabled || _journalBlocked || !_ledger.ready ||
        ![_context[@"accountID"] isEqual:context[@"accountID"]] || ![_context[@"runID"] isEqual:context[@"runID"]] ||
        ![_context[@"runStart"] isEqual:context[@"runStart"]] || ![monitoring[@"monitoringEnabled"] boolValue] ||
        [monitoring[@"storageFailure"] boolValue] || ![monitoring[@"enableEpoch"] isEqual:_context[@"enableEpoch"]]) return NO;
    id manager = XCAV33Object((id)NSClassFromString(@"XYSessionManager"), @"sharedManager");
    id user = XCAV33Object(manager, @"user");
    NSString *account = XCAV33ID(XCAV33Object(user, @"userId"));
    if (!account.length) account = XCAV33ID(XCAV33Object(user, @"userid"));
    return [account isEqual:_context[@"accountID"]] &&
        self.receiptContextValidatorV44 && self.receiptContextValidatorV44(_context);
}

- (id)verifiedChatForUser:(NSString *)user account:(NSString *)account reason:(NSString **)reason {
    id prepared = [XCANativeChatPreparationV36.shared verifiedChatForUserID:user accountID:account];
    if (prepared) return prepared;
    id cls = (id)NSClassFromString(@"XYPMMessageDataBaseManager");
    if (!XCAV33ABI(cls, @"chatWithChatUserId:", "@24@0:8@16")) {
        if (reason) *reason = @"cached_chat_lookup_abi_missing"; return nil;
    }
    id chat = nil;
    @try { chat = ((id (*)(id, SEL, id))objc_msgSend)(cls, NSSelectorFromString(@"chatWithChatUserId:"), user); }
    @catch (__unused NSException *exception) { if (reason) *reason = @"cached_chat_lookup_exception"; return nil; }
    Class expected = NSClassFromString(@"XYPMMessageChatModel");
    BOOL shape = expected && [chat isKindOfClass:expected] &&
        [XCAV33ID(XCAV33Object(chat, @"userId")) isEqual:user] &&
        [XCAV33ID(XCAV33Object(chat, @"ownerUserId")) isEqual:account] &&
        XCAV33ABI(chat, @"isGroup", "B16@0:8") && XCAV33ABI(chat, @"ownerUserCorrect", "B16@0:8");
    if (!shape) { if (reason) *reason = @"same_account_cached_chat_missing_or_mismatched"; return nil; }
    @try {
        BOOL group = ((BOOL (*)(id, SEL))objc_msgSend)(chat, NSSelectorFromString(@"isGroup"));
        BOOL owner = ((BOOL (*)(id, SEL))objc_msgSend)(chat, NSSelectorFromString(@"ownerUserCorrect"));
        if (group || !owner) { if (reason) *reason = @"cached_chat_group_or_owner_invalid"; return nil; }
    } @catch (__unused NSException *exception) { if (reason) *reason = @"cached_chat_owner_getter_exception"; return nil; }
    return chat;
}

- (id)cardForCandidate:(NSDictionary *)candidate raw:(NSDictionary *)raw reason:(NSString **)reason {
    if (![self rawMatches:candidate raw:raw reason:reason]) return nil;
    NSDictionary *user = XCAV33Dictionary(raw[@"user_info"]), *content = XCAV33Dictionary(raw[@"main_content_info"]);
    NSDictionary *background = XCAV33Dictionary(raw[@"background_info"]);
    NSString *link = XCAV33Text(content[@"link"], 512), *commentText = XCAV33Text(content[@"content"], 4096);
    NSString *image = XCAV33Text(background[@"image"], 1024), *rawNickname = XCAV33Text(user[@"nick_name"], 256);
    NSString *rawNicknameField = rawNickname.length ? @"original_response_user_info.nick_name" : @"original_response_user_info.nickname";
    if (!rawNickname.length) rawNickname = XCAV33Text(user[@"nickname"], 256);
    NSString *nativeNickname = @"", *fallbackReason = @"not_required";
    id nicknameChat = nil;
    if (!rawNickname.length) {
        nicknameChat = [self verifiedChatForUser:candidate[@"userID"] account:_context[@"accountID"] reason:&fallbackReason];
        nativeNickname = XCAV33Text(XCAV33Object(nicknameChat, @"nickname"), 256);
        if (nicknameChat && !nativeNickname.length) fallbackReason = @"native_chat_nickname_missing_or_invalid";
    }
    BOOL rawIdentityMatches = [XCAV33ID(user[@"user_id"]) isEqual:candidate[@"userID"]];
    BOOL nativeIdentityBound = nicknameChat &&
        [XCAV33ID(XCAV33Object(nicknameChat, @"userId")) isEqual:candidate[@"userID"]] &&
        [XCAV33ID(XCAV33Object(nicknameChat, @"ownerUserId")) isEqual:_context[@"accountID"]];
    XCACardNicknameSourceV33 nicknameSource = XCACardNicknameSelectV33(
        rawNickname.length, nativeNickname.length, rawIdentityMatches, nativeIdentityBound);
    NSString *nickname = nicknameSource == XCACardNicknameRawV33 ? rawNickname :
        (nicknameSource == XCACardNicknameVerifiedChatV33 ? nativeNickname : @"");
    NSString *nicknameProvenance = nicknameSource == XCACardNicknameRawV33 ? rawNicknameField :
        (nicknameSource == XCACardNicknameVerifiedChatV33 ? @"same_account_same_user_cached_chat.nickname" : @"unresolved");
    NSMutableArray *fieldNames = [NSMutableArray array];
    NSMutableDictionary *fieldTypes = [NSMutableDictionary dictionary];
    for (id key in user) if ([key isKindOfClass:NSString.class] && [key length] <= 64 && XCAV33ID(key).length)
        [fieldNames addObject:key];
    [fieldNames sortUsingSelector:@selector(compare:)];
    if (fieldNames.count > 32) [fieldNames removeObjectsInRange:NSMakeRange(32, fieldNames.count - 32)];
    for (NSString *key in fieldNames) fieldTypes[key] = NSStringFromClass([user[key] class]) ?: @"unknown";
    NSDictionary *nicknameEvidence = @{
        @"nicknameSource":nicknameProvenance, @"nicknameAvailable":@(nickname.length > 0),
        @"nicknameFallback":@"chat.nickname", @"nicknameFallbackUsed":@(nicknameSource == XCACardNicknameVerifiedChatV33),
        @"nicknameNativeIdentityBound":@(nativeIdentityBound),
        @"nicknameFallbackReason":nickname.length ? @"resolved" : (fallbackReason ?: @"native_chat_nickname_missing_or_invalid"),
        @"rawUserFieldNames":fieldNames.copy, @"rawUserFieldTypes":fieldTypes.copy,
        @"nicknameValueRecorded":@NO, @"rawTextRecorded":@NO };
    NSMutableArray *missing = [NSMutableArray array];
    if (!link.length) [missing addObject:@"main_content_info.link"];
    if (![content[@"content"] isKindOfClass:NSString.class]) [missing addObject:@"main_content_info.content"];
    if (!image.length) [missing addObject:@"background_info.image"];
    if (!nickname.length) [missing addObject:@"user_info.nickname"];
    if (missing.count) {
        if (reason) *reason = @"raw_card_fields_missing";
        NSMutableDictionary *evidence = [nicknameEvidence mutableCopy];
        [evidence addEntriesFromDictionary:@{ @"commentID":candidate[@"commentID"],
            @"missingFields":missing, @"reason":@"raw_card_fields_missing" }];
        [self emit:@"native_test_card_preflight_v33" job:nil extra:evidence.copy]; return nil;
    }
    if (![XCAV33LinkNote(link) isEqual:candidate[@"noteID"]]) {
        if (reason) *reason = @"raw_content_link_note_mismatch"; return nil;
    }
    Class cls = NSClassFromString(@"_TtC12XYMessageKit30ShareToMessageNoteCommentModel");
    NSArray *names = @[@"setCommentId:", @"setNoteId:", @"setComment:", @"setCommentVersion:",
        @"setChannel:", @"setNoteType:", @"setMessageTypeStr:", @"setLink:", @"setCover:",
        @"setCommentContent:", @"setRealCommentContent:", @"setNoteTitle:", @"setNickname:",
        @"setCommentImageUrl:", @"setCommentImageWidth:", @"setCommentImageHeight:"];
    NSArray *values = @[candidate[@"commentID"], NSNull.null, NSNull.null, @0, @6, @"normal",
        @"interactive_Lenovo_comments", link, image, commentText, @"", @"", nickname, @"", @0, @0];
    id allocated = cls && [cls isSubclassOfClass:NSObject.class] ? [cls alloc] : nil;
    if (!XCAV33ABI(allocated, @"init", "@16@0:8")) { if (reason) *reason = @"native_card_init_abi_unavailable"; return nil; }
    for (NSString *name in names) if (!XCAV33ABI(allocated, name, "v24@0:8@16")) {
        if (reason) *reason = @"native_card_setter_abi_unavailable";
        [self emit:@"native_test_card_preflight_v33" job:nil extra:@{ @"reason":@"native_card_setter_abi_unavailable", @"selector":name }]; return nil;
    }
    @try {
        id card = ((XCAV33InitIMP)objc_msgSend)(allocated, @selector(init));
        if (![card isKindOfClass:cls]) { if (reason) *reason = @"native_card_init_wrong_class"; return nil; }
        for (NSUInteger index = 0; index < names.count; index++) {
            id value = values[index] == NSNull.null ? nil : values[index];
            ((void (*)(id, SEL, id))objc_msgSend)(card, NSSelectorFromString(names[index]), value);
        }
        NSString *serialized = XCAV33Text(XCAV33Object(card, @"associateCommentJsonString"), 65536);
        NSDictionary *json = XCAV33Dictionary(serialized);
        NSString *nativeNote = XCAV33ID(XCAV33Object(card, @"noteId"));
        BOOL valid = [XCAV33ID(XCAV33Object(card, @"commentId")) isEqual:candidate[@"commentID"]] &&
            [XCAV33LinkNote(XCAV33Text(XCAV33Object(card, @"link"), 512)) isEqual:candidate[@"noteID"]] &&
            [XCAV33Text(XCAV33Object(card, @"nickname"), 256) isEqual:nickname] &&
            (!nativeNote.length || [nativeNote isEqual:candidate[@"noteID"]]) &&
            [json[@"type"] isEqual:@"shareComment"] && [XCAV33ID(json[@"commentId"]) isEqual:candidate[@"commentID"]] &&
            (!XCAV33ID(json[@"noteId"]).length || [XCAV33ID(json[@"noteId"]) isEqual:candidate[@"noteID"]]);
        NSMutableDictionary *evidence = [nicknameEvidence mutableCopy];
        [evidence addEntriesFromDictionary:@{ @"commentID":candidate[@"commentID"],
            @"noteID":candidate[@"noteID"], @"cardIdentityAndSerializationVerified":@(valid),
            @"constructionSource":@"verified_original_decoded_messages_row", @"rawTextRecorded":@NO,
            @"calibratedFixedCardFields":@YES, @"reason":valid ? @"ready" : @"card_identity_or_serialization_mismatch" }];
        [self emit:@"native_test_card_preflight_v33" job:nil extra:evidence.copy];
        if (!valid && reason) *reason = @"card_identity_or_serialization_mismatch";
        return valid ? card : nil;
    } @catch (__unused NSException *exception) { if (reason) *reason = @"native_card_construction_exception"; return nil; }
}

- (void)offerCommittedRows:(NSArray<NSDictionary *> *)records rawMessages:(NSArray<NSDictionary *> *)rawMessages
                  context:(NSDictionary *)context {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self offerCommittedRows:records rawMessages:rawMessages context:context]; }); return;
    }
    if (![self executionContextCurrent:_context] || ![context[@"enableEpoch"] isEqual:_context[@"enableEpoch"]] ||
        ![context[@"cutoffAt"] isEqual:_context[@"cutoffAt"]] || ![records isKindOfClass:NSArray.class] ||
        ![rawMessages isKindOfClass:NSArray.class]) return;
    for (id value in records) {
        _receivedRecordOffers++;
        if (![value isKindOfClass:NSDictionary.class]) { _rejected++; continue; }
        NSDictionary *record = value, *identity = XCAV33Dictionary(record[@"identity"]);
        double timestamp = [identity[@"timestampSecondsCandidate"] doubleValue];
        if (!XCAV33NativeFreshCandidate(timestamp, [_context[@"runStart"] doubleValue], NSDate.date.timeIntervalSince1970,
            [record[@"status"] isEqual:@"pending_analysis"], [record[@"eligibleAfterCutoff"] boolValue],
            [identity[@"ownRootStructuralCandidate"] boolValue], [record[@"accountID"] isEqual:_context[@"accountID"]],
            [record[@"enableEpoch"] isEqual:_context[@"enableEpoch"]],
            XCAV33ID(identity[@"commentID"]).length && XCAV33ID(identity[@"noteID"]).length && XCAV33ID(identity[@"userID"]).length) ||
            ![identity[@"referenceFieldPresenceVerified"] boolValue] ||
            [identity[@"referencePresent"] boolValue] || [identity[@"type"] doubleValue] != 166 ||
            [record[@"actionsInvoked"] boolValue] || [identity[@"userID"] isEqual:_context[@"accountID"]]) {
            _rejected++; continue;
        }
        NSString *key = [NSString stringWithFormat:@"%@/%@", _context[@"accountID"], identity[@"commentID"] ?: @""];
        if (_byKey[key]) { _duplicateComments++; continue; }
        NSMutableDictionary *candidate = [@{ @"accountID":_context[@"accountID"], @"runID":_context[@"runID"],
            @"enableEpoch":_context[@"enableEpoch"], @"commentID":identity[@"commentID"] ?: @"",
            @"noteID":identity[@"noteID"] ?: @"", @"userID":identity[@"userID"] ?: @"", @"timestamp":@(timestamp),
            @"classification":@"eligible", @"ownershipVerified":@YES, @"firstLevelVerified":@YES,
            @"identityComplete":@YES, @"freshForRun":@YES, @"committedRawOwnRootValidated":@YES } mutableCopy];
        NSDictionary *raw = nil; NSUInteger matchCount = 0;
        for (id item in rawMessages) if ([item isKindOfClass:NSDictionary.class]) {
            NSDictionary *message = item, *content = XCAV33Dictionary(message[@"main_content_info"]);
            if ([XCAV33ID(content[@"biz_id"]) isEqual:candidate[@"commentID"]]) { raw = message; matchCount++; }
        }
        NSString *reason = nil;
        if (matchCount != 1 || ![self rawMatches:candidate raw:raw reason:&reason]) {
            _missingRaw++; [self emit:@"native_test_candidate_rejected_v33" job:nil extra:@{ @"commentID":candidate[@"commentID"],
                @"reason":matchCount != 1 ? @"unique_original_raw_row_missing" : reason ?: @"raw_identity_conflict" }]; continue;
        }
        NSString *interaction = XCAV33ID(identity[@"interactionID"]);
        if (interaction.length && ![XCAV33ID(raw[@"id"]) isEqual:interaction]) {
            _identityConflicts++; [self emit:@"native_test_candidate_rejected_v33" job:nil extra:@{
                @"commentID":candidate[@"commentID"], @"reason":@"committed_message_id_raw_row_conflict" }]; continue;
        }
        NSDictionary *facts = @{ @"probeAccepted":@YES, @"runID":_context[@"runID"], @"accountID":_context[@"accountID"],
            @"userID":candidate[@"userID"], @"commentID":candidate[@"commentID"], @"noteID":candidate[@"noteID"],
            @"followStateKnown":@NO, @"followStateConflict":@NO, @"followed":@NO };
        if (!_templates.count) { _missingText++; [self emit:@"native_test_candidate_rejected_v33" job:nil extra:@{ @"commentID":candidate[@"commentID"], @"reason":@"template_missing" }]; continue; }
        NSUInteger index = arc4random_uniform((uint32_t)_templates.count);
        candidate[@"templateIndex"] = @(index); candidate[@"templateCount"] = @(_templates.count);
        [self offerCommittedCandidate:candidate.copy rawMessage:raw facts:facts card:nil text:_templates[index]];
    }
    [self drain]; [self publish];
}

- (BOOL)rawMatches:(NSDictionary *)candidate raw:(NSDictionary *)raw reason:(NSString **)reason {
    if (![raw isKindOfClass:NSDictionary.class]) { if (reason) *reason = @"raw_response_row_missing"; return NO; }
    NSDictionary *content = [raw[@"main_content_info"] isKindOfClass:NSDictionary.class] ? raw[@"main_content_info"] : @{};
    NSDictionary *background = [raw[@"background_info"] isKindOfClass:NSDictionary.class] ? raw[@"background_info"] : @{};
    NSDictionary *user = [raw[@"user_info"] isKindOfClass:NSDictionary.class] ? raw[@"user_info"] : @{};
    NSDictionary *extra = XCAV33Dictionary(raw[@"extra_info"]);
    NSString *comment = XCAV33ID(content[@"biz_id"]), *note = XCAV33ID(background[@"biz_id"]), *userID = XCAV33ID(user[@"user_id"]);
    BOOL referenceSeen = raw[@"reference_info"] != nil && raw[@"reference_info"] != NSNull.null;
    BOOL own = [XCAV33ID(extra[@"noteUserId"]) isEqual:_context[@"accountID"]];
    BOOL shape = [raw[@"type"] isKindOfClass:NSNumber.class] && [raw[@"type"] doubleValue] == 166 && !referenceSeen && own;
    if (!comment.length || !note.length || !userID.length || !shape ||
        ![comment isEqual:XCAV33ID(candidate[@"commentID"])] || ![note isEqual:XCAV33ID(candidate[@"noteID"])] ||
        ![userID isEqual:XCAV33ID(candidate[@"userID"])] || [userID isEqual:_context[@"accountID"]] ||
        (XCAV33ID(extra[@"noteId"]).length && ![XCAV33ID(extra[@"noteId"]) isEqual:note])) {
        if (reason) *reason = !shape ? @"raw_identity_not_verified_own_root" : @"candidate_raw_identity_conflict"; return NO;
    }
    return YES;
}

- (void)offerCommittedCandidate:(NSDictionary *)candidate rawMessage:(NSDictionary *)rawMessage
                           facts:(NSDictionary *)facts card:(id)card text:(NSString *)text {
    if (![candidate isKindOfClass:NSDictionary.class]) return;
    void (^work)(void) = ^{
        if (!self->_enabled || ![self->_context[@"accountID"] isEqual:candidate[@"accountID"]] ||
            ![self->_context[@"runID"] isEqual:candidate[@"runID"]] ||
            ![self->_context[@"enableEpoch"] isEqual:candidate[@"enableEpoch"]]) { self->_rejected++; return; }
        if (self.contextValidator && !self.contextValidator(self->_context)) { self->_rejected++; return; }
        NSString *reason = nil;
        if (![self rawMatches:candidate raw:rawMessage reason:&reason]) { self->_identityConflicts++; [self emit:@"native_test_candidate_rejected_v33" job:nil extra:@{@"reason":reason ?: @"raw_identity_conflict", @"commentID":candidate[@"commentID"] ?: @""}]; return; }
        NSString *account = XCAV33ID(candidate[@"accountID"]), *comment = XCAV33ID(candidate[@"commentID"]), *user = XCAV33ID(candidate[@"userID"]);
        NSString *key = [NSString stringWithFormat:@"%@/%@", account, comment];
        if (self->_byKey[key]) { self->_duplicateComments++; [self emit:@"native_test_candidate_duplicate_v33" job:nil extra:@{@"jobKey":key}]; return; }
        NSDictionary *previous = [self->_ledger entryForKey:key];
        if (!self->_ledger.ready) {
            self->_journalBlocked = YES; self->_rejected++;
            [self emit:@"automation_execution_ledger_unavailable_v36" job:nil extra:@{
                @"commentID":comment, @"reason":@"execution_receipt_read_failed_before_admission", @"actionsInvoked":@NO }]; return;
        }
        XCARecoveryDecisionV44 recovery = previous ? XCAV44RecoveryForEntry(previous) : XCARecoveryStartV44;
        if (previous && (![previous[@"accountID"] isEqual:account] ||
            ![previous[@"userID"] isEqual:user] || ![previous[@"noteID"] isEqual:candidate[@"noteID"]])) {
            self->_identityConflicts++; [self emit:@"native_test_candidate_rejected_v33" job:nil extra:@{
                @"jobKey":key, @"reason":@"durable_workflow_identity_conflict" }]; return;
        }
        if (previous && (recovery == XCARecoveryCompleteV44 || recovery == XCARecoveryNeedsReviewV44 ||
            ![previous[@"enableEpoch"] isEqual:self->_context[@"enableEpoch"]] ||
            ![previous[@"cutoffAt"] isEqual:self->_context[@"cutoffAt"]])) {
            self->_duplicateComments++;
            [self emit:@"native_test_candidate_duplicate_v33" job:nil extra:@{ @"jobKey":key,
                @"reason":@"persistent_mutation_or_terminal_receipt_no_replay", @"previousPhase":previous[@"phase"] ?: @"",
                @"needsReview":@(recovery == XCARecoveryNeedsReviewV44), @"recoveryDecision":@(recovery) }]; return;
        }
        if (![text isKindOfClass:NSString.class] || !text.length) { self->_missingText++; [self emit:@"native_test_candidate_rejected_v33" job:nil extra:@{@"reason":@"template_missing"}]; return; }
        NSMutableDictionary *copy = [candidate mutableCopy]; copy[@"accountID"] = account; copy[@"commentID"] = comment; copy[@"userID"] = user;
        copy[@"committedRawOwnRootValidated"] = @YES;
        XCAV33NativeJob *job = [XCAV33NativeJob new]; job.key = key; job.candidate = copy.copy; job.context = self->_context;
        job.sequence = self->_sequence++; job.acceptedAt = [previous[@"acceptedAt"] doubleValue] > 0 ?
            [previous[@"acceptedAt"] doubleValue] : NSDate.date.timeIntervalSince1970;
        job.status = @"queued"; job.reason = previous ? @"durable_safe_stage_continuation" : @"validated_committed_raw_row";
        job.resumeCheckpoint = previous ? XCAV44Checkpoint(previous) : @{};
        job.latest = job.resumeCheckpoint;
        job.lastJournalPhase = previous[@"lastJournalPhase"] ?: previous[@"phase"] ?: @"queued";
        job.readRetryCount = [previous[@"readRetryCount"] unsignedIntegerValue];
        job.nextAttemptAt = MIN([previous[@"nextAttemptAt"] doubleValue], job.acceptedAt + 30.0);
        XCAV33NativeVerification *verification = [XCAV33NativeVerification new]; verification.queue = self;
        job.verification = verification; job.facts = facts; job.card = card; job.text = text; job.raw = rawMessage;
        self->_byKey[key] = job; [self->_jobs addObject:job];
        if (![self persistJob:job phase:@"queued" result:@"pending_preflight"]) {
            job.status = @"blocked"; job.reason = @"queue_journal_write_failed_before_mutation"; self->_rejected++;
            BOOL mutationRecorded = previous && ![previous[@"phase"] isEqual:@"queued"];
            BOOL mayReoffer = XCAV35NativeMayReofferUnpersistedIntent(job.queuedIntentPersisted,
                job.startedAt > 0, mutationRecorded, self->_journalBlocked);
            [self emit:@"native_test_candidate_rejected_v33" job:job extra:@{
                @"reason":job.reason, @"retryAdmissionWithoutMutationAllowed":@(mayReoffer),
                @"durableInboxRetainsComment":@YES, @"actionsInvoked":@NO }];
            if (mayReoffer) {
                [self->_byKey removeObjectForKey:key];
                [self->_jobs removeObjectIdenticalTo:job];
            }
        } else {
            job.queuedIntentPersisted = YES; self->_accepted++;
            [self emit:@"native_test_candidate_queued_v33" job:job extra:@{@"rawRowIdentityValidated":@YES, @"sameResponseRowRequired":@YES, @"queuedIntentPersisted":@YES}];
        }
        [self drain]; [self publish];
    };
    if (NSThread.isMainThread) work(); else dispatch_async(dispatch_get_main_queue(), work);
}

- (void)timingSettingsChangedV48 {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self timingSettingsChangedV48]; }); return; }
    if (_lastJobCooldownOriginUptimeV48 > 0) _nextJobNotBeforeUptime = XCASerialWorkflowAfterTerminalWithIntervalV48(
        _lastJobCooldownOriginUptimeV48,XCATimingSettingsV48.shared.workflowIntervalSeconds);
    if (_enabled) [self drain];
    [self publish];
}

- (void)drain {
    if (_restoring) return;
    if (![self executionContextCurrent:_context]) {
        if (_active || _jobs.count) [self schedulePoll];
        return;
    }
    BOOL pending = NO;
    for (XCAV33NativeJob *job in _jobs) {
        if (![job.status isEqual:@"queued"]) continue;
        pending = YES;
        // Never pass a waiting head comment: its follow/card/text chain owns
        // the serial position even during a read-only dependency backoff.
        if (!XCASerialWorkflowMayStartV44(_enabled, [self executionContextCurrent:job.context],
            job.queuedIntentPersisted, _active, job.nextAttemptAt <= NSDate.date.timeIntervalSince1970,
            NSProcessInfo.processInfo.systemUptime, _nextJobNotBeforeUptime)) break;
        [_users addObject:job.candidate[@"userID"]];
        job.status = @"running";
        job.mutationIntentThisAttempt = NO;
        if (!job.startedAt) { job.startedAt = NSDate.date.timeIntervalSince1970; _started++; }
        job.nextAttemptAt = 0; _active++; _peakActive = MAX(_peakActive, _active);
        [self emit:@"native_test_job_started_v33" job:job extra:@{
            @"arrivalDispatch":@YES, @"wholeCommentSerializationRequired":@YES,
            @"sameUserSerializationRequired":@YES, @"queuedIntentPersisted":@YES,
            @"previousJobFinishedAt":@(_lastJobFinishedAt), @"interJobDelaySeconds":@(XCATimingSettingsV48.shared.workflowIntervalSeconds) }];
        [self preflightAndStart:job];
        break;
    }
    if (_active || pending) [self schedulePoll];
}
- (void)schedulePoll {
    if (_pollScheduled || ![self receiptContextCurrentV44:_context]) return;
    _pollScheduled = YES;
    NSTimeInterval delay = _active ? 0.25 : MAX(0.01, MIN(1.0,
        XCASerialWorkflowRemainingV44(NSProcessInfo.processInfo.systemUptime, _nextJobNotBeforeUptime)));
    if (!_active && delay <= 0.01) delay = 0.25;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self->_pollScheduled = NO; [self poll];
    });
}
- (void)poll {
    for (XCAV33NativeJob *job in _jobs) if ([job.status isEqual:@"running"] && !job.followReadPending && !job.verification.busy) {
        job.latest = job.verification.diagnostics; BOOL success = [job.latest[@"success"] boolValue];
        job.reason = job.latest[@"status"] ?: @"verification_ended";
        if (_active) _active--;
        [_users removeObject:job.candidate[@"userID"]];
        if (![self persistJob:job phase:@"finished" result:job.reason]) _journalBlocked = YES;
        NSDictionary *entry = [_ledger entryForKey:job.key];
        XCARecoveryDecisionV44 recovery = XCAV44RecoveryForEntry(entry ?: @{});
        if (!success && XCASerialWorkflowReadMayRetryV44(job.readRetryCount + 1) && [self receiptContextCurrentV44:job.context] &&
            (recovery == XCARecoveryStartV44 || recovery == XCARecoveryCardV44 || recovery == XCARecoveryTextV44)) {
            job.resumeCheckpoint = XCAV44Checkpoint(entry); job.status = @"queued";
            job.readRetryCount++; job.nextAttemptAt = NSDate.date.timeIntervalSince1970 + XCAV35NativeReadRetryDelay(job.readRetryCount);
            job.reason = @"confirmed_checkpoint_pending_uninvoked_stage";
            if (![self persistJob:job phase:@"queued" result:job.reason]) _journalBlocked = YES;
            [self emit:@"automation_workflow_safe_continuation_queued_v44" job:job extra:@{
                @"recoveryDecision":@(recovery), @"completedStagesNotRepeated":@YES,
                @"ambiguousMutationReplayAllowed":@NO, @"nextAttemptAt":@(job.nextAttemptAt) }];
            [XCANativeChatPreparationV36.shared releaseUserID:job.candidate[@"userID"] accountID:job.context[@"accountID"]];
            continue;
        }
        job.status = success ? @"completed" : @"needs_review";
        if (!success && !XCASerialWorkflowReadMayRetryV44(job.readRetryCount + 1)) job.reason = @"safe_continuation_retry_exhausted";
        job.finishedAt = NSDate.date.timeIntervalSince1970;
        if (success) _completed++; else { _failed++; _ambiguous++; }
        _lastJobFinishedAt = job.finishedAt;
        _lastJobCooldownOriginUptimeV48 = NSProcessInfo.processInfo.systemUptime;
        _nextJobNotBeforeUptime = XCASerialWorkflowAfterTerminalWithIntervalV48(
            _lastJobCooldownOriginUptimeV48,XCATimingSettingsV48.shared.workflowIntervalSeconds);
        [XCANativeChatPreparationV36.shared releaseUserID:job.candidate[@"userID"] accountID:job.context[@"accountID"]];
        if (![self persistJob:job phase:@"finished" result:job.reason]) _journalBlocked = YES;
        job.card = nil; job.text = nil; job.facts = nil; job.raw = nil;
        [self emit:@"native_test_job_finished_v33" job:job extra:@{@"success":@(success), @"verification":job.latest ?: @{},
            @"needsReview":@(!success), @"executionComplete":@(success), @"noRetry":@YES}];
    }
    [self compactTerminalJobs];
    [self drain]; [self publish];
}
- (void)compactTerminalJobs {
    NSUInteger kept = 0;
    for (NSUInteger index = _jobs.count; index > 0; index--) {
        XCAV33NativeJob *job = _jobs[index - 1];
        if ([job.status isEqual:@"queued"] || [job.status isEqual:@"running"] || [job.status isEqual:@"needs_review"]) continue;
        if (++kept <= XCATestQueueExportJobs) continue;
        NSDictionary *receipt = [_ledger entryForKey:job.key];
        if (!receipt || [receipt[@"phase"] isEqual:@"queued"]) continue;
        [_byKey removeObjectForKey:job.key]; [_jobs removeObjectAtIndex:index - 1];
    }
}

- (BOOL)persistJob:(XCAV33NativeJob *)job phase:(NSString *)phase result:(NSString *)result {
    BOOL active = [job.status isEqual:@"running"] && job.verification.busy;
    [self updateAckReceiptStateForJob:job terminal:!active];
    if (_journalBlocked || !_ledger.ready || !job.key.length) return NO;
    NSDictionary *previous = [_ledger entryForKey:job.key];
    if (!_ledger.ready) return NO;
    NSMutableDictionary *entry = [previous mutableCopy] ?: [NSMutableDictionary dictionary];
    NSMutableDictionary *verification = [XCAV44MergeCheckpoint(XCAV44Checkpoint(previous ?: @{}),
        job.resumeCheckpoint ?: @{}, job.latest ?: @{}) mutableCopy];
    // Intent receipts are durable before the API call. An interrupted intent is
    // uncertain even if the post-call attempted/submitted flag was never saved.
    if ([job.lastJournalPhase isEqual:@"card_intent"]) verification[@"cardIntentPersisted"] = @YES;
    if ([job.lastJournalPhase isEqual:@"text_intent"]) verification[@"textIntentPersisted"] = @YES;
    job.latest = verification.copy;
    [entry addEntriesFromDictionary:@{ @"accountID":job.candidate[@"accountID"] ?: @"", @"userID":job.candidate[@"userID"] ?: @"",
        @"commentID":job.candidate[@"commentID"] ?: @"", @"noteID":job.candidate[@"noteID"] ?: @"",
        @"enableEpoch":job.context[@"enableEpoch"] ?: @0, @"cutoffAt":job.context[@"cutoffAt"] ?: @0,
        @"phase":phase ?: @"", @"result":result ?: @"", @"status":job.status ?: @"", @"updatedAt":@(NSDate.date.timeIntervalSince1970),
        @"readRetryCount":@(job.readRetryCount), @"nextAttemptAt":@(job.nextAttemptAt),
        @"acceptedAt":@(job.acceptedAt), @"sequence":@(job.sequence), @"finishedAt":@(job.finishedAt),
        @"lastJournalPhase":job.lastJournalPhase ?: @"queued", @"verification":verification.copy,
        @"followConfirmed":job.latest[@"followConfirmed"] ?: @NO, @"cardTransportVerified":job.latest[@"cardTransportVerified"] ?: @NO,
        @"textTransportVerified":job.latest[@"textTransportVerified"] ?: @NO,
        @"followOrSendInvoked":job.latest[@"followOrSendInvoked"] ?: @NO,
        @"cardUUID":job.latest[@"cardUUID"] ?: @"", @"textUUID":job.latest[@"textUUID"] ?: @"",
        @"cardServerMessageID":job.latest[@"cardServerMessageID"] ?: @"", @"textServerMessageID":job.latest[@"textServerMessageID"] ?: @"",
        @"ambiguousRetryAllowed":@NO }];
    if (job.raw && job.candidate && job.text.length) {
        entry[@"candidate"] = job.candidate; entry[@"messageText"] = job.text ?: @"";
        // Preserve the original validated card source through every stage.
        // This also leaves reviewable evidence when a submission is uncertain.
        NSDictionary *user = XCAV33Dictionary(job.raw[@"user_info"]), *content = XCAV33Dictionary(job.raw[@"main_content_info"]);
        NSDictionary *background = XCAV33Dictionary(job.raw[@"background_info"]);
        entry[@"rawCardRow"] = @{ @"id":job.raw[@"id"] ?: @"", @"type":job.raw[@"type"] ?: @0,
            @"user_info":@{ @"user_id":user[@"user_id"] ?: @"", @"nickname":XCAV33Text(user[@"nickname"], 256),
                @"nick_name":XCAV33Text(user[@"nick_name"],256) },
            @"main_content_info":@{ @"biz_id":content[@"biz_id"] ?: @"", @"link":XCAV33Text(content[@"link"],512), @"content":XCAV33Text(content[@"content"],4096) },
            @"background_info":@{ @"biz_id":background[@"biz_id"] ?: @"", @"image":XCAV33Text(background[@"image"],1024) },
            @"extra_info":@{ @"noteUserId":job.candidate[@"accountID"] ?: @"", @"noteId":job.candidate[@"noteID"] ?: @"" } };
    }
    XCARecoveryDecisionV44 recovery = XCAV44RecoveryForEntry(entry);
    if ([job.status isEqual:@"needs_review"] && recovery != XCARecoveryCompleteV44) {
        entry[@"manualReviewRequired"] = @YES; recovery = XCARecoveryNeedsReviewV44;
    }
    entry[@"recoveryDecision"] = @(recovery);
    entry[@"executionComplete"] = @(recovery == XCARecoveryCompleteV44);
    entry[@"needsReview"] = @(recovery == XCARecoveryNeedsReviewV44);
    entry[@"pendingContinuation"] = @(recovery == XCARecoveryStartV44 || recovery == XCARecoveryCardV44 || recovery == XCARecoveryTextV44);
    BOOL saved = [_ledger saveEntry:entry.copy forKey:job.key];
    if (saved) [self registerAckReceiptsForJob:job entry:entry terminal:!active];
    return saved;
}

- (BOOL)persistVerification:(XCASingleVerification *)verification phase:(NSString *)phase result:(NSString *)result {
    for (XCAV33NativeJob *job in _jobs) if (job.verification == verification) {
        job.latest = verification.diagnostics;
        if ([@[@"follow_intent", @"card_intent", @"text_intent"] containsObject:phase]) job.mutationIntentThisAttempt = YES;
        if ([@[@"follow_intent", @"follow_confirmed", @"card_intent", @"card_submitted", @"card_ack_confirmed",
            @"text_intent", @"text_submitted", @"text_ack_confirmed"] containsObject:phase] ||
            ([phase isEqual:@"claimed"] && (!job.lastJournalPhase.length ||
                [@[@"queued", @"claimed"] containsObject:job.lastJournalPhase]))) job.lastJournalPhase = phase;
        BOOL saved = [self persistJob:job phase:phase result:result];
        if (!saved) _journalBlocked = YES;
        // BEGIN V47 DIAGNOSTIC CHECKPOINT ONLY
        // Observe the existing persistence result; never re-enter the journal
        // or change the next action if diagnostic observers fail.
        @try {
            [self emit:@"automation_comment_checkpoint_v47" job:job extra:@{
                @"journalPhase":phase ?: @"", @"journalResult":result ?: @"",
                @"persisted":@(saved), @"verification":job.latest ?: @{},
                @"checkpointObservationOnly":@YES, @"mutationInvokedByCheckpoint":@NO }];
        } @catch (__unused NSException *exception) { }
        // END V47 DIAGNOSTIC CHECKPOINT ONLY
        return saved;
    }
    return NO;
}

- (void)restoreQueuedJobs {
    if (_journalBlocked) return;
    _restoring = YES;
    NSArray *entries = [[_ledger recoverableEntriesV44] sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        double left = [a[@"acceptedAt"] doubleValue] ?: [a[@"updatedAt"] doubleValue];
        double right = [b[@"acceptedAt"] doubleValue] ?: [b[@"updatedAt"] doubleValue];
        return left < right ? NSOrderedAscending : (left > right ? NSOrderedDescending : NSOrderedSame);
    }];
    for (NSDictionary *entry in entries) {
        NSString *key = [NSString stringWithFormat:@"%@/%@",entry[@"accountID"] ?: @"",entry[@"commentID"] ?: @""];
        if (![entry isKindOfClass:NSDictionary.class] || _byKey[key] ||
            ![entry[@"accountID"] isEqual:_context[@"accountID"]] ||
            ![entry[@"enableEpoch"] isEqual:_context[@"enableEpoch"]] ||
            ![entry[@"cutoffAt"] isEqual:_context[@"cutoffAt"]]) continue;
        XCARecoveryDecisionV44 recovery = XCAV44RecoveryForEntry(entry);
        if (recovery == XCARecoveryCompleteV44) continue;
        if (recovery == XCARecoveryNeedsReviewV44) {
            XCAV33NativeJob *review = [XCAV33NativeJob new]; review.key = key; review.context = _context;
            review.candidate = @{ @"accountID":entry[@"accountID"] ?: @"", @"commentID":entry[@"commentID"] ?: @"",
                @"userID":entry[@"userID"] ?: @"", @"noteID":entry[@"noteID"] ?: @"" };
            review.status = @"needs_review"; review.reason = @"unconfirmed_submission_or_incomplete_legacy_receipt";
            review.latest = XCAV44Checkpoint(entry); review.sequence = _sequence++;
            review.acceptedAt = [entry[@"acceptedAt"] doubleValue]; review.finishedAt = [entry[@"finishedAt"] doubleValue];
            review.lastJournalPhase = entry[@"lastJournalPhase"] ?: entry[@"phase"] ?: @"";
            [_jobs addObject:review]; _byKey[key] = review; _ambiguous++;
            if (![self persistJob:review phase:entry[@"phase"] ?: @"needs_review" result:review.reason]) _journalBlocked = YES;
            [self emit:@"automation_workflow_needs_review_v44" job:review extra:@{
                @"lastJournalPhase":review.lastJournalPhase, @"pendingIntentRetained":@YES,
                @"resendInvoked":@NO, @"executionComplete":@NO }];
            continue;
        }
        NSMutableDictionary *candidate = [XCAV33Dictionary(entry[@"candidate"]) mutableCopy];
        if ([candidate[@"userID"] isEqual:_context[@"accountID"]] ||
            [candidate[@"timestamp"] doubleValue] <= [_context[@"runStart"] doubleValue]) continue;
        candidate[@"runID"] = _context[@"runID"];
        NSDictionary *raw = XCAV33Dictionary(entry[@"rawCardRow"]); NSString *reason = nil;
        if (![self rawMatches:candidate raw:raw reason:&reason]) continue;
        NSString *text = XCAV33Text(entry[@"messageText"],4096);
        if (!text.length) {
            [self emit:@"native_test_queue_restore_unresolved_v33" job:nil extra:@{ @"jobKey":key,
                @"reason":reason ?: @"saved_text_missing" }]; continue;
        }
        NSDictionary *facts = @{ @"probeAccepted":@YES, @"runID":_context[@"runID"], @"accountID":_context[@"accountID"],
            @"userID":candidate[@"userID"], @"commentID":candidate[@"commentID"], @"noteID":candidate[@"noteID"],
            @"followStateKnown":@NO, @"followStateConflict":@NO, @"followed":@NO };
        [self offerCommittedCandidate:candidate.copy rawMessage:raw facts:facts card:nil text:text];
        [self emit:@"native_test_queue_waiting_restored_v33" job:nil extra:@{ @"jobKey":key,
            @"restoredOnlyPreMutationWaitingIntent":@(recovery == XCARecoveryStartV44),
            @"recoveryDecision":@(recovery), @"confirmedStagesNotRepeated":@YES }];
    }
    _restoring = NO;
}

- (void)finishPreflight:(XCAV33NativeJob *)job reason:(NSString *)reason {
    if (![job.status isEqual:@"running"]) return;
    job.followReadPending = NO; job.status = @"needs_review";
    job.reason = reason ?: @"preflight_unresolved";
    job.finishedAt = NSDate.date.timeIntervalSince1970; if (_active) _active--;
    _failed++;
    _lastJobFinishedAt = job.finishedAt;
    _lastJobCooldownOriginUptimeV48 = NSProcessInfo.processInfo.systemUptime;
    _nextJobNotBeforeUptime = XCASerialWorkflowAfterTerminalWithIntervalV48(
        _lastJobCooldownOriginUptimeV48,XCATimingSettingsV48.shared.workflowIntervalSeconds);
    [_users removeObject:job.candidate[@"userID"]];
    BOOL saved = [self persistJob:job phase:@"preflight_stopped" result:job.reason];
    if (!saved) _journalBlocked = YES;
    job.card = nil; job.text = nil; job.facts = nil; job.raw = nil;
    [XCANativeChatPreparationV36.shared releaseUserID:job.candidate[@"userID"] accountID:job.context[@"accountID"]];
    [self emit:@"native_test_job_finished_v33" job:job extra:@{ @"success":@NO, @"skipped":@NO,
        @"terminalReceiptPersisted":@(saved), @"needsReview":@YES, @"executionComplete":@NO,
        @"pendingIntentRetained":@YES, @"noRetry":@YES,
        @"actualActionsInvoked":job.latest[@"followOrSendInvoked"] ?: @NO }];
    dispatch_async(dispatch_get_main_queue(), ^{ [self compactTerminalJobs]; [self drain]; [self publish]; });
}

- (void)preflightAndStart:(XCAV33NativeJob *)job {
    if (!job.queuedIntentPersisted) { [self finishPreflight:job reason:@"queued_receipt_missing"]; return; }
    job.followReadPending = YES;
    [self emit:@"native_test_follow_state_read_v33" job:job extra:@{ @"state":@"reading_fresh_target_state", @"actionsInvoked":@NO }];
    [XCAFreshFollowStateV33.shared readUserID:job.candidate[@"userID"] completion:^(NSString *state, NSDictionary *evidence, NSError *error) {
        if (![job.status isEqual:@"running"] || ![self receiptContextCurrentV44:job.context]) {
            [self finishPreflight:job reason:@"context_changed_before_follow_preflight"]; return;
        }
        job.followReadPending = NO;
        [self emit:@"native_test_follow_state_read_v33" job:job extra:@{ @"freshFollowState":state ?: @"", @"evidence":evidence ?: @{},
            @"errorPresent":@(error != nil), @"actionsInvoked":@NO }];
        if (!XCASerialWorkflowFollowStateUsableV44(state.UTF8String, error != nil, 1, [self receiptContextCurrentV44:job.context])) {
            job.pendingFailureEvidence = evidence ?: @{};
            [self scheduleFreshReadRetry:job reason:error ? @"fresh_follow_read_transient_error" : @"fresh_follow_state_pending"]; return;
        }
        job.followReadAt = NSDate.date.timeIntervalSince1970;
        [self prepareDependenciesAndStart:job state:state];
    }];
}
- (void)prepareDependenciesAndStart:(XCAV33NativeJob *)job state:(NSString *)state {
    job.followReadPending = YES;
    [XCANativeChatPreparationV36.shared prepareUserID:job.candidate[@"userID"] accountID:job.context[@"accountID"]
        contextValidator:^BOOL { return [job.status isEqual:@"running"] && [self receiptContextCurrentV44:job.context]; }
        completion:^(id chat, NSDictionary *evidence, NSError *error) {
        if (![job.status isEqual:@"running"] || ![self receiptContextCurrentV44:job.context]) {
            [self finishPreflight:job reason:@"context_changed_before_native_chat_preparation"]; return;
        }
        job.followReadPending = NO;
        [self emit:@"automation_test_chat_preparation_v40" job:job extra:@{ @"prepared":@(chat != nil && error == nil),
            @"evidence":evidence ?: @{}, @"errorPresent":@(error != nil), @"actionsInvoked":@NO }];
        if (!chat || error) {
            job.pendingFailureEvidence = evidence ?: @{};
            if (!job.lastPendingFailureAt) {
                job.lastPendingFailureAt = NSDate.date.timeIntervalSince1970;
                [self emit:@"automation_preflight_failure_v36" job:job extra:@{
                    @"reason":evidence[@"reason"] ?: error.localizedDescription ?: @"native_chat_dependency_pending",
                    @"persistentFailure":@YES, @"pendingIntentRetained":@YES, @"actionsInvoked":@NO,
                    @"dependencyStage":evidence[@"dependencyStage"] ?: @"native_private_chat_preparation",
                    @"nativeErrorDomain":error.domain ?: @"", @"nativeErrorCode":@(error.code),
                    @"evidence":evidence ?: @{} }];
            }
            [self emit:@"automation_dependency_pending_v36" job:job extra:@{ @"dependency":@"native_private_chat",
                @"evidence":evidence ?: @{}, @"actionsInvoked":@NO }];
            [self scheduleFreshReadRetry:job reason:@"native_chat_dependency_pending"]; return;
        }
        NSString *reason = nil;
        job.card = [self cardForCandidate:job.candidate raw:job.raw reason:&reason];
        if (!job.card) {
            job.pendingFailureEvidence = @{ @"cardReason":reason ?: @"card_dependency_pending" };
            _missingCard++; [self emit:@"automation_dependency_pending_v36" job:job extra:@{
                @"dependency":@"comment_card", @"reason":reason ?: @"card_dependency_pending", @"actionsInvoked":@NO }];
            [self scheduleFreshReadRetry:job reason:reason ?: @"card_dependency_pending"]; return;
        }
        if (NSDate.date.timeIntervalSince1970 - job.followReadAt > 2.0) {
            job.followReadPending = YES;
            [XCAFreshFollowStateV33.shared readUserID:job.candidate[@"userID"] completion:^(NSString *latestState, __unused NSDictionary *freshEvidence, NSError *freshError) {
                if (![job.status isEqual:@"running"] || ![self receiptContextCurrentV44:job.context]) {
                    [self finishPreflight:job reason:@"context_changed_after_native_chat_preparation"]; return;
                }
                job.followReadPending = NO;
                if (!XCASerialWorkflowFollowStateUsableV44(latestState.UTF8String,freshError != nil,1,[self receiptContextCurrentV44:job.context])) {
                    [self scheduleFreshReadRetry:job reason:@"fresh_follow_state_pending_after_preparation"]; return;
                }
                [self startPreparedJob:job state:latestState];
            }];
        } else {
            [self startPreparedJob:job state:state];
        }
        [self publish];
    }];
}
- (void)startPreparedJob:(XCAV33NativeJob *)job state:(NSString *)state {
    if ([job.status isEqual:@"running"] && [self receiptContextCurrentV44:job.context] &&
        ![self executionContextCurrent:job.context]) {
        [self scheduleFreshReadRetry:job reason:@"foreground_pending_before_first_mutation"]; return;
    }
    if (![job.status isEqual:@"running"] || !XCASerialWorkflowFollowStateUsableV44(state.UTF8String,
        0, 1, [self executionContextCurrent:job.context])) {
        [self finishPreflight:job reason:@"context_changed_before_prepared_execution"]; return;
    }
    NSMutableDictionary *facts = [job.facts mutableCopy]; facts[@"followStateKnown"] = @YES;
    facts[@"followed"] = @([state isEqual:@"follows"]); facts[@"followStateConflict"] = @NO;
    job.facts = facts.copy;
    XCAV33NativeVerification *verification = (XCAV33NativeVerification *)job.verification;
    job.mutationIntentThisAttempt = NO;
    [verification resetForRun:job.context];
    [verification setResumeCheckpointV44:job.resumeCheckpoint ?: @{}];
    verification.freshFollowState = state;
    verification.freshFollowIdentity = @{ @"accountID":job.candidate[@"accountID"], @"runID":job.candidate[@"runID"],
        @"userID":job.candidate[@"userID"], @"commentID":job.candidate[@"commentID"], @"noteID":job.candidate[@"noteID"] };
    NSDictionary *offer = [verification offerCandidate:job.candidate facts:job.facts card:job.card text:job.text ?: @""];
    if (![offer[@"accepted"] boolValue] && !verification.busy) {
        job.latest = verification.diagnostics;
        if ([self receiptContextCurrentV44:job.context] && !job.mutationIntentThisAttempt)
            [self scheduleFreshReadRetry:job reason:offer[@"reason"] ?: @"preflight_pending"];
        else [self finishPreflight:job reason:offer[@"reason"] ?: @"preflight_rejected"];
    }
}
- (BOOL)deferScheduledFollowRead:(XCASingleVerification *)verification evidence:(NSDictionary *)evidence reason:(NSString *)reason {
    for (XCAV33NativeJob *job in _jobs) {
        if (job.verification != verification || ![job.status isEqual:@"running"] ||
            ![self receiptContextCurrentV44:job.context] ||
            !XCAV35NativeReadRetryAllowed(_enabled, [self receiptContextCurrentV44:job.context],
                job.queuedIntentPersisted, [verification.diagnostics[@"followOrSendInvoked"] boolValue])) continue;
        if (![verification deferUnmutatedAttemptForQueue]) return NO;
        job.latest = verification.diagnostics;
        NSMutableDictionary *pending = [NSMutableDictionary dictionaryWithDictionary:
            [evidence isKindOfClass:NSDictionary.class] ? evidence : @{}];
        pending[@"dependencyStage"] = @"scheduled_fresh_follow_state_read";
        job.pendingFailureEvidence = pending.copy;
        [self scheduleFreshReadRetry:job reason:reason ?: @"scheduled_follow_state_pending"];
        return YES;
    }
    return NO;
}
- (void)scheduleFreshReadRetry:(XCAV33NativeJob *)job reason:(NSString *)reason {
    if (![job.status isEqual:@"running"]) return;
    if (!XCAV35NativeReadRetryAllowed(_enabled, [self receiptContextCurrentV44:job.context],
        job.queuedIntentPersisted, job.mutationIntentThisAttempt)) {
        [self finishPreflight:job reason:@"context_or_mutation_changed_before_follow_read_retry"]; return;
    }
    job.followReadPending = NO;
    job.readRetryCount++;
    if (!XCASerialWorkflowReadMayRetryV44(job.readRetryCount)) {
        [self emit:@"automation_preflight_failure_v36" job:job extra:@{
            @"reason":reason ?: @"dependency_pending", @"persistentFailure":@YES,
            @"readOnlyRetry":@YES, @"readRetryCount":@(job.readRetryCount), @"retryLimit":@5,
            @"pendingIntentRetained":@YES, @"needsReview":@YES, @"actionsInvoked":@NO,
            @"dependencyStage":job.pendingFailureEvidence[@"dependencyStage"] ?: @"fresh_native_preflight",
            @"evidence":job.pendingFailureEvidence ?: @{} }];
        [self finishPreflight:job reason:[@"preflight_retry_exhausted:" stringByAppendingString:reason ?: @"unknown"]];
        return;
    }
    if (_active) _active--;
    [_users removeObject:job.candidate[@"userID"]];
    NSTimeInterval delay = XCAV35NativeReadRetryDelay(job.readRetryCount);
    job.nextAttemptAt = NSDate.date.timeIntervalSince1970 + delay;
    job.status = @"queued";
    job.reason = reason ?: @"fresh_follow_state_pending";
    BOOL saved = [self persistJob:job phase:@"queued" result:job.reason];
    // The original queued receipt remains recoverable if this diagnostic update fails.
    [self emit:@"native_test_follow_state_retry_scheduled_v35" job:job extra:@{
        @"reason":job.reason, @"readOnlyRetry":@YES, @"readRetryCount":@(job.readRetryCount),
        @"nextAttemptAt":@(job.nextAttemptAt), @"backoffSeconds":@(delay), @"actionsInvoked":@NO,
        @"retryMetadataPersisted":@(saved), @"queuedIntentRetained":@YES }];
    dispatch_async(dispatch_get_main_queue(), ^{ [self drain]; [self publish]; });
}
- (void)pruneAckReceipts {
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    for (NSString *uuid in _ackBindings.allKeys) {
        NSDictionary *binding = _ackBindings[uuid];
        if (XCAV41AckBindingMayExpire([binding[@"active"] boolValue], [binding[@"terminalAt"] doubleValue], now)) {
            [_ackBindings removeObjectForKey:uuid]; [_ackHistory removeObjectForKey:uuid];
        }
    }
    NSUInteger terminalCount = 0;
    for (NSDictionary *binding in _ackBindings.allValues) if (![binding[@"active"] boolValue]) terminalCount++;
    while (XCAV41AckTerminalBindingsOverLimit(terminalCount)) {
        NSString *oldest = nil; NSTimeInterval earliest = DBL_MAX;
        for (NSString *uuid in _ackBindings) {
            NSDictionary *binding = _ackBindings[uuid];
            if ([binding[@"active"] boolValue]) continue;
            NSTimeInterval at = [binding[@"terminalAt"] doubleValue];
            if (at < earliest) { earliest = at; oldest = uuid; }
        }
        if (!oldest) break;
        [_ackBindings removeObjectForKey:oldest]; [_ackHistory removeObjectForKey:oldest];
        terminalCount--;
    }
}

- (void)updateAckReceiptStateForJob:(XCAV33NativeJob *)job terminal:(BOOL)terminal {
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    for (NSString *uuid in _ackBindings.allKeys) {
        NSMutableDictionary *known = _ackBindings[uuid];
        if (![known[@"jobKey"] isEqual:job.key]) continue;
        known[@"active"] = @(!terminal); known[@"terminalStatus"] = job.latest[@"status"] ?: job.status ?: @"";
        if (terminal && ![known[@"terminalAt"] doubleValue]) known[@"terminalAt"] = @(now);
    }
}

- (void)registerAckReceiptsForJob:(XCAV33NativeJob *)job entry:(NSDictionary *)entry terminal:(BOOL)terminal {
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    for (NSString *phase in @[@"card", @"text"]) {
        NSString *uuid = XCAV33ID(entry[[phase stringByAppendingString:@"UUID"]]);
        if (!uuid.length || ![job.latest[[phase stringByAppendingString:@"Submitted"]] boolValue]) continue;
        NSString *account = XCAV33ID(entry[@"accountID"]), *target = XCAV33ID(entry[@"userID"]);
        if (!account.length || !target.length || [account isEqual:target]) continue;
        NSMutableDictionary *known = _ackBindings[uuid];
        if (known) {
            if (![known[@"accountID"] isEqual:account] || ![known[@"userID"] isEqual:target] ||
                ![known[@"jobKey"] isEqual:job.key] || ![known[@"phase"] isEqual:phase]) {
                known[@"identityConflict"] = @YES;
            }
            continue;
        }
        _ackBindings[uuid] = [@{ @"uuid":uuid, @"accountID":account, @"userID":target,
            @"jobKey":job.key ?: @"", @"commentID":entry[@"commentID"] ?: @"", @"noteID":entry[@"noteID"] ?: @"",
            @"runID":job.context[@"runID"] ?: @"", @"submittedRunID":job.context[@"runID"] ?: @"",
            @"phase":phase, @"submittedAt":@(now),
            @"active":@(!terminal), @"terminalAt":terminal ? @(now) : @0,
            @"terminalStatus":job.latest[@"status"] ?: job.status ?: @"", @"identityConflict":@NO } mutableCopy];
    }
    [self pruneAckReceipts];
}

- (void)recordAckReceipt:(NSDictionary *)receipt {
    [self pruneAckReceipts];
    NSString *uuid = receipt[@"uuid"];
    NSMutableDictionary *binding = uuid.length ? _ackBindings[uuid] : nil;
    id session = XCAV33Object((id)NSClassFromString(@"XYSessionManager"), @"sharedManager");
    id user = XCAV33Object(session, @"user");
    NSString *current = XCAV41Identity(user, @"userId");
    if (!current.length) current = XCAV41Identity(user, @"userid");
    if (!XCAV41AckMatches(binding != nil, [binding[@"identityConflict"] boolValue],
        [binding[@"accountID"] UTF8String], current.UTF8String, [receipt[@"senderID"] UTF8String],
        [receipt[@"receiverID"] UTF8String], [binding[@"userID"] UTF8String])) return;
    NSMutableDictionary *value = [receipt mutableCopy]; value[@"phase"] = binding[@"phase"];
    NSMutableArray<NSDictionary *> *history = _ackHistory[uuid];
    if (!history) { history = [NSMutableArray array]; _ackHistory[uuid] = history; }
    for (NSDictionary *previous in history) if ([previous[@"callback"] isEqual:value]) return;
    BOOL late = ![binding[@"active"] boolValue];
    NSMutableDictionary *detail = [binding mutableCopy];
    [detail addEntriesFromDictionary:value]; detail[@"lateAfterTerminal"] = @(late);
    detail[@"capturedAt"] = @(NSDate.date.timeIntervalSince1970);
    detail[@"passiveObservationOnly"] = @YES; detail[@"resendInvoked"] = @NO;
    detail[@"terminalResultUnchanged"] = @YES; detail[@"recipientDeliveryConfirmed"] = @NO;
    detail[@"evidenceLevel"] = @"native_transport_callback";
    detail[@"messageContentRecorded"] = @NO; detail[@"errorUserInfoRecorded"] = @NO;
    [history addObject:@{ @"callback":value.copy, @"detail":detail.copy }];
    if (history.count > XCAV41AckHistoryPerUUID) [history removeObjectAtIndex:0];
    _ackReceiptCount++;
    [self emit:@"automation_message_receipt_v41" job:nil extra:detail.copy];
    [self publish];
}

- (void)observeAckMessage:(id)message success:(BOOL)success error:(id)error serverID:(NSString *)serverID {
    [self observeAckMessage:message success:success error:error serverID:serverID callbackSource:@"native_ack"];
}
- (void)observeAckMessage:(id)message success:(BOOL)success error:(id)error serverID:(NSString *)serverID
           callbackSource:(NSString *)callbackSource {
    if ([callbackSource isEqual:@"native_failure"]) success = NO;
    NSDictionary *receipt = XCAV41NativeReceiptSnapshot(message,success,error,serverID,callbackSource);
    [self observeNativeReceipt:receipt];
    dispatch_async(dispatch_get_main_queue(), ^{
        for (XCAV33NativeJob *job in self->_jobs) if ([job.status isEqual:@"running"])
            [job.verification observeAckMessage:message success:success error:error serverID:serverID];
    });
}
- (void)observeNativeReceipt:(NSDictionary *)receipt {
    NSDictionary *value = XCAV41SanitizedReceipt(receipt);
    if (!value.count) return;
    dispatch_async(dispatch_get_main_queue(), ^{ [self recordAckReceipt:value]; });
}
- (void)publish {
    NSMutableArray *jobs = [NSMutableArray array]; BOOL invoked = NO; NSUInteger queued = 0, retryPending = 0, readRetryAttempts = 0, needsReview = 0;
    NSMutableArray *ackReceipts = [NSMutableArray array];
    for (NSArray *history in _ackHistory.allValues)
        for (NSDictionary *record in history) {
            NSDictionary *detail = record[@"detail"];
            if ([detail[@"accountID"] isEqual:_context[@"accountID"]]) [ackReceipts addObject:detail];
        }
    for (XCAV33NativeJob *job in _jobs) {
        NSDictionary *latest = [job.status isEqual:@"running"] ? job.verification.diagnostics : job.latest ?: @{};
        BOOL jobInvoked = [latest[@"followOrSendInvoked"] boolValue]; invoked |= jobInvoked;
        if ([job.status isEqual:@"queued"]) queued++;
        if ([job.status isEqual:@"needs_review"]) needsReview++;
        if ([job.status isEqual:@"queued"] && job.readRetryCount) retryPending++;
        readRetryAttempts += job.readRetryCount;
        if (jobs.count >= XCATestQueueExportJobs) continue;
        [jobs addObject:@{ @"jobKey":job.key ?: @"", @"sequence":@(job.sequence),
            @"commentID":job.candidate[@"commentID"] ?: @"", @"userID":job.candidate[@"userID"] ?: @"",
            @"status":job.status ?: @"", @"reason":job.reason ?: @"", @"startedAt":@(job.startedAt),
            @"finishedAt":@(job.finishedAt), @"readRetryCount":@(job.readRetryCount),
            @"nextAttemptAt":@(job.nextAttemptAt), @"latest":latest, @"actionsInvoked":@(jobInvoked) }];
    }
    NSDictionary *value = @{ @"enabled":@(_enabled), @"mode":@"native_automation",
        @"dispatchFeature":@"XCA_SERIAL_COMMENT_WORKFLOW_V44", @"dispatchMode":@"one_complete_comment_at_a_time",
        @"dispatchPolicy":@"persisted_fifo_follow_card_text_then_configured_seconds_v48",
        @"concurrencyLimitConfigured":@YES, @"concurrencyLimit":@1, @"sameUserSerializationRequired":@YES,
        @"wholeCommentSerializationRequired":@YES, @"interJobDelaySeconds":@(XCATimingSettingsV48.shared.workflowIntervalSeconds),
        @"interJobCooldownRemainingSeconds":@(XCASerialWorkflowRemainingV44(NSProcessInfo.processInfo.systemUptime,_nextJobNotBeforeUptime)),
        @"intakePausedByQueue":@NO, @"lastJobFinishedAt":@(_lastJobFinishedAt),
        @"activeJobs":@(_active), @"queuedJobs":@(queued), @"peakActiveJobs":@(_peakActive), @"accepted":@(_accepted),
        @"pendingFreshReadRetries":@(retryPending), @"freshReadRetryAttempts":@(readRetryAttempts),
        @"receivedRecordOffers":@(_receivedRecordOffers), @"admitted":@(_accepted), @"started":@(_started),
        @"completed":@(_completed), @"failed":@(_failed), @"skipped":@(_skipped),
        @"needsReview":@(needsReview), @"readOnlyRetryLimit":@5,
        @"skippedAlreadyFollowed":@0, @"alreadyFollowedContinuesMessageStages":@YES,
        @"duplicateComments":@(_duplicateComments), @"rejected":@(_rejected),
        @"identityConflicts":@(_identityConflicts), @"missingCard":@(_missingCard), @"missingText":@(_missingText),
        @"missingRaw":@(_missingRaw), @"ambiguousNoRetry":@(_ambiguous), @"actualActionsEnabled":@YES,
        @"followOrSendInvoked":@(invoked), @"actionsInvoked":@(invoked), @"recipientDeliveryProven":@NO,
        @"journalBeforeMutationRequired":@YES, @"jobs":jobs, @"jobExportTruncated":@(_jobs.count > jobs.count),
        @"receiptExportTruncated":@NO, @"ledgerFeature":@"XCA_EXECUTION_LEDGER_V36",
        @"queueStatePersisted":@YES, @"queueJournalBlocked":@(_journalBlocked), @"queueJournalCount":@(_ledger.count),
        @"restorableQueuePhase":@"uninvoked_stages_after_confirmed_checkpoints", @"foregroundOnly":@YES, @"allPageArrivalIntake":@YES,
        @"ackDiagnosticFeature":@"XCA_ACK_RECEIPT_RETENTION_V41", @"ackReceiptCount":@(_ackReceiptCount),
        @"ackBindingCount":@(_ackBindings.count), @"ackTerminalRetentionSeconds":@(XCAV41AckReceiptRetention),
        @"ackTerminalMapLimit":@(XCAV41AckReceiptMapLimit), @"ackHistoryPerUUID":@(XCAV41AckHistoryPerUUID),
        @"lateAckMayReplayMutation":@NO,
        @"ackReceiptHistory":ackReceipts.copy,
        @"allPageArrivalCompletenessProven":@NO, @"exactlyOnceExecutionProven":@NO };
    @synchronized (self) { _published = value; }
}
- (NSDictionary *)snapshot {
    NSMutableDictionary *value = nil; @synchronized (self) { value = [_published mutableCopy] ?: [NSMutableDictionary dictionary]; }
    NSArray *entries = [_ledger receiptsForAccount:_context[@"accountID"] ?: @"" epoch:_context[@"enableEpoch"] ?: @0 cutoff:_context[@"cutoffAt"] ?: @0];
    NSMutableArray *receipts = [NSMutableArray arrayWithCapacity:entries.count];
    for (NSDictionary *entry in entries) {
        NSMutableDictionary *receipt = [entry mutableCopy];
        [receipt removeObjectForKey:@"candidate"]; [receipt removeObjectForKey:@"rawCardRow"]; [receipt removeObjectForKey:@"messageText"];
        [receipts addObject:receipt.copy];
    }
    value[@"durableExecutionReceipts"] = receipts.copy; return value.copy;
}
- (NSDictionary *)testDiagnosticsV40 {
    @synchronized (self) { return _published.copy ?: @{}; }
}
- (NSDictionary *)workflowStatusV44 {
    NSDictionary *value = nil; @synchronized (self) { value = _published; }
    return @{ @"activeJobs":value[@"activeJobs"] ?: @0, @"queuedJobs":value[@"queuedJobs"] ?: @0,
        @"completed":value[@"completed"] ?: @0, @"failed":value[@"failed"] ?: @0,
        @"needsReview":value[@"needsReview"] ?: @0, @"enabled":value[@"enabled"] ?: @NO };
}
- (BOOL)hasDurableReceiptForRecord:(NSDictionary *)record {
    if (!NSThread.isMainThread) return NO;
    NSDictionary *identity = XCAV33Dictionary(record[@"identity"]);
    if ([identity[@"timestampSecondsCandidate"] doubleValue] <= [_context[@"cutoffAt"] doubleValue]) return YES;
    if (_journalBlocked || !_ledger.ready) return NO;
    NSString *key = [NSString stringWithFormat:@"%@/%@", record[@"accountID"] ?: @"", identity[@"commentID"] ?: @""];
    NSDictionary *entry = [_ledger entryForKey:key];
    return [entry isKindOfClass:NSDictionary.class] && [entry[@"phase"] isKindOfClass:NSString.class] &&
        [entry[@"accountID"] isEqual:_context[@"accountID"]] && [entry[@"commentID"] isEqual:identity[@"commentID"]] &&
        (![entry[@"phase"] isEqual:@"queued"] ||
            ([entry[@"enableEpoch"] isEqual:_context[@"enableEpoch"]] && [entry[@"cutoffAt"] isEqual:_context[@"cutoffAt"]]));
}
- (BOOL)hasCompleteExecutionReceiptForRecord:(NSDictionary *)record {
    if (!NSThread.isMainThread || _journalBlocked || !_ledger.ready) return NO;
    NSDictionary *identity = XCAV33Dictionary(record[@"identity"]);
    NSString *account = XCAV33ID(record[@"accountID"]), *comment = XCAV33ID(identity[@"commentID"]);
    NSString *user = XCAV33ID(identity[@"userID"]), *note = XCAV33ID(identity[@"noteID"]);
    if (!account.length || !comment.length || !user.length || !note.length) return NO;
    NSString *key = [NSString stringWithFormat:@"%@/%@",account,comment];
    NSDictionary *entry = [_ledger entryForKey:key];
    if (![entry isKindOfClass:NSDictionary.class] || ![entry[@"phase"] isKindOfClass:NSString.class] ||
        ![entry[@"accountID"] isEqual:account] || ![entry[@"commentID"] isEqual:comment] ||
        ![entry[@"userID"] isEqual:user] || ![entry[@"noteID"] isEqual:note]) return NO;
    return XCAV44RecoveryForEntry(entry) == XCARecoveryCompleteV44;
}
@end
