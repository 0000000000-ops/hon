#import "XCASingleVerification.h"
#import "XCASingleVerificationPolicyV19.h"
#import "XCASingleVerificationPolicyV44.h"
#import "XCAFollowRelationshipPolicyV46.h"
#import "XCAWorkflowRecoveryPolicyV44.h"
#import "XCAClassificationV11.h"
#import "XCAWorkflowPolicyV11.h"
#import "XCARuntime.h"
#import "XCAStore.h"
#import "XCAVersion.h"
#import "XCAExecutionLedgerV36.h"
#import "XCAActionSchedulerV41.h"
#import "XCAAckGracePolicyV41.h"
#import <objc/message.h>
#import <objc/runtime.h>

static NSString *const SVJournalKey = @"XCASingleVerificationJournalV19";
static NSString *const SVScenario = @"single_native_verification";
static NSString *const SVCardSelector = @"sendAttachmenetNoteCommentWithComment:text:baseChatModel:";
typedef id (*SVInitIMP)(id __attribute__((ns_consumed)), SEL) __attribute__((ns_returns_retained));

static BOOL SVABI(id object, NSString *name, const char *expected) {
    Method method = object ? class_getInstanceMethod(object_getClass(object), NSSelectorFromString(name)) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    return actual && strcmp(actual, expected) == 0;
}

static id SVObject(id object, NSString *name) {
    if (!SVABI(object, name, "@16@0:8")) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(name)); }
    @catch (__unused NSException *exception) { return nil; }
}

static id SVLookup(id object, NSString *name, id identity) {
    if (!SVABI(object, name, "@24@0:8@16")) return nil;
    @try { return ((id (*)(id, SEL, id))objc_msgSend)(object, NSSelectorFromString(name), identity); }
    @catch (__unused NSException *exception) { return nil; }
}

static NSString *SVText(id value, NSUInteger limit) {
    return [value isKindOfClass:NSString.class] && [value length] <= limit ? [value copy] : @"";
}

static NSString *SVIdentity(id value) {
    NSString *text = SVText(value, 192);
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-:."];
    return text.length && [text rangeOfCharacterFromSet:allowed.invertedSet].location == NSNotFound ? text : @"";
}

static NSString *SVID(id object, NSString *name) { return SVIdentity(SVObject(object, name)); }
static BOOL SVIsClass(id object, NSString *name) {
    Class expected = NSClassFromString(name);
    return object && expected && [object isKindOfClass:expected];
}

static BOOL SVBool(id object, NSString *name, BOOL *known) {
    if (known) *known = NO;
    if (!SVABI(object, name, "B16@0:8")) return NO;
    @try {
        BOOL value = ((BOOL (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(name));
        if (known) *known = YES;
        return value;
    } @catch (__unused NSException *exception) { return NO; }
}

static NSString *SVAccount(void) {
    id session = SVObject((id)NSClassFromString(@"XYSessionManager"), @"sharedManager");
    id user = SVObject(session, @"user");
    NSString *account = SVID(user, @"userId");
    return account.length ? account : SVID(user, @"userid");
}

static BOOL SVAllowedScreen(void) {
    id top = XCATopController();
    return SVIsClass(top, @"XYPMMessageCenterViewController") ||
        SVIsClass(top, @"_TtC14XYMessageUIKit33InteractCommentAndATViewConroller") ||
        SVIsClass(top, @"XYMessageUIKit.InteractCommentAndATViewConroller");
}

static NSString *SVLinkNoteID(NSString *link) {
    NSURLComponents *parts = link.length ? [NSURLComponents componentsWithString:link] : nil;
    if (link.length > 512 || ![parts.scheme.lowercaseString isEqual:@"xhsdiscover"] ||
        ![parts.host.lowercaseString isEqual:@"item"] || parts.user.length || parts.password.length ||
        parts.port || parts.fragment.length || ![parts.percentEncodedPath isEqual:parts.path] ||
        ![parts.path hasPrefix:@"/discovery."]) return @"";
    NSString *note = [parts.path substringFromIndex:[@"/discovery." length]];
    NSCharacterSet *nonHex = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet;
    return note.length == 24 && [note rangeOfCharacterFromSet:nonHex].location == NSNotFound ? note.lowercaseString : @"";
}

static NSDictionary *SVMessageIdentity(id object) {
    if (!SVIsClass(object, @"XYPMMessageMessageModel")) return @{};
    return @{@"uuid":SVID(object, @"uuid"), @"senderID":SVID(object, @"sender_id"),
        @"receiverID":SVID(object, @"receiver_id")};
}

static NSDictionary *SVSubmittedIdentity(id returned) {
    if (SVIsClass(returned, @"XYPMMessageMessageModel")) return SVMessageIdentity(returned);
    if (![returned isKindOfClass:NSDictionary.class] || [returned count] > 16) return @{};
    NSDictionary *found = nil;
    for (id value in [returned allValues]) {
        if (!SVIsClass(value, @"XYPMMessageMessageModel")) continue;
        NSDictionary *identity = SVMessageIdentity(value);
        if (found && ![found isEqual:identity]) return @{};
        found = identity;
    }
    return found ?: @{};
}

@interface XCASingleVerification ()
@property(nonatomic, readwrite) BOOL busy;
@property(nonatomic, copy) NSDictionary *context;
@property(nonatomic, copy) NSDictionary *candidate;
@property(nonatomic, strong) NSMutableDictionary *latest;
@property(nonatomic, strong) NSMutableDictionary *earlyAcks;
@property(nonatomic, strong) id card;
@property(nonatomic, strong) id chat;
@property(nonatomic, strong) id chatUser;
@property(nonatomic, strong) id followInteractor;
@property(nonatomic, strong) id followDisposable;
@property(nonatomic, strong) id sender;
@property(nonatomic, copy) NSString *text;
@property(nonatomic, copy) NSString *journalIdentity;
@property(nonatomic, copy) NSString *phase;
@property(nonatomic, copy) NSString *submittedUUID;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) BOOL consumed;
@property(nonatomic) BOOL callInProgress;
@property(nonatomic) BOOL positiveFollow;
@property(nonatomic) BOOL followCompleted;
@property(nonatomic) BOOL followError;
@property(nonatomic) BOOL followConflict;
@property(nonatomic) BOOL ackResolutionScheduled;
@property(nonatomic, copy) NSDictionary *currentAck;
@property(nonatomic) BOOL nativeActionScheduled;
@property(nonatomic) BOOL ackFailurePending;
@property(nonatomic) NSUInteger ackFailureSequence;
@property(nonatomic, copy, nullable) NSDictionary *resumeCheckpointV44;
- (BOOL)contextCurrent;
- (void)finish:(NSString *)result success:(BOOL)success;
- (void)submitPhase:(NSString *)phase;
- (void)invokeFollowV41;
- (void)invokeSendV41:(NSString *)phase;
@end

@implementation XCASingleVerification
+ (instancetype)sharedVerification {
    static id shared; static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [self new]; }); return shared;
}

- (instancetype)init {
    if ((self = [super init])) {
        _context = @{}; _candidate = @{}; _latest = [NSMutableDictionary dictionary];
        _earlyAcks = [NSMutableDictionary dictionary]; _phase = @"idle"; _submittedUUID = @"";
    }
    return self;
}

- (NSDictionary *)diagnostics {
    NSMutableDictionary *result = [self.latest mutableCopy];
    result[@"mode"] = SVScenario; result[@"busy"] = @(self.busy); result[@"consumed"] = @(self.consumed);
    result[@"attemptConsumed"] = @(self.consumed);
    result[@"phase"] = self.phase ?: @"idle"; result[@"activeRun"] = self.context ?: @{};
    result[@"singleTestUserOnly"] = @NO;
    result[@"executionScope"] = @"current_account_own_root_new_comments";
    result[@"profileOrChatOpenedByVerification"] = @NO; result[@"recipientDeliveryConfirmed"] = @NO;
    result[@"persistentCommentReplayBlocked"] = @YES; result[@"automaticRetryEnabled"] = @NO;
    result[@"followRelationshipFeature"] = @"XCA_FOLLOW_BACK_RELATIONSHIP_V46";
    return result.copy;
}

- (void)emit:(NSString *)kind detail:(NSDictionary *)detail {
    NSMutableDictionary *record = [self.diagnostics mutableCopy];
    [record removeObjectForKey:@"activeRun"];
    [record addEntriesFromDictionary:self.context ?: @{}];
    [record addEntriesFromDictionary:detail ?: @{}];
    record[@"pluginVersion"] = XCAPluginVersion; record[@"scenario"] = SVScenario;
    record[@"capturedAt"] = @(NSDate.date.timeIntervalSince1970);
    record[@"observedScreen"] = NSStringFromClass([XCATopController() class]) ?: @"";
    [XCAStore.shared appendEvent:kind detail:record.copy];
    [NSNotificationCenter.defaultCenter postNotificationName:XCARuntimeDidChangeNotification object:nil];
}

- (BOOL)contextCurrent {
    XCARuntime *runtime = XCARuntime.shared;
    return NSThread.isMainThread && runtime.analyzing && [runtime.analysisScenario isEqual:SVScenario] &&
        UIApplication.sharedApplication.applicationState == UIApplicationStateActive && SVAllowedScreen() &&
        [self.context[@"runID"] length] && [self.context[@"accountID"] length] &&
        [self.context[@"runID"] isEqual:runtime.diagnostics[@"runID"]] &&
        [self.context[@"accountID"] isEqual:SVAccount()];
}

- (BOOL)receiptContextCurrentV44 { return [self contextCurrent]; }

- (void)setResumeCheckpointV44:(NSDictionary *)checkpoint {
    if (!self.busy) _resumeCheckpointV44 = [checkpoint copy];
}

- (void)disposeFollow {
    id disposable = self.followDisposable; self.followDisposable = nil;
    @try {
        if (SVABI(disposable, @"dispose", "v16@0:8"))
            ((void (*)(id, SEL))objc_msgSend)(disposable, NSSelectorFromString(@"dispose"));
    } @catch (__unused NSException *exception) {}
}

- (void)releaseNativeObjects {
    NSMutableDictionary *candidate = [self.candidate mutableCopy];
    [candidate removeObjectForKey:@"nativeInteractionObject"];
    [candidate removeObjectForKey:@"nativeCellModel"];
    self.candidate = candidate.copy ?: @{};
    self.card = nil; self.chat = nil; self.chatUser = nil; self.sender = nil;
    self.followInteractor = nil; self.text = nil;
}

- (void)resetForRun:(NSDictionary *)context {
    if (!NSThread.isMainThread) return;
    if (self.busy) [self finish:@"interrupted_no_retry" success:NO];
    _resumeCheckpointV44 = nil;
    self.generation++; [self disposeFollow]; self.context = context ?
        @{@"runID":SVIdentity(context[@"runID"]), @"accountID":SVIdentity(context[@"accountID"]),
            @"runStart":context[@"runStart"] ?: @0} : @{};
    [self releaseNativeObjects]; self.callInProgress = NO; self.submittedUUID = @"";
    self.nativeActionScheduled = NO; self.ackFailurePending = NO; self.ackFailureSequence++;
    [self.earlyAcks removeAllObjects]; self.currentAck = nil;
    if (context) {
        self.consumed = NO; self.candidate = @{}; self.journalIdentity = nil;
        self.phase = @"waiting"; self.latest = [@{@"status":@"waiting_for_one_new_test_comment",
            @"followAttempted":@NO, @"followSubmitted":@NO, @"followConfirmed":@NO,
            @"cardAttempted":@NO, @"textAttempted":@NO, @"cardSubmitted":@NO, @"textSubmitted":@NO,
            @"cardTransportVerified":@NO, @"textTransportVerified":@NO, @"followOrSendInvoked":@NO,
            @"pluginInitiatedRequest":@NO, @"businessActionsEnabled":@YES} mutableCopy];
    }
}

- (BOOL)writeJournal:(NSString *)phase result:(NSString *)result {
    if (!self.journalIdentity.length) return NO;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id stored = [defaults objectForKey:SVJournalKey];
    if (stored && ![stored isKindOfClass:NSDictionary.class]) return NO;
    NSMutableDictionary *journal = stored ? [stored mutableCopy] : [NSMutableDictionary dictionary];
    NSDictionary *entry = @{@"accountID":self.context[@"accountID"] ?: @"",
        @"runID":self.context[@"runID"] ?: @"", @"commentID":self.candidate[@"commentID"] ?: @"",
        @"noteID":self.candidate[@"noteID"] ?: @"", @"userID":self.candidate[@"userID"] ?: @"",
        @"phase":phase ?: @"", @"result":result ?: @"", @"updatedAt":@(NSDate.date.timeIntervalSince1970),
        @"replayAllowed":@NO, @"submittedUUID":self.submittedUUID ?: @""};
    journal[self.journalIdentity] = entry;
    @try {
        [defaults setObject:journal.copy forKey:SVJournalKey];
        BOOL persisted = [defaults synchronize];
        return persisted && [[[defaults dictionaryForKey:SVJournalKey] objectForKey:self.journalIdentity] isEqual:entry];
    } @catch (__unused NSException *exception) { return NO; }
}

- (void)recordSkippedCandidate:(NSDictionary *)candidate reason:(NSString *)reason {
    if (![self contextCurrent] || self.busy || self.consumed ||
        ![candidate[@"runID"] isEqual:self.context[@"runID"]] ||
        ![candidate[@"accountID"] isEqual:self.context[@"accountID"]] ||
        !XCASingleUserIdentityValid([candidate[@"accountID"] UTF8String]) ||
        !XCASingleUserIdentityValid([candidate[@"userID"] UTF8String]) ||
        [candidate[@"accountID"] isEqual:candidate[@"userID"]] ||
        !SVIdentity(candidate[@"commentID"]).length || !SVIdentity(candidate[@"noteID"]).length) return;
    self.consumed = YES; self.phase = @"skipped";
    self.latest[@"userID"] = SVIdentity(candidate[@"userID"]);
    self.latest[@"commentID"] = SVIdentity(candidate[@"commentID"]);
    self.latest[@"noteID"] = SVIdentity(candidate[@"noteID"]);
    self.latest[@"status"] = SVText(reason, 192).length ? SVText(reason, 192) : @"preflight_failed";
    self.latest[@"success"] = @NO;
    [self emit:@"verification_skipped" detail:@{@"reason":self.latest[@"status"]}];
}

- (BOOL)rowCurrent {
    id raw = self.candidate[@"nativeInteractionObject"], cell = self.candidate[@"nativeCellModel"];
    NSDictionary *facts = XCAClassifyInteractionV11(raw, cell, self.context[@"accountID"] ?: @"");
    return [facts[@"classification"] isEqual:@"eligible"] && [facts[@"firstLevelVerified"] boolValue] &&
        [facts[@"commentID"] isEqual:self.candidate[@"commentID"]] &&
        [facts[@"noteID"] isEqual:self.candidate[@"noteID"]] && [facts[@"userID"] isEqual:self.candidate[@"userID"]];
}

- (id)verifiedCachedChat {
    NSString *user = self.candidate[@"userID"], *account = self.context[@"accountID"];
    id chat = SVLookup((id)NSClassFromString(@"XYPMMessageDataBaseManager"), @"chatWithChatUserId:", user);
    BOOL groupKnown = NO, ownerKnown = NO;
    BOOL group = SVBool(chat, @"isGroup", &groupKnown), ownerCorrect = SVBool(chat, @"ownerUserCorrect", &ownerKnown);
    return SVIsClass(chat, @"XYPMMessageChatModel") && [SVID(chat, @"userId") isEqual:user] &&
        [SVID(chat, @"ownerUserId") isEqual:account] && groupKnown && !group && ownerKnown && ownerCorrect ? chat : nil;
}

- (NSString *)validatedFollowStateBeforeMutation {
    return SVText(SVObject([self verifiedCachedChat], @"follow_status"), 48);
}
- (void)refreshFollowStateForScheduledMutation:(void (^)(void))ready { ready(); }
- (BOOL)deferUnmutatedAttemptForQueue {
    if (!NSThread.isMainThread || !self.busy || [self.latest[@"followOrSendInvoked"] boolValue]) return NO;
    self.busy = NO; self.generation++;
    [self disposeFollow]; [self releaseNativeObjects];
    self.phase = @"waiting"; self.latest[@"status"] = @"scheduled_follow_read_pending";
    self.nativeActionScheduled = NO; self.callInProgress = NO;
    self.ackFailurePending = NO; self.ackFailureSequence++; self.ackResolutionScheduled = NO;
    self.currentAck = nil; [self.earlyAcks removeAllObjects];
    return YES;
}
- (BOOL)commentAlreadyJournaled:(NSString *)identity {
    id stored = [NSUserDefaults.standardUserDefaults objectForKey:SVJournalKey];
    return stored && (![stored isKindOfClass:NSDictionary.class] || stored[identity] != nil);
}

- (BOOL)cardCurrent {
    if (!SVIsClass(self.card, @"_TtC12XYMessageKit30ShareToMessageNoteCommentModel") ||
        ![SVID(self.card, @"commentId") isEqual:self.candidate[@"commentID"]] ||
        ![SVLinkNoteID(SVText(SVObject(self.card, @"link"), 512)) isEqual:self.candidate[@"noteID"]]) return NO;
    NSString *note = SVID(self.card, @"noteId");
    if (note.length && ![note isEqual:self.candidate[@"noteID"]]) return NO;
    NSString *serialized = SVText(SVObject(self.card, @"associateCommentJsonString"), 65536);
    if (!serialized.length) return NO;
    id json = [NSJSONSerialization JSONObjectWithData:[serialized dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    if (![json isKindOfClass:NSDictionary.class] || ![json[@"type"] isEqual:@"shareComment"] ||
        ![SVIdentity(json[@"commentId"]) isEqual:self.candidate[@"commentID"]]) return NO;
    NSString *serializedNote = SVIdentity(json[@"noteId"]);
    return !serializedNote.length || [serializedNote isEqual:self.candidate[@"noteID"]];
}

- (NSDictionary *)offerCandidate:(NSDictionary *)candidate facts:(NSDictionary *)facts card:(id)card text:(NSString *)text {
    if (!NSThread.isMainThread) return @{@"accepted":@NO, @"reason":@"main_thread_required"};
    NSString *account = SVIdentity(candidate[@"accountID"]), *user = SVIdentity(candidate[@"userID"]);
    NSString *comment = SVIdentity(candidate[@"commentID"]), *note = SVIdentity(candidate[@"noteID"]);
    NSString *key = [NSString stringWithFormat:@"%@/%@", account, comment];
    id journal = [NSUserDefaults.standardUserDefaults objectForKey:SVJournalKey];
    BOOL journalMalformed = journal && ![journal isKindOfClass:NSDictionary.class];
    XCASingleOfferInput input = {0};
    input.active = [self contextCurrent]; input.sameRun = [candidate[@"runID"] isEqual:self.context[@"runID"]];
    input.sameAccount = [account isEqual:self.context[@"accountID"]]; input.accountID = account.UTF8String;
    input.userID = user.UTF8String; input.consumed = self.consumed;
    input.fresh = [candidate[@"freshForRun"] boolValue] &&
        XCAWorkflowCommentFresh([candidate[@"timestamp"] doubleValue], [self.context[@"runStart"] doubleValue], NSDate.date.timeIntervalSince1970);
    input.ownRoot = [candidate[@"classification"] isEqual:@"eligible"] && [candidate[@"firstLevelVerified"] boolValue];
    input.identityComplete = comment.length && note.length && [candidate[@"identityComplete"] boolValue];
    input.journaled = [self commentAlreadyJournaled:key];
    if (XCASingleDecideOfferV44(input) == XCASingleOfferInvalid || self.consumed)
        return @{@"accepted":@NO, @"consumed":@(self.consumed), @"reason":@"scope_invalid_or_run_consumed"};
    self.consumed = YES; self.candidate = candidate.copy; self.card = card; self.text = SVText(text, 4096);
    self.journalIdentity = key; self.latest[@"userID"] = user; self.latest[@"commentID"] = comment;
    self.latest[@"noteID"] = note; self.latest[@"textLength"] = @(self.text.length);
    NSDictionary *checkpoint = self.resumeCheckpointV44;
    if (checkpoint.count) {
        XCARecoveryInputV44 recovery = {0};
        recovery.phase = [checkpoint[@"lastJournalPhase"] ?: checkpoint[@"resumePhase"] ?: checkpoint[@"phase"] UTF8String];
        recovery.payloadComplete = YES;
        recovery.followConfirmed = [checkpoint[@"followConfirmed"] boolValue];
        recovery.followAttempted = [checkpoint[@"followAttempted"] boolValue];
        recovery.cardIntent = [checkpoint[@"cardIntentPersisted"] boolValue];
        recovery.cardAttempted = [checkpoint[@"cardAttempted"] boolValue];
        recovery.cardSubmitted = [checkpoint[@"cardSubmitted"] boolValue];
        recovery.cardVerified = [checkpoint[@"cardTransportVerified"] boolValue];
        recovery.textIntent = [checkpoint[@"textIntentPersisted"] boolValue];
        recovery.textAttempted = [checkpoint[@"textAttempted"] boolValue];
        recovery.textSubmitted = [checkpoint[@"textSubmitted"] boolValue];
        recovery.textVerified = [checkpoint[@"textTransportVerified"] boolValue];
        XCARecoveryDecisionV44 resume = XCAWorkflowRecoveryV44(recovery);
        BOOL identityMatches = [checkpoint[@"commentID"] isEqual:comment] &&
            [checkpoint[@"userID"] isEqual:user] && [checkpoint[@"noteID"] isEqual:note];
        if (!identityMatches || resume == XCARecoveryNeedsReviewV44 || resume == XCARecoveryCompleteV44) {
            [self releaseNativeObjects];
            return @{@"accepted":@NO, @"consumed":@YES, @"busy":@NO, @"reason":@"resume_checkpoint_requires_review"};
        }
        for (NSString *field in @[@"followConfirmed", @"followAttempted", @"followSubmitted", @"followOrSendInvoked",
            @"cardIntentPersisted", @"cardAttempted", @"cardSubmitted", @"cardTransportVerified", @"cardUUID", @"cardServerMessageID",
            @"textIntentPersisted", @"textAttempted", @"textSubmitted", @"textTransportVerified", @"textUUID", @"textServerMessageID"])
            if (checkpoint[field]) self.latest[field] = checkpoint[field];
        self.latest[@"resumedFromCheckpointV44"] = @YES;
    }
    if (![self rowCurrent]) input.ownRoot = false;
    self.chat = [self verifiedCachedChat];
    self.chatUser = SVObject(self.chat, @"asUserModel");
    BOOL wrapperGroupKnown = NO, wrapperGroup = SVBool(self.chatUser, @"isGroup", &wrapperGroupKnown);
    input.chatVerified = self.chat && SVIsClass(self.chatUser, @"XYPMMessageChatUserModel") &&
        [SVID(self.chatUser, @"userId") isEqual:user] && wrapperGroupKnown && !wrapperGroup;
    NSString *nativeState = [self validatedFollowStateBeforeMutation];
    input.followState = XCAFollowRelationNeedsFollowV46(nativeState.UTF8String) ? XCASingleFollowNone :
        (XCAFollowRelationAlreadyFollowingV46(nativeState.UTF8String) ? XCASingleFollowAlready : XCASingleFollowUnknown);
    if (![facts[@"probeAccepted"] boolValue] || ![facts[@"runID"] isEqual:self.context[@"runID"]] ||
        ![facts[@"accountID"] isEqual:account] || ![facts[@"commentID"] isEqual:comment] ||
        ![facts[@"noteID"] isEqual:note] || ![facts[@"userID"] isEqual:user] ||
        ![facts[@"followStateKnown"] boolValue] || [facts[@"followStateConflict"] boolValue] ||
        [facts[@"followed"] boolValue] != (input.followState == XCASingleFollowAlready)) input.followState = XCASingleFollowUnknown;
    input.cardVerified = [self cardCurrent]; input.textPresent = self.text.length > 0;
    self.sender = SVObject((id)NSClassFromString(@"XYPMMessageSendManager"), @"sharedManager");
    @try {
        Class cls = NSClassFromString(@"XYUserFollowInteractor");
        id allocated = cls && [cls isSubclassOfClass:NSObject.class] ? [cls alloc] : nil;
        if (SVABI(allocated, @"init", "@16@0:8")) self.followInteractor = ((SVInitIMP)objc_msgSend)(allocated, @selector(init));
    } @catch (__unused NSException *exception) { self.followInteractor = nil; }
    id service = SVObject(self.followInteractor, @"userService");
    Class signalClass = NSClassFromString(@"RACSignal");
    Method subscription = signalClass ? class_getInstanceMethod(signalClass, NSSelectorFromString(@"subscribeNext:error:completed:")) : NULL;
    const char *subscriptionABI = subscription ? method_getTypeEncoding(subscription) : NULL;
    input.abiVerified = SVIsClass(service, @"XYUserAPIService") &&
        SVABI(self.followInteractor, @"followWithId:scene:subScene:parentSource:", "@48@0:8@16@24@32@40") &&
        subscriptionABI && strcmp(subscriptionABI, "@40@0:8@?16@?24@?32") == 0 &&
        SVABI(self.sender, SVCardSelector, "@40@0:8@16@24@32") &&
        SVABI(self.sender, @"sendTextMessageWithText:chatUserModel:", "@32@0:8@16@24");
    XCASingleOfferDecision decision = XCASingleDecideOfferV44(input);
    self.latest[@"followStateBefore"] = nativeState; self.latest[@"chatVerified"] = @(input.chatVerified);
    self.latest[@"cardVerified"] = @(input.cardVerified); self.latest[@"abiVerified"] = @(input.abiVerified);
    self.latest[@"explicitFollowServiceAvailable"] = @(service != nil);
    NSString *reason = (decision == XCASingleOfferJournaled ? @"comment_journal_exists_no_replay" :
            (journalMalformed ? @"journal_unreadable" :
                (!input.ownRoot ? @"native_row_changed" :
                    (!input.chatVerified ? @"same_account_cached_chat_missing" :
                        (input.followState == XCASingleFollowUnknown ? @"follow_state_unknown_or_conflict" :
                            (!input.cardVerified ? @"card_identity_or_serialization_invalid" :
                                (!input.textPresent ? @"text_template_missing" : @"native_service_or_abi_unavailable")))))));
    if (decision != XCASingleOfferReady || journalMalformed) {
        self.phase = @"skipped"; self.latest[@"status"] = reason; self.latest[@"success"] = @NO;
        [self emit:@"verification_skipped" detail:@{@"reason":reason}];
        [self releaseNativeObjects];
        return @{@"accepted":@NO, @"consumed":@YES, @"busy":@NO, @"reason":reason};
    }
    if (![self writeJournal:@"claimed" result:@"pending"] || ![self contextCurrent] || ![self rowCurrent]) {
        self.phase = @"blocked"; self.latest[@"status"] = @"journal_claim_or_scope_failed";
        [self emit:@"verification_skipped" detail:@{@"reason":@"journal_claim_or_scope_failed"}];
        [self releaseNativeObjects];
        return @{@"accepted":@NO, @"consumed":@YES, @"busy":@NO, @"reason":@"journal_claim_or_scope_failed"};
    }
    self.busy = YES; self.latest[@"status"] = @"follow_pending";
    [self emit:@"verification_started" detail:@{@"scope":@"one_new_comment_one_known_test_user"}];
    [self startFollow]; [self pollGeneration:self.generation];
    return @{@"accepted":@YES, @"consumed":@YES, @"busy":@(self.busy), @"reason":self.latest[@"status"] ?: @""};
}

- (void)pollGeneration:(NSUInteger)generation {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (!self.busy || generation != self.generation) return;
        if (![self contextCurrent]) {
            XCARuntime *runtime = XCARuntime.shared;
            if (runtime.automationEnabled && runtime.analyzing &&
                UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
                [self pollGeneration:generation]; return;
            }
            [self finish:@"context_or_row_changed_no_retry" success:NO]; return;
        }
        if (![self rowCurrent]) { [self finish:@"context_or_row_changed_no_retry" success:NO]; return; }
        [self pollGeneration:generation];
    });
}

- (void)finish:(NSString *)result success:(BOOL)success {
    if (!self.busy) return;
    self.busy = NO; self.latest[@"status"] = result ?: @"unconfirmed"; self.latest[@"success"] = @(success);
    self.latest[@"terminalPhase"] = self.phase ?: @"";
    BOOL saved = [self writeJournal:self.phase result:result]; self.latest[@"terminalJournalSaved"] = @(saved);
    self.phase = success ? @"complete" : @"stopped"; self.generation++;
    [self disposeFollow]; [self emit:@"verification_result" detail:@{@"result":result ?: @"", @"success":@(success)}];
    [self releaseNativeObjects];
    self.callInProgress = NO; [self.earlyAcks removeAllObjects]; self.currentAck = nil;
}

- (void)startFollow {
#if XCA_AUTOMATION_SEND_THROTTLE_V41
    NSUInteger generation = self.generation;
    self.nativeActionScheduled = YES;
    self.latest[@"status"] = @"follow_waiting_for_send_slot";
    [self emit:@"verification_phase" detail:@{ @"operation":@"follow", @"state":@"waiting_for_send_slot" }];
    [XCAActionSchedulerV41.shared scheduleAccount:self.context[@"accountID"] valid:^BOOL {
        return self.busy && generation == self.generation && [self contextCurrent] && [self rowCurrent] &&
            [self verifiedCachedChat] != nil;
    } prepare:^(void (^ready)(void)) { [self refreshFollowStateForScheduledMutation:ready]; }
        action:^{ self.nativeActionScheduled = NO; [self invokeFollowV41]; }
        cancelled:^{ self.nativeActionScheduled = NO; if (self.busy && generation == self.generation) [self finish:@"follow_slot_context_changed" success:NO]; }];
#else
    [self invokeFollowV41];
#endif
}
- (void)invokeFollowV41 {
    if (![self contextCurrent] || ![self rowCurrent] || ![self verifiedCachedChat]) { [self finish:@"follow_context_changed" success:NO]; return; }
    NSString *currentState = [self validatedFollowStateBeforeMutation];
    if (XCAFollowRelationAlreadyFollowingV46(currentState.UTF8String)) {
        self.phase = @"follow";
        self.latest[@"followConfirmed"] = @YES;
        self.latest[@"followAlreadySatisfied"] = @YES;
        self.latest[@"followConfirmationSource"] = @"fresh_target_bound_read_already_followed";
        if (![self writeJournal:@"follow_confirmed" result:@"already_followed_continue_messages"])
            { [self finish:@"journal_write_failed_after_follow_check" success:NO]; return; }
        [self emit:@"verification_phase" detail:@{@"operation":@"follow", @"state":@"already_followed_continue_messages", @"followInvoked":@NO}];
        [self submitPhase:[self.latest[@"cardTransportVerified"] boolValue] ? @"text" : @"card"];
        return;
    }
    if (!XCAFollowRelationNeedsFollowV46(currentState.UTF8String)) { [self finish:@"follow_state_unknown" success:NO]; return; }
    self.phase = @"follow"; self.positiveFollow = NO; self.followCompleted = NO; self.followError = NO; self.followConflict = NO;
    self.latest[@"followConfirmed"] = @NO;
    if (![self writeJournal:@"follow_intent" result:@"pending"]) { [self finish:@"journal_write_failed_before_follow" success:NO]; return; }
    self.latest[@"followAttempted"] = @YES; self.latest[@"followOrSendInvoked"] = @YES;
    self.latest[@"pluginInitiatedRequest"] = @YES;
    [self emit:@"verification_phase" detail:@{@"operation":@"follow", @"state":@"invoking",
        @"selector":@"followWithId:scene:subScene:parentSource:", @"scene":@"user_page", @"subScene":@"middle_follow_btn"}];
    NSUInteger generation = self.generation;
    @try {
        id signal = ((id (*)(id, SEL, id, id, id, id))objc_msgSend)(self.followInteractor,
            NSSelectorFromString(@"followWithId:scene:subScene:parentSource:"), self.candidate[@"userID"], @"user_page", @"middle_follow_btn", nil);
        self.latest[@"followSubmitted"] = @(signal != nil);
        if (!SVABI(signal, @"subscribeNext:error:completed:", "@40@0:8@?16@?24@?32")) {
            [self finish:@"follow_returned_no_verified_signal" success:NO]; return;
        }
        void (^next)(id) = ^(id value) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!self.busy || generation != self.generation || ![self.phase isEqual:@"follow"]) return;
                if (![self receiptContextCurrentV44]) { [self finish:@"follow_context_changed" success:NO]; return; }
                NSString *state = @"", *target = @"";
                if ([value isKindOfClass:NSString.class]) state = SVText(value, 48);
                else if ([value isKindOfClass:NSDictionary.class]) {
                    target = SVIdentity(value[@"userId"] ?: value[@"userid"] ?: value[@"user_id"]);
                    if ([target isEqual:self.candidate[@"userID"]]) state = SVText(value[@"fstatus"] ?: value[@"follow_status"], 48);
                } else if (SVIsClass(value, @"XYPFUser") || SVIsClass(value, @"XYPFRawUser") || SVIsClass(value, @"XYPHUser")) {
                    target = SVID(value, @"userId"); if (!target.length) target = SVID(value, @"userid");
                    if ([target isEqual:self.candidate[@"userID"]]) state = SVText(SVObject(value, @"fstatus"), 48);
                }
                // The V45 target-bound manual trace returned "both" from this
                // exact followWithId signal, then completed. Both successful
                // outbound relationships satisfy follow; a fan alone does not.
                if (XCAFollowRelationAlreadyFollowingV46(state.UTF8String)) self.positiveFollow = YES;
                if (XCAFollowRelationNeedsFollowV46(state.UTF8String) ||
                    (target.length && ![target isEqual:self.candidate[@"userID"]])) self.followConflict = YES;
                self.latest[@"followSignalNativeState"] = state;
                self.latest[@"followSignalCanonicalState"] = [NSString stringWithUTF8String:XCAFollowRelationCanonicalV46(state.UTF8String)];
                self.latest[@"followSignalPositive"] = @(self.positiveFollow); self.latest[@"followSignalConflict"] = @(self.followConflict);
                [self emit:@"verification_phase" detail:@{@"operation":@"follow", @"state":@"signal_next",
                    @"nativeState":state, @"canonicalState":self.latest[@"followSignalCanonicalState"],
                    @"returnedClass":NSStringFromClass([value class]) ?: @"nil"}];
            });
        };
        void (^error)(id) = ^(id failure) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!self.busy || generation != self.generation) return;
                self.followError = YES; self.latest[@"followSignalError"] = @YES;
                NSDictionary *errorInfo = [failure isKindOfClass:NSError.class] ?
                    @{@"domain":[failure domain] ?: @"", @"code":@([failure code])} : @{};
                [self emit:@"verification_phase" detail:@{@"operation":@"follow", @"state":@"signal_error", @"error":errorInfo}];
                [self finish:@"follow_signal_error" success:NO];
            });
        };
        void (^completed)(void) = ^{
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!self.busy || generation != self.generation || ![self.phase isEqual:@"follow"]) return;
                self.followCompleted = YES; self.latest[@"followSignalCompleted"] = @YES;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    if (!self.busy || generation != self.generation || ![self.phase isEqual:@"follow"]) return;
                    BOOL positive = self.positiveFollow && !self.followConflict;
                    if (!XCASingleFollowConfirmed([self receiptContextCurrentV44], positive, self.followCompleted, self.followError, false)) {
                        [self finish:@"follow_completed_without_confirmed_success" success:NO]; return;
                    }
                    NSString *after = SVText(SVObject([self verifiedCachedChat], @"follow_status"), 48);
                    self.latest[@"followStateAfter"] = after; self.latest[@"followConfirmed"] = @YES;
                    self.latest[@"cachedFollowStateAfterUsedAsProof"] = @NO;
                    self.latest[@"followConfirmationSource"] = @"explicit_target_follow_signal_follows_or_both_then_completed_v46";
                    if (![self writeJournal:@"follow_confirmed" result:@"success"]) { [self finish:@"journal_write_failed_after_follow" success:NO]; return; }
                    [self disposeFollow]; [self submitPhase:[self.latest[@"cardTransportVerified"] boolValue] ? @"text" : @"card"];
                });
            });
        };
        self.followDisposable = ((id (*)(id, SEL, id, id, id))objc_msgSend)(signal,
            NSSelectorFromString(@"subscribeNext:error:completed:"), next, error, completed);
    } @catch (__unused NSException *exception) { [self finish:@"follow_invocation_exception_no_retry" success:NO]; return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self.busy && generation == self.generation && [self.phase isEqual:@"follow"] &&
            ![self.latest[@"followConfirmed"] boolValue])
            [self finish:@"follow_timeout_ambiguous_no_retry" success:NO];
    });
}

- (void)submitPhase:(NSString *)phase {
#if XCA_AUTOMATION_SEND_THROTTLE_V41
    NSUInteger generation = self.generation;
    self.nativeActionScheduled = YES;
    self.latest[@"status"] = [phase stringByAppendingString:@"_waiting_for_send_slot"];
    [self emit:@"verification_phase" detail:@{ @"operation":phase, @"state":@"waiting_for_send_slot" }];
    [XCAActionSchedulerV41.shared scheduleAccount:self.context[@"accountID"] valid:^BOOL {
        return self.busy && generation == self.generation && [self contextCurrent] && [self rowCurrent] &&
            [self.latest[@"followConfirmed"] boolValue];
    } action:^{ self.nativeActionScheduled = NO; [self invokeSendV41:phase]; }
        cancelled:^{ self.nativeActionScheduled = NO; if (self.busy && generation == self.generation) [self finish:@"send_slot_context_changed" success:NO]; }];
#else
    [self invokeSendV41:phase];
#endif
}
- (void)invokeSendV41:(NSString *)phase {
    id currentChat = [self verifiedCachedChat];
    id currentWrapper = SVObject(currentChat, @"asUserModel");
    BOOL groupKnown = NO, group = SVBool(currentWrapper, @"isGroup", &groupKnown);
    BOOL wrapperVerified = SVIsClass(currentWrapper, @"XYPMMessageChatUserModel") &&
        [SVID(currentWrapper, @"userId") isEqual:self.candidate[@"userID"]] && groupKnown && !group;
    if (!self.busy || ![self contextCurrent] || ![self rowCurrent] || ![self.latest[@"followConfirmed"] boolValue] ||
        !currentChat || !wrapperVerified || ![self cardCurrent]) { [self finish:@"send_context_or_card_changed" success:NO]; return; }
    self.chat = currentChat; self.chatUser = currentWrapper;
    if ([phase isEqual:@"text"] && ![self.latest[@"cardTransportVerified"] boolValue]) { [self finish:@"text_blocked_card_unconfirmed" success:NO]; return; }
    self.phase = phase; self.submittedUUID = @""; self.currentAck = nil; self.ackResolutionScheduled = NO;
    self.ackFailurePending = NO; self.ackFailureSequence++;
    [self.earlyAcks removeAllObjects];
    self.latest[@"status"] = [phase stringByAppendingString:@"_pending"];
    self.latest[[phase stringByAppendingString:@"IntentPersisted"]] = @YES;
    if (![self writeJournal:[phase stringByAppendingString:@"_intent"] result:@"pending"]) { [self finish:@"journal_write_failed_before_send" success:NO]; return; }
    self.latest[[phase stringByAppendingString:@"Attempted"]] = @YES;
    self.latest[@"followOrSendInvoked"] = @YES;
    [self emit:@"verification_phase" detail:@{@"operation":phase, @"state":@"invoking"}];
    NSUInteger generation = self.generation; id returned = nil; self.callInProgress = YES;
    @try {
        if ([phase isEqual:@"card"]) returned = ((id (*)(id, SEL, id, id, id))objc_msgSend)(self.sender,
            NSSelectorFromString(SVCardSelector), self.card, @"", self.chatUser);
        else returned = ((id (*)(id, SEL, id, id))objc_msgSend)(self.sender,
            NSSelectorFromString(@"sendTextMessageWithText:chatUserModel:"), self.text, self.chatUser);
    } @catch (__unused NSException *exception) {
        self.callInProgress = NO; [self finish:@"send_invocation_exception_no_retry" success:NO]; return;
    }
    self.callInProgress = NO;
    if (!self.busy || generation != self.generation || ![self contextCurrent]) { [self finish:@"send_context_changed_no_retry" success:NO]; return; }
    NSDictionary *identity = SVSubmittedIdentity(returned);
    NSString *uuid = identity[@"uuid"] ?: @"";
    BOOL bound = uuid.length && [identity[@"senderID"] isEqual:self.context[@"accountID"]] &&
        [identity[@"receiverID"] isEqual:self.candidate[@"userID"]];
    if (!bound) { [self finish:@"submission_identity_unverified_no_retry" success:NO]; return; }
    self.submittedUUID = uuid; self.latest[[phase stringByAppendingString:@"UUID"]] = uuid;
    self.latest[[phase stringByAppendingString:@"Submitted"]] = @YES;
    if (![self writeJournal:[phase stringByAppendingString:@"_submitted"] result:@"pending_ack"]) { [self finish:@"journal_write_failed_after_submission" success:NO]; return; }
    [self emit:@"verification_phase" detail:@{@"operation":phase, @"state":@"submitted_waiting_ack", @"uuid":uuid,
        @"senderID":identity[@"senderID"], @"receiverID":identity[@"receiverID"]}];
    NSDictionary *early = self.earlyAcks[uuid]; [self.earlyAcks removeAllObjects];
    if (early) [self processAck:early generation:generation];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self.busy && generation == self.generation && [self.phase isEqual:phase] && [self.submittedUUID isEqual:uuid] &&
            XCAAckTimeoutMayFinishV41([self.latest[[phase stringByAppendingString:@"TransportVerified"]] boolValue],
                self.ackFailurePending, self.ackResolutionScheduled))
            [self finish:[phase stringByAppendingString:@"_ack_timeout_ambiguous_no_retry"] success:NO];
    });
}

- (void)observeAckMessage:(id)message success:(BOOL)success error:(id)error serverID:(NSString *)serverID {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self observeAckMessage:message success:success error:error serverID:serverID];
        });
        return;
    }
    if (!self.busy || ![self receiptContextCurrentV44]) return;
    NSDictionary *identity = SVMessageIdentity(message);
    BOOL errorPresent = error != nil && error != NSNull.null;
    NSDictionary *ack = @{@"uuid":identity[@"uuid"] ?: @"", @"senderID":identity[@"senderID"] ?: @"",
        @"receiverID":identity[@"receiverID"] ?: @"", @"success":@(success), @"errorPresent":@(errorPresent),
        @"errorDomain":[error isKindOfClass:NSError.class] ? [error domain] ?: @"" : @"",
        @"errorCode":[error isKindOfClass:NSError.class] ? @([error code]) : @0,
        @"serverID":SVIdentity(serverID)};
    NSUInteger generation = self.generation;
    void (^record)(void) = ^{
        if (!self.busy || generation != self.generation || ![self receiptContextCurrentV44] ||
            (!([self.phase isEqual:@"card"] || [self.phase isEqual:@"text"]))) return;
        if (![ack[@"uuid"] length] || ![ack[@"senderID"] isEqual:self.context[@"accountID"]] ||
            ![ack[@"receiverID"] isEqual:self.candidate[@"userID"]]) return;
        if (self.callInProgress) {
            if (self.earlyAcks.count >= 16 && !self.earlyAcks[ack[@"uuid"]]) return;
            NSDictionary *previous = self.earlyAcks[ack[@"uuid"]];
            BOOL incomingFailure = [ack[@"errorPresent"] boolValue] || ![ack[@"success"] boolValue];
            BOOL previousConfirmed = XCASingleAckSuccessful(YES,[previous[@"success"] boolValue],
                [previous[@"errorPresent"] boolValue],[previous[@"serverID"] length] > 0);
            BOOL incomingConfirmed = XCASingleAckSuccessful(YES,[ack[@"success"] boolValue],
                [ack[@"errorPresent"] boolValue],[ack[@"serverID"] length] > 0);
            if (XCAAckPreferIncomingV41(previous != nil,previousConfirmed,incomingFailure,incomingConfirmed))
                self.earlyAcks[ack[@"uuid"]] = ack;
            return;
        }
        [self processAck:ack generation:generation];
    };
    record();
}

- (void)processAck:(NSDictionary *)ack generation:(NSUInteger)generation {
    if (!self.busy || generation != self.generation) return;
    BOOL matches = XCASingleAckMatches([self receiptContextCurrentV44], self.submittedUUID.UTF8String,
        [ack[@"uuid"] UTF8String], [self.context[@"accountID"] UTF8String], [ack[@"senderID"] UTF8String],
        [self.candidate[@"userID"] UTF8String], [ack[@"receiverID"] UTF8String]);
    if (!matches) return;
    [self emit:@"verification_phase" detail:@{ @"operation":self.phase, @"state":@"native_callback_observed",
        @"uuid":self.submittedUUID, @"rawSuccess":ack[@"success"] ?: @NO, @"errorPresent":ack[@"errorPresent"] ?: @NO,
        @"errorDomain":ack[@"errorDomain"] ?: @"", @"errorCode":ack[@"errorCode"] ?: @0,
        @"serverMessageID":ack[@"serverID"] ?: @"" }];
    if ([self.latest[[self.phase stringByAppendingString:@"TransportVerified"]] boolValue]) return;
    if ([ack[@"errorPresent"] boolValue] || ![ack[@"success"] boolValue]) {
#if XCA_AUTOMATION_SEND_THROTTLE_V41
        self.currentAck = ack;
        self.latest[@"lastNativeErrorDomain"] = ack[@"errorDomain"] ?: @"";
        self.latest[@"lastNativeErrorCode"] = ack[@"errorCode"] ?: @0;
        self.latest[@"lastNativeSuccessFlag"] = ack[@"success"] ?: @NO;
        if (!self.ackFailurePending) {
            self.ackFailurePending = YES; NSUInteger sequence = ++self.ackFailureSequence;
            NSString *phase = self.phase, *uuid = self.submittedUUID;
            [self emit:@"verification_phase" detail:@{ @"operation":phase, @"state":@"failure_observed_waiting_final_callback",
                @"uuid":uuid, @"observationGraceSeconds":@3, @"resendInvoked":@NO }];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(3.0*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
                if (!XCAAckGraceMayExpireV41(self.busy,generation == self.generation,sequence == self.ackFailureSequence,
                    self.ackFailurePending,[self.phase isEqual:phase],[self.submittedUUID isEqual:uuid])) return;
                [self finish:[phase stringByAppendingString:@"_native_failure_no_retry"] success:NO];
            });
        }
#else
        [self emit:@"verification_phase" detail:@{@"operation":self.phase, @"state":@"ack_failure", @"uuid":self.submittedUUID}];
        [self finish:[self.phase stringByAppendingString:@"_native_failure_no_retry"] success:NO]; return;
#endif
        return;
    }
    if (!XCASingleAckSuccessful(matches, [ack[@"success"] boolValue], [ack[@"errorPresent"] boolValue], [ack[@"serverID"] length] > 0)) return;
    if (self.ackFailurePending) {
        self.ackFailurePending = NO; self.ackFailureSequence++;
        [self emit:@"verification_phase" detail:@{ @"operation":self.phase, @"state":@"same_uuid_recovered_native_success",
            @"uuid":self.submittedUUID, @"resendInvoked":@NO }];
    }
    self.currentAck = ack; if (self.ackResolutionScheduled) return;
    self.ackResolutionScheduled = YES; NSString *phase = self.phase, *uuid = self.submittedUUID;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (!self.busy || generation != self.generation || ![self.phase isEqual:phase] || ![self.submittedUUID isEqual:uuid]) return;
        if (![self receiptContextCurrentV44]) { [self finish:@"ack_context_changed_no_retry" success:NO]; return; }
        if (self.ackFailurePending || !XCASingleAckSuccessful(YES,[self.currentAck[@"success"] boolValue],
            [self.currentAck[@"errorPresent"] boolValue],[self.currentAck[@"serverID"] length] > 0)) {
            self.ackResolutionScheduled = NO; return;
        }
        self.latest[[phase stringByAppendingString:@"TransportVerified"]] = @YES;
        self.latest[[phase stringByAppendingString:@"ServerMessageID"]] = self.currentAck[@"serverID"] ?: @"";
        if (![self writeJournal:[phase stringByAppendingString:@"_ack_confirmed"] result:@"native_transport_success"]) {
            [self finish:@"journal_write_failed_after_ack" success:NO]; return;
        }
        [self emit:@"verification_phase" detail:@{@"operation":phase, @"state":@"native_transport_success",
            @"uuid":uuid, @"serverMessageID":self.currentAck[@"serverID"] ?: @""}];
        if ([phase isEqual:@"card"]) [self submitPhase:@"text"];
        else [self finish:@"follow_card_text_native_transport_confirmed" success:YES];
    });
}
@end
