/* Observe the host's already executing serializers. Captured request context
 * determines route scope only; request identities are never response proof. */
typedef id (*XCAH23SerializerIMP)(id, SEL, id, id, id, id, id, NSError **);
typedef id (*XCAH23PreprocessorIMP)(id, SEL, id, NSUInteger, id, id, id, id, id, NSError **);
typedef id (*XCAH23AFSerializerIMP)(id, SEL, id, id, NSError **);
static XCAH23SerializerIMP gH23Serializer;
static XCAH23PreprocessorIMP gH23Edith, gH23Route;
static XCAH23AFSerializerIMP gH23AF;
static NSMutableDictionary *gH23Coverage;
static NSMutableDictionary *gH23Counts;
static NSDictionary *gH23Run;
static BOOL gH23Installed;
static __thread const void *gH23RequestScope;

static BOOL XCAH23ContextCurrent(NSDictionary *capture) {
    return capture && [capture[@"runID"] isEqual:gH23Run[@"runID"]] &&
        [capture[@"accountID"] isEqual:gH23Run[@"accountID"]] &&
        [capture[@"capturedAt"] doubleValue] >= [gH23Run[@"runStart"] doubleValue];
}

static NSDictionary *XCAH23CaptureRequest(id request, NSString *source) {
    @try {
        @synchronized (gH23Counts) {
            if (![gH23Run[@"runID"] length]) return nil;
            gH23Counts[source] = @([gH23Counts[source] unsignedIntegerValue] + 1);
        }
        if (![request isKindOfClass:NSURLRequest.class]) return nil;
        NSDictionary *capture = [XCANetworkObservationV33.shared captureExistingHostRequest:request source:source];
        @synchronized (gH23Counts) {
            if (!XCAH23ContextCurrent(capture)) return nil;
            NSString *selected = [source stringByAppendingString:@"/selectedResponseScope"];
            gH23Counts[selected] = @([gH23Counts[selected] unsignedIntegerValue] + 1);
        }
        return capture;
    } @catch (__unused NSException *exception) { return nil; }
}

static void XCAH23CaptureResponse(NSDictionary *capture, id data, id decoded, id response, id nativeError) {
    @try {
        @synchronized (gH23Counts) { if (!XCAH23ContextCurrent(capture)) return; }
        [XCANetworkObservationV33.shared observeExistingHostResponseData:[data isKindOfClass:NSData.class] ? data : nil
            decodedPayload:decoded response:[response isKindOfClass:NSURLResponse.class] ? response : nil
            error:[nativeError isKindOfClass:NSError.class] ? nativeError : nil capturedContext:capture];
    } @catch (__unused NSException *exception) {}
}

static id XCAH23Serialize(id self, SEL selector, id stream, id request, id response, id data, id nativeError, NSError **error) {
    NSDictionary *capture = XCAH23CaptureRequest(request, @"XYWorldSnake.JsonResponseSerializer.serializeDataWithSteam:request:response:data:error:error:");
    const void *previous = gH23RequestScope;
    gH23RequestScope = (__bridge const void *)capture;
    id result = nil;
    @try { result = gH23Serializer ? gH23Serializer(self, selector, stream, request, response, data, nativeError, error) : nil; }
    @finally { gH23RequestScope = previous; }
    XCAH23CaptureResponse(capture, data, result, response, nativeError);
    return result;
}

#define XCA_H23_PREPROCESSOR(NAME, ORIGINAL, SOURCE) \
static id NAME(id self, SEL selector, id object, NSUInteger options, id keyPath, id stream, id request, id response, id nativeError, NSError **error) { \
    NSDictionary *capture = XCAH23CaptureRequest(request, SOURCE); \
    const void *previous = gH23RequestScope; \
    gH23RequestScope = (__bridge const void *)capture; \
    id result = nil; \
    @try { result = ORIGINAL ? ORIGINAL(self, selector, object, options, keyPath, stream, request, response, nativeError, error) : nil; } \
    @finally { gH23RequestScope = previous; } \
    XCAH23CaptureResponse(capture, [object isKindOfClass:NSData.class] ? object : nil, result, response, nativeError); \
    return result; \
}
XCA_H23_PREPROCESSOR(XCAH23EdithPreprocess, gH23Edith, @"XYAPIRoute.XYAPIEdithRouteJsonPreprocessor.preprocess")
XCA_H23_PREPROCESSOR(XCAH23RoutePreprocess, gH23Route, @"XYAPIRoute.XYAPIRouteJsonPreprocessor.preprocess")
#undef XCA_H23_PREPROCESSOR

static id XCAH23AFSerialize(id self, SEL selector, id response, id data, NSError **error) {
    NSDictionary *capture = (__bridge NSDictionary *)gH23RequestScope;
    @try {
        @synchronized (gH23Counts) {
            if ([gH23Run[@"runID"] length]) {
                NSString *key = capture ? @"AFJSONResponseSerializer/scopedExistingRequest" : @"AFJSONResponseSerializer/noVerifiedRequestArgument";
                gH23Counts[key] = @([gH23Counts[key] unsignedIntegerValue] + 1);
            }
        }
    } @catch (__unused NSException *exception) {}
    id result = gH23AF ? gH23AF(self, selector, response, data, error) : nil;
    XCAH23CaptureResponse(capture, data, result, response, nil);
    return result;
}

static void XCAResetHostNetworkCalibrationV23(void) {
    if (!NSThread.isMainThread) return;
    if (!gH23Counts) gH23Counts = [NSMutableDictionary dictionary];
    @synchronized (gH23Counts) {
        gH23Run = @{@"runID":gRuntime.runID ?: @"", @"accountID":gRuntime.runAccountID ?: @"", @"runStart":@(gRuntime.runStart)};
        [gH23Counts removeAllObjects];
    }
}
static void XCAStopHostNetworkCalibrationV23(void) {
    @synchronized (gH23Counts) { gH23Run = @{}; }
}
static NSDictionary *XCAHostNetworkCalibrationDiagnosticsV23(void) {
    @synchronized (gH23Counts) {
        return @{@"mode":@"existing_host_json_response_serializers_v23", @"installed":@(gH23Installed),
            @"activeRun":gH23Run ?: @{}, @"callbackCoverage":gH23Coverage.copy ?: @{}, @"sourceObservationCounts":gH23Counts.copy ?: @{},
            @"declaredTargets":@4, @"countsAreNotUniqueHTTPRequests":@YES, @"responseIdentityJoinedFromRequest":@NO,
            @"AFRequiresVerifiedEnclosingRequestScope":@YES, @"requestInvokedByAnalysis":@NO,
            @"navigationInvokedByAnalysis":@NO, @"followOrSendInvokedByAnalysis":@NO};
    }
}
static void XCAInstallHostNetworkCalibrationV23(XCARuntime *runtime) {
    if (gH23Installed) return;
    gH23Coverage = [NSMutableDictionary dictionary];
    if (!gH23Counts) gH23Counts = [NSMutableDictionary dictionary];
#define XCA_H23_INSTALL(CLASS, SELECTOR, ENCODING, WRAPPER, ORIGINAL) \
    do { \
        Class cls = NSClassFromString(CLASS); SEL sel = NSSelectorFromString(SELECTOR); \
        Method method = cls ? class_getInstanceMethod(cls, sel) : NULL; \
        const char *actual = method ? method_getTypeEncoding(method) : NULL; \
        BOOL valid = actual && strcmp(actual, ENCODING) == 0; \
        NSString *key = [NSString stringWithFormat:@"%@/%@", CLASS, SELECTOR]; \
        if (valid) XCAEvidenceHook(cls, SELECTOR, ENCODING, (IMP)WRAPPER, (IMP *)&ORIGINAL, NO, runtime); \
        gH23Coverage[key] = ORIGINAL ? @"installed" : (method ? @"abi_mismatch_or_hook_rejected" : @"missing"); \
    } while (0)
    XCA_H23_INSTALL(@"_TtC12XYWorldSnake22JsonResponseSerializer", @"serializeDataWithSteam:request:response:data:error:error:", "@64@0:8@16@24@32@40@48^@56", XCAH23Serialize, gH23Serializer);
    XCA_H23_INSTALL(@"_TtC10XYAPIRoute31XYAPIEdithRouteJsonPreprocessor", @"preprocess:options:keyPath:steam:request:response:error:error:", "@80@0:8@16Q24@32@40@48@56@64^@72", XCAH23EdithPreprocess, gH23Edith);
    XCA_H23_INSTALL(@"_TtC10XYAPIRoute26XYAPIRouteJsonPreprocessor", @"preprocess:options:keyPath:steam:request:response:error:error:", "@80@0:8@16Q24@32@40@48@56@64^@72", XCAH23RoutePreprocess, gH23Route);
    XCA_H23_INSTALL(@"AFJSONResponseSerializer", @"responseObjectForResponse:data:error:", "@40@0:8@16@24^@32", XCAH23AFSerialize, gH23AF);
#undef XCA_H23_INSTALL
    gH23Installed = YES;
    runtime.diag[@"XCA_HOST_NETWORK_CALIBRATION_V23"] = @YES;
}
