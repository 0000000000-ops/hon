/* Read factories are correlated only with subscriptions the host already
 * makes. No request, subscription, transform or model constructor is called. */
typedef id (*XCAR22SubscribeIMP)(id, SEL, void (^)(id), void (^)(NSError *), void (^)(void));
typedef id (*XCAR22Obj1ReturnIMP)(id, SEL, id);
typedef id (*XCAR22BoxFactoryIMP)(id, SEL, NSInteger, NSInteger, id);
static XCAR22SubscribeIMP gR22Subscribe;
static XCAR22Obj1ReturnIMP gR22Map, gR22FlattenMap, gR22DeliverOn;
static XCAR22Obj1ReturnIMP gR22AgentBuild, gR22AgentCell;
static XCAR22BoxFactoryIMP gR22MessageBoxFactory;
static XCAAIObj1VoidIMP gR22ResponseComments, gR22ResponseContent, gR22ResponsePage, gR22ResponseCursor;
static XCAAIObj1VoidIMP gR22IntentComments, gR22IntentPage, gR22FocusRoot, gR22FocusSub, gR22ListItems;
static NSMapTable *gR22Signals;
static NSMutableDictionary *gR22CallbackCounts;
static NSMutableDictionary *gR22Diagnostics;
static NSDictionary *gR22Run;
static BOOL gR22Installed;

static NSArray *XCAR22ApprovedSources(void) {
    return @[@"XYPHMessageAPIRouter.fetchMessageCommentWithParams:",
        @"XYPHMessageNotificationViewModel.createApiWithParams:",
        @"XYPHMessageAPIRouter.notificationMessageForType:parameters:",
        @"XYPHMessageAPIRouter.fetchMessageWithNotificationType:param:",
        @"XYPHMessageAPIRouter.fetchMessageBoxList:num:startId:"];
}

static void XCAResetReadResponseV22(void) {
    if (!NSThread.isMainThread) return;
    @synchronized (gR22Signals) {
        [gR22Signals removeAllObjects];
        gR22CallbackCounts = [NSMutableDictionary dictionary];
        gR22Run = XCAAICapture() ?: @{};
        gR22Diagnostics = [@{ @"mode":@"host_read_factory_subscription_observation_v22",
            @"requestCount":@0, @"responseCount":@0, @"errorCount":@0, @"completedCount":@0,
            @"existingSubscriptionCount":@0, @"derivedSignalCount":@0, @"typedModelCount":@0,
            @"observationLimitReached":@NO } mutableCopy];
    }
}

static void XCAStopReadResponseV22(void) {
    if (!NSThread.isMainThread) return;
    @synchronized (gR22Signals) {
        [gR22Signals removeAllObjects]; [gR22CallbackCounts removeAllObjects]; gR22Run = @{};
    }
}

static NSDictionary *XCAReadResponseDiagnosticsV22(void) {
    @synchronized (gR22Signals) {
        NSMutableDictionary *out = [gR22Diagnostics mutableCopy] ?: [NSMutableDictionary dictionary];
        out[@"installed"] = @(gR22Installed);
        out[@"activeRun"] = gR22Run ?: @{};
        out[@"trackedWeakSignalCount"] = @(gR22Signals.count);
        out[@"approvedFactorySources"] = XCAR22ApprovedSources();
        out[@"factorySignalCapacity"] = @128;
        out[@"maxCallbacksPerOperation"] = @64;
        out[@"requestInvokedByAnalysis"] = @NO;
        out[@"subscriptionInvokedByAnalysis"] = @NO;
        out[@"transformInvokedByAnalysis"] = @NO;
        out[@"requestIdentityJoinedIntoResponse"] = @NO;
        out[@"responseReadSemanticsVerified"] = @NO;
        return out.copy;
    }
}

static void XCAR22Observe(NSDictionary *context, id host, id value, NSString *source,
                        NSString *kind, NSString *counter, NSDictionary *extra) {
    if (!context) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!XCAAICurrent(context)) return;
        @synchronized (gR22Signals) {
            if (![gR22Run[@"runID"] isEqual:context[@"runID"]]) return;
            gR22Diagnostics[counter] = @([gR22Diagnostics[counter] unsignedIntegerValue] + 1);
        }
        NSMutableDictionary *detail = [extra mutableCopy] ?: [NSMutableDictionary dictionary];
        detail[@"pathFamily"] = @"native_read_response";
        detail[@"readSemanticsVerified"] = @NO;
        detail[@"requestIdentityJoinedIntoResponse"] = @NO;
        detail[@"responseIdentitySource"] = @"returned_payload_only";
        XCAAIObserve(context, host, value, source, kind, detail.copy);
    });
}

static NSDictionary *XCAR22SignalContext(id signal) {
    if (!signal || !gRuntime.backendArrivalAnalysisEnabled) return nil;
    @synchronized (gR22Signals) {
        NSDictionary *context = [gR22Signals objectForKey:signal];
        if (![context[@"runID"] isEqual:gRuntime.runID] ||
            ![context[@"accountID"] isEqual:gRuntime.runAccountID] ||
            [context[@"capturedAt"] doubleValue] < gRuntime.runStart) return nil;
        return context;
    }
}

static void XCARegisterReadSignalV22(id signal, NSString *source, NSDictionary *capturedContext, id params) {
    @try {
    Class cls = NSClassFromString(@"RACSignal");
    if (!signal || !cls || ![signal isKindOfClass:cls] || !capturedContext ||
        ![XCAR22ApprovedSources() containsObject:source] || !gRuntime.backendArrivalAnalysisEnabled ||
        ![capturedContext[@"runID"] isEqual:gRuntime.runID] ||
        ![capturedContext[@"accountID"] isEqual:gRuntime.runAccountID] ||
        [capturedContext[@"capturedAt"] doubleValue] < gRuntime.runStart) return;
    NSDictionary *context;
    @synchronized (gR22Signals) {
        if (![gR22Run[@"runID"] isEqual:capturedContext[@"runID"]]) return;
        NSDictionary *existing = [gR22Signals objectForKey:signal];
        if (existing) return;
        if (gR22Signals.count >= 128) { gR22Diagnostics[@"observationLimitReached"] = @YES; return; }
        NSMutableDictionary *scoped = [capturedContext mutableCopy];
        scoped[@"operationID"] = NSUUID.UUID.UUIDString;
        scoped[@"factorySource"] = source;
        scoped[@"derivationSources"] = @[];
        NSUInteger budget = 160;
        id shape = ([params isKindOfClass:NSDictionary.class] || [params isKindOfClass:NSArray.class]) ?
            XCAAIEventShape(params, 0, &budget) : @{ @"class":XCAAIClass(params) };
        scoped[@"requestParamsSnapshot"] = XCAPayloadV9Snapshot(shape ?: @{});
        context = scoped.copy;
        [gR22Signals setObject:context forKey:signal];
    }
    XCAR22Observe(context, nil, nil, source, @"backend_native_read_factory_registered", @"requestCount",
        @{ @"operationID":context[@"operationID"], @"factorySource":source,
            @"returnedClass":XCAAIClass(signal), @"requestParamsSnapshot":context[@"requestParamsSnapshot"],
            @"factoryInvokedByHost":@YES });
    } @catch (__unused NSException *exception) {}
}

static void XCAR22Propagate(id input, id result, NSString *source) {
    @try {
    NSDictionary *context = XCAR22SignalContext(input);
    Class cls = NSClassFromString(@"RACSignal");
    if (!context || !result || !cls || ![result isKindOfClass:cls] || result == input) return;
    @synchronized (gR22Signals) {
        if (![gR22Run[@"runID"] isEqual:context[@"runID"]]) return;
        NSDictionary *existing = [gR22Signals objectForKey:result];
        if (existing) return;
        if (gR22Signals.count >= 128) { gR22Diagnostics[@"observationLimitReached"] = @YES; return; }
        NSMutableDictionary *derived = [context mutableCopy];
        NSArray *previous = context[@"derivationSources"] ?: @[];
        if (previous.count < 8) derived[@"derivationSources"] = [previous arrayByAddingObject:source];
        [gR22Signals setObject:derived.copy forKey:result];
        gR22Diagnostics[@"derivedSignalCount"] = @([gR22Diagnostics[@"derivedSignalCount"] unsignedIntegerValue] + 1);
    }
    } @catch (__unused NSException *exception) {}
}

static void XCAR22Callback(NSDictionary *operation, id value, NSString *event) {
    if (!operation) return;
    NSString *operationID = operation[@"operationID"];
    @synchronized (gR22Signals) {
        if (![gR22Run[@"runID"] isEqual:operation[@"runID"]]) return;
        NSUInteger count = [gR22CallbackCounts[operationID] unsignedIntegerValue];
        if (count >= 64) { gR22Diagnostics[@"observationLimitReached"] = @YES; return; }
        gR22CallbackCounts[operationID] = @(count + 1);
    }
    NSMutableDictionary *context = [operation mutableCopy];
    context[@"capturedAt"] = @(NSDate.date.timeIntervalSince1970);
    NSMutableDictionary *extra = [@{ @"operationID":operationID ?: @"",
        @"factorySource":operation[@"factorySource"] ?: @"", @"signalEvent":event,
        @"derivationSources":operation[@"derivationSources"] ?: @[],
        @"existingHostSubscription":@YES, @"callbackForwardedOnce":@YES,
        @"requestParamsSnapshot":operation[@"requestParamsSnapshot"] ?: @{} } mutableCopy];
    NSString *counter = [event isEqual:@"next"] ? @"responseCount" : ([event isEqual:@"error"] ? @"errorCount" : @"completedCount");
    if ([event isEqual:@"next"]) XCAListCalibrationExternalV23(context.copy, nil, value,
        [NSString stringWithFormat:@"%@/host_signal_next", operation[@"factorySource"] ?: @"read_factory"],
        @"responseCount", extra.copy);
    if ([event isEqual:@"error"]) extra[@"error"] = XCAErrorSnapshot(value);
    XCAR22Observe(context.copy, nil, [event isEqual:@"next"] ? value : nil,
        [NSString stringWithFormat:@"%@/host_signal_%@", operation[@"factorySource"] ?: @"read_factory", event],
        @"backend_native_read_signal_response", counter, extra.copy);
}

static id XCAR22Subscribe(id self, SEL selector, void (^next)(id), void (^error)(NSError *), void (^completed)(void)) {
    NSDictionary *context = nil;
    @try { context = XCAR22SignalContext(self); }
    @catch (__unused NSException *exception) {}
    if (!context) return gR22Subscribe ? gR22Subscribe(self, selector, next, error, completed) : nil;
    void (^observedNext)(id) = nil;
    void (^observedError)(NSError *) = nil;
    void (^observedCompleted)(void) = nil;
    if (next) observedNext = ^(id value) {
        @try { XCAR22Callback(context, value, @"next"); }
        @catch (__unused NSException *exception) {}
        next(value);
    };
    if (error) observedError = ^(NSError *value) {
        @try { XCAR22Callback(context, value, @"error"); }
        @catch (__unused NSException *exception) {}
        error(value);
    };
    if (completed) observedCompleted = ^{
        @try { XCAR22Callback(context, nil, @"completed"); }
        @catch (__unused NSException *exception) {}
        completed();
    };
    @try { XCAR22Observe(context, nil, nil, @"RACSignal.subscribeNext:error:completed:",
        @"backend_native_existing_read_subscription", @"existingSubscriptionCount",
        @{ @"operationID":context[@"operationID"] ?: @"", @"factorySource":context[@"factorySource"] ?: @"",
            @"originalNextPresent":@(next != nil), @"originalErrorPresent":@(error != nil),
            @"originalCompletedPresent":@(completed != nil), @"nilCallbacksPreserved":@YES }); }
    @catch (__unused NSException *exception) {}
    return gR22Subscribe ? gR22Subscribe(self, selector, observedNext, observedError, observedCompleted) : nil;
}

#define XCA_R22_DERIVE(NAME, ORIGINAL, SOURCE) \
static id NAME(id self, SEL selector, id argument) { \
    id result = ORIGINAL ? ORIGINAL(self, selector, argument) : nil; \
    XCAR22Propagate(self, result, SOURCE); return result; \
}
XCA_R22_DERIVE(XCAR22Map, gR22Map, @"RACStream.map:")
XCA_R22_DERIVE(XCAR22FlattenMap, gR22FlattenMap, @"RACStream.flattenMap:")
XCA_R22_DERIVE(XCAR22DeliverOn, gR22DeliverOn, @"RACSignal.deliverOn:")
#undef XCA_R22_DERIVE

#define XCA_R22_SETTER(NAME, ORIGINAL, SOURCE) \
static void NAME(id self, SEL selector, id value) { \
    NSDictionary *context = nil; \
    @try { context = XCAAICapture(); } @catch (__unused NSException *exception) {} \
    if (ORIGINAL) ORIGINAL(self, selector, value); \
    @try { XCAR22Observe(context, self, value, SOURCE, @"backend_native_typed_read_response", @"typedModelCount", @{ @"typedModelProvenance":@"host_response_model_setter", @"relationSemanticsVerified":@NO }); } \
    @catch (__unused NSException *exception) {} \
}
XCA_R22_SETTER(XCAR22ResponseComments, gR22ResponseComments, @"NoteCommentResponseModel.setComments:")
XCA_R22_SETTER(XCAR22ResponseContent, gR22ResponseContent, @"NoteCommentResponseModel.setContainerContent:")
XCA_R22_SETTER(XCAR22ResponsePage, gR22ResponsePage, @"NoteCommentResponseModel.setPageContext:")
XCA_R22_SETTER(XCAR22ResponseCursor, gR22ResponseCursor, @"NoteCommentResponseModel.setCursor:")
XCA_R22_SETTER(XCAR22IntentComments, gR22IntentComments, @"NoteCommentIntentResponseModel.setComments:")
XCA_R22_SETTER(XCAR22IntentPage, gR22IntentPage, @"NoteCommentIntentResponseModel.setPageContext:")
XCA_R22_SETTER(XCAR22FocusRoot, gR22FocusRoot, @"NoteCommentFocusResponseModel.setRootComment:")
XCA_R22_SETTER(XCAR22FocusSub, gR22FocusSub, @"NoteCommentFocusResponseModel.setSubComments:")
XCA_R22_SETTER(XCAR22ListItems, gR22ListItems, @"XYCommentListResponse.setItems:")
#undef XCA_R22_SETTER

#define XCA_R22_TRANSFORM(NAME, ORIGINAL, SOURCE) \
static id NAME(id self, SEL selector, id value) { \
    NSDictionary *context = nil; \
    @try { context = XCAAICapture(); } @catch (__unused NSException *exception) {} \
    id result = ORIGINAL ? ORIGINAL(self, selector, value) : nil; \
    @try { XCAR22Observe(context, nil, result, SOURCE, @"backend_native_typed_read_response", @"typedModelCount", @{ @"inputClass":XCAAIClass(value), @"typedModelProvenance":@"host_model_transform_return" }); } \
    @catch (__unused NSException *exception) {} \
    return result; \
}
XCA_R22_TRANSFORM(XCAR22AgentBuild, gR22AgentBuild, @"CommentAgentDataSource.buildDataFrom:")
XCA_R22_TRANSFORM(XCAR22AgentCell, gR22AgentCell, @"CommentAgentDataSource.createCellVMFrom:")
#undef XCA_R22_TRANSFORM

static id XCAR22MessageBoxFactory(id self, SEL selector, NSInteger type, NSInteger number, id startID) {
    NSDictionary *context = nil;
    @try { context = XCAAICapture(); } @catch (__unused NSException *exception) {}
    id result = gR22MessageBoxFactory ? gR22MessageBoxFactory(self, selector, type, number, startID) : nil;
    @try {
    NSDictionary *params = @{ @"type":@(type), @"number":@(number), @"startIDClass":XCAAIClass(startID) };
    XCARegisterReadSignalV22(result, @"XYPHMessageAPIRouter.fetchMessageBoxList:num:startId:", context, params);
    XCAR22Observe(context, nil, nil, @"XYPHMessageAPIRouter.fetchMessageBoxList:num:startId:",
        @"backend_native_read_factory_observed", @"typedModelCount", @{ @"returnedClass":XCAAIClass(result), @"nativeType":@(type), @"requestedCount":@(number), @"typeMeaningVerified":@NO });
    } @catch (__unused NSException *exception) {}
    return result;
}

static void XCAInstallReadResponseV22(XCARuntime *runtime) {
    if (!gR22Signals) gR22Signals = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality valueOptions:NSPointerFunctionsStrongMemory];
#define XCA_R22_INSTALL(CLASS, SELECTOR, ENCODING, WRAPPER, ORIGINAL, CLASSMETHOD) \
    XCAEvidenceHook(NSClassFromString(CLASS), SELECTOR, ENCODING, (IMP)WRAPPER, (IMP *)&ORIGINAL, CLASSMETHOD, runtime)
    XCA_R22_INSTALL(@"RACSignal", @"subscribeNext:error:completed:", "@40@0:8@?16@?24@?32", XCAR22Subscribe, gR22Subscribe, NO);
    XCA_R22_INSTALL(@"RACStream", @"map:", "@24@0:8@?16", XCAR22Map, gR22Map, NO);
    XCA_R22_INSTALL(@"RACStream", @"flattenMap:", "@24@0:8@?16", XCAR22FlattenMap, gR22FlattenMap, NO);
    XCA_R22_INSTALL(@"RACSignal", @"deliverOn:", "@24@0:8@16", XCAR22DeliverOn, gR22DeliverOn, NO);
    XCA_R22_INSTALL(@"_TtC11XYNoteBasic24NoteCommentResponseModel", @"setComments:", "v24@0:8@16", XCAR22ResponseComments, gR22ResponseComments, NO);
    XCA_R22_INSTALL(@"_TtC11XYNoteBasic24NoteCommentResponseModel", @"setContainerContent:", "v24@0:8@16", XCAR22ResponseContent, gR22ResponseContent, NO);
    XCA_R22_INSTALL(@"_TtC11XYNoteBasic24NoteCommentResponseModel", @"setPageContext:", "v24@0:8@16", XCAR22ResponsePage, gR22ResponsePage, NO);
    XCA_R22_INSTALL(@"_TtC11XYNoteBasic24NoteCommentResponseModel", @"setCursor:", "v24@0:8@16", XCAR22ResponseCursor, gR22ResponseCursor, NO);
    XCA_R22_INSTALL(@"_TtC11XYNoteBasic30NoteCommentIntentResponseModel", @"setComments:", "v24@0:8@16", XCAR22IntentComments, gR22IntentComments, NO);
    XCA_R22_INSTALL(@"_TtC11XYNoteBasic30NoteCommentIntentResponseModel", @"setPageContext:", "v24@0:8@16", XCAR22IntentPage, gR22IntentPage, NO);
    XCA_R22_INSTALL(@"_TtC11XYNoteBasic29NoteCommentFocusResponseModel", @"setRootComment:", "v24@0:8@16", XCAR22FocusRoot, gR22FocusRoot, NO);
    XCA_R22_INSTALL(@"_TtC11XYNoteBasic29NoteCommentFocusResponseModel", @"setSubComments:", "v24@0:8@16", XCAR22FocusSub, gR22FocusSub, NO);
    XCA_R22_INSTALL(@"_TtC12XYNoteModels21XYCommentListResponse", @"setItems:", "v24@0:8@16", XCAR22ListItems, gR22ListItems, NO);
    XCA_R22_INSTALL(@"_TtC12XYNoteModule22CommentAgentDataSource", @"buildDataFrom:", "@24@0:8@16", XCAR22AgentBuild, gR22AgentBuild, NO);
    XCA_R22_INSTALL(@"_TtC12XYNoteModule22CommentAgentDataSource", @"createCellVMFrom:", "@24@0:8@16", XCAR22AgentCell, gR22AgentCell, NO);
    XCA_R22_INSTALL(@"XYPHMessageAPIRouter", @"fetchMessageBoxList:num:startId:", "@40@0:8q16q24@32", XCAR22MessageBoxFactory, gR22MessageBoxFactory, YES);
#undef XCA_R22_INSTALL
    gR22Installed = YES;
    runtime.diag[@"XCA_READ_RESPONSE_CORRELATION_V22"] = @YES;
    runtime.diag[@"V22ReadResponseHookTargets"] = @16;
    runtime.diag[@"V22ReadResponseObservationMode"] = @"existing_host_read_signal_subscriptions_and_typed_response_models";
}
