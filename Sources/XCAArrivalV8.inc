/* V8 observes the already-decoded arrival path before a notification row is
 * rendered.  Every target below is present in objc_metadata.json.  These
 * wrappers forward the host invocation exactly once and never call a parser,
 * transport, callback, or subscription themselves. */
typedef id (*XCAV8ParseDataIMP)(id, SEL, NSData *, NSError **);
typedef id (*XCAV8ParseRegistryIMP)(id, SEL, NSData *, id, NSError **);
typedef void (*XCAV8SetBodyIMP)(id, SEL, id);

static XCAV8ParseDataIMP gV8PushMessageParse;
static XCAV8ParseDataIMP gV8PushOneMessageParse;
static XCAV8ParseDataIMP gV8RoomPushMessageParse;
static XCAV8SetBodyIMP gV8LongLinkSetBody;
static XCAV8ParseRegistryIMP gV8PushRegistry, gV8OneRegistry, gV8RoomRegistry;

static NSNumber *XCAV8Number(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    if (!object || ![object respondsToSelector:selector]) return nil;
    Method method = class_getInstanceMethod(object_getClass(object), selector);
    if (!method || method_getNumberOfArguments(method) != 2) return nil;
    char returned[16] = {0};
    method_getReturnType(method, returned, sizeof(returned));
    @try {
        if (returned[0] == 'q') return @(((int64_t (*)(id, SEL))objc_msgSend)(object, selector));
        if (returned[0] == 'Q') return @(((uint64_t (*)(id, SEL))objc_msgSend)(object, selector));
        if (returned[0] == 'i') return @(((int32_t (*)(id, SEL))objc_msgSend)(object, selector));
        if (returned[0] == 'I') return @(((uint32_t (*)(id, SEL))objc_msgSend)(object, selector));
        if (returned[0] == 'B') return @(((BOOL (*)(id, SEL))objc_msgSend)(object, selector));
    } @catch (__unused NSException *exception) {}
    return nil;
}

static id XCAV8Object(id object, NSString *selector) {
    if (!object || ![object respondsToSelector:NSSelectorFromString(selector)]) return nil;
    return XCAObj0(object, selector);
}

static NSString *XCAV8String(id object, NSString *selector, NSUInteger maxLength) {
    if (!object || ![object respondsToSelector:NSSelectorFromString(selector)]) return nil;
    id value = XCAObj0(object, selector);
    return XCAString(value, maxLength);
}

static NSDictionary *XCAV8KnownMessageFields(id object) {
    if (!object) return @{};
    NSMutableDictionary *fields = [NSMutableDictionary dictionary];
    NSString *className = NSStringFromClass(object_getClass(object)) ?: @"";
    fields[@"class"] = className;
    if ([className isEqualToString:@"PushMessage"]) {
        for (NSString *key in @[@"domain", @"topic"]) {
            NSString *value = XCAV8String(object, key, 192);
            if (value.length) fields[key] = value;
        }
        for (NSString *key in @[@"pushid", @"qos", @"ts"]) {
            NSNumber *value = XCAV8Number(object, key);
            if (value) fields[key] = value;
        }
        id payload = XCAV8Object(object, @"payload");
        if ([payload isKindOfClass:NSString.class]) fields[@"payloadCharacterCount"] = @([payload length]);
    } else if ([className isEqualToString:@"RoomPushMessage"]) {
        for (NSString *key in @[@"uuid", @"msgId", @"roomId", @"roomType", @"senderId", @"receiverId", @"encoding"]) {
            NSString *value = XCAV8String(object, key, 192);
            if (value.length) fields[key] = value;
        }
        for (NSString *key in @[@"command", @"priority", @"ts", @"qos"]) {
            NSNumber *value = XCAV8Number(object, key);
            if (value) fields[key] = value;
        }
        id customData = XCAV8Object(object, @"customData");
        if ([customData isKindOfClass:NSData.class]) fields[@"customDataLength"] = @([(NSData *)customData length]);
    } else if ([className isEqualToString:@"PushOneMessage"]) {
        for (NSString *key in @[@"version", @"elementOneOfCase"]) {
            NSNumber *value = XCAV8Number(object, key);
            if (value) fields[key] = value;
        }
        id nested = XCAV8Object(object, @"pushMessage");
        if (nested) fields[@"pushMessage"] = XCAV8KnownMessageFields(nested);
    } else if ([className isEqualToString:@"XYPHMessageDetectUserMessage"]) {
        for (NSString *key in @[@"type", @"mapedType", @"commentAndMetionCount", @"likeAndCollectCount", @"followCount"]) {
            NSNumber *value = XCAV8Number(object, key);
            if (value) fields[key] = value;
        }
        fields[@"containsCommentIdentity"] = @NO;
    } else if ([className isEqualToString:@"XYLongLinkResponsePackage"]) {
        NSString *messageID = XCAV8String(object, @"msgId", 192);
        if (messageID.length) fields[@"msgId"] = messageID;
        id extra = XCAV8Object(object, @"extraInfo");
        if ([extra isKindOfClass:NSDictionary.class]) {
            NSMutableDictionary *codes = [NSMutableDictionary dictionary];
            for (NSString *key in @[@"type", @"businessCategory", @"command", @"serviceId", @"service_id", @"category", @"code"]) {
                id value = extra[key];
                if ([value isKindOfClass:NSNumber.class] && isfinite([value doubleValue])) codes[key] = value;
            }
            fields[@"extraNumericCodes"] = codes;
        }
    }
    return [fields copy];
}

static void XCARecordPayloadV9(id push, NSString *source, NSTimeInterval capturedAt) {
    if (!XCAActive(gRuntime)) return;
    if (gRuntime.lightweightIntakeEnabled && ![XCAV8String(push, @"topic", 192) isEqual:@"message_center"]) return;
    id text = XCAV8Object(push, @"payload");
    NSDictionary *snapshot = nil;
    if (gRuntime.lightweightIntakeEnabled) {
        NSData *data = [text isKindOfClass:NSString.class] && [text lengthOfBytesUsingEncoding:NSUTF8StringEncoding] <= 256 * 1024 ?
            [text dataUsingEncoding:NSUTF8StringEncoding] : nil;
        id decoded = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        id you = [decoded isKindOfClass:NSDictionary.class] ? decoded[@"you"] : nil;
        id total = [you isKindOfClass:NSDictionary.class] ? you[@"total"] : nil;
        snapshot = @{ @"utf8Length":@(data.length), @"lightweightMessageCenterProjection":@YES,
            @"decodedFields":@{ @"you":@{ @"total":[total isKindOfClass:NSNumber.class] ? total : @0 } } };
    } else snapshot = XCAPayloadV9Snapshot(text);
    NSNumber *messageID = XCAV8Number(push, @"pushid");
    NSString *key = [NSString stringWithFormat:@"payloadV9/%@/%@", messageID ?: @0,
        snapshot[@"utf8Length"] ?: @0];
    if ([gRuntime.ingressIdentityKeys containsObject:key]) return;
    if (gRuntime.ingressIdentityKeys.count < 1024) [gRuntime.ingressIdentityKeys addObject:key];
#if !XCA_PRODUCTION_AUTOMATION
    XCAEvent(gRuntime, @"arrival_payload_decoded", @{ @"eventSource":source, @"source":source,
        @"capturedAt":@(capturedAt), @"pushMessageID":messageID ?: @0,
        @"topic":XCAV8String(push, @"topic", 192) ?: @"", @"domain":XCAV8String(push, @"domain", 192) ?: @"",
        @"payload":snapshot, @"observationStage":@"decoded_native_push_payload",
        @"classificationProven":@NO });
#endif
    if ([XCAV8String(push, @"topic", 192) isEqualToString:@"message_center"]) {
        id decoded = snapshot[@"decodedFields"];
        id you = [decoded isKindOfClass:NSDictionary.class] ? decoded[@"you"] : nil;
        id total = [you isKindOfClass:NSDictionary.class] ? you[@"total"] : nil;
        if ([total isKindOfClass:NSNumber.class] && [total integerValue] > 0) {
            NSString *arrivalKey = [NSString stringWithFormat:@"push/%@", messageID ?: @(capturedAt)];
#if !XCA_PRODUCTION_AUTOMATION
            [XCAWorkflowV11.shared observeArrivalKey:arrivalKey at:capturedAt];
#endif
            if (gRuntime.backendArrivalAnalysisEnabled &&
                [gRuntime.analysisScenario isEqual:@"backend_arrival_headless_read"]) {
                NSDictionary *trigger = @{ @"runID":gRuntime.runID ?: @"", @"accountID":gRuntime.runAccountID ?: @"",
                    @"capturedAt":@(capturedAt), @"pushMessageID":messageID ?: @0,
                    @"arrivalKey":arrivalKey, @"topic":@"message_center", @"countIsClassificationProof":@NO };
                XCAHeadlessReadPushTriggerV33(trigger, source ?: @"native_new_comment_signal");
            }
        }
    }
}

/* Exported within the translation unit for the V7 ingress wrapper. The
 * payload is scanned by the bounded ingress tree, while semantic fields are
 * restricted to generated protobuf model properties above. */
static void XCAObserveArrivalPayloadV8(id payload, NSString *source, NSTimeInterval capturedAt) {
    if (!gRuntime.analyzing) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!XCAActive(gRuntime) || capturedAt < gRuntime.runStart) return;
        NSString *safeSource = source ?: @"arrival";
        NSString *className = NSStringFromClass(object_getClass(payload)) ?: @"";
        if (gRuntime.lightweightIntakeEnabled) {
            if ([className isEqual:@"PushMessage"])
                XCARecordPayloadV9(payload, safeSource, capturedAt);
            else if ([className isEqual:@"PushOneMessage"]) {
                id push = XCAV8Object(payload, @"pushMessage");
                if (push) XCARecordPayloadV9(push, [safeSource stringByAppendingString:@"/pushMessage"], capturedAt);
            }
            return;
        }
        BOOL protobuf = [@[@"PushMessage", @"PushOneMessage", @"RoomPushMessage"] containsObject:className];
        NSMutableDictionary *detail = [@{
            @"source":safeSource, @"eventSource":safeSource, @"capturedAt":@(capturedAt),
            @"payloadClass":NSStringFromClass(object_getClass(payload)) ?: @"nil",
            @"fields":XCAV8KnownMessageFields(payload),
            @"hostInvocationOnly":@YES,
            @"observationStage":@"native_arrival_decoded"
        } mutableCopy];
        id body = nil;
        if ([payload isKindOfClass:NSData.class]) {
            body = payload;
            detail[@"bodyLength"] = @([(NSData *)payload length]);
        } else if ([className isEqualToString:@"XYLongLinkResponsePackage"]) {
            body = XCAV8Object(payload, @"body");
            if ([body isKindOfClass:NSData.class]) detail[@"bodyLength"] = @([(NSData *)body length]);
        }
        if (protobuf) detail[@"generatedClass"] = className;
        XCAEvent(gRuntime, protobuf ? @"arrival_protobuf_observed" : @"arrival_transport_observed", detail);
        XCAProbeEvent(payload, @"ingress", source ?: @"arrival");
        XCAScanIngressTree(payload, source ?: @"arrival", capturedAt);
        if (body && body != payload) XCAScanIngressTree(body, source ?: @"arrival_body", capturedAt);
        if ([className isEqualToString:@"PushMessage"]) {
            XCARecordPayloadV9(payload, safeSource, capturedAt);
            id text = XCAV8Object(payload, @"payload");
            if ([text isKindOfClass:NSString.class] && [text length] <= 256 * 1024)
                XCAScanIngressTree([text dataUsingEncoding:NSUTF8StringEncoding],
                    [safeSource stringByAppendingString:@"/payload"], capturedAt);
        } else if ([className isEqualToString:@"RoomPushMessage"]) {
            id data = XCAV8Object(payload, @"customData");
            if ([data isKindOfClass:NSData.class])
                XCAScanIngressTree(data, [safeSource stringByAppendingString:@"/customData"], capturedAt);
        }
        id nested = [className isEqualToString:@"PushOneMessage"] ? XCAV8Object(payload, @"pushMessage") : nil;
        if (nested) {
            XCARecordPayloadV9(nested, [safeSource stringByAppendingString:@"/pushMessage"], capturedAt);
            XCAEvent(gRuntime, @"arrival_protobuf_observed", @{
                @"source":safeSource, @"eventSource":safeSource, @"capturedAt":@(capturedAt),
                @"payloadClass":NSStringFromClass(object_getClass(nested)) ?: @"nil",
                @"generatedClass":NSStringFromClass(object_getClass(nested)) ?: @"nil",
                @"fields":XCAV8KnownMessageFields(nested), @"hostInvocationOnly":@YES });
            XCAScanIngressTree(nested, source ?: @"arrival_nested", capturedAt);
            id text = XCAV8Object(nested, @"payload");
            if ([text isKindOfClass:NSString.class] && [text length] <= 256 * 1024)
                XCAScanIngressTree([text dataUsingEncoding:NSUTF8StringEncoding],
                    [safeSource stringByAppendingString:@"/pushMessage/payload"], capturedAt);
        }
    });
}

static id XCAV8ParsePushMessage(id self, SEL selector, NSData *data, NSError **error) {
    id result = gV8PushMessageParse ? gV8PushMessageParse(self, selector, data, error) : nil;
    XCAObserveArrivalPayloadV8(result ?: data, @"PushMessage.parseFromData:error:", NSDate.date.timeIntervalSince1970);
    return result;
}
static id XCAV8ParsePushOneMessage(id self, SEL selector, NSData *data, NSError **error) {
    id result = gV8PushOneMessageParse ? gV8PushOneMessageParse(self, selector, data, error) : nil;
    XCAObserveArrivalPayloadV8(result ?: data, @"PushOneMessage.parseFromData:error:", NSDate.date.timeIntervalSince1970);
    return result;
}
static id XCAV8ParseRoomPushMessage(id self, SEL selector, NSData *data, NSError **error) {
    id result = gV8RoomPushMessageParse ? gV8RoomPushMessageParse(self, selector, data, error) : nil;
    XCAObserveArrivalPayloadV8(result ?: data, @"RoomPushMessage.parseFromData:error:", NSDate.date.timeIntervalSince1970);
    return result;
}
static void XCAV8LongLinkSetBody(id self, SEL selector, id body) {
    if (gV8LongLinkSetBody) gV8LongLinkSetBody(self, selector, body);
    XCAObserveArrivalPayloadV8(self, @"XYLongLinkResponsePackage.setBody:", NSDate.date.timeIntervalSince1970);
}

#define XCA_V8_REGISTRY_WRAPPER(NAME, ORIGINAL, LABEL) \
static id NAME(id self, SEL selector, NSData *data, id registry, NSError **error) { \
    NSTimeInterval capturedAt = NSDate.date.timeIntervalSince1970; \
    id result = ORIGINAL ? ORIGINAL(self, selector, data, registry, error) : nil; \
    XCAObserveArrivalPayloadV8(result ?: data, LABEL, capturedAt); \
    return result; \
}
XCA_V8_REGISTRY_WRAPPER(XCAV8PushRegistry, gV8PushRegistry, @"PushMessage.parseFromData:extensionRegistry:error:")
XCA_V8_REGISTRY_WRAPPER(XCAV8OneRegistry, gV8OneRegistry, @"PushOneMessage.parseFromData:extensionRegistry:error:")
XCA_V8_REGISTRY_WRAPPER(XCAV8RoomRegistry, gV8RoomRegistry, @"RoomPushMessage.parseFromData:extensionRegistry:error:")
#undef XCA_V8_REGISTRY_WRAPPER

static void XCAInstallArrivalV8(XCARuntime *runtime) {
    Class push = NSClassFromString(@"PushMessage");
    Class one = NSClassFromString(@"PushOneMessage");
#if !XCA_PRODUCTION_AUTOMATION
    Class room = NSClassFromString(@"RoomPushMessage");
    Class package = NSClassFromString(@"XYLongLinkResponsePackage");
#endif
    runtime.diag[@"V8ArrivalHookTargets"] = @7;
    runtime.diag[@"V8ArrivalObservationMode"] = @"decoded_native_protobuf_and_longlink_body";
#define XCA_V8_INSTALL(CLASS, SELECTOR, ENCODING, WRAPPER, ORIGINAL, CLASSMETHOD) \
    XCAEvidenceHook(CLASS, SELECTOR, ENCODING, (IMP)WRAPPER, (IMP *)&ORIGINAL, CLASSMETHOD, runtime)
    XCA_V8_INSTALL(push, @"parseFromData:error:", "@32@0:8@16^@24", XCAV8ParsePushMessage, gV8PushMessageParse, YES);
    XCA_V8_INSTALL(one, @"parseFromData:error:", "@32@0:8@16^@24", XCAV8ParsePushOneMessage, gV8PushOneMessageParse, YES);
#if !XCA_PRODUCTION_AUTOMATION
    XCA_V8_INSTALL(room, @"parseFromData:error:", "@32@0:8@16^@24", XCAV8ParseRoomPushMessage, gV8RoomPushMessageParse, YES);
    XCA_V8_INSTALL(package, @"setBody:", "v24@0:8@16", XCAV8LongLinkSetBody, gV8LongLinkSetBody, NO);
#endif
    XCA_V8_INSTALL(push, @"parseFromData:extensionRegistry:error:", "@40@0:8@16@24^@32", XCAV8PushRegistry, gV8PushRegistry, YES);
    XCA_V8_INSTALL(one, @"parseFromData:extensionRegistry:error:", "@40@0:8@16@24^@32", XCAV8OneRegistry, gV8OneRegistry, YES);
#if !XCA_PRODUCTION_AUTOMATION
    XCA_V8_INSTALL(room, @"parseFromData:extensionRegistry:error:", "@40@0:8@16@24^@32", XCAV8RoomRegistry, gV8RoomRegistry, YES);
#endif
#undef XCA_V8_INSTALL
}
