/* Compare metadata from live host construction; never copy signed requests. */
typedef id (*XCAQ25Object0IMP)(id, SEL);
typedef void (*XCAQ25ObjectSetterIMP)(id, SEL, id);
static XCAQ25Object0IMP gQ25Router, gQ25Configuration, gQ25Session, gQ25MutableRequest, gQ25Request;
static XCAQ25ObjectSetterIMP gQ25SetRouter;
static NSObject *gQ25Lock;
static NSMutableDictionary *gQ25Coverage, *gQ25Counts;
static NSMutableArray *gQ25Stages, *gQ25Requests, *gQ25Responses;
static NSDictionary *gQ25Run;
static __weak id gQ25CurrentRouter;
static NSString *gQ25RouterAccount;
static __thread NSUInteger gQ25Depth;

static NSString *XCAQ25Class(id value) { return value ? NSStringFromClass(object_getClass(value)) ?: @"unknown" : @"nil"; }
static BOOL XCAQ25Current(NSDictionary *capture) {
    return NSThread.isMainThread && XCAActive(gRuntime) && gRuntime.backendArrivalAnalysisEnabled &&
        [capture[@"runID"] isEqual:gRuntime.runID] && [capture[@"runID"] isEqual:gQ25Run[@"runID"]] &&
        [capture[@"accountID"] isEqual:gRuntime.runAccountID] && [capture[@"accountID"] isEqual:XCAAccountID()] &&
        [capture[@"capturedAt"] doubleValue] >= gRuntime.runStart;
}
static NSDictionary *XCAQ25Capture(void) {
    if (gQ25Depth || !gRuntime.backendArrivalAnalysisEnabled || gRuntime.probing) return nil;
    NSDictionary *scope = NSThread.currentThread.threadDictionary[@"XCAHeadlessReadOperationV24"];
    BOOL probe = [scope[@"runID"] isEqual:gRuntime.runID] && [scope[@"accountID"] isEqual:gRuntime.runAccountID] &&
        [scope[@"operationID"] length] > 0;
    return @{ @"runID":gRuntime.runID ?: @"", @"accountID":gRuntime.runAccountID ?: @"",
        @"capturedAt":@(NSDate.date.timeIntervalSince1970), @"pluginReadProbe":@(probe),
        @"operationID":probe ? scope[@"operationID"] : @"", @"originPage":NSThread.isMainThread ?
            (NSStringFromClass(XCATopController().class) ?: @"unknown") : @"off_main_origin_unknown" };
}
static NSDictionary *XCAQ25RequestShape(id value) {
    if (![value isKindOfClass:NSURLRequest.class]) return @{};
    NSURLRequest *request = value;
    NSURLComponents *url = [NSURLComponents componentsWithURL:request.URL resolvingAgainstBaseURL:NO];
    BOOL matches = [url.host.lowercaseString isEqual:@"edith.xiaohongshu.com"] &&
        [url.path isEqual:@"/api/sns/v3/message/you/mentions"] && [request.HTTPMethod.uppercaseString isEqual:@"GET"];
    if (!matches) return @{ @"allowlistedRoute":@NO, @"unrelatedRequestRecorded":@NO };
    NSMutableDictionary *presence = [NSMutableDictionary dictionary];
    NSMutableArray *headerFields = [NSMutableArray array];
    for (NSString *name in @[@"Authorization",@"Cookie",@"shield",@"x-s",@"x-s-common",@"x-t",@"x-mini-s1",
        @"xy-common-params",@"xy-platform-info",@"User-Agent",@"Referer",@"x-gateway-session"])
        presence[name.lowercaseString] = @([request valueForHTTPHeaderField:name].length > 0);
    for (NSString *name in presence)
        [headerFields addObject:@{ @"field":name, @"present":presence[name], @"valueRecorded":@NO }];
    NSMutableArray *keys = [NSMutableArray array]; NSNumber *size = nil; NSUInteger sizeCount = 0;
    for (NSURLQueryItem *item in url.queryItems) {
        if (keys.count < 32 && item.name.length <= 64) [keys addObject:item.name];
        if ([item.name isEqual:@"size"]) {
            sizeCount++;
            if (item.value.length && item.value.length <= 2 &&
                [item.value rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet].location == NSNotFound &&
                item.value.integerValue >= 1 && item.value.integerValue <= 50) size = @(item.value.integerValue);
        }
    }
    NSMutableDictionary *result = [@{ @"allowlistedRoute":@YES, @"method":@"GET", @"host":url.host.lowercaseString,
        @"path":url.path, @"queryKeyNames":keys.copy, @"knownHeaderPresence":presence.copy,
        @"headerFieldPresence":headerFields.copy,
        @"explicitRequestHeaderCount":@(request.allHTTPHeaderFields.count), @"bodyPresent":@(request.HTTPBody.length > 0 || request.HTTPBodyStream != nil),
        @"headerValuesRecorded":@NO, @"queryValuesRecorded":@NO, @"signedRequestRetained":@NO,
        @"cookieHandlingEnabled":@(request.HTTPShouldHandleCookies), @"transportHeadersNotObserved":@YES } mutableCopy];
    if (sizeCount == 1 && size) result[@"publicSize"] = size;
    return result.copy;
}
static id XCAQ25Object(id object, NSString *selector) {
    Method method = object ? class_getInstanceMethod(object_getClass(object), NSSelectorFromString(selector)) : NULL;
    const char *abi = method ? method_getTypeEncoding(method) : NULL;
    if (!abi || strcmp(abi,"@16@0:8")) return nil;
    @try { return ((id (*)(id,SEL))objc_msgSend)(object,NSSelectorFromString(selector)); }
    @catch (__unused NSException *exception) { return nil; }
}
static void XCARequestConstructionObserveResultV33(id input, id result, NSString *source, id owner) {
    @try {
        NSDictionary *capture = XCAQ25Capture(); if (!capture) return;
        NSDictionary *inputShape = XCAQ25RequestShape(input), *resultShape = XCAQ25RequestShape(result);
        NSString *ownerClass = XCAQ25Class(owner), *inputClass = XCAQ25Class(input), *resultClass = XCAQ25Class(result);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!XCAQ25Current(capture)) return;
            @synchronized (gQ25Lock) {
                NSUInteger count = [gQ25Counts[source] unsignedIntegerValue];
                if (count >= 12 || gQ25Stages.count >= 192) return;
                gQ25Counts[source] = @(count + 1);
                NSMutableDictionary *detail = [capture mutableCopy];
                detail[@"eventSource"] = source; detail[@"ownerClass"] = ownerClass;
                detail[@"inputClass"] = inputClass; detail[@"resultClass"] = resultClass;
                if (inputShape.count) detail[@"inputRequestShape"] = inputShape;
                if (resultShape.count) detail[@"resultRequestShape"] = resultShape;
                detail[@"diagnosticOnly"] = @YES; detail[@"requestInvokedByObserver"] = @NO;
                detail[@"navigationByAnalysis"] = @NO; detail[@"businessActionsEnabled"] = @NO;
                gQ25Depth++;
                @try {
                    Class ws = NSClassFromString(@"_TtC12XYWorldSnake5WSURL");
                    Class routerClass = NSClassFromString(@"WorldSnakeRouter");
                    NSDictionary *ownerShape = ws && [owner isKindOfClass:ws] ?
                        XCAQ25RequestShape(XCAQ25Object(owner,@"asMutableURLRequest")) : @{};
                    if ([ownerShape[@"allowlistedRoute"] boolValue]) detail[@"ownerRequestShape"] = ownerShape;
                    id candidate = ws && [owner isKindOfClass:ws] ? XCAQ25Object(owner,@"router") : nil;
                    if (!candidate && routerClass && [owner isKindOfClass:routerClass]) candidate = owner;
                    if (candidate && routerClass && [candidate isKindOfClass:routerClass]) {
                        detail[@"routerClass"] = XCAQ25Class(candidate);
                        detail[@"sessionClass"] = XCAQ25Class(XCAQ25Object(candidate,@"session"));
                        detail[@"configurationClass"] = XCAQ25Class(XCAQ25Object(candidate,@"configurationItem"));
                        if (![capture[@"pluginReadProbe"] boolValue] &&
                            ([inputShape[@"allowlistedRoute"] boolValue] || [resultShape[@"allowlistedRoute"] boolValue] ||
                             [ownerShape[@"allowlistedRoute"] boolValue])) {
                            gQ25CurrentRouter = candidate; gQ25RouterAccount = capture[@"accountID"];
                            detail[@"weakCurrentRouterObserved"] = @YES;
                        }
                    }
                } @catch (__unused NSException *exception) {}
                @finally { gQ25Depth--; }
                [gQ25Stages addObject:detail.copy];
                [XCAStore.shared appendEvent:@"backend_request_construction_stage" detail:detail.copy];
            }
        });
    } @catch (__unused NSException *exception) {}
}
static void XCARequestConstructionObserveNetworkV33(NSDictionary *capture) {
    if (![capture isKindOfClass:NSDictionary.class]) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!XCAQ25Current(capture)) return;
        @synchronized (gQ25Lock) {
            if (gQ25Requests.count >= 128) return;
            [gQ25Requests addObject:capture.copy];
            [XCAStore.shared appendEvent:@"backend_request_construction_network" detail:capture];
        }
    });
}
static void XCARequestConstructionObserveResponseV33(NSDictionary *payload, NSDictionary *capture) {
    if (!XCAQ25Current(capture) || ![capture[@"request"][@"path"] isEqual:@"/api/sns/v3/message/you/mentions"]) return;
    @synchronized (gQ25Lock) {
        if (gQ25Responses.count >= 128) return;
        NSMutableDictionary *row = [capture mutableCopy]; [row removeObjectForKey:@"redactedPayload"];
        row[@"serverSuccess"] = payload[@"success"] ?: NSNull.null; row[@"serverCode"] = payload[@"code"] ?: NSNull.null;
        row[@"sanitizedServerMessages"] = payload[@"sanitizedServerMessages"] ?: @{};
        [gQ25Responses addObject:row.copy];
        [XCAStore.shared appendEvent:@"backend_request_construction_response" detail:row.copy];
    }
}
static void XCAResetRequestConstructionV33(void) {
    if (!NSThread.isMainThread) return;
    @synchronized (gQ25Lock) {
        gQ25Run = @{ @"runID":gRuntime.runID ?: @"", @"accountID":gRuntime.runAccountID ?: @"" };
        gQ25Counts = [NSMutableDictionary dictionary]; gQ25Stages = [NSMutableArray array];
        gQ25Requests = [NSMutableArray array]; gQ25Responses = [NSMutableArray array];
        gQ25CurrentRouter = nil; gQ25RouterAccount = nil;
    }
}
static void XCAStopRequestConstructionV33(void) {
    @synchronized (gQ25Lock) { gQ25Run = @{}; gQ25CurrentRouter = nil; gQ25RouterAccount = nil; }
}
static NSDictionary *XCARequestConstructionDiagnosticsV33(void) {
    @synchronized (gQ25Lock) {
        return @{ @"mode":@"XCA_REQUEST_CONSTRUCTION_V33", @"coverage":gQ25Coverage.copy ?: @{},
            @"sourceCounts":gQ25Counts.copy ?: @{}, @"stages":gQ25Stages.copy ?: @[],
            @"requests":gQ25Requests.copy ?: @[], @"responses":gQ25Responses.copy ?: @[],
            @"weakRouterAvailable":@(gQ25CurrentRouter != nil), @"maxStages":@192, @"maxRequests":@128,
            @"headerValuesRecorded":@NO, @"signedRequestRetained":@NO, @"requestInvokedByObserver":@NO };
    }
}
#define XCA_Q25_GETTER(NAME, ORIGINAL, SOURCE) \
static id NAME(id self,SEL selector) { \
    id result = ORIGINAL ? ORIGINAL(self,selector) : nil; \
    @try { XCARequestConstructionObserveResultV33(nil,result,SOURCE,self); } @catch (__unused NSException *exception) {} \
    return result; \
}
XCA_Q25_GETTER(XCAQ25Router,gQ25Router,@"WSRURL.router")
XCA_Q25_GETTER(XCAQ25Configuration,gQ25Configuration,@"WorldSnakeRouter.configurationItem")
XCA_Q25_GETTER(XCAQ25Session,gQ25Session,@"WorldSnakeRouter.session")
XCA_Q25_GETTER(XCAQ25MutableRequest,gQ25MutableRequest,@"WSURL.asMutableURLRequest")
XCA_Q25_GETTER(XCAQ25Request,gQ25Request,@"WSURL.urlRequest")
#undef XCA_Q25_GETTER
static void XCAQ25SetRouter(id self,SEL selector,id value) {
    if (gQ25SetRouter) gQ25SetRouter(self,selector,value);
    @try { XCARequestConstructionObserveResultV33(nil,value,@"WSRURL.setRouter:",self); } @catch (__unused NSException *exception) {}
}
static void XCAInstallRequestConstructionV33(XCARuntime *runtime) {
    if (gQ25Lock) return;
    gQ25Lock = [NSObject new]; gQ25Coverage = [NSMutableDictionary dictionary];
#define XCA_Q25_INSTALL(CLASS, SELECTOR, ABI, WRAPPER, ORIGINAL) \
    do { Class cls=NSClassFromString(CLASS); Method m=cls?class_getInstanceMethod(cls,NSSelectorFromString(SELECTOR)):NULL; \
        const char *actual=m?method_getTypeEncoding(m):NULL; \
        if (actual && !strcmp(actual,ABI)) XCAEvidenceHook(cls,SELECTOR,ABI,(IMP)WRAPPER,(IMP*)&ORIGINAL,NO,runtime); \
        gQ25Coverage[[CLASS stringByAppendingFormat:@".%@",SELECTOR]]=@{ @"installed":@(ORIGINAL!=NULL), \
            @"expectedABI":@ABI, @"actualABI":actual?[NSString stringWithUTF8String:actual]:@"missing" }; \
    } while(0)
    XCA_Q25_INSTALL(@"_TtC12XYWorldSnake6WSRURL",@"router","@16@0:8",XCAQ25Router,gQ25Router);
    XCA_Q25_INSTALL(@"_TtC12XYWorldSnake6WSRURL",@"setRouter:","v24@0:8@16",XCAQ25SetRouter,gQ25SetRouter);
    XCA_Q25_INSTALL(@"WorldSnakeRouter",@"configurationItem","@16@0:8",XCAQ25Configuration,gQ25Configuration);
    XCA_Q25_INSTALL(@"WorldSnakeRouter",@"session","@16@0:8",XCAQ25Session,gQ25Session);
    XCA_Q25_INSTALL(@"_TtC12XYWorldSnake5WSURL",@"asMutableURLRequest","@16@0:8",XCAQ25MutableRequest,gQ25MutableRequest);
    XCA_Q25_INSTALL(@"_TtC12XYWorldSnake5WSURL",@"urlRequest","@16@0:8",XCAQ25Request,gQ25Request);
#undef XCA_Q25_INSTALL
}
