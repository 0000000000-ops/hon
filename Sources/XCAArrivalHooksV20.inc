/* Observe host calls only. All arguments, callbacks and return values are
 * forwarded unchanged; this module cannot initiate a request or subscription. */
typedef void (*XCAAIObj1VoidIMP)(id, SEL, id);
typedef void (*XCAAIObj2VoidIMP)(id, SEL, id, id);
typedef void (*XCAAIObj3VoidIMP)(id, SEL, id, id, id);
typedef void (*XCAAIInsertSignedIMP)(id, SEL, id, NSInteger, id);
typedef void (*XCAAIInsertUnsignedIMP)(id, SEL, id, NSUInteger, id);
typedef id (*XCAAIReturnObj0IMP)(id, SEL);
typedef id (*XCAAIReturnObj1IMP)(id, SEL, id);
static XCAAIObj1VoidIMP gAIUpdateDetect, gAIUpdateFlex, gAISetCenter, gAISetUserMessage, gAISetFlexMessages;
static XCAAIObj1VoidIMP gAISetMessageID, gAISetMessageContent, gAISetMessageLink, gAISetHandles;
static XCAAIObj1VoidIMP gAISetDescInfo, gAISetExtraInfo;
static XCAAIObj2VoidIMP gAIUpdateChatSet, gAIWillCreateCell;
static XCAAIObj3VoidIMP gAIAfterCreateCell;
static XCAAIInsertSignedIMP gAIInsertBuffer;
static XCAAIInsertUnsignedIMP gAIInsertCenter;
static XCAAIReturnObj0IMP gAIToDictionary;
static XCAAIReturnObj1IMP gAIFetchComment, gAICreateApi;

static NSDictionary *XCAAICapture(void) {
    if (!gRuntime.analyzing || !gRuntime.backendArrivalAnalysisEnabled) return nil;
    return @{ @"runID":gRuntime.runID ?: @"", @"accountID":gRuntime.runAccountID ?: @"",
        @"capturedAt":@(NSDate.date.timeIntervalSince1970) };
}

static BOOL XCAAICurrent(NSDictionary *context) {
    return context && XCAActive(gRuntime) && gRuntime.backendArrivalAnalysisEnabled &&
        [context[@"runID"] isEqual:gRuntime.runID] && [context[@"accountID"] isEqual:gRuntime.runAccountID] &&
        [context[@"capturedAt"] doubleValue] >= gRuntime.runStart;
}

static NSString *XCAAIClass(id object) { return object ? NSStringFromClass(object_getClass(object)) ?: @"unknown" : @"nil"; }

static id XCAAIObject(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    Method method = object ? class_getInstanceMethod(object_getClass(object), selector) : NULL;
    const char *encoding = method ? method_getTypeEncoding(method) : NULL;
    if (!encoding || strcmp(encoding, "@16@0:8")) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, selector); }
    @catch (__unused NSException *exception) { return nil; }
}

static NSString *XCAAIIdentity(id object) {
    if (![object isKindOfClass:NSString.class] || ![object length] || [object length] > 192) return nil;
    return [object rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location == NSNotFound ? object : nil;
}

static NSDictionary *XCAAILinkShape(NSString *text) {
    NSURLComponents *parts = [text isKindOfClass:NSString.class] && text.length <= 4096 ?
        [NSURLComponents componentsWithString:text] : nil;
    if (!parts.scheme.length || !parts.host.length) return @{};
    return @{ @"scheme":parts.scheme, @"host":parts.host, @"path":parts.path ?: @"",
        @"queryPresent":@(parts.query.length > 0), @"queryRecorded":@NO,
        @"userinfoRecorded":@NO, @"fragmentRecorded":@NO };
}

static NSDictionary *XCAAILinkIdentity(NSString *text) {
    NSURLComponents *parts = [text isKindOfClass:NSString.class] && text.length <= 4096 ?
        [NSURLComponents componentsWithString:text] : nil;
    if (!parts.scheme.length || !parts.host.length) return @{};
    NSDictionary *approved = @{ @"comment_id":@"comment_id", @"commentId":@"commentId", @"commentID":@"commentID",
        @"note_id":@"note_id", @"noteId":@"noteId", @"noteID":@"noteID",
        @"user_id":@"user_id", @"userId":@"userId", @"userID":@"userID", @"comment_user_id":@"comment_user_id",
        @"reference_id":@"reference_id", @"referenceId":@"referenceId", @"parent_id":@"parent_id", @"parentId":@"parentId" };
    NSMutableDictionary *out = [NSMutableDictionary dictionary]; BOOL duplicateConflict = NO;
    for (NSURLQueryItem *item in parts.queryItems) {
        NSString *key = approved[item.name], *value = XCAAIIdentity(item.value);
        if (!key || !value) continue;
        if (out[key] && ![out[key] isEqual:value]) { duplicateConflict = YES; continue; }
        out[key] = value;
    }
    if ([parts.scheme.lowercaseString isEqual:@"xhsdiscover"] && [parts.host.lowercaseString isEqual:@"item"] &&
        !parts.user.length && !parts.password.length && !parts.port && !parts.fragment.length &&
        [parts.percentEncodedPath isEqual:parts.path] && [parts.path hasPrefix:@"/discovery."]) {
        NSString *note = [parts.path substringFromIndex:[@"/discovery." length]];
        NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet;
        if (note.length == 24 && [note rangeOfCharacterFromSet:bad].location == NSNotFound) {
            NSString *pathNote = note.lowercaseString;
            for (NSString *alias in @[@"note_id",@"noteId",@"noteID"])
                if (out[alias] && ![out[alias] isEqual:pathNote]) duplicateConflict = YES;
            out[@"note_id"] = pathNote;
            out[@"notePathIdentityIsStructuralOnly"] = @YES;
        }
    }
    if (!out.count) return @{};
    out[@"queryIdentityConflict"] = @(duplicateConflict);
    out[@"linkIdentityIsStructuralOnly"] = @YES;
    out[@"ownRootSemanticProofAvailable"] = @NO;
    return out.copy;
}

static id XCAAIEventShape(id object, NSUInteger depth, NSUInteger *budget) {
    if (!object || !*budget || depth > 5) return nil;
    (*budget)--;
    if ([object isKindOfClass:NSString.class]) {
        NSString *text = object;
        if (text.length > 512) return @{ @"stringLength":@(text.length), @"truncated":@YES };
        NSDictionary *url = XCAAILinkShape(text);
        return url.count ? url : text;
    }
    if (object == NSNull.null || [object isKindOfClass:NSNumber.class]) return object;
    if ([object isKindOfClass:NSArray.class]) {
        NSMutableArray *out = [NSMutableArray array];
        for (id child in [(NSArray *)object subarrayWithRange:NSMakeRange(0, MIN([(NSArray *)object count], 24U))]) {
            id safe = XCAAIEventShape(child, depth + 1, budget);
            if (safe) [out addObject:safe];
            if (!*budget) break;
        }
        return out.copy;
    }
    if ([object isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary *out = [NSMutableDictionary dictionary]; NSUInteger count = 0;
        for (id key in object) {
            if (++count > 40 || !*budget) break;
            if (![key isKindOfClass:NSString.class] || [key length] > 128) continue;
            NSString *lower = [(NSString *)key lowercaseString]; BOOL sensitive = NO;
            if (![@[@"author",@"authorid",@"author_id",@"noteauthorid",@"note_author_id"] containsObject:lower])
                for (NSString *part in @[@"auth",@"token",@"cookie",@"phone",@"mobile",@"password",@"secret",@"device",@"session",@"credential",@"signature",@"apikey",@"api_key"]) {
                    if ([lower containsString:part]) { sensitive = YES; break; }
                }
            id safe = sensitive ? @"[redacted]" : XCAAIEventShape(object[key], depth + 1, budget);
            if (safe) out[key] = safe;
        }
        return out.copy;
    }
    return @{ @"class":XCAAIClass(object) };
}

static void XCAAIObserve(NSDictionary *context, id host, id payload, NSString *source,
                        NSString *kind, NSDictionary *extra) {
    if (!context) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!XCAAICurrent(context)) return;
        if (gRuntime.lightweightIntakeEnabled) {
            NSMutableDictionary *compact = [extra mutableCopy] ?: [NSMutableDictionary dictionary];
            compact[@"eventSource"] = source ?: @"backend_hook";
            compact[@"capturedAt"] = context[@"capturedAt"] ?: @0;
            compact[@"hostClass"] = XCAAIClass(host);
            compact[@"payloadClass"] = XCAAIClass(payload);
            compact[@"lightweightIntake"] = @YES;
            XCAEvent(gRuntime, kind ?: @"backend_native_read_observed", compact.copy);
            return;
        }
        XCAListCalibrationSnapshotBeginV23();
        @try {
        NSTimeInterval at = [context[@"capturedAt"] doubleValue];
        NSMutableDictionary *detail = [@{ @"eventSource":source ?: @"backend_hook", @"capturedAt":@(at),
            @"hostClass":XCAAIClass(host), @"payloadClass":XCAAIClass(payload), @"hostInvocationOnly":@YES,
            @"businessActionsEnabled":@NO, @"navigationByAnalysis":@NO, @"requestInvokedByAnalysis":@NO,
            @"subscriptionInvokedByAnalysis":@NO, @"pageContaminated":@(gRuntime.backendEvidenceContaminated) } mutableCopy];
        if (extra) [detail addEntriesFromDictionary:extra];
        if ([payload isKindOfClass:NSDictionary.class] || [payload isKindOfClass:NSArray.class]) {
            NSUInteger budget = 160;
            id safe = XCAAIEventShape(payload, 0, &budget);
            detail[@"payloadSnapshot"] = XCAPayloadV9Snapshot(safe ?: @{});
        } else if ([payload isKindOfClass:NSString.class]) {
            detail[@"payloadStringLength"] = @([payload length]);
            detail[@"rawStringRecorded"] = @NO;
        }
        NSString *link = [source hasSuffix:@"setMessageLink:"] && [payload isKindOfClass:NSString.class] ? payload : nil;
        if ([XCAAIClass(host) isEqual:@"XYIANotificationMessage"]) {
            id nativeLink = XCAAIObject(host, @"messageLink");
            if ([nativeLink isKindOfClass:NSString.class]) link = nativeLink;
            NSString *messageID = XCAAIIdentity(XCAAIObject(host, @"messageId"));
            if (messageID) detail[@"notificationMessageID"] = messageID;
        }
        NSDictionary *linkIdentity = link ? XCAAILinkIdentity(link) : @{};
        if (link) detail[@"messageLinkShape"] = XCAAILinkShape(link);
        if (linkIdentity.count) detail[@"messageLinkIdentity"] = linkIdentity;
        XCAEvent(gRuntime, kind ?: @"backend_native_read_observed", detail);
        if (host) XCAScanIngressTree(host, [source stringByAppendingString:@"/host"], at);
        if (payload && payload != host) XCAScanIngressTree(payload, [source stringByAppendingString:@"/payload"], at);
        if (linkIdentity.count && ![linkIdentity[@"queryIdentityConflict"] boolValue])
            XCAScanIngressTree(linkIdentity, [source stringByAppendingString:@"/notificationLinkIdentity"], at);
        } @finally { XCAListCalibrationSnapshotEndV23(); }
    });
}

#define XCA_AI_OBJ1(NAME, ORIGINAL, LABEL) \
static void NAME(id self, SEL selector, id value) { \
    NSDictionary *context = XCAAICapture(); \
    if (ORIGINAL) ORIGINAL(self, selector, value); \
    XCAAIObserve(context, self, value, LABEL, @"backend_native_read_observed", nil); \
}
XCA_AI_OBJ1(XCAAIUpdateDetect, gAIUpdateDetect, @"XYPMMessageDataCenterManager.updateDetectInfoWithMessage:")
XCA_AI_OBJ1(XCAAIUpdateFlex, gAIUpdateFlex, @"XYPMMessageDataCenterManager.updateFlexNotificationWithDetectMessage:")
XCA_AI_OBJ1(XCAAISetCenter, gAISetCenter, @"XYPMMessageDataCenterManager.setMessageCenterModel:")
XCA_AI_OBJ1(XCAAISetUserMessage, gAISetUserMessage, @"XYPHMessageDetectMessage.setUserMessage:")
XCA_AI_OBJ1(XCAAISetFlexMessages, gAISetFlexMessages, @"XYPHMessageDetectMessage.setFlexMessages:")
XCA_AI_OBJ1(XCAAISetMessageID, gAISetMessageID, @"XYIANotificationMessage.setMessageId:")
XCA_AI_OBJ1(XCAAISetMessageContent, gAISetMessageContent, @"XYIANotificationMessage.setMessageContent:")
XCA_AI_OBJ1(XCAAISetMessageLink, gAISetMessageLink, @"XYIANotificationMessage.setMessageLink:")
XCA_AI_OBJ1(XCAAISetHandles, gAISetHandles, @"XYIANotificationMessage.setHandles:")
XCA_AI_OBJ1(XCAAISetDescInfo, gAISetDescInfo, @"InteractMessageModel.setDescInfo:")
XCA_AI_OBJ1(XCAAISetExtraInfo, gAISetExtraInfo, @"XYLongLinkResponsePackage.setExtraInfo:")
#undef XCA_AI_OBJ1

static void XCAAIUpdateChatSet(id self, SEL selector, id message, id source) {
    NSDictionary *context = XCAAICapture();
    if (gAIUpdateChatSet) gAIUpdateChatSet(self, selector, message, source);
    XCAAIObserve(context, self, message, @"XYPMMessageDataBufferManager.updateChatSetWithDetectMessage:source:",
        @"backend_native_read_observed", @{ @"sourceClass":XCAAIClass(source) });
}

static void XCAAIInsertBuffer(id self, SEL selector, id messages, NSInteger source, id completion) {
    NSDictionary *context = XCAAICapture();
    if (gAIInsertBuffer) gAIInsertBuffer(self, selector, messages, source, completion);
    XCAAIObserve(context, self, messages, @"XYPMMessageDataBufferManager.insertMessages:sourceType:completion:",
        @"backend_native_response_observed", @{ @"sourceType":@(source), @"completionForwardedUnchanged":@YES });
}

static void XCAAIInsertCenter(id self, SEL selector, id messages, NSUInteger source, id completion) {
    NSDictionary *context = XCAAICapture();
    if (gAIInsertCenter) gAIInsertCenter(self, selector, messages, source, completion);
    XCAAIObserve(context, self, messages, @"XYPMMessageDataCenterManager.insertMessages:messageSourceType:completionBlock:",
        @"backend_native_response_observed", @{ @"sourceType":@(source), @"completionForwardedUnchanged":@YES });
}

static id XCAAIRequest(id self, SEL selector, id params) {
    NSDictionary *context = XCAAICapture();
    id result = gAIFetchComment ? gAIFetchComment(self, selector, params) : nil;
    @try { XCAListCalibrationExternalV23(context, nil, params,
        @"XYPHMessageAPIRouter.fetchMessageCommentWithParams:", @"requestCount", nil); }
    @catch (__unused NSException *exception) {}
    XCARegisterReadSignalV22(result,@"XYPHMessageAPIRouter.fetchMessageCommentWithParams:",context,params);
    XCAAIObserve(context, nil, params, @"XYPHMessageAPIRouter.fetchMessageCommentWithParams:",
        @"backend_native_request_observed", @{ @"returnedClass":XCAAIClass(result), @"classMethod":@YES });
    return result;
}

static id XCAAICreateApi(id self, SEL selector, id params) {
    NSDictionary *context = XCAAICapture();
    id result = gAICreateApi ? gAICreateApi(self, selector, params) : nil;
    @try { XCAListCalibrationExternalV23(context, self, params,
        @"XYPHMessageNotificationViewModel.createApiWithParams:", @"requestCount", nil); }
    @catch (__unused NSException *exception) {}
    XCARegisterReadSignalV22(result,@"XYPHMessageNotificationViewModel.createApiWithParams:",context,params);
    XCAAIObserve(context, self, params, @"XYPHMessageNotificationViewModel.createApiWithParams:",
        @"backend_native_request_observed", @{ @"returnedClass":XCAAIClass(result) });
    return result;
}

static id XCAAISerializeInteraction(id self, SEL selector) {
    NSDictionary *context = XCAAICapture();
    id result = gAIToDictionary ? gAIToDictionary(self, selector) : nil;
    @try { XCAListCalibrationExternalV23(context, self, result,
        @"InteractMessageModel.toDictionary", @"modelCount", nil); }
    @catch (__unused NSException *exception) {}
    XCAAIObserve(context, self, result, @"InteractMessageModel.toDictionary",
        @"backend_native_response_observed", @{ @"serializationInvokedByAnalysis":@NO });
    return result;
}

static void XCAAIWillCreateCell(id self, SEL selector, id message, id scene) {
    NSDictionary *context = XCAAICapture();
    if (gAIWillCreateCell) gAIWillCreateCell(self, selector, message, scene);
    @try { XCAListCalibrationExternalV23(context, nil, message,
        @"InteractEventHub.willCreateCellModelWith:scene:", @"modelCount", nil); }
    @catch (__unused NSException *exception) {}
    XCAAIObserve(context, nil, message, @"InteractEventHub.willCreateCellModelWith:scene:",
        @"backend_native_response_observed", @{ @"sceneClass":XCAAIClass(scene), @"beforeCellModelCreated":@YES });
}

static void XCAAIAfterCreateCell(id self, SEL selector, id cell, id message, id scene) {
    NSDictionary *context = XCAAICapture();
    if (gAIAfterCreateCell) gAIAfterCreateCell(self, selector, cell, message, scene);
    @try { XCAListCalibrationExternalV23(context, cell, message,
        @"InteractEventHub.afterCreatedCellModel:interactMessage:scene:", @"modelCount", nil); }
    @catch (__unused NSException *exception) {}
    XCAAIObserve(context, nil, message, @"InteractEventHub.afterCreatedCellModel:interactMessage:scene:",
        @"backend_native_response_observed", @{ @"cellClass":XCAAIClass(cell), @"sceneClass":XCAAIClass(scene) });
}

static void XCAInstallArrivalHooksV20(XCARuntime *runtime) {
#define XCA_AI_INSTALL(CLASS, SELECTOR, ENCODING, WRAPPER, ORIGINAL, CLASSMETHOD) \
    XCAEvidenceHook(NSClassFromString(CLASS), SELECTOR, ENCODING, (IMP)WRAPPER, (IMP *)&ORIGINAL, CLASSMETHOD, runtime)
    XCA_AI_INSTALL(@"XYPMMessageDataCenterManager", @"updateDetectInfoWithMessage:", "v24@0:8@16", XCAAIUpdateDetect, gAIUpdateDetect, NO);
    XCA_AI_INSTALL(@"XYPMMessageDataCenterManager", @"updateFlexNotificationWithDetectMessage:", "v24@0:8@16", XCAAIUpdateFlex, gAIUpdateFlex, NO);
    XCA_AI_INSTALL(@"XYPMMessageDataCenterManager", @"setMessageCenterModel:", "v24@0:8@16", XCAAISetCenter, gAISetCenter, NO);
    XCA_AI_INSTALL(@"XYPHMessageDetectMessage", @"setUserMessage:", "v24@0:8@16", XCAAISetUserMessage, gAISetUserMessage, NO);
    XCA_AI_INSTALL(@"XYPHMessageDetectMessage", @"setFlexMessages:", "v24@0:8@16", XCAAISetFlexMessages, gAISetFlexMessages, NO);
    XCA_AI_INSTALL(@"XYPMMessageDataBufferManager", @"updateChatSetWithDetectMessage:source:", "v32@0:8@16@24", XCAAIUpdateChatSet, gAIUpdateChatSet, NO);
    XCA_AI_INSTALL(@"XYPMMessageDataBufferManager", @"insertMessages:sourceType:completion:", "v40@0:8@16q24@?32", XCAAIInsertBuffer, gAIInsertBuffer, NO);
    XCA_AI_INSTALL(@"XYPMMessageDataCenterManager", @"insertMessages:messageSourceType:completionBlock:", "v40@0:8@16Q24@?32", XCAAIInsertCenter, gAIInsertCenter, NO);
    XCA_AI_INSTALL(@"XYIANotificationMessage", @"setMessageId:", "v24@0:8@16", XCAAISetMessageID, gAISetMessageID, NO);
    XCA_AI_INSTALL(@"XYIANotificationMessage", @"setMessageContent:", "v24@0:8@16", XCAAISetMessageContent, gAISetMessageContent, NO);
    XCA_AI_INSTALL(@"XYIANotificationMessage", @"setMessageLink:", "v24@0:8@16", XCAAISetMessageLink, gAISetMessageLink, NO);
    XCA_AI_INSTALL(@"XYIANotificationMessage", @"setHandles:", "v24@0:8@16", XCAAISetHandles, gAISetHandles, NO);
    XCA_AI_INSTALL(@"XYPHMessageAPIRouter", @"fetchMessageCommentWithParams:", "@24@0:8@16", XCAAIRequest, gAIFetchComment, YES);
    XCA_AI_INSTALL(@"XYPHMessageNotificationViewModel", @"createApiWithParams:", "@24@0:8@16", XCAAICreateApi, gAICreateApi, NO);
    XCA_AI_INSTALL(@"_TtC12XYMessageKit20InteractMessageModel", @"toDictionary", "@16@0:8", XCAAISerializeInteraction, gAIToDictionary, NO);
    XCA_AI_INSTALL(@"_TtC12XYMessageKit20InteractMessageModel", @"setDescInfo:", "v24@0:8@16", XCAAISetDescInfo, gAISetDescInfo, NO);
    XCA_AI_INSTALL(@"_TtC14XYMessageUIKit16InteractEventHub", @"willCreateCellModelWith:scene:", "v32@0:8@16@24", XCAAIWillCreateCell, gAIWillCreateCell, NO);
    XCA_AI_INSTALL(@"_TtC14XYMessageUIKit16InteractEventHub", @"afterCreatedCellModel:interactMessage:scene:", "v40@0:8@16@24@32", XCAAIAfterCreateCell, gAIAfterCreateCell, NO);
    XCA_AI_INSTALL(@"XYLongLinkResponsePackage", @"setExtraInfo:", "v24@0:8@16", XCAAISetExtraInfo, gAISetExtraInfo, NO);
#undef XCA_AI_INSTALL
    runtime.diag[@"V20BackendArrivalHookTargets"] = @19;
    runtime.diag[@"V20BackendArrivalObservationMode"] = @"existing_native_arguments_and_return_values_only";
    runtime.diag[@"V20BackendRequestReplayEnabled"] = @NO;
    runtime.diag[@"V20BackendSubscriptionsInvoked"] = @NO;
}
