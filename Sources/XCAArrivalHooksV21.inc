/* Broaden passive observation of calls made by the host. Callback arguments
 * remain untouched; reads, requests and cache updates are never initiated here. */
typedef id (*XCAAI21ReturnObj2IMP)(id, SEL, id, id);
typedef id (*XCAAI21ReturnObj3IMP)(id, SEL, id, id, id);
typedef id (*XCAAI21ReturnIntObjIMP)(id, SEL, NSInteger, id);
typedef BOOL (*XCAAI21BoolObjIMP)(id, SEL, id);
typedef void (*XCAAI21ObjIntVoidIMP)(id, SEL, id, NSInteger);
typedef void (*XCAAI21BoolBlocksVoidIMP)(id, SEL, BOOL, id, id);
typedef void (*XCAAI21ObjBoolVoidIMP)(id, SEL, id, BOOL);

static XCAAIObj1VoidIMP gAI21ShowIM, gAI21ShowHey, gAI21CustomService;
static XCAAI21BoolObjIMP gAI21ShowNotification, gAI21Emit;
static XCAAI21ObjIntVoidIMP gAI21Covered;
static XCAAIReturnObj1IMP gAI21PushURL;
static XCAAI21BoolBlocksVoidIMP gAI21LoadData, gAI21LoadNewData;
static XCAAIReturnObj0IMP gAI21DataArray, gAI21Cursor;
static XCAAI21ReturnObj2IMP gAI21NotificationFactory;
static XCAAI21ReturnIntObjIMP gAI21TypedFactory;
static XCAAIObj1VoidIMP gAI21CachedEvents, gAI21DealIM;
static XCAAIReturnObj1IMP gAI21SafeDictionary;
static XCAAIObj3VoidIMP gAI21RealTimeUpdates;
static XCAAIReturnObj0IMP gAI21DBCenter;
static XCAAIReturnObj1IMP gAI21DBUUID, gAI21DBLatest;
static XCAAI21ReturnObj2IMP gAI21DBMessage;
static XCAAI21ReturnObj3IMP gAI21DBContent;
static XCAAIReturnObj0IMP gAI21SortedChats;
static XCAAIReturnObj1IMP gAI21FilterMessages;
static XCAAIObj1VoidIMP gAI21SaveMessages, gAI21UpdateMessages, gAI21UpdateChat;
static XCAAIObj2VoidIMP gAI21PreloadPush;
static XCAAI21ObjBoolVoidIMP gAI21CacheSort;
static XCAAIObj1VoidIMP gAI21InsertReceiving;

static NSString *gAI21ObservationRun;
static NSMutableDictionary<NSString *, NSNumber *> *gAI21ObservationCounts;
static NSUInteger gAI21ObservationTotal;

static void XCAAI21Observe(NSDictionary *context, id host, id payload, NSString *source,
                          NSString *family, NSString *kind, NSDictionary *extra) {
    if (!context) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!XCAAICurrent(context)) return;
        if (![gAI21ObservationRun isEqual:context[@"runID"]]) {
            gAI21ObservationRun = [context[@"runID"] copy];
            gAI21ObservationCounts = [NSMutableDictionary dictionary];
            gAI21ObservationTotal = 0;
        }
        NSUInteger count = [gAI21ObservationCounts[source] unsignedIntegerValue];
        if (count >= 24 || gAI21ObservationTotal >= 384) {
            gRuntime.diag[@"V21NativePathObservationLimited"] = @YES;
            return;
        }
        gAI21ObservationCounts[source] = @(count + 1); gAI21ObservationTotal++;
        NSMutableDictionary *detail = [extra mutableCopy] ?: [NSMutableDictionary dictionary];
        detail[@"pathFamily"] = family;
        detail[@"pathObservationIndex"] = @(count + 1);
        detail[@"hostCallForwardedUnchanged"] = @YES;
        detail[@"callbackWrappingInvoked"] = @NO;
        detail[@"cacheReadInvokedByAnalysis"] = @NO;
        XCAAIObserve(context, host, payload, source, kind, detail.copy);
    });
}

#define XCA_AI21_VOID1(NAME, ORIGINAL, SOURCE, FAMILY, KIND) \
static void NAME(id self, SEL selector, id value) { \
    NSDictionary *context = XCAAICapture(); \
    if (ORIGINAL) ORIGINAL(self, selector, value); \
    XCAAI21Observe(context, self, value, SOURCE, FAMILY, KIND, nil); \
}
XCA_AI21_VOID1(XCAAI21ShowIM, gAI21ShowIM, @"XYInAppNotificationManager.showIMNotificationViewWithNotificationMessage:", @"app_notification", @"backend_native_read_observed")
XCA_AI21_VOID1(XCAAI21ShowHey, gAI21ShowHey, @"XYInAppNotificationManager.showHeyNotificationViewWithNotificationMessage:", @"app_notification", @"backend_native_read_observed")
XCA_AI21_VOID1(XCAAI21CustomService, gAI21CustomService, @"XYInAppNotificationManager.showNotificationViewIfNeededWithCustomServiceMessage:", @"app_notification", @"backend_native_read_observed")
XCA_AI21_VOID1(XCAAI21CachedEvents, gAI21CachedEvents, @"XYPHMessageNotificationViewModel.batchUpdateCachedEventInfo:", @"native_model", @"backend_native_response_observed")
XCA_AI21_VOID1(XCAAI21DealIM, gAI21DealIM, @"XYSocketBridge.dealIMMessage:", @"native_model", @"backend_native_read_observed")
XCA_AI21_VOID1(XCAAI21SaveMessages, gAI21SaveMessages, @"XYPMMessageDataBufferManager.saveMessagesToDB:", @"native_cache", @"backend_native_response_observed")
XCA_AI21_VOID1(XCAAI21UpdateMessages, gAI21UpdateMessages, @"XYPMMessageDataBufferManager.updateMessages:", @"native_cache", @"backend_native_response_observed")
XCA_AI21_VOID1(XCAAI21UpdateChat, gAI21UpdateChat, @"XYPMMessageDataBufferManager.updateAnyKindChat:", @"native_cache", @"backend_native_response_observed")
XCA_AI21_VOID1(XCAAI21InsertReceiving, gAI21InsertReceiving, @"LastestMessageDataSource.insertReceivingMessages:", @"native_cache", @"backend_native_response_observed")
#undef XCA_AI21_VOID1

#define XCA_AI21_BOOL1(NAME, ORIGINAL, SOURCE) \
static BOOL NAME(id self, SEL selector, id value) { \
    NSDictionary *context = XCAAICapture(); \
    BOOL result = ORIGINAL ? ORIGINAL(self, selector, value) : NO; \
    XCAAI21Observe(context, self, value, SOURCE, @"app_notification", @"backend_native_read_observed", @{ @"nativeReturnedBool":@(result), @"boolMeaningVerified":@NO }); \
    return result; \
}
XCA_AI21_BOOL1(XCAAI21ShowNotification, gAI21ShowNotification, @"XYInAppNotificationManager.showNotificationViewWithNotificationMessage:")
XCA_AI21_BOOL1(XCAAI21Emit, gAI21Emit, @"XYInAppNotificationManager.hostEmit:")
#undef XCA_AI21_BOOL1

static void XCAAI21Covered(id self, SEL selector, id message, NSInteger category) {
    NSDictionary *context = XCAAICapture();
    if (gAI21Covered) gAI21Covered(self, selector, message, category);
    XCAAI21Observe(context, self, message, @"XYInAppNotificationManager.hostTrackCovered:winnerBuzCategory:",
        @"app_notification", @"backend_native_read_observed", @{ @"winnerBusinessCategory":@(category) });
}

static id XCAAI21PushURL(id self, SEL selector, id userInfo) {
    NSDictionary *context = XCAAICapture();
    id result = gAI21PushURL ? gAI21PushURL(self, selector, userInfo) : nil;
    NSString *link = [result isKindOfClass:NSString.class] ? result : nil;
    NSDictionary *shape = link ? XCAAILinkShape(link) : @{};
    NSDictionary *identity = link ? XCAAILinkIdentity(link) : @{};
    XCAAI21Observe(context, nil, userInfo, @"XYPHNotificationManager.getPushUrlFromUserInfo:",
        @"app_notification", @"backend_native_response_observed", @{ @"returnedClass":XCAAIClass(result),
            @"returnedLinkShape":shape, @"returnedLinkIdentity":identity, @"rawLinkRecorded":@NO });
    if (identity.count && ![identity[@"queryIdentityConflict"] boolValue])
        XCAAI21Observe(context, nil, identity, @"XYPHNotificationManager.getPushUrlFromUserInfo:/recognizedLinkIdentity",
            @"app_notification", @"backend_native_response_observed", @{ @"identityIsStructuralOnly":@YES });
    return result;
}

#define XCA_AI21_LOAD(NAME, ORIGINAL, SOURCE) \
static void NAME(id self, SEL selector, BOOL refresh, id success, id failure) { \
    NSDictionary *context = XCAAICapture(); \
    if (ORIGINAL) ORIGINAL(self, selector, refresh, success, failure); \
    XCAAI21Observe(context, self, nil, SOURCE, @"native_read", @"backend_native_request_observed", @{ @"refresh":@(refresh), @"callbacksForwardedUnchanged":@YES }); \
}
XCA_AI21_LOAD(XCAAI21LoadData, gAI21LoadData, @"XYPHMessageNotificationViewModel.loadDataWithRefresh:successHandle:failureHandle:")
XCA_AI21_LOAD(XCAAI21LoadNewData, gAI21LoadNewData, @"XYPHMessageNotificationViewModel.loadNewDataWithRefresh:successHandle:failureHandle:")
#undef XCA_AI21_LOAD

#define XCA_AI21_RETURN0(NAME, ORIGINAL, SOURCE, FAMILY) \
static id NAME(id self, SEL selector) { \
    NSDictionary *context = XCAAICapture(); \
    id result = ORIGINAL ? ORIGINAL(self, selector) : nil; \
    XCAAI21Observe(context, nil, result, SOURCE, FAMILY, @"backend_native_response_observed", nil); \
    return result; \
}
XCA_AI21_RETURN0(XCAAI21DataArray, gAI21DataArray, @"XYPHMessageNotificationViewModel.dataArray", @"native_read")
XCA_AI21_RETURN0(XCAAI21Cursor, gAI21Cursor, @"XYPHMessageNotificationViewModel.cursor", @"native_read")
XCA_AI21_RETURN0(XCAAI21DBCenter, gAI21DBCenter, @"XYPMMessageDataBaseManager.messageCenterModel", @"native_cache")
XCA_AI21_RETURN0(XCAAI21SortedChats, gAI21SortedChats, @"XYPMMessageDataBufferManager.sortedAllChats", @"native_cache")
#undef XCA_AI21_RETURN0

#define XCA_AI21_RETURN1(NAME, ORIGINAL, SOURCE, FAMILY) \
static id NAME(id self, SEL selector, id input) { \
    NSDictionary *context = XCAAICapture(); \
    id result = ORIGINAL ? ORIGINAL(self, selector, input) : nil; \
    XCAAI21Observe(context, nil, result, SOURCE, FAMILY, @"backend_native_response_observed", @{ @"inputClass":XCAAIClass(input) }); \
    return result; \
}
XCA_AI21_RETURN1(XCAAI21SafeDictionary, gAI21SafeDictionary, @"XYPMMessageNetworkManager.safeDictionary:", @"native_model")
XCA_AI21_RETURN1(XCAAI21DBUUID, gAI21DBUUID, @"XYPMMessageDataBaseManager.messageWithUuid:", @"native_cache")
XCA_AI21_RETURN1(XCAAI21DBLatest, gAI21DBLatest, @"XYPMMessageDataBaseManager.latestMessagesWithChatId:", @"native_cache")
XCA_AI21_RETURN1(XCAAI21FilterMessages, gAI21FilterMessages, @"XYPMMessageDataBufferManager.filterValidMessages:", @"native_cache")
#undef XCA_AI21_RETURN1

static id XCAAI21NotificationFactory(id self, SEL selector, id type, id params) {
    NSDictionary *context = XCAAICapture();
    id result = gAI21NotificationFactory ? gAI21NotificationFactory(self, selector, type, params) : nil;
    XCARegisterReadSignalV22(result,@"XYPHMessageAPIRouter.notificationMessageForType:parameters:",context,params);
    XCAAI21Observe(context, self, params, @"XYPHMessageAPIRouter.notificationMessageForType:parameters:",
        @"native_read", @"backend_native_request_observed", @{ @"nativeTypeClass":XCAAIClass(type), @"returnedClass":XCAAIClass(result) });
    return result;
}

static id XCAAI21TypedFactory(id self, SEL selector, NSInteger type, id params) {
    NSDictionary *context = XCAAICapture();
    id result = gAI21TypedFactory ? gAI21TypedFactory(self, selector, type, params) : nil;
    XCARegisterReadSignalV22(result,@"XYPHMessageAPIRouter.fetchMessageWithNotificationType:param:",context,params);
    XCAAI21Observe(context, self, params, @"XYPHMessageAPIRouter.fetchMessageWithNotificationType:param:",
        @"native_read", @"backend_native_request_observed", @{ @"nativeType":@(type), @"returnedClass":XCAAIClass(result), @"typeMeaningVerified":@NO });
    return result;
}

static void XCAAI21RealTimeUpdates(id self, SEL selector, id models, id chatID, id tableModel) {
    NSDictionary *context = XCAAICapture();
    if (gAI21RealTimeUpdates) gAI21RealTimeUpdates(self, selector, models, chatID, tableModel);
    XCAAI21Observe(context, nil, models, @"MessageRealTimeUpdateService.handlePushEventWithUpdateModelArr:chatId:tableVM:",
        @"native_model", @"backend_native_response_observed", @{ @"tableModelClass":XCAAIClass(tableModel), @"chatIDArgumentClass":XCAAIClass(chatID) });
}

static id XCAAI21DBMessage(id self, SEL selector, id messageID, id chatID) {
    NSDictionary *context = XCAAICapture();
    id result = gAI21DBMessage ? gAI21DBMessage(self, selector, messageID, chatID) : nil;
    XCAAI21Observe(context, nil, result, @"XYPMMessageDataBaseManager.messageWithMessageId:chatId:",
        @"native_cache", @"backend_native_response_observed", nil);
    return result;
}

static id XCAAI21DBContent(id self, SEL selector, id content, id chatID, id messageID) {
    NSDictionary *context = XCAAICapture();
    id result = gAI21DBContent ? gAI21DBContent(self, selector, content, chatID, messageID) : nil;
    XCAAI21Observe(context, nil, result, @"XYPMMessageDataBaseManager.sourceContentWithLocalContent:chatId:msgId:",
        @"native_cache", @"backend_native_response_observed", @{ @"sourceContentArgumentClass":XCAAIClass(content) });
    return result;
}

static void XCAAI21PreloadPush(id self, SEL selector, id push, id scene) {
    NSDictionary *context = XCAAICapture();
    if (gAI21PreloadPush) gAI21PreloadPush(self, selector, push, scene);
    XCAAI21Observe(context, self, push, @"XYPMMessageDataBufferManager.preloadMessageFromPush:scence:",
        @"native_cache", @"backend_native_read_observed", @{ @"sceneClass":XCAAIClass(scene) });
}

static void XCAAI21CacheSort(id self, SEL selector, id messages, BOOL sort) {
    NSDictionary *context = XCAAICapture();
    if (gAI21CacheSort) gAI21CacheSort(self, selector, messages, sort);
    XCAAI21Observe(context, self, messages, @"MessageCacheModel.cache:needSort:",
        @"native_cache", @"backend_native_response_observed", @{ @"nativeNeedsSort":@(sort) });
}

static void XCAAI21InstallCatalogHook(XCARuntime *runtime, NSMutableDictionary *catalog,
    NSString *family, NSString *className, NSString *selector, const char *encoding,
    IMP wrapper, IMP *original, BOOL classMethod) {
    Class cls = NSClassFromString(className);
    Class target = classMethod ? object_getClass(cls) : cls;
    Method method = target ? class_getInstanceMethod(target, NSSelectorFromString(selector)) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    BOOL valid = actual && !strcmp(actual, encoding);
    XCAEvidenceHook(cls, selector, encoding, wrapper, original, classMethod, runtime);
    NSMutableArray *entries = catalog[family];
    if (!entries) { entries = [NSMutableArray array]; catalog[family] = entries; }
    [entries addObject:@{ @"class":className, @"selector":selector, @"classMethod":@(classMethod),
        @"expectedABI":[NSString stringWithUTF8String:encoding], @"actualABI":actual ? [NSString stringWithUTF8String:actual] : @"missing",
        @"available":@(valid), @"observationOnly":@YES }];
}

static void XCAInstallArrivalHooksV21(XCARuntime *runtime) {
    NSMutableDictionary *catalog = [NSMutableDictionary dictionary];
#define XCA_AI21_INSTALL(FAMILY, CLASS, SELECTOR, ENCODING, WRAPPER, ORIGINAL, CLASSMETHOD) \
    XCAAI21InstallCatalogHook(runtime, catalog, FAMILY, CLASS, SELECTOR, ENCODING, (IMP)WRAPPER, (IMP *)&ORIGINAL, CLASSMETHOD)
    XCA_AI21_INSTALL(@"app_notification", @"XYInAppNotificationManager", @"showIMNotificationViewWithNotificationMessage:", "v24@0:8@16", XCAAI21ShowIM, gAI21ShowIM, NO);
    XCA_AI21_INSTALL(@"app_notification", @"XYInAppNotificationManager", @"showNotificationViewWithNotificationMessage:", "B24@0:8@16", XCAAI21ShowNotification, gAI21ShowNotification, NO);
    XCA_AI21_INSTALL(@"app_notification", @"XYInAppNotificationManager", @"showHeyNotificationViewWithNotificationMessage:", "v24@0:8@16", XCAAI21ShowHey, gAI21ShowHey, NO);
    XCA_AI21_INSTALL(@"app_notification", @"XYInAppNotificationManager", @"showNotificationViewIfNeededWithCustomServiceMessage:", "v24@0:8@16", XCAAI21CustomService, gAI21CustomService, NO);
    XCA_AI21_INSTALL(@"app_notification", @"XYInAppNotificationManager", @"hostEmit:", "B24@0:8@16", XCAAI21Emit, gAI21Emit, NO);
    XCA_AI21_INSTALL(@"app_notification", @"XYInAppNotificationManager", @"hostTrackCovered:winnerBuzCategory:", "v32@0:8@16q24", XCAAI21Covered, gAI21Covered, NO);
    XCA_AI21_INSTALL(@"app_notification", @"XYPHNotificationManager", @"getPushUrlFromUserInfo:", "@24@0:8@16", XCAAI21PushURL, gAI21PushURL, NO);
    XCA_AI21_INSTALL(@"native_read", @"XYPHMessageNotificationViewModel", @"loadDataWithRefresh:successHandle:failureHandle:", "v36@0:8B16@?20@?28", XCAAI21LoadData, gAI21LoadData, NO);
    XCA_AI21_INSTALL(@"native_read", @"XYPHMessageNotificationViewModel", @"loadNewDataWithRefresh:successHandle:failureHandle:", "v36@0:8B16@?20@?28", XCAAI21LoadNewData, gAI21LoadNewData, NO);
    XCA_AI21_INSTALL(@"native_read", @"XYPHMessageNotificationViewModel", @"dataArray", "@16@0:8", XCAAI21DataArray, gAI21DataArray, NO);
    XCA_AI21_INSTALL(@"native_read", @"XYPHMessageNotificationViewModel", @"cursor", "@16@0:8", XCAAI21Cursor, gAI21Cursor, NO);
    XCA_AI21_INSTALL(@"native_read", @"XYPHMessageAPIRouter", @"notificationMessageForType:parameters:", "@32@0:8@16@24", XCAAI21NotificationFactory, gAI21NotificationFactory, NO);
    XCA_AI21_INSTALL(@"native_read", @"XYPHMessageAPIRouter", @"fetchMessageWithNotificationType:param:", "@32@0:8q16@24", XCAAI21TypedFactory, gAI21TypedFactory, NO);
    XCA_AI21_INSTALL(@"native_model", @"XYPHMessageNotificationViewModel", @"batchUpdateCachedEventInfo:", "v24@0:8@16", XCAAI21CachedEvents, gAI21CachedEvents, NO);
    XCA_AI21_INSTALL(@"native_model", @"XYPMMessageNetworkManager", @"safeDictionary:", "@24@0:8@16", XCAAI21SafeDictionary, gAI21SafeDictionary, YES);
    XCA_AI21_INSTALL(@"native_model", @"XYSocketBridge", @"dealIMMessage:", "v24@0:8@16", XCAAI21DealIM, gAI21DealIM, NO);
    XCA_AI21_INSTALL(@"native_model", @"_TtC14XYMessageUIKit28MessageRealTimeUpdateService", @"handlePushEventWithUpdateModelArr:chatId:tableVM:", "v40@0:8@16@24@32", XCAAI21RealTimeUpdates, gAI21RealTimeUpdates, NO);
    XCA_AI21_INSTALL(@"native_cache", @"XYPMMessageDataBaseManager", @"messageCenterModel", "@16@0:8", XCAAI21DBCenter, gAI21DBCenter, YES);
    XCA_AI21_INSTALL(@"native_cache", @"XYPMMessageDataBaseManager", @"messageWithUuid:", "@24@0:8@16", XCAAI21DBUUID, gAI21DBUUID, YES);
    XCA_AI21_INSTALL(@"native_cache", @"XYPMMessageDataBaseManager", @"latestMessagesWithChatId:", "@24@0:8@16", XCAAI21DBLatest, gAI21DBLatest, YES);
    XCA_AI21_INSTALL(@"native_cache", @"XYPMMessageDataBaseManager", @"messageWithMessageId:chatId:", "@32@0:8@16@24", XCAAI21DBMessage, gAI21DBMessage, YES);
    XCA_AI21_INSTALL(@"native_cache", @"XYPMMessageDataBaseManager", @"sourceContentWithLocalContent:chatId:msgId:", "@40@0:8@16@24@32", XCAAI21DBContent, gAI21DBContent, YES);
    XCA_AI21_INSTALL(@"native_cache", @"XYPMMessageDataBufferManager", @"sortedAllChats", "@16@0:8", XCAAI21SortedChats, gAI21SortedChats, NO);
    XCA_AI21_INSTALL(@"native_cache", @"XYPMMessageDataBufferManager", @"filterValidMessages:", "@24@0:8@16", XCAAI21FilterMessages, gAI21FilterMessages, NO);
    XCA_AI21_INSTALL(@"native_cache", @"XYPMMessageDataBufferManager", @"saveMessagesToDB:", "v24@0:8@16", XCAAI21SaveMessages, gAI21SaveMessages, NO);
    XCA_AI21_INSTALL(@"native_cache", @"XYPMMessageDataBufferManager", @"updateMessages:", "v24@0:8@16", XCAAI21UpdateMessages, gAI21UpdateMessages, NO);
    XCA_AI21_INSTALL(@"native_cache", @"XYPMMessageDataBufferManager", @"updateAnyKindChat:", "v24@0:8@16", XCAAI21UpdateChat, gAI21UpdateChat, NO);
    XCA_AI21_INSTALL(@"native_cache", @"XYPMMessageDataBufferManager", @"preloadMessageFromPush:scence:", "v32@0:8@16@24", XCAAI21PreloadPush, gAI21PreloadPush, NO);
    XCA_AI21_INSTALL(@"native_cache", @"_TtC12XYMessageKit17MessageCacheModel", @"cache:needSort:", "v28@0:8@16B24", XCAAI21CacheSort, gAI21CacheSort, NO);
    XCA_AI21_INSTALL(@"native_cache", @"_TtC14XYMessageUIKit24LastestMessageDataSource", @"insertReceivingMessages:", "v24@0:8@16", XCAAI21InsertReceiving, gAI21InsertReceiving, NO);
#undef XCA_AI21_INSTALL
    runtime.diag[@"V21NativePathCatalog"] = catalog.copy;
    runtime.diag[@"XCA_MULTI_PATH_ANALYSIS_V21"] = @YES;
    runtime.diag[@"V21NativePathHookTargets"] = @30;
    runtime.diag[@"V21NativePathObservationMode"] = @"host_calls_only_without_callback_wrapping_or_new_request";
    runtime.diag[@"V21NativePathObservationLimitPerSelector"] = @24;
    runtime.diag[@"V21NativePathObservationLimitPerRun"] = @384;
}
