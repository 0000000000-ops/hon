/* Native comment-list reads: learn the exact parameters from a host request,
 * observe that request's existing subscription, and replay only on an explicit
 * foreground read. No screen, controller, route, or gesture is constructed. */
typedef id (*XCAV10SubscribeIMP)(id, SEL, void (^)(id), void (^)(NSError *), void (^)(void));
static XCAReturnObj1IMP gV10CommentFactory;
static XCAV10SubscribeIMP gV10Subscribe;
static NSMapTable *gV10DetailsSignals;
static NSDictionary *gV10DetailsParams;
static NSString *gV10DetailsAccount;
static NSDictionary *gV10ReplayContext;
static id gV10ReadDisposable;
static NSString *gV10ReadOperation;
static BOOL gV10ReadInFlight;
static NSTimeInterval gV10LastReadAt;

static BOOL XCAV10Signature(id object, NSString *selectorName, const char *expected) {
    Method method = object ? class_getInstanceMethod(object_getClass(object), NSSelectorFromString(selectorName)) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    return actual && strcmp(actual, expected) == 0;
}

static NSData *XCAV10JSON(id object) {
    if (![object isKindOfClass:NSDictionary.class] && ![object isKindOfClass:NSArray.class]) return nil;
    @try {
        if (![NSJSONSerialization isValidJSONObject:object]) return nil;
        NSData *data = [NSJSONSerialization dataWithJSONObject:object options:0 error:NULL];
        return data.length <= 256 * 1024 ? data : nil;
    } @catch (__unused NSException *exception) { return nil; }
}

static void XCAStopDetailsV10(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ XCAStopDetailsV10(); }); return; }
    id disposable = gV10ReadDisposable;
    gV10ReadDisposable = nil; gV10ReadOperation = nil; gV10ReadInFlight = NO;
    if (XCAV10Signature(disposable, @"dispose", "v16@0:8")) {
        @try { ((void (*)(id, SEL))objc_msgSend)(disposable, @selector(dispose)); }
        @catch (__unused NSException *exception) {}
    }
}

static void XCAV10DetailsResponse(NSDictionary *context, id value, NSString *event) {
    if (!context) return;
    NSTimeInterval capturedAt = NSDate.date.timeIntervalSince1970;
    void (^record)(void) = ^{
        BOOL current = [context[@"runID"] isEqualToString:gRuntime.runID] &&
            [context[@"accountID"] isEqualToString:gRuntime.runAccountID];
        BOOL pluginRead = [context[@"pluginRead"] boolValue];
        BOOL terminal = ![event isEqualToString:@"next"];
        if (pluginRead && ![context[@"operationID"] isEqualToString:gV10ReadOperation]) return;
        if (terminal && pluginRead && [context[@"operationID"] isEqualToString:gV10ReadOperation]) {
            gV10ReadInFlight = NO; gV10ReadOperation = nil; gV10ReadDisposable = nil;
        }
        if (!current || !XCAActive(gRuntime)) return;
        if (pluginRead) {
            gRuntime.detailsStatus = [event isEqualToString:@"next"] ? @"已收到原生互动详情，继续记录本次返回" :
                ([event isEqualToString:@"error"] ? @"原生互动读取失败，查看日志中的错误码" : @"原生互动读取完成，查看详情日志");
            XCAChanged(gRuntime);
        }
        NSMutableDictionary *detail = [context mutableCopy];
        detail[@"signalEvent"] = event; detail[@"capturedAt"] = @(capturedAt);
        detail[@"responseClass"] = NSStringFromClass(object_getClass(value)) ?: @"nil";
        detail[@"recipientActionPerformed"] = @NO;
        if ([event isEqualToString:@"error"]) {
            detail[@"error"] = XCAErrorSnapshot(value);
            XCAEvent(gRuntime, pluginRead ? @"details_read_error" : @"details_response_observed", detail);
        } else if ([event isEqualToString:@"completed"]) {
            XCAEvent(gRuntime, pluginRead ? @"details_read_completed" : @"details_response_observed", detail);
        } else {
            NSData *data = XCAV10JSON(value);
            detail[@"snapshot"] = data ? XCAPayloadV9Snapshot(data) : XCASnapshot(value, @"ingress");
            XCAEvent(gRuntime, @"details_response_observed", detail);
            XCAScanIngressTree(value, @"native_comment_list_response", capturedAt);
            if ([value isKindOfClass:NSArray.class]) {
                NSArray *items = value;
                for (NSUInteger i = 0; i < MIN(items.count, 32U); i++)
                    XCACollectIngressIdentity(items[i], @"native_comment_list_response", 0, capturedAt);
            }
        }
    };
    if (NSThread.isMainThread) record(); else dispatch_async(dispatch_get_main_queue(), record);
}

static id XCAV10Subscribe(id self, SEL selector, void (^next)(id),
                          void (^error)(NSError *), void (^completed)(void)) {
    NSDictionary *context;
    @synchronized (gV10DetailsSignals) { context = [gV10DetailsSignals objectForKey:self]; }
    if (!context || !gRuntime.analyzing) return gV10Subscribe ? gV10Subscribe(self, selector, next, error, completed) : nil;
    void (^observedNext)(id) = ^(id value) {
        XCAV10DetailsResponse(context, value, @"next"); if (next) next(value);
    };
    if (!next) observedNext = nil;
    void (^observedError)(NSError *) = ^(NSError *value) {
        XCAV10DetailsResponse(context, value, @"error"); if (error) error(value);
    };
    void (^observedCompleted)(void) = ^{
        XCAV10DetailsResponse(context, nil, @"completed"); if (completed) completed();
    };
    return gV10Subscribe ? gV10Subscribe(self, selector, observedNext, observedError, observedCompleted) : nil;
}

static id XCAV10CommentFactory(id self, SEL selector, id params) {
    NSTimeInterval capturedAt = NSDate.date.timeIntervalSince1970;
    id result = gV10CommentFactory ? gV10CommentFactory(self, selector, params) : nil;
    if (!gRuntime.analyzing) return result;
    NSData *serialized = XCAV10JSON(params);
    NSDictionary *context = (NSThread.isMainThread ? gV10ReplayContext : nil) ?: @{
        @"operationID":NSUUID.UUID.UUIDString, @"runID":gRuntime.runID ?: @"",
        @"accountID":gRuntime.runAccountID ?: @"", @"pluginRead":@NO,
        @"paramsOrigin":@"observed_native_comment_factory" };
    Class signalClass = NSClassFromString(@"RACSignal");
    BOOL signal = signalClass && [result isKindOfClass:signalClass];
    if (signal) @synchronized (gV10DetailsSignals) {
        if (gV10DetailsSignals.count < 128) [gV10DetailsSignals setObject:context forKey:result];
    }
    void (^record)(void) = ^{
        if (!XCAActive(gRuntime) || capturedAt < gRuntime.runStart || ![context[@"runID"] isEqualToString:gRuntime.runID]) return;
        NSMutableDictionary *detail = [context mutableCopy];
        detail[@"capturedAt"] = @(capturedAt); detail[@"selector"] = NSStringFromSelector(selector);
        detail[@"returnedClass"] = NSStringFromClass(object_getClass(result)) ?: @"nil";
        detail[@"returnedRACSignal"] = @(signal);
        detail[@"paramsSnapshot"] = serialized ? XCAPayloadV9Snapshot(serialized) : @{};
        XCAEvent(gRuntime, @"details_request_observed", detail);
        if (![context[@"pluginRead"] boolValue] && signal && serialized && [params isKindOfClass:NSDictionary.class]) {
            id decoded = [NSJSONSerialization JSONObjectWithData:serialized options:0 error:NULL];
            if ([decoded isKindOfClass:NSDictionary.class]) {
                gV10DetailsParams = decoded; gV10DetailsAccount = [gRuntime.runAccountID copy];
                gRuntime.diag[@"detailsReadCalibrated"] = @YES;
                gRuntime.diag[@"detailsReplayReady"] = @YES;
                gRuntime.diag[@"detailsReadParamsOrigin"] = @"native_observed_exact_replay";
                gRuntime.detailsStatus = @"已捕获原生互动读取参数，可返回首页读取详情";
                XCAChanged(gRuntime);
            }
        }
    };
    if (NSThread.isMainThread) record(); else dispatch_async(dispatch_get_main_queue(), record);
    return result;
}

static BOOL XCAReadDetailsV10(void) {
    if (!XCAActive(gRuntime)) return NO;
    NSString *reason = nil;
    NSString *screen = NSStringFromClass(XCATopController().class) ?: @"unknown";
    if ([screen rangeOfString:@"Home" options:NSCaseInsensitiveSearch].location == NSNotFound) reason = @"details_read_requires_home_screen";
    else if (!gV10DetailsParams || ![gV10DetailsAccount isEqualToString:gRuntime.runAccountID]) reason = @"native_comment_request_params_not_observed_for_this_account";
    else if (gV10ReadInFlight) reason = @"previous_details_read_in_progress";
    else if (NSDate.date.timeIntervalSince1970 - gV10LastReadAt < 5.0) reason = @"details_read_throttled";
    Class api = NSClassFromString(@"XYPHMessageAPIRouter");
    if (!reason && !XCAV10Signature(api, @"fetchMessageCommentWithParams:", "@24@0:8@16")) reason = @"native_comment_factory_abi_unavailable";
    if (reason) {
        XCAEvent(gRuntime, @"details_read_unavailable", @{ @"reason":reason }); return NO;
    }
    NSDictionary *context = @{ @"operationID":NSUUID.UUID.UUIDString, @"runID":gRuntime.runID,
        @"accountID":gRuntime.runAccountID, @"pluginRead":@YES, @"paramsOrigin":@"native_observed_exact_replay" };
    gV10ReplayContext = context;
    id signal = nil;
    @try { signal = ((id (*)(id, SEL, id))objc_msgSend)(api, @selector(fetchMessageCommentWithParams:), gV10DetailsParams); }
    @catch (__unused NSException *exception) {}
    @finally { gV10ReplayContext = nil; }
    Class signalClass = NSClassFromString(@"RACSignal");
    if (!signalClass || ![signal isKindOfClass:signalClass] || !gV10Subscribe ||
        !XCAV10Signature(signal, @"subscribeNext:error:completed:", "@40@0:8@?16@?24@?32")) {
        XCAEvent(gRuntime, @"details_read_unavailable", @{ @"reason":@"native_factory_did_not_return_verified_read_signal" }); return NO;
    }
    gV10ReadInFlight = YES; gV10ReadOperation = context[@"operationID"];
    gV10LastReadAt = NSDate.date.timeIntervalSince1970;
    XCAEvent(gRuntime, @"details_read_started", context);
    id disposable;
    @try {
        disposable = gV10Subscribe(signal, @selector(subscribeNext:error:completed:),
            ^(id value) { XCAV10DetailsResponse(context, value, @"next"); },
            ^(NSError *error) { XCAV10DetailsResponse(context, error, @"error"); },
            ^{ XCAV10DetailsResponse(context, nil, @"completed"); });
    } @catch (__unused NSException *exception) {
        XCAStopDetailsV10();
        XCAEvent(gRuntime, @"details_read_error", @{ @"reason":@"native_read_subscription_exception", @"operationID":context[@"operationID"] });
        return NO;
    }
    if (gV10ReadInFlight && [gV10ReadOperation isEqualToString:context[@"operationID"]]) gV10ReadDisposable = disposable;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (!gV10ReadInFlight || ![gV10ReadOperation isEqualToString:context[@"operationID"]]) return;
        XCAStopDetailsV10();
        if (XCAActive(gRuntime) && [context[@"runID"] isEqualToString:gRuntime.runID])
            XCAEvent(gRuntime, @"details_read_error", @{ @"reason":@"native_details_read_timeout", @"operationID":context[@"operationID"] });
    });
    return YES;
}

/* Runtime/UI bridge: return status through the existing diagnostic fields;
 * callers remain on the main queue and this never constructs a controller. */
static void XCAReadInteractionDetailsV10(XCARuntime *runtime) {
    BOOL started = XCAReadDetailsV10();
    if (!started) runtime.detailsStatus = @"暂时无法读取，请查看日志中的具体原因";
    else if (gV10ReadInFlight) runtime.detailsStatus = @"原生互动读取已开始；等待返回";
    runtime.diag[@"detailsReplayReady"] = @(gV10DetailsParams != nil && [gV10DetailsAccount isEqualToString:runtime.runAccountID]);
    XCAChanged(runtime);
}

static void XCAStopInteractionDetailsV10(void) {
    XCAStopDetailsV10();
}

static void XCAInstallDetailsV10(XCARuntime *runtime) {
    gV10DetailsSignals = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality valueOptions:NSPointerFunctionsStrongMemory];
    XCAEvidenceHook(NSClassFromString(@"XYPHMessageAPIRouter"), @"fetchMessageCommentWithParams:",
        "@24@0:8@16", (IMP)XCAV10CommentFactory, (IMP *)&gV10CommentFactory, YES, runtime);
    XCAEvidenceHook(NSClassFromString(@"RACSignal"), @"subscribeNext:error:completed:",
        "@40@0:8@?16@?24@?32", (IMP)XCAV10Subscribe, (IMP *)&gV10Subscribe, NO, runtime);
    runtime.diag[@"detailsReadMode"] = @"native_observed_exact_replay_without_navigation";
    runtime.diag[@"detailsReadCalibrated"] = @(gV10DetailsParams != nil && [gV10DetailsAccount isEqualToString:runtime.runAccountID]);
}
