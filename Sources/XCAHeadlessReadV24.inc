/* V24 headless read probe.  The probe only uses the app's current WorldSnake
 * session and a fresh, allowlisted GET request.  It never replays an old
 * signed request, reads auth headers, or falls back to NSURLSession. */
typedef id (*XCAH24Obj0IMP)(id, SEL);
typedef id (*XCAH24Obj1IMP)(id, SEL, id);
typedef id (*XCAH24Obj2IMP)(id, SEL, id, id);
typedef void (*XCAH24ShipGetIMP)(id, SEL, id, id, void (^)(id), void (^)(id), id);
typedef id (*XCAH24InitURLIMP)(id __attribute__((ns_consumed)), SEL, id) __attribute__((ns_returns_retained));
typedef id (*XCAH24SubscribeIMP)(id, SEL, void (^)(id), void (^)(NSError *), void (^)(void));

static XCAH24InitURLIMP gH24WSRInit;
static XCAH24Obj0IMP gH24WSRData, gH24WSRRaw, gH24RACJSON;
static XCAH24Obj1IMP gH24RouterBuild, gH24SessionData, gH24RACJSONKey;
static XCAH24Obj2IMP gH24ShipURLRequest;
static XCAH24ShipGetIMP gH24ShipGet;
static NSObject *gH24Lock;
static NSMutableDictionary *gH24Coverage, *gH24Counts;
static NSDictionary *gH24Run;
static NSMutableSet *gH24Operations, *gH24PushKeys;
static NSMutableDictionary *gH24LiveOperations;
static NSTimeInterval gH24LastTrigger;
static NSDictionary *gH24PendingPush;
static NSString *gH24PendingPushSource;
static BOOL gH24Installed;
static __thread NSUInteger gH24Depth;
static void XCAH24Finish(NSDictionary *operation);

static BOOL XCAH24Scenario(void) {
    return gRuntime.backendArrivalAnalysisEnabled &&
        [gRuntime.analysisScenario hasPrefix:@"backend_arrival_headless"];
}

static NSString *XCAH24Screen(void) {
    if (!NSThread.isMainThread) return @"off_main_thread";
    return NSStringFromClass(XCATopController().class) ?: @"unknown";
}

static BOOL XCAH24RestrictedScreen(NSString *screen) {
    return [screen containsString:@"InteractCommentAndATViewConroller"] ||
        [screen containsString:@"Comment"] || [screen containsString:@"Profile"] ||
        [screen containsString:@"XYPFUser"] || [screen hasPrefix:@"XCAPanel"] ||
        [screen isEqual:@"UIAlertController"];
}

static NSDictionary *XCAH24Capture(void) {
    if (!XCAH24Scenario() || gH24Depth || gRuntime.probing) return nil;
    return @{ @"runID":gRuntime.runID ?: @"", @"accountID":gRuntime.runAccountID ?: @"",
        @"capturedAt":@(NSDate.date.timeIntervalSince1970), @"originPage":XCAH24Screen() };
}

static BOOL XCAH24Current(NSDictionary *context) {
    if (!NSThread.isMainThread) return NO;
    return context && XCAH24Scenario() &&
        [context[@"runID"] isEqual:gRuntime.runID] && [context[@"accountID"] isEqual:gRuntime.runAccountID] &&
        [context[@"accountID"] isEqual:XCAAccountID()] &&
        [context[@"runID"] isEqual:gH24Run[@"runID"]] &&
        [context[@"capturedAt"] doubleValue] >= gRuntime.runStart;
}

static NSDictionary *XCAH24Route(id request) {
    NSURLRequest *urlRequest = nil;
    if ([request isKindOfClass:NSURLRequest.class]) urlRequest = request;
    else {
        Class allowed = NSClassFromString(@"_TtC12XYWorldSnake5WSURL");
        if (!request || !allowed || ![request isKindOfClass:allowed]) return @{};
        Class cls = object_getClass(request); Method m = cls ? class_getInstanceMethod(cls, @selector(urlRequest)) : NULL;
        if (m && !strcmp(method_getTypeEncoding(m), "@16@0:8"))
            @try { urlRequest = ((id (*)(id, SEL))objc_msgSend)(request, @selector(urlRequest)); } @catch (__unused NSException *exception) {}
        if (![urlRequest isKindOfClass:NSURLRequest.class]) {
            m = cls ? class_getInstanceMethod(cls, @selector(asMutableURLRequest)) : NULL;
            if (m && !strcmp(method_getTypeEncoding(m), "@16@0:8"))
                @try { urlRequest = ((id (*)(id, SEL))objc_msgSend)(request, @selector(asMutableURLRequest)); } @catch (__unused NSException *exception) {}
        }
    }
    NSURL *url = urlRequest.URL;
    if (!url.host.length || !url.path.length) return @{};
    NSMutableDictionary *out = [@{ @"host":url.host.lowercaseString, @"path":url.path,
        @"method":urlRequest.HTTPMethod.uppercaseString ?: @"GET", @"queryPresent":@(url.query.length > 0),
        @"queryRecorded":@NO, @"headersRecorded":@NO, @"bodyRecorded":@NO } mutableCopy];
    NSMutableArray *keys = [NSMutableArray array];
    for (NSURLQueryItem *item in [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].queryItems)
        if (item.name.length && item.name.length < 80) [keys addObject:item.name];
    out[@"queryKeyNames"] = keys.copy;
    BOOL route = [url.scheme.lowercaseString isEqual:@"https"] && !url.user.length && !url.password.length &&
        !url.port && !url.fragment.length && !urlRequest.HTTPBody.length && !urlRequest.HTTPBodyStream &&
        [out[@"host"] isEqual:@"edith.xiaohongshu.com"] &&
        [out[@"path"] isEqual:@"/api/sns/v3/message/you/mentions"] &&
        [out[@"method"] isEqual:@"GET"];
    out[@"allowlistedMentionsReadRoute"] = @(route);
    BOOL cleanQuery = YES;
    for (NSURLQueryItem *item in [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].queryItems) {
        NSString *size = item.value ?: @"";
        NSCharacterSet *nonDigits = NSCharacterSet.decimalDigitCharacterSet.invertedSet;
        if (![item.name isEqual:@"size"] || !size.length || size.length > 3 ||
            [size rangeOfCharacterFromSet:nonDigits].location != NSNotFound || size.integerValue < 1 || size.integerValue > 50) cleanQuery = NO;
    }
    out[@"cleanBoundedReadQuery"] = @(cleanQuery);
    return out.copy;
}

static BOOL XCAH24ABI(id object, NSString *selectorName, const char *expected, BOOL classMethod) {
    Class target = classMethod ? object_getClass(object) : object_getClass(object);
    Method method = object ? class_getInstanceMethod(target, NSSelectorFromString(selectorName)) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    return actual && strcmp(actual, expected) == 0;
}

static NSDictionary *XCAH24Readiness(void) {
    Class urlClass = NSClassFromString(@"_TtC12XYWorldSnake6WSRURL");
    Class sessionClass = NSClassFromString(@"_TtC12XYWorldSnake19XYWorldSnakeSession");
    Class requestClass = NSClassFromString(@"_TtC12XYWorldSnake21WorldSnakeDataRequest");
    Class signalClass = NSClassFromString(@"RACSignal");
    NSMutableArray *missing = [NSMutableArray array];
    for (NSDictionary *item in @[
        @{ @"class":@"_TtC12XYWorldSnake6WSRURL", @"selector":@"initWithUrlRequest:", @"abi":@"@24@0:8@16" },
        @{ @"class":@"_TtC12XYWorldSnake6WSRURL", @"selector":@"asMutableURLRequest", @"abi":@"@16@0:8" },
        @{ @"class":@"_TtC12XYWorldSnake6WSRURL", @"selector":@"data", @"abi":@"@16@0:8" },
        @{ @"class":@"_TtC12XYWorldSnake21WorldSnakeDataRequest", @"selector":@"rac_signalForJSONResponse", @"abi":@"@16@0:8" },
        @{ @"class":@"RACSignal", @"selector":@"subscribeNext:error:completed:", @"abi":@"@40@0:8@?16@?24@?32" } ]) {
        Class cls = NSClassFromString(item[@"class"]);
        Method method = cls ? class_getInstanceMethod(cls, NSSelectorFromString(item[@"selector"])) : NULL;
        const char *abi = method ? method_getTypeEncoding(method) : NULL;
        if (!abi || strcmp(abi, [item[@"abi"] UTF8String])) [missing addObject:[item[@"class"] stringByAppendingFormat:@".%@", item[@"selector"]]];
    }
    if (!urlClass || !sessionClass || !requestClass || !signalClass) [missing addObject:@"required_native_class_missing"];
    return @{ @"ready":@(missing.count == 0), @"missingABI":missing.copy,
        @"signedRequestReplayRequired":@NO, @"nativeAuthenticationSuccessProven":@NO };
}

static NSDictionary *XCAH24OperationContext(BOOL baseline, NSString *source) {
    NSString *screen = XCAH24Screen();
    if (!XCAH24Scenario() || ![gH24Run[@"runID"] isEqual:gRuntime.runID] ||
        !NSThread.isMainThread || UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
        XCAH24RestrictedScreen(screen) || !gRuntime.runAccountID.length || ![gRuntime.runAccountID isEqual:XCAAccountID()]) return nil;
    @synchronized (gH24Lock) {
        if (gH24LiveOperations.count) { gH24Counts[@"triggerWhileBusyCount"] = @([gH24Counts[@"triggerWhileBusyCount"] unsignedIntegerValue] + 1); return nil; }
        if (gH24Operations.count >= 4) { gH24Counts[@"operationLimitReached"] = @YES; return nil; }
        NSString *operation = NSUUID.UUID.UUIDString;
        NSMutableDictionary *out = [@{ @"runID":gRuntime.runID ?: @"", @"accountID":gRuntime.runAccountID ?: @"",
            @"operationID":operation, @"capturedAt":@(NSDate.date.timeIntervalSince1970), @"baseline":@(baseline),
            @"source":source ?: @"headless_trigger", @"originPage":screen, @"requestedPageKnown":@YES,
            @"pageContaminated":@NO, @"headlessRead":@YES, @"wasReadPageIndependent":@YES,
            @"pluginReadProbe":@YES, @"probeOriginVerified":@YES, @"readProbeOperationID":operation,
            @"readProbeBaseline":@(baseline), @"pageContextVerified":@YES } mutableCopy];
        [gH24Operations addObject:operation]; gH24Counts[@"operationCount"] = @(gH24Operations.count);
        return out.copy;
    }
}

static id XCAH24ScopePush(NSDictionary *operation) {
    NSMutableDictionary *thread = NSThread.currentThread.threadDictionary;
    id previous = thread[@"XCAHeadlessReadOperationV24"];
    thread[@"XCAHeadlessReadOperationV24"] = operation ?: @{};
    return previous;
}
static void XCAH24ScopePop(id previous) {
    NSMutableDictionary *thread = NSThread.currentThread.threadDictionary;
    if (previous) thread[@"XCAHeadlessReadOperationV24"] = previous;
    else [thread removeObjectForKey:@"XCAHeadlessReadOperationV24"];
}

static void XCAH24Record(NSDictionary *operation, NSString *kind, NSDictionary *extra) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ XCAH24Record(operation, kind, extra); }); return;
    }
    if (!XCAH24Current(operation)) return;
    NSMutableDictionary *detail = [@{ @"eventSource":@"headless_read_probe_v24", @"headlessRead":@YES,
        @"operationID":operation[@"operationID"] ?: @"", @"baseline":operation[@"baseline"] ?: @NO,
        @"originPage":operation[@"originPage"] ?: @"unknown", @"requestedPageKnown":@YES,
        @"pageContaminated":@NO, @"wasReadPageIndependent":@YES, @"pluginRequestedNetwork":@YES,
        @"navigationByAnalysis":@NO, @"businessActionsEnabled":@NO, @"headersRecorded":@NO,
        @"authRecorded":@NO, @"signedRequestRetained":@NO } mutableCopy];
    if (extra) [detail addEntriesFromDictionary:extra];
    if (![operation[@"operationID"] length]) {
        detail[@"pluginRequestedNetwork"] = @NO; detail[@"headlessRead"] = @NO;
        detail[@"pageContaminated"] = @(XCAH24RestrictedScreen(operation[@"originPage"] ?: @"unknown"));
        detail[@"wasReadPageIndependent"] = @NO;
    }
    XCAEvent(gRuntime, kind ?: @"backend_headless_read_observed", detail.copy);
}

static NSDictionary *XCAH24ResponsePayload(id value) {
    if (!value) return @{};
    if ([value isKindOfClass:NSDictionary.class] || [value isKindOfClass:NSArray.class]) {
        NSDictionary *dict = [value isKindOfClass:NSDictionary.class] ? value : @{};
        id messages = [dict[@"data"] isKindOfClass:NSDictionary.class] ? dict[@"data"][@"messages"] : nil;
        return @{ @"dictionaryReturned":@([value isKindOfClass:NSDictionary.class]),
            @"messagesArrayReturned":@([messages isKindOfClass:NSArray.class]),
            @"returnedMessageCount":@([messages isKindOfClass:NSArray.class] ? [messages count] : 0),
            @"explicitSuccess":@([dict[@"success"] isKindOfClass:NSNumber.class] && [dict[@"success"] boolValue]),
            @"codeZero":@([dict[@"code"] isKindOfClass:NSNumber.class] && [dict[@"code"] integerValue] == 0),
            @"rawValueExported":@NO };
    }
    return @{ @"returnedClass":XCAAIClass(value), @"decodedValueRecorded":@NO };
}

static void XCAH24ObserveNext(NSDictionary *operation, id value) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ XCAH24ObserveNext(operation, value); }); return; }
    if (!XCAH24Current(operation)) return;
    NSDictionary *projection = XCAH24ResponsePayload(value);
    @synchronized (gH24Lock) {
        if (!gH24LiveOperations[operation[@"operationID"]]) return;
        gH24Counts[@"responseCount"] = @([gH24Counts[@"responseCount"] unsignedIntegerValue] + 1);
        BOOL verified = [projection[@"explicitSuccess"] boolValue] && [projection[@"codeZero"] boolValue] && [projection[@"messagesArrayReturned"] boolValue];
        if (verified) gH24Counts[@"successfulReadCount"] = @([gH24Counts[@"successfulReadCount"] unsignedIntegerValue] + 1);
    }
    XCAH24Record(operation, @"backend_headless_read_response", @{ @"responsePayloadProjection":projection,
        @"responseClass":XCAAIClass(value), @"responseDecodedByHostSignal":@YES,
        @"responseIdentityJoinedWithRequest":@NO, @"HTTPStatusObserved":@NO });
    void (^observer)(id, NSDictionary *) = objc_getAssociatedObject(gH24Lock, "XCAHeadlessPayloadObserverV24");
    if (observer) {
        NSMutableDictionary *metadata = [operation mutableCopy]; metadata[@"responsePayloadProjection"] = projection;
        metadata[@"responseAt"] = @(NSDate.date.timeIntervalSince1970); metadata[@"errorPresent"] = @NO;
        metadata[@"HTTPStatusObserved"] = @NO; metadata[@"statusCode"] = @0;
        metadata[@"nativeReadCallbackVerified"] = @YES; metadata[@"nativeRequestRouteVerified"] = @YES;
        metadata[@"requestedRoute"] = @{ @"method":@"GET", @"host":@"edith.xiaohongshu.com", @"path":@"/api/sns/v3/message/you/mentions" };
        @try { observer(value, metadata.copy); } @catch (__unused NSException *exception) {}
    }
    @synchronized (gH24Lock) {
        NSMutableDictionary *live = gH24LiveOperations[operation[@"operationID"]];
        if (live) live[@"nextSeen"] = @YES;
    }
}

static void XCAH24ObserveError(NSDictionary *operation, id error) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ XCAH24ObserveError(operation, error); }); return; }
    if (!XCAH24Current(operation)) return;
    @synchronized (gH24Lock) { gH24Counts[@"errorCount"] = @([gH24Counts[@"errorCount"] unsignedIntegerValue] + 1); }
    XCAH24Record(operation, @"backend_headless_read_error", @{ @"errorPresent":@YES,
        @"errorDomain":[error isKindOfClass:NSError.class] ? [error domain] ?: @"" : @"unknown",
        @"errorCode":[error isKindOfClass:NSError.class] ? @([error code]) : @0 });
}

static void XCAHeadlessReadPushTriggerV24(NSDictionary *context, NSString *source);
static void XCAH24Finish(NSDictionary *operation) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ XCAH24Finish(operation); }); return; }
    NSDictionary *pending = nil; NSString *source = nil;
    @synchronized (gH24Lock) {
        if (![operation[@"runID"] isEqual:gH24Run[@"runID"]] || ![operation[@"accountID"] isEqual:gH24Run[@"accountID"]]) return;
        NSDictionary *live = gH24LiveOperations[operation[@"operationID"]];
        if (!live || ![live[@"context"][@"runID"] isEqual:operation[@"runID"]]) return;
        [gH24LiveOperations removeObjectForKey:operation[@"operationID"]];
        pending = gH24PendingPush; source = gH24PendingPushSource;
        gH24PendingPush = nil; gH24PendingPushSource = nil;
        NSString *pendingKey = pending[@"pushMessageID"] ?: [NSString stringWithFormat:@"%@/%@", pending[@"topic"] ?: @"", pending[@"capturedAt"] ?: @0];
        if (pending) [gH24PushKeys removeObject:pendingKey];
    }
    if (pending) XCAHeadlessReadPushTriggerV24(pending, source);
}

static id XCAH24InvokeFresh(NSDictionary *operation) {
    if (!XCAH24Current(operation)) return nil;
    NSDictionary *readiness = XCAH24Readiness();
    if (![readiness[@"ready"] boolValue]) { XCAH24Record(operation, @"backend_headless_read_rejected", @{ @"reason":@"exact_native_api_unavailable", @"readiness":readiness }); return nil; }
    NSURL *url = [NSURL URLWithString:@"https://edith.xiaohongshu.com/api/sns/v3/message/you/mentions?size=20"];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url]; request.HTTPMethod = @"GET";
    Class urlClass = NSClassFromString(@"_TtC12XYWorldSnake6WSRURL");
    id urlObject = nil; id nativeRequest = nil; id signal = nil; id disposable = nil;
    id previousScope = XCAH24ScopePush(operation);
    @synchronized (gH24Lock) { gH24LiveOperations[operation[@"operationID"]] = [NSMutableDictionary dictionaryWithDictionary:@{ @"context":operation, @"state":@"constructing" }]; }
    gH24Depth++;
    @try {
        urlObject = ((XCAH24InitURLIMP)objc_msgSend)([urlClass alloc], @selector(initWithUrlRequest:), request);
        id effectiveRequest = ((id (*)(id, SEL))objc_msgSend)(urlObject, @selector(asMutableURLRequest));
        NSDictionary *route = XCAH24Route(effectiveRequest);
        if (![route[@"allowlistedMentionsReadRoute"] boolValue] || ![route[@"cleanBoundedReadQuery"] boolValue]) {
            XCAH24Record(operation, @"backend_headless_read_rejected", @{ @"reason":@"fresh_url_route_not_allowlisted", @"route":route ?: @{} });
            XCAH24Finish(operation); return nil;
        }
        @synchronized (gH24Lock) { gH24Counts[@"nativeRequestInvocationCount"] = @([gH24Counts[@"nativeRequestInvocationCount"] unsignedIntegerValue] + 1); }
        nativeRequest = ((id (*)(id, SEL))objc_msgSend)(urlObject, @selector(data));
        Class nativeRequestClass = NSClassFromString(@"_TtC12XYWorldSnake21WorldSnakeDataRequest");
        if (!nativeRequest || ![nativeRequest isKindOfClass:nativeRequestClass] ||
            !XCAH24ABI(nativeRequest, @"rac_signalForJSONResponse", "@16@0:8", NO)) {
            XCAH24Record(operation, @"backend_headless_read_rejected", @{ @"reason":@"native_request_unavailable", @"returnedClass":XCAAIClass(nativeRequest) }); XCAH24Finish(operation); return nil;
        }
        signal = ((id (*)(id, SEL))objc_msgSend)(nativeRequest, @selector(rac_signalForJSONResponse));
        if (!signal || ![signal isKindOfClass:NSClassFromString(@"RACSignal")]) {
            XCAH24Record(operation, @"backend_headless_read_rejected", @{ @"reason":@"native_json_signal_unavailable" }); XCAH24Finish(operation); return nil;
        }
        if (!XCAH24ABI(signal, @"subscribeNext:error:completed:", "@40@0:8@?16@?24@?32", NO)) { XCAH24Record(operation, @"backend_headless_read_rejected", @{ @"reason":@"native_subscription_abi_mismatch" }); XCAH24Finish(operation); return nil; }
        void (^next)(id) = ^(id value) { XCAH24ObserveNext(operation, value); };
        void (^error)(NSError *) = ^(NSError *value) { XCAH24ObserveError(operation, value); XCAH24Finish(operation); };
        void (^completed)(void) = ^{
            dispatch_async(dispatch_get_main_queue(), ^{
                if (XCAH24Current(operation)) { @synchronized (gH24Lock) { gH24Counts[@"completedCount"] = @([gH24Counts[@"completedCount"] unsignedIntegerValue] + 1); } XCAH24Record(operation, @"backend_headless_read_completed", nil); }
                XCAH24Finish(operation);
            });
        };
        XCAH24Record(operation, @"backend_headless_read_started", @{ @"route":route, @"requestClass":XCAAIClass(nativeRequest), @"signalClass":XCAAIClass(signal), @"querySizeSource":@"bounded_analysis_default_20", @"HTTPStatusObserved":@NO });
        @synchronized (gH24Lock) { gH24Counts[@"nativeSubscriptionInvocationCount"] = @([gH24Counts[@"nativeSubscriptionInvocationCount"] unsignedIntegerValue] + 1); }
        disposable = ((XCAH24SubscribeIMP)objc_msgSend)(signal, @selector(subscribeNext:error:completed:), next, error, completed);
        @synchronized (gH24Lock) {
            NSMutableDictionary *live = gH24LiveOperations[operation[@"operationID"]];
            if (live) {
                live[@"state"] = @"subscribed";
                live[@"request"] = nativeRequest; live[@"signal"] = signal;
                if (disposable) live[@"disposable"] = disposable;
            }
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!XCAH24Current(operation)) return;
            id activeDisposable = nil; BOOL stillLive = NO;
            @synchronized (gH24Lock) { stillLive = gH24LiveOperations[operation[@"operationID"]] != nil; activeDisposable = gH24LiveOperations[operation[@"operationID"]][@"disposable"]; }
            if (!stillLive) return;
            XCAH24Record(operation, @"backend_headless_read_timeout", @{ @"reason":@"native_probe_15s_timeout", @"nativeDisposablePresent":@(activeDisposable != nil) });
            if (XCAH24ABI(activeDisposable, @"dispose", "v16@0:8", NO))
                @try { ((void (*)(id, SEL))objc_msgSend)(activeDisposable, @selector(dispose)); } @catch (__unused NSException *exception) {}
            XCAH24Finish(operation);
        });
        return disposable;
    } @catch (NSException *exception) {
        XCAH24Record(operation, @"backend_headless_read_rejected", @{ @"reason":@"host_native_exception", @"exceptionClass":NSStringFromClass(exception.class) ?: @"NSException" });
        XCAH24Finish(operation); return nil;
    } @finally { XCAH24ScopePop(previousScope); gH24Depth--; }
}

static void XCAHeadlessReadPushTriggerV24(NSDictionary *context, NSString *source) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!XCAH24Current(context)) return;
        @synchronized (gH24Lock) {
            if (gH24Operations.count >= 4) { gH24Counts[@"operationLimitReached"] = @YES; return; }
            NSString *key = context[@"pushMessageID"] ?: [NSString stringWithFormat:@"%@/%@", context[@"topic"] ?: @"", context[@"capturedAt"] ?: @0];
            if ([gH24PushKeys containsObject:key]) return;
            if (gH24PushKeys.count < 128) [gH24PushKeys addObject:key];
            if (gH24LiveOperations.count) { gH24PendingPush = context; gH24PendingPushSource = source; gH24Counts[@"pendingPushCoalesced"] = @YES; return; }
            NSTimeInterval now = NSDate.date.timeIntervalSince1970;
            if (now - gH24LastTrigger < 1.0) {
                [gH24PushKeys removeObject:key];
                gH24Counts[@"throttledTriggerCount"] = @([gH24Counts[@"throttledTriggerCount"] unsignedIntegerValue] + 1);
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ XCAHeadlessReadPushTriggerV24(context, source); }); return;
            }
            gH24LastTrigger = now;
        }
        NSDictionary *operation = XCAH24OperationContext(NO, source ?: @"push");
        if (operation) XCAH24InvokeFresh(operation);
    });
}
static void XCAH24InitialAttempt(NSString *runID, NSUInteger attempt) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (!XCAH24Scenario() || ![runID isEqual:gRuntime.runID] || attempt > 8) return;
        if ([XCAH24Screen() hasPrefix:@"XCAPanel"] && attempt < 8) { XCAH24InitialAttempt(runID, attempt + 1); return; }
        NSDictionary *operation = XCAH24OperationContext(YES, @"initial_baseline");
        if (operation) XCAH24InvokeFresh(operation);
    });
}
static void XCAHeadlessReadInitialProbeV24(void) { XCAH24InitialAttempt(gRuntime.runID ?: @"", 0); }
static void XCAHeadlessReadSetPayloadObserverV24(void (^observer)(id, NSDictionary *)) {
    @synchronized (gH24Lock) { objc_setAssociatedObject(gH24Lock, "XCAHeadlessPayloadObserverV24", [observer copy], OBJC_ASSOCIATION_COPY_NONATOMIC); }
}

static void XCAH24PassiveRoute(NSDictionary *context, NSString *source, NSDictionary *route) {
    if (!context) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!XCAH24Current(context)) return;
        @synchronized (gH24Lock) {
            NSString *key = [@"factory/" stringByAppendingString:source ?: @"unknown"];
            NSUInteger count = [gH24Counts[key] unsignedIntegerValue];
            if (count >= 16) { gH24Counts[@"factoryObservationLimited"] = @YES; return; }
            gH24Counts[key] = @(count + 1);
        }
        NSDictionary *safeRoute = [route[@"allowlistedMentionsReadRoute"] boolValue] ? route :
            @{ @"allowlistedMentionsReadRoute":@NO, @"unrelatedRouteRecorded":@NO,
                @"returnedClass":route[@"returnedClass"] ?: @"unrecorded" };
        XCAH24Record(context, @"backend_headless_factory_observed", @{ @"factorySource":source ?: @"", @"route":safeRoute, @"activeProbeFactory":@NO });
    });
}
#define XCA_H24_GETTER(NAME, ORIGINAL, SOURCE) \
static id NAME(id self, SEL selector) { \
    NSDictionary *context = nil; @try { context = XCAH24Capture(); } @catch (__unused NSException *exception) {} \
    id result = ORIGINAL ? ORIGINAL(self, selector) : nil; \
    @try { if (context) XCAH24PassiveRoute(context, SOURCE, @{@"returnedClass":XCAAIClass(result)}); } @catch (__unused NSException *exception) {} return result; \
}
XCA_H24_GETTER(XCAH24WSRData, gH24WSRData, @"WSRURL.data")
XCA_H24_GETTER(XCAH24WSRRaw, gH24WSRRaw, @"WSRURL.rawURLString")
XCA_H24_GETTER(XCAH24RACJSON, gH24RACJSON, @"WorldSnakeDataRequest.rac_signalForJSONResponse")
#undef XCA_H24_GETTER

static id XCAH24WSRInit(id self __attribute__((ns_consumed)), SEL selector, id request) __attribute__((ns_returns_retained)) {
    NSDictionary *context = nil; @try { context = XCAH24Capture(); } @catch (__unused NSException *exception) {}
    id result = gH24WSRInit ? gH24WSRInit(self, selector, request) : nil;
    @try { if (context) XCAH24PassiveRoute(context, @"WSRURL.initWithUrlRequest:", XCAH24Route(request)); } @catch (__unused NSException *exception) {} return result;
}
static id XCAH24RouterBuild(id self, SEL selector, id request) {
    NSDictionary *context = XCAH24Capture(); id result = gH24RouterBuild ? gH24RouterBuild(self, selector, request) : nil;
    if (context) XCAH24PassiveRoute(context, @"WorldSnakeRouter.buildURLWithURLRequest:", XCAH24Route(result)); return result;
}
static id XCAH24SessionData(id self, SEL selector, id request) {
    NSDictionary *context = XCAH24Capture(); id result = gH24SessionData ? gH24SessionData(self, selector, request) : nil;
    if (context) XCAH24PassiveRoute(context, @"WorldSnakeSession.dataWithURLRequestConvertible:", XCAH24Route(request)); return result;
}
static id XCAH24RACJSONKey(id self, SEL selector, id keyPath) {
    NSDictionary *context = XCAH24Capture(); id result = gH24RACJSONKey ? gH24RACJSONKey(self, selector, keyPath) : nil;
    if (context) XCAH24PassiveRoute(context, @"WorldSnakeDataRequest.rac_signalForJSONResponseWithKeyPath:", @{@"keyPathRecorded":@NO, @"returnedClass":XCAAIClass(result)}); return result;
}
static id XCAH24ShipURLRequest(id self, SEL selector, id url, id queries) {
    NSDictionary *context = XCAH24Capture(); id result = gH24ShipURLRequest ? gH24ShipURLRequest(self, selector, url, queries) : nil;
    if (context) XCAH24PassiveRoute(context, @"XYShipURLSession.p_getURLRequestWithURLString:queries:", XCAH24Route(result)); return result;
}
static void XCAH24ShipGet(id self, SEL selector, id url, id queries, void (^success)(id), void (^failure)(id), id retry) {
    NSDictionary *context = XCAH24Capture(); if (gH24ShipGet) gH24ShipGet(self, selector, url, queries, success, failure, retry);
    if (context) XCAH24PassiveRoute(context, @"XYShipURLSession.get:queries:success:failure:retryConfig:", @{@"urlClass":XCAAIClass(url), @"queriesClass":XCAAIClass(queries), @"callbacksForwardedUnchanged":@YES});
}

static void XCAH24InstallHook(XCARuntime *runtime, NSString *className, NSString *selector, const char *encoding, IMP wrapper, IMP *original) {
    Class cls = NSClassFromString(className); Method method = cls ? class_getInstanceMethod(cls, NSSelectorFromString(selector)) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL; BOOL valid = actual && !strcmp(actual, encoding);
    NSString *key = [NSString stringWithFormat:@"-[%@ %@]", className, selector];
    if (valid) XCAEvidenceHook(cls, selector, encoding, wrapper, original, NO, runtime);
    gH24Coverage[key] = @{ @"class":className, @"selector":selector, @"expectedEncoding":[NSString stringWithUTF8String:encoding], @"actualEncoding":actual ? [NSString stringWithUTF8String:actual] : @"missing", @"installed":@(valid && original && *original), @"readOnly":@YES };
}

static void XCAResetHeadlessReadV24(void) {
    if (!NSThread.isMainThread) return;
    @synchronized (gH24Lock) { gH24Run = XCAH24Scenario() ? @{ @"runID":gRuntime.runID ?: @"", @"accountID":gRuntime.runAccountID ?: @"", @"runStart":@(gRuntime.runStart) } : @{}; gH24Counts = [@{ @"operationCount":@0, @"responseCount":@0, @"successfulReadCount":@0, @"nativeRequestInvocationCount":@0, @"nativeSubscriptionInvocationCount":@0, @"errorCount":@0, @"completedCount":@0, @"operationLimitReached":@NO } mutableCopy]; gH24Operations = [NSMutableSet set]; gH24PushKeys = [NSMutableSet set]; gH24LiveOperations = [NSMutableDictionary dictionary]; gH24PendingPush = nil; gH24PendingPushSource = nil; gH24LastTrigger = 0; }
}
static void XCAStopHeadlessReadV24(void) {
    if (!NSThread.isMainThread) return;
    NSArray *live = nil;
    @synchronized (gH24Lock) {
        gH24Run = @{}; live = gH24LiveOperations.allValues.copy;
        [gH24LiveOperations removeAllObjects]; gH24PendingPush = nil; gH24PendingPushSource = nil;
    }
    for (NSDictionary *item in live) {
        id disposable = item[@"disposable"];
        if (XCAH24ABI(disposable, @"dispose", "v16@0:8", NO))
            @try { ((void (*)(id, SEL))objc_msgSend)(disposable, @selector(dispose)); } @catch (__unused NSException *exception) {}
    }
}
static NSDictionary *XCAHeadlessReadDiagnosticsV24(void) {
    @synchronized (gH24Lock) {
        NSMutableDictionary *out = [gH24Counts mutableCopy] ?: [NSMutableDictionary dictionary];
        NSUInteger installed = 0; for (NSDictionary *entry in gH24Coverage.allValues) if ([entry[@"installed"] boolValue]) installed++;
        out[@"mode"] = @"host_current_stack_fresh_read_v24"; out[@"installed"] = @(gH24Installed);
        out[@"activeRun"] = gH24Run ?: @{}; out[@"coverage"] = gH24Coverage.copy ?: @{};
        out[@"installedHookCount"] = @(installed); out[@"readiness"] = XCAH24Readiness();
        out[@"inflightOperationCount"] = @(gH24LiveOperations.count); out[@"pendingPushPresent"] = @(gH24PendingPush != nil);
        out[@"maxOperationsPerRun"] = @4; out[@"freshRequestOnly"] = @YES;
        out[@"activeReadInvoked"] = @([gH24Counts[@"nativeRequestInvocationCount"] unsignedIntegerValue] > 0);
        out[@"requestInvokedByAnalysis"] = out[@"activeReadInvoked"];
        out[@"subscriptionInvokedByAnalysis"] = @([gH24Counts[@"nativeSubscriptionInvocationCount"] unsignedIntegerValue] > 0);
        out[@"fallbackNSURLSession"] = @NO; out[@"signedRequestRetained"] = @NO;
        out[@"headersRecorded"] = @NO; out[@"authRecorded"] = @NO; out[@"pageIndependentIdentityProven"] = @NO;
        return out.copy;
    }
}

static void XCAInstallHeadlessReadV24(XCARuntime *runtime) {
    if (gH24Installed) return;
    gH24Lock = [[NSObject alloc] init]; gH24Coverage = [NSMutableDictionary dictionary]; gH24Counts = [NSMutableDictionary dictionary]; gH24Operations = [NSMutableSet set]; gH24PushKeys = [NSMutableSet set]; gH24LiveOperations = [NSMutableDictionary dictionary];
#define XCA_H24_INSTALL(CLASS, SELECTOR, ENCODING, WRAPPER, ORIGINAL) XCAH24InstallHook(runtime, CLASS, SELECTOR, ENCODING, (IMP)WRAPPER, (IMP *)&ORIGINAL)
    XCA_H24_INSTALL(@"_TtC12XYWorldSnake6WSRURL", @"initWithUrlRequest:", "@24@0:8@16", XCAH24WSRInit, gH24WSRInit);
    XCA_H24_INSTALL(@"_TtC12XYWorldSnake6WSRURL", @"data", "@16@0:8", XCAH24WSRData, gH24WSRData);
    XCA_H24_INSTALL(@"_TtC12XYWorldSnake6WSRURL", @"rawURLString", "@16@0:8", XCAH24WSRRaw, gH24WSRRaw);
    XCA_H24_INSTALL(@"WorldSnakeRouter", @"buildURLWithURLRequest:", "@24@0:8@16", XCAH24RouterBuild, gH24RouterBuild);
    XCA_H24_INSTALL(@"_TtC12XYWorldSnake19XYWorldSnakeSession", @"dataWithURLRequestConvertible:", "@24@0:8@16", XCAH24SessionData, gH24SessionData);
    XCA_H24_INSTALL(@"_TtC12XYWorldSnake21WorldSnakeDataRequest", @"rac_signalForJSONResponse", "@16@0:8", XCAH24RACJSON, gH24RACJSON);
    XCA_H24_INSTALL(@"_TtC12XYWorldSnake21WorldSnakeDataRequest", @"rac_signalForJSONResponseWithKeyPath:", "@24@0:8@16", XCAH24RACJSONKey, gH24RACJSONKey);
    XCA_H24_INSTALL(@"XYShipURLSession", @"p_getURLRequestWithURLString:queries:", "@32@0:8@16@24", XCAH24ShipURLRequest, gH24ShipURLRequest);
    XCA_H24_INSTALL(@"XYShipURLSession", @"get:queries:success:failure:retryConfig:", "v56@0:8@16@24@?32@?40@48", XCAH24ShipGet, gH24ShipGet);
#undef XCA_H24_INSTALL
    gH24Installed = YES; runtime.diag[@"XCA_HEADLESS_READ_V24"] = @YES; runtime.diag[@"V24HeadlessReadHookTargets"] = @(gH24Coverage.count);
}
