/* V7 observes native ingress before notification rows are rendered. All
 * selectors and encodings below are verified in the supplied 9.48 metadata.
 * The host invokes these methods; every wrapper forwards that call once and
 * only inspects existing arguments on the foreground main queue. */
typedef void (*XCAV7Obj2VoidIMP)(id, SEL, id, id);
typedef void (*XCAV7Obj3VoidIMP)(id, SEL, id, id, id);
static XCAObj1IMP gV7SetRawJSON, gV7SetUserInfo, gV7SetContentInfo;
static XCAObj1IMP gV7SetReferenceInfo, gV7SetCoverInfo;
static XCAObj1IMP gV7SetMessages, gV7InAppSocketEvent;
static XCAObj1IMP gV7UpdateMessageInfo, gV7UpdateSocketMessage;
static XCAObj1IMP gV7NotificationSocketEvent;
static XCAObj1IMP gV7DealPush, gV7ReceiveSignal, gV7ReceiveIM;
static XCAV7Obj3VoidIMP gV7RemoteNotification;
static XCAArrivalTrackIMP gV7HostTrackArrive;
static XCAObj1IMP gV7UsernameTap, gV7RouterSetMessage;
static XCAV7Obj2VoidIMP gV7AccountProfileJump;

static void XCAObserveIngressV7(id host, id payload, NSString *source,
                                NSString *payloadRole, BOOL isInteraction,
                                NSTimeInterval capturedAt) {
    if (!gRuntime.analyzing) return;
    /* In particular, Swift model setters can run while an initializer is
     * constructing the model. Defer getters until its current call returns.
     * capturedAt separates an old queued observation from a new analysis run. */
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!XCAActive(gRuntime) || capturedAt < gRuntime.runStart) return;
        if (gRuntime.lightweightIntakeEnabled) {
            XCAObserveArrivalPayloadV8(payload, source, capturedAt);
            return;
        }
        NSMutableDictionary *detail = [@{
            @"eventSource":source, @"capturedAt":@(capturedAt),
            @"hostClass":NSStringFromClass(object_getClass(host)) ?: @"nil",
            @"payloadClass":NSStringFromClass(object_getClass(payload)) ?: @"nil",
            @"payloadSnapshot":XCASnapshot(payload, payloadRole ?: @"ingress"),
            @"observationStage":@"native_ingress_argument", @"hostInvocationOnly":@YES
        } mutableCopy];
        if (isInteraction) detail[@"modelSnapshot"] = XCASnapshot(host, @"interaction");
        XCAEvent(gRuntime, @"ingress_native_observed", detail);
        XCAProbeEvent(payload, payloadRole ?: @"ingress", source);
        XCAScanIngressTree(payload, source, capturedAt);
        if (isInteraction && gRuntime.backendArrivalAnalysisEnabled)
            XCAScanIngressTree(host, [source stringByAppendingString:@"/completed_model"], capturedAt);
        XCAObserveArrivalPayloadV8(payload, source, capturedAt);
        if (isInteraction) {
            XCACollectIngressIdentity(host, source, (NSInteger)XCAInt64_0(host, @"type"), capturedAt);
        } else if ([payload isKindOfClass:NSArray.class]) {
            NSArray *items = payload;
            for (NSUInteger i = 0; i < MIN(items.count, 16U); i++) {
                XCACollectIngressIdentity(items[i], source, 0, capturedAt);
            }
        } else {
            XCACollectIngressIdentity(payload, source, 0, capturedAt);
        }
    });
}

#define XCA_V7_MODEL_SETTER(NAME, ORIGINAL, ROLE) \
static void NAME(id self, SEL selector, id value) { \
    NSTimeInterval capturedAt = NSDate.date.timeIntervalSince1970; \
    if (ORIGINAL) ORIGINAL(self, selector, value); \
    XCAObserveIngressV7(self, value, [@"native_model_setter:" stringByAppendingString:NSStringFromSelector(selector)], ROLE, YES, capturedAt); \
}
XCA_V7_MODEL_SETTER(XCAV7SetRawJSON, gV7SetRawJSON, @"ingress")
XCA_V7_MODEL_SETTER(XCAV7SetUserInfo, gV7SetUserInfo, @"interactionUser")
XCA_V7_MODEL_SETTER(XCAV7SetContentInfo, gV7SetContentInfo, @"interactionContent")
XCA_V7_MODEL_SETTER(XCAV7SetReferenceInfo, gV7SetReferenceInfo, @"interactionReference")
XCA_V7_MODEL_SETTER(XCAV7SetCoverInfo, gV7SetCoverInfo, @"interactionCover")
#undef XCA_V7_MODEL_SETTER

#define XCA_V7_PAYLOAD_OBSERVER(NAME, ORIGINAL, LABEL) \
static void NAME(id self, SEL selector, id payload) { \
    NSTimeInterval capturedAt = NSDate.date.timeIntervalSince1970; \
    if (ORIGINAL) ORIGINAL(self, selector, payload); \
    XCAObserveIngressV7(self, payload, LABEL, @"ingress", NO, capturedAt); \
}
XCA_V7_PAYLOAD_OBSERVER(XCAV7SetMessages, gV7SetMessages, @"XYInAppNotificationManager.setMessages:")
XCA_V7_PAYLOAD_OBSERVER(XCAV7InAppSocketEvent, gV7InAppSocketEvent, @"XYInAppNotificationManager.setSocketResponseEvent:")
XCA_V7_PAYLOAD_OBSERVER(XCAV7UpdateMessageInfo, gV7UpdateMessageInfo, @"XYPHMessageManager.updateMessageInfoWith:")
XCA_V7_PAYLOAD_OBSERVER(XCAV7UpdateSocketMessage, gV7UpdateSocketMessage, @"XYPHMessageManager.updateSocketMessageWithUserMessage:")
XCA_V7_PAYLOAD_OBSERVER(XCAV7NotificationSocketEvent, gV7NotificationSocketEvent, @"XYPHNotificationManager.setSocketResponseEvent:")
XCA_V7_PAYLOAD_OBSERVER(XCAV7DealPush, gV7DealPush, @"XYSocketBridge.dealPushMessage:")
XCA_V7_PAYLOAD_OBSERVER(XCAV7ReceiveSignal, gV7ReceiveSignal, @"XYSocketBridge.receiveSignalMessage:")
XCA_V7_PAYLOAD_OBSERVER(XCAV7ReceiveIM, gV7ReceiveIM, @"XYSocketBridge.receiveIMMessage:")
#undef XCA_V7_PAYLOAD_OBSERVER

static void XCAV7RemoteNotification(id self, SEL selector, id payload,
                                     id application, id traceID) {
    NSTimeInterval capturedAt = NSDate.date.timeIntervalSince1970;
    if (gV7RemoteNotification) gV7RemoteNotification(self, selector, payload, application, traceID);
    /* Application and trace identifiers are not needed for comment identity. */
    XCAObserveIngressV7(self, payload, @"XYPHNotificationManager.remoteNotification:", @"ingress", NO, capturedAt);
}

static void XCAV7HostTrackArrive(id self, SEL selector, id message, NSInteger code) {
    NSTimeInterval capturedAt = NSDate.date.timeIntervalSince1970;
    if (gV7HostTrackArrive) gV7HostTrackArrive(self, selector, message, code);
    XCAObserveIngressV7(self, message, @"XYInAppNotificationManager.hostTrackArrive:code:", @"ingress", NO, capturedAt);
}

static void XCAV7UsernameTap(id self, SEL selector, id cellModel) {
    /* Capture the actual native action before the host changes screens. */
    XCASelectTappedCell(cellModel, @"native_username_action");
    if (gV7UsernameTap) gV7UsernameTap(self, selector, cellModel);
}

static void XCAV7AccountProfileJump(id self, SEL selector, id cellModel, id source) {
    XCASelectTappedCell(cellModel, @"native_account_profile_jump");
    if (gV7AccountProfileJump) gV7AccountProfileJump(self, selector, cellModel, source);
}

static void XCAV7RouterSetMessage(id self, SEL selector, id message) {
    NSTimeInterval capturedAt = NSDate.date.timeIntervalSince1970;
    if (gV7RouterSetMessage) gV7RouterSetMessage(self, selector, message);
    /* A router context alone is only structural evidence, not proof of a tap. */
    XCAObserveIngressV7(self, message, @"InteractRouterContext.setInteractMessage:", @"interaction", NO, capturedAt);
}

static void XCAInstallIngressV7(XCARuntime *runtime) {
    Class model = NSClassFromString(@"_TtC12XYMessageKit20InteractMessageModel");
    Class notification = NSClassFromString(@"XYInAppNotificationManager");
    Class phMessage = NSClassFromString(@"XYPHMessageManager");
    Class phNotification = NSClassFromString(@"XYPHNotificationManager");
    Class socket = NSClassFromString(@"XYSocketBridge");
    Class behavior = NSClassFromString(@"_TtC14XYMessageUIKit27InteractListBehaviorService");
    NSUInteger available = 0;
    NSArray *classes = @[(id)model ?: NSNull.null, (id)notification ?: NSNull.null,
        (id)phMessage ?: NSNull.null, (id)phNotification ?: NSNull.null, (id)socket ?: NSNull.null,
        (id)behavior ?: NSNull.null];
    for (id cls in classes) if (cls != NSNull.null) available++;
    runtime.diag[@"V7IngressHostClassesAvailable"] = @(available);
    runtime.diag[@"V7IngressHookTargets"] = @18;
    runtime.diag[@"V7IngressObservationMode"] = @"existing_native_arguments_only";
#define XCA_V7_INSTALL(CLASS, SELECTOR, ENCODING, WRAPPER, ORIGINAL) \
    XCAEvidenceHook(CLASS, SELECTOR, ENCODING, (IMP)WRAPPER, (IMP *)&ORIGINAL, NO, runtime)
    XCA_V7_INSTALL(model, @"setRawJSONDictionary:", "v24@0:8@16", XCAV7SetRawJSON, gV7SetRawJSON);
    XCA_V7_INSTALL(model, @"setUserInfo:", "v24@0:8@16", XCAV7SetUserInfo, gV7SetUserInfo);
    XCA_V7_INSTALL(model, @"setContentInfo:", "v24@0:8@16", XCAV7SetContentInfo, gV7SetContentInfo);
    XCA_V7_INSTALL(model, @"setReferenceInfo:", "v24@0:8@16", XCAV7SetReferenceInfo, gV7SetReferenceInfo);
    XCA_V7_INSTALL(model, @"setCoverInfo:", "v24@0:8@16", XCAV7SetCoverInfo, gV7SetCoverInfo);
    XCA_V7_INSTALL(notification, @"setMessages:", "v24@0:8@16", XCAV7SetMessages, gV7SetMessages);
    XCA_V7_INSTALL(notification, @"setSocketResponseEvent:", "v24@0:8@16", XCAV7InAppSocketEvent, gV7InAppSocketEvent);
    XCA_V7_INSTALL(notification, @"hostTrackArrive:code:", "v32@0:8@16q24", XCAV7HostTrackArrive, gV7HostTrackArrive);
    XCA_V7_INSTALL(phMessage, @"updateMessageInfoWith:", "v24@0:8@16", XCAV7UpdateMessageInfo, gV7UpdateMessageInfo);
    XCA_V7_INSTALL(phMessage, @"updateSocketMessageWithUserMessage:", "v24@0:8@16", XCAV7UpdateSocketMessage, gV7UpdateSocketMessage);
    XCA_V7_INSTALL(phNotification, @"setSocketResponseEvent:", "v24@0:8@16", XCAV7NotificationSocketEvent, gV7NotificationSocketEvent);
    XCA_V7_INSTALL(phNotification, @"_didReceiveRemoteNotification:application:evokeTraceID:", "v40@0:8@16@24@32", XCAV7RemoteNotification, gV7RemoteNotification);
    XCA_V7_INSTALL(socket, @"dealPushMessage:", "v24@0:8@16", XCAV7DealPush, gV7DealPush);
    XCA_V7_INSTALL(socket, @"receiveSignalMessage:", "v24@0:8@16", XCAV7ReceiveSignal, gV7ReceiveSignal);
    XCA_V7_INSTALL(socket, @"receiveIMMessage:", "v24@0:8@16", XCAV7ReceiveIM, gV7ReceiveIM);
    XCA_V7_INSTALL(behavior, @"interactDidClickUserNameWithCellModel:", "v24@0:8@16", XCAV7UsernameTap, gV7UsernameTap);
    XCA_V7_INSTALL(behavior, @"performAccountProfileJumpWithCellModel:source:", "v32@0:8@16@24", XCAV7AccountProfileJump, gV7AccountProfileJump);
    XCA_V7_INSTALL(NSClassFromString(@"_TtC12XYMessageKit21InteractRouterContext"), @"setInteractMessage:", "v24@0:8@16", XCAV7RouterSetMessage, gV7RouterSetMessage);
#undef XCA_V7_INSTALL
}
