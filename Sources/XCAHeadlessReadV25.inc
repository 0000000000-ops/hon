/* V25 headless read probe.  The probe only uses the app's current WorldSnake
 * session and a fresh, allowlisted GET request.  It never replays an old
 * signed request, reads auth headers, or falls back to NSURLSession. */
typedef id (*XCAH25Obj0IMP)(id, SEL);
typedef id (*XCAH25Obj1IMP)(id, SEL, id);
typedef id (*XCAH25Obj2IMP)(id, SEL, id, id);
typedef void (*XCAH25ShipGetIMP)(id, SEL, id, id, void (^)(id), void (^)(id), id);
typedef id (*XCAH25InitURLIMP)(id __attribute__((ns_consumed)), SEL, id) __attribute__((ns_returns_retained));
typedef id (*XCAH25SubscribeIMP)(id, SEL, void (^)(id), void (^)(NSError *), void (^)(void));

static XCAH25InitURLIMP gH25WSRInit;
static XCAH25Obj0IMP gH25WSRData, gH25PMData, gH25WSRRaw, gH25RACJSON;
static XCAH25Obj1IMP gH25RouterBuild, gH25SessionData, gH25RACJSONKey;
static XCAH25Obj2IMP gH25ShipURLRequest;
static XCAH25ShipGetIMP gH25ShipGet;
static NSObject *gH25Lock;
static NSMutableDictionary *gH25Coverage, *gH25Counts;
static NSDictionary *gH25Run;
static NSMutableSet *gH25Operations, *gH25PushKeys;
static NSMutableDictionary *gH25LiveOperations;
static NSTimeInterval gH25LastTrigger;
static NSDictionary *gH25PendingPush;
static NSString *gH25PendingPushSource;
static BOOL gH25Installed;
static __thread NSUInteger gH25Depth;
static void XCAH25Finish(NSDictionary *operation);

static BOOL XCAH25Scenario(void) {
    return gRuntime.backendArrivalAnalysisEnabled &&
        [gRuntime.analysisScenario hasPrefix:@"backend_arrival_headless"];
}

static NSString *XCAH25Screen(void) {
    if (!NSThread.isMainThread) return @"off_main_thread";
    return NSStringFromClass(XCATopController().class) ?: @"unknown";
}

static BOOL XCAH25RestrictedScreen(NSString *screen) {
    return [screen containsString:@"InteractCommentAndATViewConroller"] ||
        [screen containsString:@"Comment"] || [screen containsString:@"Profile"] ||
        [screen containsString:@"XYPFUser"] || [screen hasPrefix:@"XCAPanel"] ||
        [screen isEqual:@"UIAlertController"];
}

static NSDictionary *XCAH25Capture(void) {
    if (!XCAH25Scenario() || gH25Depth || gQ25Depth || gRuntime.probing) return nil;
    return @{ @"runID":gRuntime.runID ?: @"", @"accountID":gRuntime.runAccountID ?: @"",
        @"capturedAt":@(NSDate.date.timeIntervalSince1970), @"originPage":XCAH25Screen() };
}

static BOOL XCAH25Current(NSDictionary *context) {
    if (!NSThread.isMainThread) return NO;
    return context && XCAH25Scenario() &&
        [context[@"runID"] isEqual:gRuntime.runID] && [context[@"accountID"] isEqual:gRuntime.runAccountID] &&
        [context[@"accountID"] isEqual:XCAAccountID()] &&
        [context[@"runID"] isEqual:gH25Run[@"runID"]] &&
        [context[@"capturedAt"] doubleValue] >= gRuntime.runStart;
}

static NSDictionary *XCAH25Route(id request) {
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

static BOOL XCAH25ABI(id object, NSString *selectorName, const char *expected, BOOL classMethod) {
    Class target = classMethod ? object_getClass(object) : object_getClass(object);
    Method method = object ? class_getInstanceMethod(target, NSSelectorFromString(selectorName)) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    return actual && strcmp(actual, expected) == 0;
}

static NSDictionary *XCAH25Readiness(void) {
    Class urlClass = NSClassFromString(@"_TtC12XYWorldSnake6WSRURL");
    Class sessionClass = NSClassFromString(@"_TtC12XYWorldSnake19XYWorldSnakeSession");
    Class requestClass = NSClassFromString(@"_TtC12XYWorldSnake21WorldSnakeDataRequest");
    Class signalClass = NSClassFromString(@"RACSignal");
    NSMutableArray *missing = [NSMutableArray array];
    for (NSDictionary *item in @[
        @{ @"class":@"_TtC12XYWorldSnake6WSRURL", @"selector":@"initWithUrlRequest:", @"abi":@"@24@0:8@16" },
        @{ @"class":@"_TtC12XYWorldSnake6WSRURL", @"selector":@"asMutableURLRequest", @"abi":@"@16@0:8" },
        @{ @"class":@"_TtC12XYWorldSnake6WSRURL", @"selector":@"xypm_data", @"abi":@"@16@0:8" },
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

static NSDictionary *XCAH25OperationContext(BOOL baseline, NSString *source) {
    NSString *screen = XCAH25Screen();
    if (!XCAH25Scenario() || ![gH25Run[@"runID"] isEqual:gRuntime.runID] ||
        !NSThread.isMainThread || UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
        XCAH25RestrictedScreen(screen) || !gRuntime.runAccountID.length || ![gRuntime.runAccountID isEqual:XCAAccountID()]) return nil;
    @synchronized (gH25Lock) {
        if (gH25LiveOperations.count) { gH25Counts[@"triggerWhileBusyCount"] = @([gH25Counts[@"triggerWhileBusyCount"] unsignedIntegerValue] + 1); return nil; }
        if (gH25Operations.count >= 4) { gH25Counts[@"operationLimitReached"] = @YES; return nil; }
        NSString *operation = NSUUID.UUID.UUIDString;
        NSMutableDictionary *out = [@{ @"runID":gRuntime.runID ?: @"", @"accountID":gRuntime.runAccountID ?: @"",
            @"operationID":operation, @"capturedAt":@(NSDate.date.timeIntervalSince1970), @"baseline":@(baseline),
            @"source":source ?: @"headless_trigger", @"originPage":screen, @"requestedPageKnown":@YES,
            @"pageContaminated":@NO, @"headlessRead":@YES, @"wasReadPageIndependent":@YES,
            @"pluginReadProbe":@YES, @"probeOriginVerified":@YES, @"readProbeOperationID":operation,
            @"readProbeBaseline":@(baseline), @"pageContextVerified":@YES } mutableCopy];
        out[@"readMode"] = @"fresh_native_xypm_data";
        [gH25Operations addObject:operation]; gH25Counts[@"operationCount"] = @(gH25Operations.count);
        return out.copy;
    }
}

static id XCAH25ScopePush(NSDictionary *operation) {
    NSMutableDictionary *thread = NSThread.currentThread.threadDictionary;
    id previous = thread[@"XCAHeadlessReadOperationV24"];
    thread[@"XCAHeadlessReadOperationV24"] = operation ?: @{};
    return previous;
}
static void XCAH25ScopePop(id previous) {
    NSMutableDictionary *thread = NSThread.currentThread.threadDictionary;
    if (previous) thread[@"XCAHeadlessReadOperationV24"] = previous;
    else [thread removeObjectForKey:@"XCAHeadlessReadOperationV24"];
}

static void XCAH25Record(NSDictionary *operation, NSString *kind, NSDictionary *extra) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ XCAH25Record(operation, kind, extra); }); return;
    }
    if (!XCAH25Current(operation)) return;
    NSMutableDictionary *detail = [@{ @"eventSource":@"headless_read_probe_v25", @"headlessRead":@YES,
        @"operationID":operation[@"operationID"] ?: @"", @"baseline":operation[@"baseline"] ?: @NO,
        @"originPage":operation[@"originPage"] ?: @"unknown", @"requestedPageKnown":@YES,
        @"pageContaminated":@NO, @"wasReadPageIndependent":@YES, @"pluginRequestedNetwork":@YES,
        @"navigationByAnalysis":@NO, @"businessActionsEnabled":@NO, @"headersRecorded":@NO,
        @"authRecorded":@NO, @"signedRequestRetained":@NO } mutableCopy];
    detail[@"readMode"] = operation[@"readMode"] ?: @"host_existing_construction";
    if (extra) [detail addEntriesFromDictionary:extra];
    if (![operation[@"operationID"] length]) {
        detail[@"pluginRequestedNetwork"] = @NO; detail[@"headlessRead"] = @NO;
        detail[@"pageContaminated"] = @(XCAH25RestrictedScreen(operation[@"originPage"] ?: @"unknown"));
        detail[@"wasReadPageIndependent"] = @NO;
    }
    XCAEvent(gRuntime, kind ?: @"backend_headless_read_observed", detail.copy);
}

static NSDictionary *XCAH25ResponsePayload(id value) {
    if (!value) return @{};
    if ([value isKindOfClass:NSDictionary.class] || [value isKindOfClass:NSArray.class]) {
        NSDictionary *dict = [value isKindOfClass:NSDictionary.class] ? value : @{};
        id messages = [dict[@"data"] isKindOfClass:NSDictionary.class] ? dict[@"data"][@"messages"] : nil;
        NSMutableArray *fields = [NSMutableArray array];
        for (NSString *field in @[@"success",@"code",@"data",@"messages",@"msg",@"message",@"alertmsg",@"errmsg"])
            if (dict[field] != nil) [fields addObject:field];
        return @{ @"dictionaryReturned":@([value isKindOfClass:NSDictionary.class]),
            @"knownReturnedFieldNames":fields.copy, @"rootMessagesArrayReturned":@([dict[@"messages"] isKindOfClass:NSArray.class]),
            @"messagesArrayReturned":@([messages isKindOfClass:NSArray.class]),
            @"returnedMessageCount":@([messages isKindOfClass:NSArray.class] ? [messages count] : 0),
            @"explicitSuccess":@([dict[@"success"] isKindOfClass:NSNumber.class] && [dict[@"success"] boolValue]),
            @"codeZero":@([dict[@"code"] isKindOfClass:NSNumber.class] && [dict[@"code"] integerValue] == 0),
            @"rawValueExported":@NO };
    }
    return @{ @"returnedClass":XCAAIClass(value), @"decodedValueRecorded":@NO };
}

static void XCAH25ObserveNext(NSDictionary *operation, id value) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ XCAH25ObserveNext(operation, value); }); return; }
    if (!XCAH25Current(operation)) return;
    NSDictionary *projection = XCAH25ResponsePayload(value);
    @synchronized (gH25Lock) {
        if (!gH25LiveOperations[operation[@"operationID"]]) return;
        gH25Counts[@"responseCount"] = @([gH25Counts[@"responseCount"] unsignedIntegerValue] + 1);
        BOOL verified = [projection[@"explicitSuccess"] boolValue] && [projection[@"codeZero"] boolValue] && [projection[@"messagesArrayReturned"] boolValue];
        if (verified) gH25Counts[@"successfulReadCount"] = @([gH25Counts[@"successfulReadCount"] unsignedIntegerValue] + 1);
    }
    XCAH25Record(operation, @"backend_headless_read_response", @{ @"responsePayloadProjection":projection,
        @"responseClass":XCAAIClass(value), @"responseDecodedByHostSignal":@YES,
        @"responseIdentityJoinedWithRequest":@NO, @"HTTPStatusObserved":@NO });
    void (^observer)(id, NSDictionary *) = objc_getAssociatedObject(gH25Lock, "XCAHeadlessPayloadObserverV25");
    if (observer) {
        NSMutableDictionary *metadata = [operation mutableCopy]; metadata[@"responsePayloadProjection"] = projection;
        metadata[@"responseAt"] = @(NSDate.date.timeIntervalSince1970); metadata[@"errorPresent"] = @NO;
        metadata[@"HTTPStatusObserved"] = @NO; metadata[@"statusCode"] = @0;
        metadata[@"nativeReadCallbackVerified"] = @YES; metadata[@"nativeRequestRouteVerified"] = @YES;
        metadata[@"requestedRoute"] = @{ @"method":@"GET", @"host":@"edith.xiaohongshu.com", @"path":@"/api/sns/v3/message/you/mentions" };
        @try { observer(value, metadata.copy); } @catch (__unused NSException *exception) {}
    }
    @synchronized (gH25Lock) {
        NSMutableDictionary *live = gH25LiveOperations[operation[@"operationID"]];
        if (live) live[@"nextSeen"] = @YES;
    }
}

static void XCAH25ObserveError(NSDictionary *operation, id error) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ XCAH25ObserveError(operation, error); }); return; }
    if (!XCAH25Current(operation)) return;
    @synchronized (gH25Lock) { gH25Counts[@"errorCount"] = @([gH25Counts[@"errorCount"] unsignedIntegerValue] + 1); }
    XCAH25Record(operation, @"backend_headless_read_error", @{ @"errorPresent":@YES,
        @"errorDomain":[error isKindOfClass:NSError.class] ? [error domain] ?: @"" : @"unknown",
        @"errorCode":[error isKindOfClass:NSError.class] ? @([error code]) : @0 });
}

static void XCAHeadlessReadPushTriggerV25(NSDictionary *context, NSString *source);
static void XCAH25Finish(NSDictionary *operation) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ XCAH25Finish(operation); }); return; }
    NSDictionary *pending = nil; NSString *source = nil;
    @synchronized (gH25Lock) {
        if (![operation[@"runID"] isEqual:gH25Run[@"runID"]] || ![operation[@"accountID"] isEqual:gH25Run[@"accountID"]]) return;
        NSDictionary *live = gH25LiveOperations[operation[@"operationID"]];
        if (!live || ![live[@"context"][@"runID"] isEqual:operation[@"runID"]]) return;
        [gH25LiveOperations removeObjectForKey:operation[@"operationID"]];
        pending = gH25PendingPush; source = gH25PendingPushSource;
        gH25PendingPush = nil; gH25PendingPushSource = nil;
        NSString *pendingKey = pending[@"pushMessageID"] ?: [NSString stringWithFormat:@"%@/%@", pending[@"topic"] ?: @"", pending[@"capturedAt"] ?: @0];
        if (pending) [gH25PushKeys removeObject:pendingKey];
    }
    if (pending) XCAHeadlessReadPushTriggerV25(pending, source);
}

static id XCAH25InvokeFresh(NSDictionary *operation) {
    if (!XCAH25Current(operation)) return nil;
    NSDictionary *readiness = XCAH25Readiness();
    if (![readiness[@"ready"] boolValue]) { XCAH25Record(operation, @"backend_headless_read_rejected", @{ @"reason":@"exact_native_api_unavailable", @"readiness":readiness }); return nil; }
    NSURL *url = [NSURL URLWithString:@"https://edith.xiaohongshu.com/api/sns/v3/message/you/mentions?size=20"];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url]; request.HTTPMethod = @"GET";
    Class urlClass = NSClassFromString(@"_TtC12XYWorldSnake6WSRURL");
    id urlObject = nil; id nativeRequest = nil; id signal = nil; id disposable = nil;
    id previousScope = XCAH25ScopePush(operation);
    @synchronized (gH25Lock) { gH25LiveOperations[operation[@"operationID"]] = [NSMutableDictionary dictionaryWithDictionary:@{ @"context":operation, @"state":@"constructing" }]; }
    gH25Depth++;
    @try {
        urlObject = ((XCAH25InitURLIMP)objc_msgSend)([urlClass alloc], @selector(initWithUrlRequest:), request);
        id effectiveRequest = ((id (*)(id, SEL))objc_msgSend)(urlObject, @selector(asMutableURLRequest));
        NSDictionary *route = XCAH25Route(effectiveRequest);
        if (![route[@"allowlistedMentionsReadRoute"] boolValue] || ![route[@"cleanBoundedReadQuery"] boolValue]) {
            XCAH25Record(operation, @"backend_headless_read_rejected", @{ @"reason":@"fresh_url_route_not_allowlisted", @"route":route ?: @{} });
            XCAH25Finish(operation); return nil;
        }
        @synchronized (gH25Lock) { gH25Counts[@"nativeRequestInvocationCount"] = @([gH25Counts[@"nativeRequestInvocationCount"] unsignedIntegerValue] + 1); }
        XCARequestConstructionObserveResultV25(effectiveRequest,nil,@"probe_before_xypm_data",urlObject);
        nativeRequest = ((id (*)(id, SEL))objc_msgSend)(urlObject, @selector(xypm_data));
        XCARequestConstructionObserveResultV25(effectiveRequest,nativeRequest,@"probe_after_xypm_data",urlObject);
        Class nativeRequestClass = NSClassFromString(@"_TtC12XYWorldSnake21WorldSnakeDataRequest");
        Class signalClass = NSClassFromString(@"RACSignal");
        BOOL returnedSignal = nativeRequest && signalClass && [nativeRequest isKindOfClass:signalClass];
        if (!returnedSignal && (!nativeRequest || ![nativeRequest isKindOfClass:nativeRequestClass] ||
            !XCAH25ABI(nativeRequest, @"rac_signalForJSONResponse", "@16@0:8", NO))) {
            XCAH25Record(operation, @"backend_headless_read_rejected", @{ @"reason":@"native_request_unavailable", @"returnedClass":XCAAIClass(nativeRequest) }); XCAH25Finish(operation); return nil;
        }
        signal = returnedSignal ? nativeRequest : ((id (*)(id, SEL))objc_msgSend)(nativeRequest, @selector(rac_signalForJSONResponse));
        if (!signal || ![signal isKindOfClass:NSClassFromString(@"RACSignal")]) {
            XCAH25Record(operation, @"backend_headless_read_rejected", @{ @"reason":@"native_json_signal_unavailable" }); XCAH25Finish(operation); return nil;
        }
        if (!XCAH25ABI(signal, @"subscribeNext:error:completed:", "@40@0:8@?16@?24@?32", NO)) { XCAH25Record(operation, @"backend_headless_read_rejected", @{ @"reason":@"native_subscription_abi_mismatch" }); XCAH25Finish(operation); return nil; }
        void (^next)(id) = ^(id value) { XCAH25ObserveNext(operation, value); };
        void (^error)(NSError *) = ^(NSError *value) { XCAH25ObserveError(operation, value); XCAH25Finish(operation); };
        void (^completed)(void) = ^{
            dispatch_async(dispatch_get_main_queue(), ^{
                if (XCAH25Current(operation)) { @synchronized (gH25Lock) { gH25Counts[@"completedCount"] = @([gH25Counts[@"completedCount"] unsignedIntegerValue] + 1); } XCAH25Record(operation, @"backend_headless_read_completed", nil); }
                XCAH25Finish(operation);
            });
        };
        XCAH25Record(operation, @"backend_headless_read_started", @{ @"route":route, @"requestClass":XCAAIClass(nativeRequest), @"signalClass":XCAAIClass(signal), @"querySizeSource":@"bounded_analysis_default_20", @"HTTPStatusObserved":@NO });
        @synchronized (gH25Lock) { gH25Counts[@"nativeSubscriptionInvocationCount"] = @([gH25Counts[@"nativeSubscriptionInvocationCount"] unsignedIntegerValue] + 1); }
        disposable = ((XCAH25SubscribeIMP)objc_msgSend)(signal, @selector(subscribeNext:error:completed:), next, error, completed);
        @synchronized (gH25Lock) {
            NSMutableDictionary *live = gH25LiveOperations[operation[@"operationID"]];
            if (live) {
                live[@"state"] = @"subscribed";
                live[@"request"] = nativeRequest; live[@"signal"] = signal;
                if (disposable) live[@"disposable"] = disposable;
            }
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!XCAH25Current(operation)) return;
            id activeDisposable = nil; BOOL stillLive = NO;
            @synchronized (gH25Lock) { stillLive = gH25LiveOperations[operation[@"operationID"]] != nil; activeDisposable = gH25LiveOperations[operation[@"operationID"]][@"disposable"]; }
            if (!stillLive) return;
            XCAH25Record(operation, @"backend_headless_read_timeout", @{ @"reason":@"native_probe_15s_timeout", @"nativeDisposablePresent":@(activeDisposable != nil) });
            if (XCAH25ABI(activeDisposable, @"dispose", "v16@0:8", NO))
                @try { ((void (*)(id, SEL))objc_msgSend)(activeDisposable, @selector(dispose)); } @catch (__unused NSException *exception) {}
            XCAH25Finish(operation);
        });
        return disposable;
    } @catch (NSException *exception) {
        XCAH25Record(operation, @"backend_headless_read_rejected", @{ @"reason":@"host_native_exception", @"exceptionClass":NSStringFromClass(exception.class) ?: @"NSException" });
        XCAH25Finish(operation); return nil;
    } @finally { XCAH25ScopePop(previousScope); gH25Depth--; }
}

static void XCAHeadlessReadPushTriggerV25(NSDictionary *context, NSString *source) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!XCAH25Current(context)) return;
        @synchronized (gH25Lock) {
            if (gH25Operations.count >= 4) { gH25Counts[@"operationLimitReached"] = @YES; return; }
            NSString *key = context[@"pushMessageID"] ?: [NSString stringWithFormat:@"%@/%@", context[@"topic"] ?: @"", context[@"capturedAt"] ?: @0];
            if ([gH25PushKeys containsObject:key]) return;
            if (gH25PushKeys.count < 128) [gH25PushKeys addObject:key];
            if (gH25LiveOperations.count) { gH25PendingPush = context; gH25PendingPushSource = source; gH25Counts[@"pendingPushCoalesced"] = @YES; return; }
            NSTimeInterval now = NSDate.date.timeIntervalSince1970;
            if (now - gH25LastTrigger < 1.0) {
                [gH25PushKeys removeObject:key];
                gH25Counts[@"throttledTriggerCount"] = @([gH25Counts[@"throttledTriggerCount"] unsignedIntegerValue] + 1);
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ XCAHeadlessReadPushTriggerV25(context, source); }); return;
            }
            gH25LastTrigger = now;
        }
        NSDictionary *operation = XCAH25OperationContext(NO, source ?: @"push");
        if (operation) XCAH25InvokeFresh(operation);
    });
}
static void XCAH25InitialAttempt(NSString *runID, NSUInteger attempt) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (!XCAH25Scenario() || ![runID isEqual:gRuntime.runID] || attempt > 8) return;
        if ([XCAH25Screen() hasPrefix:@"XCAPanel"] && attempt < 8) { XCAH25InitialAttempt(runID, attempt + 1); return; }
        NSDictionary *operation = XCAH25OperationContext(YES, @"initial_baseline");
        if (operation) XCAH25InvokeFresh(operation);
    });
}
static void XCAHeadlessReadInitialProbeV25(void) { XCAH25InitialAttempt(gRuntime.runID ?: @"", 0); }
static void XCAHeadlessReadSetPayloadObserverV25(void (^observer)(id, NSDictionary *)) {
    @synchronized (gH25Lock) { objc_setAssociatedObject(gH25Lock, "XCAHeadlessPayloadObserverV25", [observer copy], OBJC_ASSOCIATION_COPY_NONATOMIC); }
}

static void XCAH25PassiveRoute(NSDictionary *context, NSString *source, NSDictionary *route) {
    if (!context) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!XCAH25Current(context)) return;
        @synchronized (gH25Lock) {
            NSString *key = [@"factory/" stringByAppendingString:source ?: @"unknown"];
            NSUInteger count = [gH25Counts[key] unsignedIntegerValue];
            if (count >= 16) { gH25Counts[@"factoryObservationLimited"] = @YES; return; }
            gH25Counts[key] = @(count + 1);
        }
        NSDictionary *safeRoute = [route[@"allowlistedMentionsReadRoute"] boolValue] ? route :
            @{ @"allowlistedMentionsReadRoute":@NO, @"unrelatedRouteRecorded":@NO,
                @"returnedClass":route[@"returnedClass"] ?: @"unrecorded" };
        XCAH25Record(context, @"backend_headless_factory_observed", @{ @"factorySource":source ?: @"", @"route":safeRoute, @"activeProbeFactory":@NO });
    });
}
#define XCA_H25_GETTER(NAME, ORIGINAL, SOURCE) \
static id NAME(id self, SEL selector) { \
    NSDictionary *context = nil; @try { context = XCAH25Capture(); } @catch (__unused NSException *exception) {} \
    id result = ORIGINAL ? ORIGINAL(self, selector) : nil; \
    @try { if (context) { XCAH25PassiveRoute(context, SOURCE, @{@"returnedClass":XCAAIClass(result)}); \
        XCARequestConstructionObserveResultV25(self,result,SOURCE,self); } } @catch (__unused NSException *exception) {} return result; \
}
XCA_H25_GETTER(XCAH25WSRData, gH25WSRData, @"WSRURL.data")
XCA_H25_GETTER(XCAH25PMData, gH25PMData, @"WSRURL.xypm_data")
XCA_H25_GETTER(XCAH25WSRRaw, gH25WSRRaw, @"WSRURL.rawURLString")
XCA_H25_GETTER(XCAH25RACJSON, gH25RACJSON, @"WorldSnakeDataRequest.rac_signalForJSONResponse")
#undef XCA_H25_GETTER

static id XCAH25WSRInit(id self __attribute__((ns_consumed)), SEL selector, id request) __attribute__((ns_returns_retained)) {
    NSDictionary *context = nil; @try { context = XCAH25Capture(); } @catch (__unused NSException *exception) {}
    id result = gH25WSRInit ? gH25WSRInit(self, selector, request) : nil;
    @try { if (context) XCAH25PassiveRoute(context, @"WSRURL.initWithUrlRequest:", XCAH25Route(request)); } @catch (__unused NSException *exception) {} return result;
}
static id XCAH25RouterBuild(id self, SEL selector, id request) {
    NSDictionary *context = XCAH25Capture(); id result = gH25RouterBuild ? gH25RouterBuild(self, selector, request) : nil;
    @try { if (context) { XCAH25PassiveRoute(context, @"WorldSnakeRouter.buildURLWithURLRequest:", XCAH25Route(result));
        XCARequestConstructionObserveResultV25(request,result,@"WorldSnakeRouter.buildURLWithURLRequest:",self); } }
    @catch (__unused NSException *exception) {} return result;
}
static id XCAH25SessionData(id self, SEL selector, id request) {
    NSDictionary *context = XCAH25Capture(); id result = gH25SessionData ? gH25SessionData(self, selector, request) : nil;
    @try { if (context) { XCAH25PassiveRoute(context, @"WorldSnakeSession.dataWithURLRequestConvertible:", XCAH25Route(request));
        XCARequestConstructionObserveResultV25(request,result,@"WorldSnakeSession.dataWithURLRequestConvertible:",self); } }
    @catch (__unused NSException *exception) {} return result;
}
static id XCAH25RACJSONKey(id self, SEL selector, id keyPath) {
    NSDictionary *context = XCAH25Capture(); id result = gH25RACJSONKey ? gH25RACJSONKey(self, selector, keyPath) : nil;
    if (context) XCAH25PassiveRoute(context, @"WorldSnakeDataRequest.rac_signalForJSONResponseWithKeyPath:", @{@"keyPathRecorded":@NO, @"returnedClass":XCAAIClass(result)}); return result;
}
static id XCAH25ShipURLRequest(id self, SEL selector, id url, id queries) {
    NSDictionary *context = XCAH25Capture(); id result = gH25ShipURLRequest ? gH25ShipURLRequest(self, selector, url, queries) : nil;
    @try { if (context) { XCAH25PassiveRoute(context, @"XYShipURLSession.p_getURLRequestWithURLString:queries:", XCAH25Route(result));
        XCARequestConstructionObserveResultV25(nil,result,@"XYShipURLSession.p_getURLRequestWithURLString:queries:",self); } }
    @catch (__unused NSException *exception) {} return result;
}
static void XCAH25ShipGet(id self, SEL selector, id url, id queries, void (^success)(id), void (^failure)(id), id retry) {
    NSDictionary *context = XCAH25Capture(); if (gH25ShipGet) gH25ShipGet(self, selector, url, queries, success, failure, retry);
    if (context) XCAH25PassiveRoute(context, @"XYShipURLSession.get:queries:success:failure:retryConfig:", @{@"urlClass":XCAAIClass(url), @"queriesClass":XCAAIClass(queries), @"callbacksForwardedUnchanged":@YES});
}

static void XCAH25InstallHook(XCARuntime *runtime, NSString *className, NSString *selector, const char *encoding, IMP wrapper, IMP *original) {
    Class cls = NSClassFromString(className); Method method = cls ? class_getInstanceMethod(cls, NSSelectorFromString(selector)) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL; BOOL valid = actual && !strcmp(actual, encoding);
    NSString *key = [NSString stringWithFormat:@"-[%@ %@]", className, selector];
    if (valid) XCAEvidenceHook(cls, selector, encoding, wrapper, original, NO, runtime);
    gH25Coverage[key] = @{ @"class":className, @"selector":selector, @"expectedEncoding":[NSString stringWithUTF8String:encoding], @"actualEncoding":actual ? [NSString stringWithUTF8String:actual] : @"missing", @"installed":@(valid && original && *original), @"readOnly":@YES };
}

static void XCAResetHeadlessReadV25(void) {
    if (!NSThread.isMainThread) return;
    @synchronized (gH25Lock) { gH25Run = XCAH25Scenario() ? @{ @"runID":gRuntime.runID ?: @"", @"accountID":gRuntime.runAccountID ?: @"", @"runStart":@(gRuntime.runStart) } : @{}; gH25Counts = [@{ @"operationCount":@0, @"responseCount":@0, @"successfulReadCount":@0, @"nativeRequestInvocationCount":@0, @"nativeSubscriptionInvocationCount":@0, @"errorCount":@0, @"completedCount":@0, @"operationLimitReached":@NO } mutableCopy]; gH25Operations = [NSMutableSet set]; gH25PushKeys = [NSMutableSet set]; gH25LiveOperations = [NSMutableDictionary dictionary]; gH25PendingPush = nil; gH25PendingPushSource = nil; gH25LastTrigger = 0; }
}
static void XCAStopHeadlessReadV25(void) {
    if (!NSThread.isMainThread) return;
    NSArray *live = nil;
    @synchronized (gH25Lock) {
        gH25Run = @{}; live = gH25LiveOperations.allValues.copy;
        [gH25LiveOperations removeAllObjects]; gH25PendingPush = nil; gH25PendingPushSource = nil;
    }
    for (NSDictionary *item in live) {
        id disposable = item[@"disposable"];
        if (XCAH25ABI(disposable, @"dispose", "v16@0:8", NO))
            @try { ((void (*)(id, SEL))objc_msgSend)(disposable, @selector(dispose)); } @catch (__unused NSException *exception) {}
    }
}
static NSDictionary *XCAHeadlessReadDiagnosticsV25(void) {
    @synchronized (gH25Lock) {
        NSMutableDictionary *out = [gH25Counts mutableCopy] ?: [NSMutableDictionary dictionary];
        NSUInteger installed = 0; for (NSDictionary *entry in gH25Coverage.allValues) if ([entry[@"installed"] boolValue]) installed++;
        out[@"mode"] = @"host_current_stack_fresh_read_v25"; out[@"installed"] = @(gH25Installed);
        out[@"activeRun"] = gH25Run ?: @{}; out[@"coverage"] = gH25Coverage.copy ?: @{};
        out[@"installedHookCount"] = @(installed); out[@"readiness"] = XCAH25Readiness();
        out[@"inflightOperationCount"] = @(gH25LiveOperations.count); out[@"pendingPushPresent"] = @(gH25PendingPush != nil);
        out[@"maxOperationsPerRun"] = @4; out[@"freshRequestOnly"] = @YES;
        out[@"activeReadInvoked"] = @([gH25Counts[@"nativeRequestInvocationCount"] unsignedIntegerValue] > 0);
        out[@"requestInvokedByAnalysis"] = out[@"activeReadInvoked"];
        out[@"subscriptionInvokedByAnalysis"] = @([gH25Counts[@"nativeSubscriptionInvocationCount"] unsignedIntegerValue] > 0);
        out[@"fallbackNSURLSession"] = @NO; out[@"signedRequestRetained"] = @NO;
        out[@"headersRecorded"] = @NO; out[@"authRecorded"] = @NO; out[@"pageIndependentIdentityProven"] = @NO;
        return out.copy;
    }
}

static void XCAInstallHeadlessReadV25(XCARuntime *runtime) {
    if (gH25Installed) return;
    gH25Lock = [[NSObject alloc] init]; gH25Coverage = [NSMutableDictionary dictionary]; gH25Counts = [NSMutableDictionary dictionary]; gH25Operations = [NSMutableSet set]; gH25PushKeys = [NSMutableSet set]; gH25LiveOperations = [NSMutableDictionary dictionary];
#define XCA_H25_INSTALL(CLASS, SELECTOR, ENCODING, WRAPPER, ORIGINAL) XCAH25InstallHook(runtime, CLASS, SELECTOR, ENCODING, (IMP)WRAPPER, (IMP *)&ORIGINAL)
    XCA_H25_INSTALL(@"_TtC12XYWorldSnake6WSRURL", @"initWithUrlRequest:", "@24@0:8@16", XCAH25WSRInit, gH25WSRInit);
    XCA_H25_INSTALL(@"_TtC12XYWorldSnake6WSRURL", @"data", "@16@0:8", XCAH25WSRData, gH25WSRData);
    XCA_H25_INSTALL(@"_TtC12XYWorldSnake6WSRURL", @"xypm_data", "@16@0:8", XCAH25PMData, gH25PMData);
    XCA_H25_INSTALL(@"_TtC12XYWorldSnake6WSRURL", @"rawURLString", "@16@0:8", XCAH25WSRRaw, gH25WSRRaw);
    XCA_H25_INSTALL(@"WorldSnakeRouter", @"buildURLWithURLRequest:", "@24@0:8@16", XCAH25RouterBuild, gH25RouterBuild);
    XCA_H25_INSTALL(@"_TtC12XYWorldSnake19XYWorldSnakeSession", @"dataWithURLRequestConvertible:", "@24@0:8@16", XCAH25SessionData, gH25SessionData);
    XCA_H25_INSTALL(@"_TtC12XYWorldSnake21WorldSnakeDataRequest", @"rac_signalForJSONResponse", "@16@0:8", XCAH25RACJSON, gH25RACJSON);
    XCA_H25_INSTALL(@"_TtC12XYWorldSnake21WorldSnakeDataRequest", @"rac_signalForJSONResponseWithKeyPath:", "@24@0:8@16", XCAH25RACJSONKey, gH25RACJSONKey);
    XCA_H25_INSTALL(@"XYShipURLSession", @"p_getURLRequestWithURLString:queries:", "@32@0:8@16@24", XCAH25ShipURLRequest, gH25ShipURLRequest);
    XCA_H25_INSTALL(@"XYShipURLSession", @"get:queries:success:failure:retryConfig:", "v56@0:8@16@24@?32@?40@48", XCAH25ShipGet, gH25ShipGet);
#undef XCA_H25_INSTALL
    gH25Installed = YES; runtime.diag[@"XCA_HEADLESS_READ_V25"] = @YES; runtime.diag[@"V25HeadlessReadHookTargets"] = @(gH25Coverage.count);
}
