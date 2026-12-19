/* Calibrate calls the host makes while loading its actual interaction list.
 * Swift-only lazy fields are not dereferenced or invoked. */
typedef void (*XCAL23Void0IMP)(id, SEL);
typedef void (*XCAL23BoolVoidIMP)(id, SEL, BOOL);
typedef void (*XCAL23ResultIMP)(id, SEL, BOOL, NSInteger);
typedef NSInteger (*XCAL23IntegerIMP)(id, SEL);

static XCAL23Void0IMP gL23PageLoad, gL23RequestStart;
static XCAL23BoolVoidIMP gL23PageWillAppear, gL23PageDidAppear;
static XCAL23ResultIMP gL23RequestResult;
static XCAAIReturnObj0IMP gL23Table, gL23APM, gL23EventHub;
static XCAAIReturnObj0IMP gL23ModelID, gL23User, gL23Content, gL23Reference, gL23Cover;
static XCAAIReturnObj0IMP gL23RawJSON, gL23ReferenceComment;
static XCAL23IntegerIMP gL23Type, gL23Timestamp;
static XCAAIObj1VoidIMP gL23DSLSetter, gL23EngagedSetter, gL23GuidanceSetter;
static XCAAIObj1VoidIMP gL23DescTextSetter, gL23ReferenceTextSetter, gL23ContentTextSetter, gL23BizExtraSetter;
static XCAAIReturnObj0IMP gL23DSLData, gL23CellUser, gL23CellUnique;

static NSObject *gL23Lock;
static NSMutableDictionary *gL23Coverage, *gL23Diagnostics, *gL23ExternalCoverage;
static NSMutableDictionary *gL23SourceCounts, *gL23ResolvedClasses;
static NSMutableArray *gL23Rows;
static NSMutableSet *gL23RowKeys;
static NSDictionary *gL23Run;
static BOOL gL23Installed, gL23PageObserved;
static __thread NSUInteger gL23ReadingDepth;

static void XCAListCalibrationSnapshotBeginV23(void) { gL23ReadingDepth++; }
static void XCAListCalibrationSnapshotEndV23(void) { if (gL23ReadingDepth) gL23ReadingDepth--; }

static BOOL XCAL23Enabled(void) {
    return gRuntime.backendArrivalAnalysisEnabled &&
        [gRuntime.analysisScenario isEqual:@"backend_arrival_list_calibration"];
}

static NSDictionary *XCAL23Capture(void) {
    if (gL23ReadingDepth || gRuntime.probing || !XCAL23Enabled()) return nil;
    NSMutableDictionary *context = [XCAAICapture() mutableCopy];
    if (!context) return nil;
    BOOL onMain = NSThread.isMainThread;
    NSString *screen = onMain ? NSStringFromClass(XCATopController().class) ?: @"unknown" : @"not_read_off_main_thread";
    context[@"v23PagePresent"] = @([screen containsString:@"InteractCommentAndATViewConroller"]);
    context[@"v23PagePresenceKnown"] = @(onMain);
    context[@"v23ObservedScreen"] = screen;
    return context.copy;
}

static void XCAResetListCalibrationV23(void) {
    if (!NSThread.isMainThread) return;
    @synchronized (gL23Lock) {
        gL23Run = XCAL23Enabled() ? XCAL23Capture() ?: @{} : @{};
        gL23SourceCounts = [NSMutableDictionary dictionary];
        gL23ExternalCoverage = [NSMutableDictionary dictionary];
        gL23ResolvedClasses = [NSMutableDictionary dictionary];
        gL23Rows = [NSMutableArray array]; gL23RowKeys = [NSMutableSet set];
        gL23PageObserved = [gL23Run[@"v23PagePresent"] boolValue];
        gL23Diagnostics = [@{ @"mode":@"passive_actual_interaction_list_calibration_v23",
            @"requestCount":@0, @"responseCount":@0, @"modelCount":@0, @"lifecycleCount":@0,
            @"requestAnchorCount":@0, @"responseAnchorCount":@0, @"completeRowCount":@0,
            @"observationCount":@0, @"observationLimitReached":@NO } mutableCopy];
    }
}

static void XCAStopListCalibrationV23(void) {
    if (!NSThread.isMainThread) return;
    @synchronized (gL23Lock) { gL23Run = @{}; }
}

static NSDictionary *XCAListCalibrationDiagnosticsV23(void) {
    @synchronized (gL23Lock) {
        NSMutableDictionary *out = [gL23Diagnostics mutableCopy] ?: [NSMutableDictionary dictionary];
        NSUInteger installed = 0;
        for (NSDictionary *entry in gL23Coverage.allValues) if ([entry[@"installed"] boolValue]) installed++;
        out[@"installed"] = @(gL23Installed); out[@"installedHookCount"] = @(installed);
        out[@"hookTargetCount"] = @(gL23Coverage.count);
        out[@"coverage"] = gL23Coverage.copy ?: @{};
        out[@"externalCoverage"] = gL23ExternalCoverage.copy ?: @{};
        out[@"resolvedClassCatalog"] = gL23ResolvedClasses.copy ?: @{};
        out[@"identityRows"] = gL23Rows.copy ?: @[];
        out[@"activeRun"] = gL23Run ?: @{};
        out[@"pageEverObservedInRun"] = @(gL23PageObserved);
        out[@"maxObservationsPerSource"] = @16; out[@"maxObservationsPerRun"] = @512;
        out[@"maxIdentityRows"] = @128; out[@"maxResolvedClasses"] = @16;
        out[@"requestInvokedByAnalysis"] = @NO; out[@"subscriptionInvokedByAnalysis"] = @NO;
        out[@"navigationByAnalysis"] = @NO; out[@"businessActionsEnabled"] = @NO;
        out[@"pageIndependentIdentityProven"] = @NO;
        out[@"apmResultIsDecodedResponse"] = @NO;
        out[@"swiftLazyIvarsRead"] = @NO;
        return out.copy;
    }
}

static NSArray *XCAL23MethodCatalog(Class cls) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSUInteger level = 0; cls && level < 3 && out.count < 80; level++, cls = class_getSuperclass(cls)) {
        unsigned int count = 0; Method *methods = class_copyMethodList(cls, &count);
        for (unsigned int i = 0; i < count && out.count < 80; i++) {
            NSString *selector = NSStringFromSelector(method_getName(methods[i]));
            NSString *lower = selector.lowercaseString;
            BOOL relevant = NO;
            for (NSString *token in @[@"load",@"fetch",@"refresh",@"request",@"reload",@"data",@"tableview",@"filter"])
                if ([lower containsString:token]) { relevant = YES; break; }
            if (!relevant || selector.length > 192) continue;
            const char *abi = method_getTypeEncoding(methods[i]);
            [out addObject:@{ @"selector":selector, @"encoding":abi ? [NSString stringWithUTF8String:abi] : @"missing",
                @"declaringClass":NSStringFromClass(cls) ?: @"unknown", @"methodInvokedByAnalysis":@NO }];
        }
        free(methods);
    }
    return out.copy;
}

static NSDictionary *XCAL23TableShape(id value) {
    if (![value isKindOfClass:UITableView.class] || !NSThread.isMainThread) return @{};
    UITableView *table = value;
    id dataSource = table.dataSource, delegate = table.delegate;
    NSMutableDictionary *out = [@{ @"tableClass":XCAAIClass(value),
        @"dataSourceClass":XCAAIClass(dataSource), @"delegateClass":XCAAIClass(delegate),
        @"source":@"host_returned_table_existing_uikit_properties", @"swiftLazyIvarsRead":@NO } mutableCopy];
    for (id object in @[dataSource ?: NSNull.null, delegate ?: NSNull.null]) {
        if (object == NSNull.null) continue;
        NSString *name = XCAAIClass(object);
        @synchronized (gL23Lock) {
            if (!gL23ResolvedClasses[name] && gL23ResolvedClasses.count < 16)
                gL23ResolvedClasses[name] = @{ @"class":name, @"source":@"comment_controller_returned_table",
                    @"methods":XCAL23MethodCatalog(object_getClass(object)), @"methodInvokedByAnalysis":@NO };
        }
    }
    return out.copy;
}

static NSDictionary *XCAL23RowSnapshot(id object) {
    if (!object || gL23ReadingDepth) return @{};
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    gL23ReadingDepth++;
    @try {
        Class cellClass = NSClassFromString(@"_TtC14XYMessageUIKit24InteractMessageCellModel");
        Class modelClass = NSClassFromString(@"_TtC12XYMessageKit20InteractMessageModel");
        id model = cellClass && [object isKindOfClass:cellClass] ? XCAAIObject(object, @"raw") : object;
        if (!modelClass || ![model isKindOfClass:modelClass]) return @{};
        id user = XCAAIObject(model, @"userInfo"), content = XCAAIObject(model, @"contentInfo");
        id cover = XCAAIObject(model, @"coverInfo"), reference = XCAAIObject(model, @"referenceInfo");
        NSString *userID = XCAAIIdentity(XCAAIObject(user, @"userId"));
        NSString *commentID = XCAAIIdentity(XCAAIObject(content, @"id"));
        NSString *noteID = XCAAIIdentity(XCAAIObject(cover, @"id"));
        NSString *referenceID = XCAAIIdentity(XCAAIObject(reference, @"id"));
        NSString *interactionID = XCAAIIdentity(XCAAIObject(model, @"id"));
        out[@"interactionID"] = interactionID ?: @"";
        out[@"commentID"] = commentID ?: @""; out[@"noteID"] = noteID ?: @""; out[@"userID"] = userID ?: @"";
        out[@"identityComplete"] = @(commentID.length && noteID.length && userID.length);
        out[@"schemaProvenance"] = @"same_native_interaction_user_content_cover_fields";
        for (NSString *name in @[@"type",@"timestamp"]) {
            SEL selector = NSSelectorFromString(name);
            Method method = class_getInstanceMethod(object_getClass(model), selector);
            const char *abi = method ? method_getTypeEncoding(method) : NULL;
            if (abi && strcmp(abi, "q16@0:8") == 0)
                out[name] = @(((NSInteger (*)(id, SEL))objc_msgSend)(model, selector));
        }
        out[@"numericMeaningVerified"] = @NO;
        out[@"referencePresent"] = @(reference != nil); out[@"referenceID"] = referenceID ?: @"";
        out[@"referenceRoleVerified"] = @NO; out[@"parentCommentIDProven"] = @NO;
        id desc = XCAAIObject(XCAAIObject(model, @"descInfo"), @"content");
        if ([desc isKindOfClass:NSString.class] && [desc length] <= 160) out[@"nativeDescription"] = desc;
        id footnote = XCAAIObject(XCAAIObject(model, @"descInfo"), @"footnote");
        if ([footnote isKindOfClass:NSString.class] && [footnote length] <= 160) out[@"nativeFootnote"] = footnote;
        id link = XCAAIObject(content, @"link");
        if ([link isKindOfClass:NSString.class]) {
            out[@"contentLinkShape"] = XCAAILinkShape(link);
            out[@"contentLinkIdentity"] = XCAAILinkIdentity(link);
        }
        id text = XCAAIObject(content, @"content");
        out[@"commentTextAvailable"] = @([text isKindOfClass:NSString.class] && [text length] > 0);
        out[@"rawCommentTextRecorded"] = @NO;
        out[@"pageIndependentIdentityProven"] = @NO;
        out[@"ownRootSemanticProofAvailable"] = @NO;
    } @catch (__unused NSException *exception) {
        out[@"snapshotReadFailed"] = @YES;
    } @finally { gL23ReadingDepth--; }
    return out.copy;
}

static void XCAL23Observe(NSDictionary *context, id host, id value, NSString *source,
                         NSString *counter, NSDictionary *extra, BOOL external) {
    if (!context || !source.length) return;
    id primitiveSnapshot = nil;
    if ([value isKindOfClass:NSDictionary.class] || [value isKindOfClass:NSArray.class]) {
        XCAListCalibrationSnapshotBeginV23();
        @try {
            NSUInteger budget = 160;
            primitiveSnapshot = XCAPayloadV9Snapshot(XCAAIEventShape(value, 0, &budget) ?: @{});
        } @catch (__unused NSException *exception) {}
        @finally { XCAListCalibrationSnapshotEndV23(); }
    }
    NSDictionary *table = [source isEqual:@"InteractCommentAndATViewConroller.gestureConflictTableView"] ? XCAL23TableShape(value) : @{};
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!XCAL23Enabled() || !XCAAICurrent(context)) return;
        @synchronized (gL23Lock) {
            if (![gL23Run[@"runID"] isEqual:context[@"runID"]]) return;
            NSUInteger sourceCount = [gL23SourceCounts[source] unsignedIntegerValue];
            if (sourceCount >= 16 || [gL23Diagnostics[@"observationCount"] unsignedIntegerValue] >= 512) {
                gL23Diagnostics[@"observationLimitReached"] = @YES; return;
            }
            /* Setters may run during model assembly. Read the same retained
             * model only after the host invocation has returned. */
            NSDictionary *row = XCAL23RowSnapshot(host);
            if (!row.count) row = XCAL23RowSnapshot(value);
            gL23SourceCounts[source] = @(sourceCount + 1);
            gL23Diagnostics[@"observationCount"] = @([gL23Diagnostics[@"observationCount"] unsignedIntegerValue] + 1);
            if (counter.length) gL23Diagnostics[counter] = @([gL23Diagnostics[counter] unsignedIntegerValue] + 1);
            if ([extra[@"requestTimingAnchorOnly"] boolValue]) gL23Diagnostics[@"requestAnchorCount"] = @([gL23Diagnostics[@"requestAnchorCount"] unsignedIntegerValue] + 1);
            if ([extra[@"responseTimingAnchorOnly"] boolValue]) gL23Diagnostics[@"responseAnchorCount"] = @([gL23Diagnostics[@"responseAnchorCount"] unsignedIntegerValue] + 1);
            BOOL forcedPage = [extra[@"page_present"] boolValue];
            if (forcedPage || [context[@"v23PagePresent"] boolValue]) gL23PageObserved = YES;
            if (external && (gL23ExternalCoverage[source] || gL23ExternalCoverage.count < 64)) {
                gL23ExternalCoverage[source] = @{ @"source":source, @"observationCount":@(sourceCount + 1),
                    @"counter":counter ?: @"", @"existingObserverAdapter":@YES, @"additionalHookInstalled":@NO };
            }
            NSMutableDictionary *detail = [extra mutableCopy] ?: [NSMutableDictionary dictionary];
            detail[@"pathFamily"] = @"actual_interaction_list_calibration";
            detail[@"page_present"] = @(forcedPage || [context[@"v23PagePresent"] boolValue]);
            detail[@"page_presence_known"] = @(forcedPage || [context[@"v23PagePresenceKnown"] boolValue]);
            detail[@"pageEverObservedInRun"] = @(gL23PageObserved);
            detail[@"pageIndependentIdentityProven"] = @NO;
            detail[@"calibrationEvidenceOnly"] = @YES;
            detail[@"observedScreenAtCapture"] = context[@"v23ObservedScreen"] ?: @"external_capture";
            detail[@"hostCallForwardedUnchanged"] = @YES;
            detail[@"callbackInvokedByAnalysis"] = @NO;
            detail[@"sourceObservationIndex"] = @(sourceCount + 1);
            if (row.count) {
                detail[@"nativeRowSnapshot"] = row;
                detail[@"nativeRowReadDeferredToMainQueue"] = @YES;
                detail[@"nativeRowSnapshotAt"] = @(NSDate.date.timeIntervalSince1970);
            }
            if (table.count) detail[@"returnedTableShape"] = table;
            if ([row[@"identityComplete"] boolValue]) {
                NSString *key = [NSString stringWithFormat:@"%@/%@/%@", row[@"commentID"], row[@"noteID"], row[@"userID"]];
                if (![gL23RowKeys containsObject:key] && gL23Rows.count < 128) {
                    [gL23RowKeys addObject:key];
                    NSMutableDictionary *saved = [row mutableCopy];
                    saved[@"eventSource"] = source; saved[@"capturedAt"] = context[@"capturedAt"] ?: @0;
                    saved[@"page_present"] = detail[@"page_present"];
                    saved[@"page_presence_known"] = detail[@"page_presence_known"];
                    saved[@"pageEverObservedInRun"] = @(gL23PageObserved);
                    [gL23Rows addObject:saved.copy]; gL23Diagnostics[@"completeRowCount"] = @(gL23Rows.count);
                }
            }
            XCAListCalibrationSnapshotBeginV23();
            @try {
                detail[@"eventSource"] = source; detail[@"capturedAt"] = context[@"capturedAt"] ?: @0;
                detail[@"hostClass"] = XCAAIClass(host); detail[@"payloadClass"] = XCAAIClass(value);
                detail[@"hostInvocationOnly"] = @YES; detail[@"businessActionsEnabled"] = @NO;
                detail[@"navigationByAnalysis"] = @NO; detail[@"requestInvokedByAnalysis"] = @NO;
                detail[@"subscriptionInvokedByAnalysis"] = @NO;
                detail[@"pageContaminated"] = @(gRuntime.backendEvidenceContaminated);
                if (primitiveSnapshot) {
                    detail[@"payloadSnapshot"] = primitiveSnapshot;
                    detail[@"primitivePayloadSnapshotCapturedSynchronously"] = @YES;
                } else if ([value isKindOfClass:NSAttributedString.class]) {
                    NSString *text = [value string];
                    detail[@"attributedTextLength"] = @(text.length);
                    if ([source containsString:@"setDescAttribuedText:"] && text.length <= 160)
                        detail[@"nativeDescriptionText"] = text;
                    detail[@"rawAttributedTextRecorded"] = @([source containsString:@"setDescAttribuedText:"] && text.length <= 160);
                } else if ([value isKindOfClass:NSString.class]) {
                    detail[@"payloadStringLength"] = @([value length]); detail[@"rawStringRecorded"] = @NO;
                }
                XCAEvent(gRuntime, @"backend_list_calibration_observed", detail.copy);
            } @catch (__unused NSException *exception) {}
            @finally { XCAListCalibrationSnapshotEndV23(); }
        }
    });
}

/* Existing wrappers feed this adapter rather than wrapping a selector twice. */
static void XCAListCalibrationExternalV23(NSDictionary *context, id host, id payload,
    NSString *source, NSString *counter, NSDictionary *extra) {
    if (gL23ReadingDepth || gRuntime.probing || !XCAL23Enabled() || !context) return;
    @try {
        NSMutableDictionary *enriched = [context mutableCopy];
        NSDictionary *page = XCAL23Capture();
        for (NSString *key in @[@"v23PagePresent",@"v23PagePresenceKnown",@"v23ObservedScreen"])
            if (page[key]) enriched[key] = page[key];
        XCAL23Observe(enriched.copy, host, payload, source, counter, extra, YES);
    } @catch (__unused NSException *exception) {}
}

#define XCA_L23_GETTER(NAME, ORIGINAL, SOURCE) \
static id NAME(id self, SEL selector) { \
    NSDictionary *context = nil; \
    @try { context = XCAL23Capture(); } @catch (__unused NSException *exception) {} \
    id result = ORIGINAL ? ORIGINAL(self, selector) : nil; \
    @try { XCAL23Observe(context, self, result, SOURCE, @"modelCount", @{ @"provenance":@"host_existing_getter_return" }, NO); } \
    @catch (__unused NSException *exception) {} \
    return result; \
}
XCA_L23_GETTER(XCAL23Table, gL23Table, @"InteractCommentAndATViewConroller.gestureConflictTableView")
XCA_L23_GETTER(XCAL23APM, gL23APM, @"InteractCommentAndATViewConroller.apmTracker")
XCA_L23_GETTER(XCAL23EventHub, gL23EventHub, @"InteractCommentAndATViewConroller.eventHub")
XCA_L23_GETTER(XCAL23ModelID, gL23ModelID, @"InteractMessageModel.id")
XCA_L23_GETTER(XCAL23User, gL23User, @"InteractMessageModel.userInfo")
XCA_L23_GETTER(XCAL23Content, gL23Content, @"InteractMessageModel.contentInfo")
XCA_L23_GETTER(XCAL23Reference, gL23Reference, @"InteractMessageModel.referenceInfo")
XCA_L23_GETTER(XCAL23Cover, gL23Cover, @"InteractMessageModel.coverInfo")
XCA_L23_GETTER(XCAL23RawJSON, gL23RawJSON, @"InteractMessageModel.rawJSONDictionary")
XCA_L23_GETTER(XCAL23ReferenceComment, gL23ReferenceComment, @"InteractMessageModel.mapRefrenceToPHNoteComment")
XCA_L23_GETTER(XCAL23DSLData, gL23DSLData, @"InteractMessageCellModel.dslDataDictionary")
XCA_L23_GETTER(XCAL23CellUser, gL23CellUser, @"InteractMessageCellModel.userId")
XCA_L23_GETTER(XCAL23CellUnique, gL23CellUnique, @"InteractMessageCellModel.uniqueIdentifier")
#undef XCA_L23_GETTER

#define XCA_L23_SETTER(NAME, ORIGINAL, SOURCE) \
static void NAME(id self, SEL selector, id value) { \
    NSDictionary *context = nil; \
    @try { context = XCAL23Capture(); } @catch (__unused NSException *exception) {} \
    if (ORIGINAL) ORIGINAL(self, selector, value); \
    @try { XCAL23Observe(context, self, value, SOURCE, @"modelCount", @{ @"provenance":@"host_existing_model_setter" }, NO); } \
    @catch (__unused NSException *exception) {} \
}
XCA_L23_SETTER(XCAL23DSLSetter, gL23DSLSetter, @"InteractMessageModel.setDsl:")
XCA_L23_SETTER(XCAL23EngagedSetter, gL23EngagedSetter, @"InteractMessageModel.setEngagedInfo:")
XCA_L23_SETTER(XCAL23GuidanceSetter, gL23GuidanceSetter, @"InteractMessageModel.setGuidanceInfo:")
XCA_L23_SETTER(XCAL23DescTextSetter, gL23DescTextSetter, @"InteractMessageCellModel.setDescAttribuedText:")
XCA_L23_SETTER(XCAL23ReferenceTextSetter, gL23ReferenceTextSetter, @"InteractMessageCellModel.setReferenceAttribuedText:")
XCA_L23_SETTER(XCAL23ContentTextSetter, gL23ContentTextSetter, @"InteractMessageCellModel.setContentAttribuedText:")
XCA_L23_SETTER(XCAL23BizExtraSetter, gL23BizExtraSetter, @"InteractMessageCellModel.setBizExtraInfo:")
#undef XCA_L23_SETTER

#define XCA_L23_INTEGER(NAME, ORIGINAL, SOURCE, KEY) \
static NSInteger NAME(id self, SEL selector) { \
    NSDictionary *context = nil; \
    @try { context = XCAL23Capture(); } @catch (__unused NSException *exception) {} \
    NSInteger result = ORIGINAL ? ORIGINAL(self, selector) : 0; \
    @try { XCAL23Observe(context, self, nil, SOURCE, @"modelCount", @{ KEY:@(result), @"numericMeaningVerified":@NO }, NO); } \
    @catch (__unused NSException *exception) {} \
    return result; \
}
XCA_L23_INTEGER(XCAL23Type, gL23Type, @"InteractMessageModel.type", @"nativeType")
XCA_L23_INTEGER(XCAL23Timestamp, gL23Timestamp, @"InteractMessageModel.timestamp", @"nativeTimestamp")
#undef XCA_L23_INTEGER

static void XCAL23PageLoad(id self, SEL selector) {
    NSDictionary *context = nil;
    @try { context = XCAL23Capture(); } @catch (__unused NSException *exception) {}
    if (gL23PageLoad) gL23PageLoad(self, selector);
    @try { XCAL23Observe(context, self, nil, @"InteractCommentAndATViewConroller.viewDidLoad", @"lifecycleCount",
        @{ @"page_present":@YES, @"pageLifecycleAnchor":@YES }, NO); }
    @catch (__unused NSException *exception) {}
}

#define XCA_L23_APPEAR(NAME, ORIGINAL, SOURCE) \
static void NAME(id self, SEL selector, BOOL animated) { \
    NSDictionary *context = nil; \
    @try { context = XCAL23Capture(); } @catch (__unused NSException *exception) {} \
    if (ORIGINAL) ORIGINAL(self, selector, animated); \
    @try { XCAL23Observe(context, self, nil, SOURCE, @"lifecycleCount", @{ @"page_present":@YES, @"pageLifecycleAnchor":@YES }, NO); } \
    @catch (__unused NSException *exception) {} \
}
XCA_L23_APPEAR(XCAL23PageWillAppear, gL23PageWillAppear, @"InteractCommentAndATViewConroller.viewWillAppear:")
XCA_L23_APPEAR(XCAL23PageDidAppear, gL23PageDidAppear, @"InteractCommentAndATViewConroller.viewDidAppear:")
#undef XCA_L23_APPEAR

static void XCAL23RequestStart(id self, SEL selector) {
    NSDictionary *context = nil;
    @try { context = XCAL23Capture(); } @catch (__unused NSException *exception) {}
    if (gL23RequestStart) gL23RequestStart(self, selector);
    @try { XCAL23Observe(context, self, nil, @"InteractPageInstanceAPMTracker.startRequestData", @"requestCount",
        @{ @"requestTimingAnchorOnly":@YES, @"requestParametersAvailable":@NO, @"commentControllerBindingVerified":@NO }, NO); }
    @catch (__unused NSException *exception) {}
}

static void XCAL23RequestResult(id self, SEL selector, BOOL success, NSInteger count) {
    NSDictionary *context = nil;
    @try { context = XCAL23Capture(); } @catch (__unused NSException *exception) {}
    if (gL23RequestResult) gL23RequestResult(self, selector, success, count);
    @try { XCAL23Observe(context, self, nil, @"InteractPageInstanceAPMTracker.requestDataResultWithSucces:count:", @"responseCount",
        @{ @"responseTimingAnchorOnly":@YES, @"decodedResponseAvailable":@NO, @"nativeSuccess":@(success),
            @"nativeResultCount":@(count), @"commentControllerBindingVerified":@NO }, NO); }
    @catch (__unused NSException *exception) {}
}

static void XCAL23InstallHook(XCARuntime *runtime, NSString *className, NSString *selector,
    const char *encoding, IMP wrapper, IMP *original) {
    Class cls = NSClassFromString(className);
    Method method = cls ? class_getInstanceMethod(cls, NSSelectorFromString(selector)) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    BOOL compatible = actual && strcmp(actual, encoding) == 0;
    NSString *key = [NSString stringWithFormat:@"-[%@ %@]", className, selector];
    if (compatible) XCAEvidenceHook(cls, selector, encoding, wrapper, original, NO, runtime);
    BOOL installed = compatible && original && *original != NULL;
    gL23Coverage[key] = @{ @"class":className, @"selector":selector,
        @"expectedEncoding":[NSString stringWithUTF8String:encoding],
        @"actualEncoding":actual ? [NSString stringWithUTF8String:actual] : @"missing",
        @"installed":@(installed), @"failureReason":installed ? @"" :
            (!compatible ? (method ? @"abi_mismatch" : @"missing_method") : @"original_imp_missing"),
        @"invocationOnly":@YES };
}

static void XCAInstallListCalibrationV23(XCARuntime *runtime) {
    if (gL23Installed) return;
    gL23Lock = [[NSObject alloc] init]; gL23Coverage = [NSMutableDictionary dictionary];
#define XCA_L23_INSTALL(CLASS, SELECTOR, ENCODING, WRAPPER, ORIGINAL) \
    XCAL23InstallHook(runtime, CLASS, SELECTOR, ENCODING, (IMP)WRAPPER, (IMP *)&ORIGINAL)
    XCA_L23_INSTALL(@"_TtC14XYMessageUIKit33InteractCommentAndATViewConroller", @"viewDidLoad", "v16@0:8", XCAL23PageLoad, gL23PageLoad);
    XCA_L23_INSTALL(@"_TtC14XYMessageUIKit33InteractCommentAndATViewConroller", @"viewWillAppear:", "v20@0:8B16", XCAL23PageWillAppear, gL23PageWillAppear);
    XCA_L23_INSTALL(@"_TtC14XYMessageUIKit33InteractCommentAndATViewConroller", @"viewDidAppear:", "v20@0:8B16", XCAL23PageDidAppear, gL23PageDidAppear);
    XCA_L23_INSTALL(@"_TtC14XYMessageUIKit33InteractCommentAndATViewConroller", @"gestureConflictTableView", "@16@0:8", XCAL23Table, gL23Table);
    XCA_L23_INSTALL(@"_TtC14XYMessageUIKit33InteractCommentAndATViewConroller", @"apmTracker", "@16@0:8", XCAL23APM, gL23APM);
    XCA_L23_INSTALL(@"_TtC14XYMessageUIKit33InteractCommentAndATViewConroller", @"eventHub", "@16@0:8", XCAL23EventHub, gL23EventHub);
    XCA_L23_INSTALL(@"_TtC14XYMessageUIKit30InteractPageInstanceAPMTracker", @"startRequestData", "v16@0:8", XCAL23RequestStart, gL23RequestStart);
    XCA_L23_INSTALL(@"_TtC14XYMessageUIKit30InteractPageInstanceAPMTracker", @"requestDataResultWithSucces:count:", "v28@0:8B16q20", XCAL23RequestResult, gL23RequestResult);
    XCA_L23_INSTALL(@"_TtC12XYMessageKit20InteractMessageModel", @"id", "@16@0:8", XCAL23ModelID, gL23ModelID);
    XCA_L23_INSTALL(@"_TtC12XYMessageKit20InteractMessageModel", @"userInfo", "@16@0:8", XCAL23User, gL23User);
    XCA_L23_INSTALL(@"_TtC12XYMessageKit20InteractMessageModel", @"contentInfo", "@16@0:8", XCAL23Content, gL23Content);
    XCA_L23_INSTALL(@"_TtC12XYMessageKit20InteractMessageModel", @"referenceInfo", "@16@0:8", XCAL23Reference, gL23Reference);
    XCA_L23_INSTALL(@"_TtC12XYMessageKit20InteractMessageModel", @"coverInfo", "@16@0:8", XCAL23Cover, gL23Cover);
    XCA_L23_INSTALL(@"_TtC12XYMessageKit20InteractMessageModel", @"rawJSONDictionary", "@16@0:8", XCAL23RawJSON, gL23RawJSON);
    XCA_L23_INSTALL(@"_TtC12XYMessageKit20InteractMessageModel", @"mapRefrenceToPHNoteComment", "@16@0:8", XCAL23ReferenceComment, gL23ReferenceComment);
    XCA_L23_INSTALL(@"_TtC12XYMessageKit20InteractMessageModel", @"type", "q16@0:8", XCAL23Type, gL23Type);
    XCA_L23_INSTALL(@"_TtC12XYMessageKit20InteractMessageModel", @"timestamp", "q16@0:8", XCAL23Timestamp, gL23Timestamp);
    XCA_L23_INSTALL(@"_TtC12XYMessageKit20InteractMessageModel", @"setDsl:", "v24@0:8@16", XCAL23DSLSetter, gL23DSLSetter);
    XCA_L23_INSTALL(@"_TtC12XYMessageKit20InteractMessageModel", @"setEngagedInfo:", "v24@0:8@16", XCAL23EngagedSetter, gL23EngagedSetter);
    XCA_L23_INSTALL(@"_TtC12XYMessageKit20InteractMessageModel", @"setGuidanceInfo:", "v24@0:8@16", XCAL23GuidanceSetter, gL23GuidanceSetter);
    XCA_L23_INSTALL(@"_TtC14XYMessageUIKit24InteractMessageCellModel", @"setDescAttribuedText:", "v24@0:8@16", XCAL23DescTextSetter, gL23DescTextSetter);
    XCA_L23_INSTALL(@"_TtC14XYMessageUIKit24InteractMessageCellModel", @"setReferenceAttribuedText:", "v24@0:8@16", XCAL23ReferenceTextSetter, gL23ReferenceTextSetter);
    XCA_L23_INSTALL(@"_TtC14XYMessageUIKit24InteractMessageCellModel", @"setContentAttribuedText:", "v24@0:8@16", XCAL23ContentTextSetter, gL23ContentTextSetter);
    XCA_L23_INSTALL(@"_TtC14XYMessageUIKit24InteractMessageCellModel", @"setBizExtraInfo:", "v24@0:8@16", XCAL23BizExtraSetter, gL23BizExtraSetter);
    XCA_L23_INSTALL(@"_TtC14XYMessageUIKit24InteractMessageCellModel", @"dslDataDictionary", "@16@0:8", XCAL23DSLData, gL23DSLData);
    XCA_L23_INSTALL(@"_TtC14XYMessageUIKit24InteractMessageCellModel", @"userId", "@16@0:8", XCAL23CellUser, gL23CellUser);
    XCA_L23_INSTALL(@"_TtC14XYMessageUIKit24InteractMessageCellModel", @"uniqueIdentifier", "@16@0:8", XCAL23CellUnique, gL23CellUnique);
#undef XCA_L23_INSTALL
    gL23Installed = YES;
    runtime.diag[@"XCA_LIST_CALIBRATION_V23"] = @YES;
    runtime.diag[@"V23ListCalibrationHookTargets"] = @(gL23Coverage.count);
}
