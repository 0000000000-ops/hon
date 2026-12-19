/* Included in XCARuntime.m to share the already-guarded observation context.
 * These wrappers forward the host's original invocation exactly once. They do
 * not subscribe to RAC signals or initiate business actions. */
typedef void (*XCAAckIMP)(id, SEL, id, uint64_t, BOOL, NSInteger, id);
typedef void (*XCAFailureIMP)(id, SEL, id, uint64_t, NSInteger, id);
typedef void (*XCAArrivalTrackIMP)(id, SEL, id, NSInteger);
typedef void (*XCAArrivalQuotaIMP)(id, SEL, id, NSInteger, id, id);
static XCAAckIMP gNativeAck;
static XCAFailureIMP gNativeFailure;
static XCAInt64SetterIMP gMessageStatus;
static XCAObj1IMP gSignalNext, gSignalError;
static void (*gSignalCompleted)(id, SEL);
static XCABoolSetterIMP gPHFollowState, gPFFollowState;
static XCAObj1IMP gPHFollowString, gPFFollowString;
static XCAArrivalTrackIMP gFullArrival;
static XCAArrivalQuotaIMP gFullArrivalQuota;

static void XCAObserveNativeResult(id message, BOOL success, uint64_t source,
                                   NSInteger channel, id error, NSString *kind,
                                   NSTimeInterval capturedAt) {
#if XCA_AUTOMATION_SEND_THROTTLE_V41
    NSString *server = XCAString(XCAObj0(message,@"message_id"),192) ?: @"";
    [XCANativeTestQueueV33.shared observeAckMessage:message success:success error:error serverID:server
        callbackSource:[kind isEqual:@"message_failure_observed"] ? @"native_failure" : @"native_ack"];
    return;
#endif
    if (!gRuntime.analyzing) return;
    void (^record)(void) = ^{
        if (!XCAActive(gRuntime) || capturedAt < gRuntime.runStart) return;
        if (gRuntime.nativeExecutionTestEnabled) {
            NSString *server = XCAString(XCAObj0(message, @"message_id"), 192) ?: @"";
            [XCANativeTestQueueV33.shared observeAckMessage:message success:success error:error serverID:server];
            if (gRuntime.lightweightIntakeEnabled) return;
        }
        NSDictionary *snapshot = XCASnapshot(message, @"message");
        NSArray *keys = XCAMessageKeys(snapshot);
        NSDictionary *operation = XCAOperationForMessage(message, snapshot);
        NSString *serverID = XCAString(XCAField(snapshot, @"message_id"), 192) ?: @"";
        if (gRuntime.executionVerificationEnabled) [XCASingleVerification.sharedVerification observeAckMessage:message
            success:success error:error serverID:serverID];
        [XCAWorkflowV11.shared observeAckMessage:message success:success error:error serverID:serverID];
        BOOL hasError = error != nil && error != NSNull.null;
        XCAManualResult result = XCAManualResultClassification(success,hasError,serverID.length>0);
        NSString *classification = result==XCAManualResultFailure ? @"native_failure" :
            (result==XCAManualResultSuccess ? @"native_success" : @"unconfirmed");
        if (!operation && !hasError && !serverID.length) return;
        NSString *resultKey = [NSString stringWithFormat:@"%@/%@/%@/%@/%ld", operation[@"operationID"] ?: @"unbound",
            keys.firstObject ?: @"unknown", classification, hasError ? XCAErrorSnapshot(error)[@"domain"] ?: @"unknown" : @"none",
            (long)(hasError ? [XCAErrorSnapshot(error)[@"code"] integerValue] : 0)];
        if ([gRuntime.nativeResultKeys containsObject:resultKey]) {
            gRuntime.diag[@"duplicateNativeResultCount"] = @([gRuntime.diag[@"duplicateNativeResultCount"] unsignedIntegerValue] + 1);
            return;
        }
        if (gRuntime.nativeResultKeys.count < 512) [gRuntime.nativeResultKeys addObject:resultKey];
        NSMutableDictionary *detail = [@{ @"messageKeys":keys,
            @"messageKey":keys.firstObject ?: @"", @"snapshot":snapshot,
            @"success":@(success), @"rawSuccess":@(success), @"resultClassification":classification,
            @"serverMessageID":serverID, @"errorPresent":@(hasError), @"triggerSource":@(source), @"channel":@(channel),
            @"error":XCAErrorSnapshot(error), @"matchedOperation":@(operation != nil),
            @"capturedAt":@(capturedAt), @"evidenceLevel":@"native_transport_callback",
            @"recipientDeliveryConfirmed":@NO } mutableCopy];
        if (operation) [detail addEntriesFromDictionary:operation];
        XCAEvent(gRuntime, kind, detail);
    };
    if (NSThread.isMainThread) record(); else dispatch_async(dispatch_get_main_queue(), record);
}

static void XCANativeAck(id self, SEL selector, id message, uint64_t source,
                          BOOL success, NSInteger channel, id error) {
    NSTimeInterval at = NSDate.date.timeIntervalSince1970;
    if (gNativeAck) gNativeAck(self, selector, message, source, success, channel, error);
    XCAObserveNativeResult(message, success, source, channel, error, @"message_ack_observed", at);
}

static void XCANativeFailure(id self, SEL selector, id message, uint64_t source,
                              NSInteger scene, id error) {
    NSTimeInterval at = NSDate.date.timeIntervalSince1970;
    if (gNativeFailure) gNativeFailure(self, selector, message, source, scene, error);
    XCAObserveNativeResult(message, NO, source, scene, error, @"message_failure_observed", at);
}

static void XCAMessageSetStatus(id self, SEL selector, int64_t status) {
    if (gMessageStatus) gMessageStatus(self, selector, status);
    if (gRuntime.lightweightIntakeEnabled) return;
    if (!gRuntime.analyzing) return;
    NSTimeInterval at = NSDate.date.timeIntervalSince1970;
    void (^record)(void) = ^{
        if (!XCAActive(gRuntime) || at < gRuntime.runStart) return;
        NSDictionary *snapshot = XCASnapshot(self, @"message");
        NSArray *keys = XCAMessageKeys(snapshot);
        NSDictionary *operation = XCAOperationForMessage(self, snapshot);
        // Loading old chat history changes hundreds of unrelated models.
        if (!operation) return;
        NSString *statusKey = [NSString stringWithFormat:@"%@/%lld", operation[@"operationID"], (long long)status];
        if ([gRuntime.nativeResultKeys containsObject:statusKey]) return;
        if (gRuntime.nativeResultKeys.count < 512) [gRuntime.nativeResultKeys addObject:statusKey];
        NSMutableDictionary *detail = [@{ @"messageKeys":keys, @"messageKey":keys.firstObject ?: @"",
            @"rawSendStatus":@(status), @"snapshot":snapshot, @"matchedOperation":@(operation != nil),
            @"statusMeaning":@"unverified_enum", @"capturedAt":@(at) } mutableCopy];
        if (operation) [detail addEntriesFromDictionary:operation];
        XCAEvent(gRuntime, @"message_status_observed", detail);
    };
    if (NSThread.isMainThread) record(); else dispatch_async(dispatch_get_main_queue(), record);
}

static void XCARecordSignal(id signal, id value, NSString *event, NSTimeInterval at) {
    if (!gRuntime.analyzing) return;
    NSDictionary *context;
    @synchronized (gRuntime.followSignals) { context = [gRuntime.followSignals objectForKey:signal]; }
    if (!context) return;
    void (^record)(void) = ^{
        if (!XCAActive(gRuntime) || at < gRuntime.runStart) return;
        if (!context || ![context[@"runID"] isEqualToString:gRuntime.runID]) return;
        NSMutableDictionary *detail = [context mutableCopy];
        detail[@"signalEvent"] = event; detail[@"capturedAt"] = @(at);
        detail[@"resultConfirmed"] = @NO;
        if ([event isEqualToString:@"error"]) detail[@"error"] = XCAErrorSnapshot(value);
        else detail[@"snapshot"] = XCASnapshot(value, @"ingress");
        XCAEvent(gRuntime, @"native_signal_event", detail);
    };
    if (NSThread.isMainThread) record(); else dispatch_async(dispatch_get_main_queue(), record);
}
static void XCASignalNext(id self, SEL selector, id value) {
    NSTimeInterval at = NSDate.date.timeIntervalSince1970;
    if (gSignalNext) gSignalNext(self, selector, value);
    XCARecordSignal(self, value, @"next", at);
}
static void XCASignalError(id self, SEL selector, id error) {
    NSTimeInterval at = NSDate.date.timeIntervalSince1970;
    if (gSignalError) gSignalError(self, selector, error);
    XCARecordSignal(self, error, @"error", at);
}
static void XCASignalCompleted(id self, SEL selector) {
    NSTimeInterval at = NSDate.date.timeIntervalSince1970;
    if (gSignalCompleted) gSignalCompleted(self, selector);
    XCARecordSignal(self, nil, @"completed", at);
}

static void XCARecordFollowState(id user, NSDictionary *before, NSTimeInterval at) {
    if (gRuntime.lightweightIntakeEnabled) return;
    if (!gRuntime.analyzing) return;
    void (^record)(void) = ^{
        if (!XCAActive(gRuntime) || at < gRuntime.runStart) return;
        NSDictionary *after = XCASnapshot(user, @"user");
        NSString *userID = XCAString(XCAField(after, @"userId"), 128) ?: XCAString(XCAField(after, @"userid"), 128);
        if (!userID.length || [userID isEqualToString:gRuntime.runAccountID]) return;
        XCAEvent(gRuntime, @"follow_state_changed", @{ @"userID":userID, @"beforeState":before ?: @{},
            @"afterState":after, @"beforeStateAvailable":@(before.count > 0), @"capturedAt":@(at), @"serverResultConfirmed":@NO });
    };
    if (NSThread.isMainThread) record(); else dispatch_async(dispatch_get_main_queue(), record);
}
#define XCA_BOOL_STATE_WRAPPER(NAME, ORIGINAL) \
static void NAME(id self, SEL sel, BOOL value) { \
    NSDictionary *before = XCAFollowBefore(self); \
    NSTimeInterval at = NSDate.date.timeIntervalSince1970; \
    if (ORIGINAL) ORIGINAL(self, sel, value); \
    XCARecordFollowState(self, before, at); \
}
#define XCA_STRING_STATE_WRAPPER(NAME, ORIGINAL) \
static void NAME(id self, SEL sel, id value) { \
    NSDictionary *before = XCAFollowBefore(self); \
    NSTimeInterval at = NSDate.date.timeIntervalSince1970; \
    if (ORIGINAL) ORIGINAL(self, sel, value); \
    XCARecordFollowState(self, before, at); \
}
XCA_BOOL_STATE_WRAPPER(XCAPHFollowState, gPHFollowState)
XCA_BOOL_STATE_WRAPPER(XCAPFFollowState, gPFFollowState)
XCA_STRING_STATE_WRAPPER(XCAPHFollowString, gPHFollowString)
XCA_STRING_STATE_WRAPPER(XCAPFFollowString, gPFFollowString)
#undef XCA_BOOL_STATE_WRAPPER
#undef XCA_STRING_STATE_WRAPPER

static void XCARecordFullArrival(id message, NSInteger code, NSTimeInterval at, NSString *source) {
    if (!gRuntime.analyzing) return;
    void (^record)(void) = ^{
        if (!XCAActive(gRuntime) || at < gRuntime.runStart) return;
        XCAEvent(gRuntime, @"arrival_track_observed", @{ @"rawCode":@(code), @"arrivedAt":@(at),
            @"eventSource":source, @"codeMeaning":@"unverified_enum" });
        XCACollectIngressIdentity(message, source, code, at);
    };
    if (NSThread.isMainThread) record(); else dispatch_async(dispatch_get_main_queue(), record);
}
static void XCAFullArrival(id self, SEL selector, id message, NSInteger code) {
    NSTimeInterval at = NSDate.date.timeIntervalSince1970;
    if (gFullArrival) gFullArrival(self, selector, message, code);
    XCARecordFullArrival(message, code, at, @"full_arrive");
}
static void XCAFullArrivalQuota(id self, SEL selector, id message, NSInteger code, id decision, id reason) {
    NSTimeInterval at = NSDate.date.timeIntervalSince1970;
    if (gFullArrivalQuota) gFullArrivalQuota(self, selector, message, code, decision, reason);
    XCARecordFullArrival(message, code, at, @"full_arrive_quota");
}

static void XCAEvidenceHook(Class cls, NSString *name, const char *expected, IMP replacement,
                              IMP *original, BOOL classMethod, XCARuntime *r) {
    Class target = classMethod ? object_getClass(cls) : cls;
    SEL selector = NSSelectorFromString(name);
    Method method = target ? class_getInstanceMethod(target, selector) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    NSString *label = [NSString stringWithFormat:@"%c[%@ %@]", classMethod ? '+' : '-', NSStringFromClass(cls) ?: @"missing", name];
    BOOL valid = actual && strcmp(actual, expected) == 0;
    r.diag[label] = @(valid);
    r.diag[[label stringByAppendingString:@".ABI"]] = actual ? [NSString stringWithUTF8String:actual] : @"missing";
    if (!valid) return;
    class_addMethod(target, selector, method_getImplementation(method), actual);
    method = class_getInstanceMethod(target, selector);
    IMP current = method_getImplementation(method);
    if (current == replacement) return;
    typedef void (*HookFn)(Class, SEL, IMP, IMP *);
    HookFn hook = (HookFn)dlsym(RTLD_DEFAULT, "MSHookMessageEx");
    if (hook) hook(target, selector, replacement, original);
    else { *original = current; method_setImplementation(method, replacement); }
}

static void XCAInstallEvidenceHooks(XCARuntime *r) {
    XCAEvidenceHook(NSClassFromString(@"XYPMMessageSendArriveAPM"),
        @"trackSendMessageAckWithMessage:triggerSource:success:channel:error:", "v52@0:8@16Q24B32q36@44",
        (IMP)XCANativeAck, (IMP *)&gNativeAck, YES, r);
    XCAEvidenceHook(NSClassFromString(@"XYPMMessageSendArriveAPM"),
        @"trackSendMessageFailureWith:triggerSource:scene:error:", "v48@0:8@16Q24q32@40",
        (IMP)XCANativeFailure, (IMP *)&gNativeFailure, YES, r);
#if XCA_PRODUCTION_AUTOMATION && !XCA_MANUAL_DIAGNOSTICS_V43
    return;
#else
    XCAEvidenceHook(NSClassFromString(@"XYPMMessageMessageModel"), @"setSendStatus:", "v24@0:8q16", (IMP)XCAMessageSetStatus, (IMP *)&gMessageStatus, NO, r);
    XCAEvidenceHook(NSClassFromString(@"RACSubject"), @"sendNext:", "v24@0:8@16", (IMP)XCASignalNext, (IMP *)&gSignalNext, NO, r);
    XCAEvidenceHook(NSClassFromString(@"RACSubject"), @"sendError:", "v24@0:8@16", (IMP)XCASignalError, (IMP *)&gSignalError, NO, r);
    XCAEvidenceHook(NSClassFromString(@"RACSubject"), @"sendCompleted", "v16@0:8", (IMP)XCASignalCompleted, (IMP *)&gSignalCompleted, NO, r);
    XCAEvidenceHook(NSClassFromString(@"XYPHUser"), @"setFollowed:", "v20@0:8B16", (IMP)XCAPHFollowState, (IMP *)&gPHFollowState, NO, r);
    XCAEvidenceHook(NSClassFromString(@"XYPFUser"), @"setFollowed:", "v20@0:8B16", (IMP)XCAPFFollowState, (IMP *)&gPFFollowState, NO, r);
    XCAEvidenceHook(NSClassFromString(@"XYPHUser"), @"setFstatus:", "v24@0:8@16", (IMP)XCAPHFollowString, (IMP *)&gPHFollowString, NO, r);
    XCAEvidenceHook(NSClassFromString(@"XYPFUser"), @"setFstatus:", "v24@0:8@16", (IMP)XCAPFFollowString, (IMP *)&gPFFollowString, NO, r);
    XCAEvidenceHook(NSClassFromString(@"XYInAppNotificationManager"), @"trackFullArriveForMessage:code:", "v32@0:8@16q24", (IMP)XCAFullArrival, (IMP *)&gFullArrival, NO, r);
    XCAEvidenceHook(NSClassFromString(@"XYInAppNotificationManager"), @"trackFullArriveForMessage:code:quotaDecision:quotaReason:", "v48@0:8@16q24@32@40", (IMP)XCAFullArrivalQuota, (IMP *)&gFullArrivalQuota, NO, r);
#endif
}
