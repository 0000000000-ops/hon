/* Parse an observed list response only; row identity never comes from a request. */
#import <CoreFoundation/CoreFoundation.h>
#import "XCAMentionsResponseV33.h"
#import "XCADurableInboxV33.h"

/* XCA_LI24_PORTABLE_BEGIN */
typedef enum {
    XCAL24TimeUnknown = 0,
    XCAL24TimeHistorical = 1,
    XCAL24TimeStartSecondAmbiguous = 2,
    XCAL24TimeAfterStartCandidate = 3,
    XCAL24TimeFutureRejected = 4
} XCAL24TimeState;

static double XCAL24NormalizeTime(double raw) {
    if (!isfinite(raw) || raw <= 0) return 0;
    double value = raw >= 1000000000000.0 ? raw / 1000.0 : raw;
    return value >= 946684800.0 && value <= 4102444800.0 ? value : 0;
}

static XCAL24TimeState XCAL24Freshness(double timestamp, double runStart, double responseAt) {
    if (!isfinite(timestamp) || timestamp <= 0 || !isfinite(runStart) || runStart <= 0 ||
        !isfinite(responseAt) || responseAt < runStart) return XCAL24TimeUnknown;
    if (timestamp > responseAt + 2.0) return XCAL24TimeFutureRejected;
    if (timestamp < floor(runStart)) return XCAL24TimeHistorical;
    if (timestamp <= runStart) return XCAL24TimeStartSecondAmbiguous;
    return XCAL24TimeAfterStartCandidate;
}

/* Relation state: -1 unknown, 0 observed absent/null, 1 observed non-null. */
static int XCAL24OwnRootCandidate(int complete, int ownerOwn, int relationState,
                                  long type, int selfComment, int noteConflict) {
    return complete && ownerOwn && relationState == 0 && type == 166 &&
        !selfComment && !noteConflict;
}
static int XCAL24NewSinceBaseline(int hasKey, int baselineRow, int baselineSeen, int duplicate) {
    return hasKey && !baselineRow && !baselineSeen && !duplicate;
}
static int XCAL24IndependentEvidenceAllowed(int complete, int independent, int existing,
                                           unsigned long count, unsigned long limit) {
    return complete && independent && (existing || count < limit);
}
static int XCAL28FullReturnedWindow(unsigned long sourceRows, unsigned long requestedSize) {
    return sourceRows >= 20 || (requestedSize >= 1 && requestedSize <= 50 && sourceRows >= requestedSize);
}
static int XCAL28IndependentRead(int verifiedProbe, int nativeScope, int httpRoute,
                                 int pageVerified, int pageContaminated, int commentPage,
                                 int globalContaminated, int independentOperation) {
    if (verifiedProbe && (nativeScope || httpRoute)) return pageVerified;
    return pageVerified && !pageContaminated && !commentPage &&
        (independentOperation || !globalContaminated);
}
/* XCA_LI24_PORTABLE_END */

static __weak XCARuntime *gLI24Runtime;
static NSObject *gLI24Lock;
static NSDictionary *gLI24Run;
static NSMutableDictionary *gLI24Stats;
static NSMutableDictionary *gLI24IndependentEvidence;
static NSMutableDictionary *gLI27ResponseSummaries, *gLI27RowIndexes;
static NSMutableArray *gLI24Rows, *gLI24Pages;
static NSMutableSet *gLI24CommentKeys, *gLI24BaselineKeys, *gLI24UserKeys;
static NSMutableSet *gLI24IndependentCommentKeys;
static NSSet *gLI27PreviousPageKeys;
static BOOL gLI24Installed, gLI24BaselineObserved;
static const NSUInteger XCAL24ResponseLimit = 64;
static const NSUInteger XCAL27ResponseObservationLimit = 128;
static const NSUInteger XCAL24RowLimit = 3200;
static const NSUInteger XCAL24PageLimit = 64;
static const NSUInteger XCAL24IndependentEvidenceLimit = 3200;
static const NSUInteger XCAL27RowsPerPageLimit = 50;

static NSDictionary *XCAL24Dict(id value) {
    return [value isKindOfClass:NSDictionary.class] ? value : @{};
}
static NSString *XCAL24ID(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length] > 192) return @"";
    NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-:."].invertedSet;
    return [value rangeOfCharacterFromSet:bad].location == NSNotFound ? value : @"";
}
static BOOL XCAL24Number(id value) {
    return [value isKindOfClass:NSNumber.class] &&
        CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID() && isfinite([value doubleValue]);
}
static void XCAL24Count(NSString *key, NSUInteger amount) {
    gLI24Stats[key] = @([gLI24Stats[key] unsignedIntegerValue] + amount);
}
static NSString *XCAL24FreshnessName(XCAL24TimeState state) {
    switch (state) {
        case XCAL24TimeHistorical: return @"timestamp_before_run_candidate";
        case XCAL24TimeStartSecondAmbiguous: return @"same_start_second_ambiguous";
        case XCAL24TimeAfterStartCandidate: return @"timestamp_after_run_start_candidate";
        case XCAL24TimeFutureRejected: return @"future_timestamp_rejected";
        default: return @"timestamp_missing_or_unrecognized";
    }
}
static BOOL XCAL24RouteFields(NSDictionary *route) {
    return [route[@"method"] isEqual:@"GET"] && [route[@"host"] isEqual:@"edith.xiaohongshu.com"] &&
        [route[@"path"] isEqual:@"/api/sns/v3/message/you/mentions"];
}
static BOOL XCAL24ExactRoute(NSDictionary *capture) {
    return [capture[@"finalResponseReadRouteVerified"] boolValue] &&
        XCAL24RouteFields(XCAL24Dict(capture[@"finalResponseRoute"]));
}
static BOOL XCAL24NativeReadScope(NSDictionary *capture) {
    return [capture[@"nativeRequestRouteVerified"] boolValue] && [capture[@"nativeReadCallbackVerified"] boolValue] &&
        [capture[@"pluginReadProbe"] boolValue] && [capture[@"probeOriginVerified"] boolValue] &&
        [XCAL24ID(capture[@"readProbeOperationID"]) length] > 0 &&
        XCAL24RouteFields(XCAL24Dict(capture[@"requestedRoute"]));
}

static void XCAResetListIdentityV33(void) {
    if (!NSThread.isMainThread) return;
    @synchronized (gLI24Lock) {
        XCARuntime *runtime = gLI24Runtime;
        gLI24Run = runtime.backendArrivalAnalysisEnabled && runtime.analyzing ?
            @{ @"runID":runtime.runID ?: @"", @"accountID":runtime.runAccountID ?: @"",
               @"runStart":@(runtime.runStart) } : @{};
        gLI24Stats = [@{ @"responseCount":@0, @"acceptedResponseObservationCount":@0,
            @"http200ListResponseCount":@0, @"nativeCallbackListResponseCount":@0,
            @"nativeDecodedListResponseCount":@0, @"duplicateResponseEvidenceCount":@0,
            @"noOverlapAfterBaselineResponseCount":@0, @"fullWindowAfterBaselineResponseCount":@0,
            @"noOverlapFullWindowResponseCount":@0, @"uniqueRowCount":@0, @"completeIdentityRowCount":@0,
            @"duplicateCommentObservationCount":@0, @"distinctEligibleUserCount":@0,
            @"duplicateEligibleUserObservationCount":@0, @"ownRootCandidateRowCount":@0,
            @"timestampAfterStartCandidateCount":@0, @"newSinceFirstListCandidateCount":@0,
            @"pageIndependentCompleteRowCount":@0, @"diagnosticOnlyCompleteRowCount":@0,
            @"historicalTimestampCandidateCount":@0, @"ambiguousFreshnessCount":@0,
            @"referencePresentRowCount":@0, @"unknownReferenceRowCount":@0,
            @"truncatedResponseCount":@0, @"rowCapacityDrops":@0, @"responseCapacityDrops":@0,
            @"invalidResponseCount":@0, @"latestResponseSummary":@{} } mutableCopy];
        gLI24Rows = [NSMutableArray array]; gLI24Pages = [NSMutableArray array];
        gLI24CommentKeys = [NSMutableSet set]; gLI24BaselineKeys = [NSMutableSet set]; gLI24UserKeys = [NSMutableSet set];
        gLI24IndependentEvidence = [NSMutableDictionary dictionary];
        gLI27ResponseSummaries = [NSMutableDictionary dictionary];
        gLI27RowIndexes = [NSMutableDictionary dictionary];
        gLI27PreviousPageKeys = [NSSet set];
        gLI24IndependentCommentKeys = [NSMutableSet set];
        gLI24BaselineObserved = NO;
    }
}
static void XCAStopListIdentityV33(void) {
    if (!NSThread.isMainThread) return;
    @synchronized (gLI24Lock) { gLI24Run = @{}; }
}
static NSDictionary *XCAListIdentityDiagnosticsV33(void) {
    @synchronized (gLI24Lock) {
        NSMutableDictionary *out = [gLI24Stats mutableCopy] ?: [NSMutableDictionary dictionary];
        out[@"mode"] = @"durable_mentions_identity_before_diagnostic_retention_v28";
        out[@"installed"] = @(gLI24Installed); out[@"activeRun"] = gLI24Run ?: @{};
        out[@"identityRows"] = gLI24Rows.copy ?: @[]; out[@"observedPages"] = gLI24Pages.copy ?: @[];
        out[@"pageIndependentIdentityObservations"] = gLI24IndependentEvidence.allValues.copy ?: @[];
        out[@"pageIndependentUniqueCommentCount"] = @(gLI24IndependentCommentKeys.count);
        out[@"pageIndependentDistinctOperationIdentityCount"] = @(gLI24IndependentEvidence.count);
        out[@"firstObservedListBaselineAvailable"] = @(gLI24BaselineObserved);
        out[@"maxResponsesPerRun"] = @(XCAL24ResponseLimit); out[@"maxUniqueRowsPerRun"] = @(XCAL24RowLimit);
        out[@"maxResponseObservationsPerRun"] = @(XCAL27ResponseObservationLimit);
        out[@"maxProjectedRowsPerResponse"] = @(XCAL27RowsPerPageLimit);
        out[@"responseCountMeansDistinctOperationOrObservedRequest"] = @YES;
        out[@"nativeAndHTTPEvidenceMergedByOperation"] = @YES;
        out[@"maxPageSummariesPerRun"] = @(XCAL24PageLimit);
        out[@"maxPageIndependentEvidenceRows"] = @(XCAL24IndependentEvidenceLimit);
        out[@"independentObservationCountsIncludeRepeatedNetworkAndNativeCallbacks"] = @YES;
        out[@"independentEvidenceDoesNotAlterBaselineOrFreshness"] = @YES;
        out[@"requestInvokedByAnalysis"] = @NO; out[@"subscriptionInvokedByAnalysis"] = @NO;
        out[@"navigationByAnalysis"] = @NO; out[@"businessActionsEnabled"] = @NO;
        out[@"paginationCompleteProven"] = @NO; out[@"deliveryOrExecutionDedupProven"] = @NO;
        out[@"timestampSemanticRoleVerified"] = @NO; out[@"newCommentSemanticProofAvailable"] = @NO;
        out[@"baselineIsPartialObservedListOnly"] = @YES;
        out[@"baselinePartial"] = @([gLI24Stats[@"baselinePartial"] boolValue]);
        out[@"sameTimestampAsRunStartIsAmbiguous"] = @YES;
        out[@"userDedupScope"] = @"current_run_current_account_observed_candidate_rows_only";
        out[@"nativeCallbackDoesNotEstablishHTTPStatus"] = @YES;
        out[@"nativeDecodedMessagesDoNotInventServerSuccess"] = @YES;
        out[@"noOverlapIsCoverageUnknownNotMissedCommentProof"] = @YES;
        out[@"continuousOrCompleteCoverageProven"] = @NO;
        out[@"durableObservationBeforeDiagnosticCapacity"] = @YES;
        out[@"durableFreshnessUsesPersistedEnableTime"] = @YES;
        out[@"diagnosticWindowIsNotInboxLifetime"] = @YES;
        out[@"verifiedPluginReadIgnoresPriorUIContamination"] = @YES;
        return out.copy;
    }
}

static NSDictionary *XCAL24Row(NSDictionary *raw, NSDictionary *capture, BOOL baselineResponse, BOOL baselineRow,
                               BOOL diagnosticOnly, BOOL pageIndependentRead) {
    NSDictionary *content = XCAL24Dict(raw[@"main_content_info"]), *background = XCAL24Dict(raw[@"background_info"]);
    NSDictionary *user = XCAL24Dict(raw[@"user_info"]), *extra = XCAL24Dict(raw[@"extra_info"]);
    NSDictionary *reference = XCAL24Dict(raw[@"reference_info"]);
    NSDictionary *presence = XCAL24Dict(raw[@"v24ProjectionFieldPresence"]);
    BOOL projected = [raw[@"v24ProjectedWholeRow"] boolValue] && presence[@"reference_info"] != nil;
    NSString *commentID = XCAL24ID(content[@"biz_id"]), *noteID = XCAL24ID(background[@"biz_id"]);
    NSString *userID = XCAL24ID(user[@"user_id"]), *ownerID = XCAL24ID(extra[@"noteUserId"]);
    NSString *extraNote = XCAL24ID(extra[@"noteId"]), *parentID = XCAL24ID(reference[@"biz_id"]);
    NSString *interactionID = XCAL24ID(raw[@"id"]), *account = gLI24Run[@"accountID"] ?: @"";
    BOOL complete = commentID.length && noteID.length && userID.length;
    BOOL ownerKnown = ownerID.length && account.length, ownerOwn = ownerKnown && [ownerID isEqual:account];
    BOOL noteConflict = extraNote.length && noteID.length && ![extraNote isEqual:noteID];
    BOOL selfComment = userID.length && [userID isEqual:account];
    BOOL referenceSeen = raw[@"reference_info"] != nil;
    BOOL referencePresent = referenceSeen && raw[@"reference_info"] != NSNull.null;
    int relation = referencePresent ? 1 : (projected ? 0 : -1);
    if (projected && presence[@"reference_info"] && [presence[@"reference_info"] boolValue] != referenceSeen) relation = -1;
    double rawType = XCAL24Number(raw[@"type"]) ? [raw[@"type"] doubleValue] : 0;
    long type = rawType == 166.0 ? 166 : (rawType == 168.0 ? 168 : 0);
    NSString *titleCategory = XCAL24ID(raw[@"nativeTitleCategory"]);
    BOOL titleContradiction = [titleCategory isEqual:@"reply_to_your_comment_candidate"];
    BOOL ownRoot = !titleContradiction && XCAL24OwnRootCandidate(complete, ownerOwn, relation, type, selfComment, noteConflict);
    double timestamp = XCAL24Number(raw[@"timestamp"]) ? XCAL24NormalizeTime([raw[@"timestamp"] doubleValue]) : 0;
    double responseAt = [capture[@"responseAt"] doubleValue];
    XCAL24TimeState freshness = XCAL24Freshness(timestamp, [gLI24Run[@"runStart"] doubleValue], responseAt);
    NSString *key = complete ? [NSString stringWithFormat:@"%@/%@/%@/%@/%@",
        gLI24Run[@"runID"], account, commentID, noteID, userID] : @"";
    BOOL duplicate = key.length && [gLI24CommentKeys containsObject:key];
    NSString *userKey = userID.length ? [NSString stringWithFormat:@"%@/%@",account,userID] : @"";
    BOOL duplicateUser = ownRoot && userKey.length && [gLI24UserKeys containsObject:userKey];
    BOOL wasBaseline = key.length && [gLI24BaselineKeys containsObject:key];
    BOOL newVsBaseline = XCAL24NewSinceBaseline(key.length > 0, baselineRow, wasBaseline, duplicate);
    NSMutableDictionary *row = [@{ @"commentID":commentID, @"noteID":noteID, @"userID":userID,
        @"ownerID":ownerID, @"extraNoteID":extraNote, @"interactionID":interactionID, @"parentCommentIDCandidate":parentID,
        @"identityComplete":@(complete), @"identityProvenance":@"same_observed_response_data_messages_row",
        @"requestIdentityJoinedWithResponse":@NO, @"type":@(type), @"referencePresent":@(referencePresent),
        @"referenceFieldPresenceVerified":@(relation >= 0), @"referenceRelationState":@(relation),
        @"referenceSemanticsVerified":@NO, @"approvedStructuralFieldsProjected":@(projected),
        @"ownerMatchedCurrentAccount":@(ownerOwn), @"ownerKnown":@(ownerKnown), @"selfComment":@(selfComment),
        @"noteIdentityConflict":@(noteConflict), @"ownRootStructuralCandidate":@(ownRoot),
        @"nativeTitleCategory":titleCategory, @"titleCategoryContradiction":@(titleContradiction),
        @"timestampSecondsCandidate":@(timestamp), @"timestampMeaningVerified":@NO,
        @"freshnessState":XCAL24FreshnessName(freshness), @"timestampAfterRunStartCandidate":@(freshness == XCAL24TimeAfterStartCandidate),
        @"baselineResponse":@(baselineResponse), @"baselineRow":@(baselineRow),
        @"firstObservedListBaselineRow":@(baselineRow), @"baselineIDSeenBefore":@(wasBaseline),
        @"newSinceFirstObservedListCandidate":@(newVsBaseline),
        @"newOwnRootAfterBaselineCandidate":@(newVsBaseline && ownRoot && freshness == XCAL24TimeAfterStartCandidate),
        @"duplicateCommentObservation":@(duplicate), @"duplicateEligibleUserObservation":@(duplicateUser),
        @"observationDedupKey":key, @"userDedupKey":userKey,
        @"runID":gLI24Run[@"runID"] ?: @"", @"accountID":account,
        @"diagnosticOnly":@(diagnosticOnly), @"pageIndependentIdentityObserved":@(complete && pageIndependentRead),
        @"automaticExecutionReady":@NO, @"freshNewCommentProven":@NO,
        @"capturedAt":capture[@"capturedAt"] ?: @0, @"responseAt":capture[@"responseAt"] ?: @0,
        @"originPage":capture[@"originPage"] ?: @"unknown", @"eventSource":capture[@"eventSource"] ?: @"observed_network_list_response" } mutableCopy];
    NSString *classification = @"unresolved_structural_candidate";
    if (noteConflict) classification = @"note_identity_conflict";
    else if (selfComment) classification = @"self_comment_excluded";
    else if (ownerKnown && !ownerOwn) classification = @"other_owner_note_candidate";
    else if (ownerOwn && relation == 1) classification = @"own_note_reference_present_excluded";
    else if (ownRoot) classification = @"own_note_root_structural_candidate";
    else if (ownerOwn && type == 168) classification = @"own_note_reply_type_excluded";
    row[@"classification"] = classification;
    return row.copy;
}

/* Preserve a later headless proof when the same row was first seen in a UI
 * calibration response. This separate evidence never promotes it to new. */
static void XCAL24KeepIndependentEvidence(NSDictionary *row, NSDictionary *capture) {
    if (![row[@"identityComplete"] boolValue] || ![row[@"pageIndependentIdentityObserved"] boolValue]) return;
    NSString *identityKey = row[@"observationDedupKey"];
    if (!identityKey.length) return;
    NSString *operation = XCAL24ID(capture[@"readProbeOperationID"]);
    NSString *scope = operation.length ? operation :
        [NSString stringWithFormat:@"observed_request_%.6f", [capture[@"capturedAt"] doubleValue]];
    NSString *evidenceKey = [identityKey stringByAppendingFormat:@"/%@", scope];
    NSDictionary *previous = gLI24IndependentEvidence[evidenceKey];
    if (!XCAL24IndependentEvidenceAllowed(YES, YES, previous != nil, gLI24IndependentEvidence.count, XCAL24IndependentEvidenceLimit)) {
        XCAL24Count(@"pageIndependentEvidenceCapacityDrops", 1); return;
    }
    NSMutableDictionary *evidence = [NSMutableDictionary dictionary];
    for (NSString *key in @[@"commentID", @"noteID", @"userID", @"ownerID", @"parentCommentIDCandidate",
        @"identityComplete", @"ownRootStructuralCandidate", @"classification", @"timestampSecondsCandidate",
        @"freshnessState", @"baselineRow", @"newOwnRootAfterBaselineCandidate", @"diagnosticOnly",
        @"pageIndependentIdentityObserved", @"responseAt", @"originPage", @"readProbeOperationID",
        @"actualHTTP200Observed", @"nativeReadCallbackVerified", @"nativeDecodedMessagesObserved",
        @"explicitServerSuccessObserved"])
        if (row[key] != nil) evidence[key] = row[key];
    evidence[@"independentEvidenceKey"] = evidenceKey;
    evidence[@"independentEvidenceScope"] = operation.length ? @"verified_read_operation" : @"observed_network_request_time";
    evidence[@"actualHTTP200Observed"] = @([row[@"actualHTTP200Observed"] boolValue] || [previous[@"actualHTTP200Observed"] boolValue]);
    evidence[@"nativeReadCallbackVerified"] = @([row[@"nativeReadCallbackVerified"] boolValue] || [previous[@"nativeReadCallbackVerified"] boolValue]);
    evidence[@"nativeDecodedMessagesObserved"] = @([row[@"nativeDecodedMessagesObserved"] boolValue] || [previous[@"nativeDecodedMessagesObserved"] boolValue]);
    evidence[@"explicitServerSuccessObserved"] = @([row[@"explicitServerSuccessObserved"] boolValue] || [previous[@"explicitServerSuccessObserved"] boolValue]);
    evidence[@"observationCountForIdentityOperation"] = @([previous[@"observationCountForIdentityOperation"] unsignedIntegerValue] + 1);
    evidence[@"executionReadinessChangedByIndependentEvidence"] = @NO;
    if (previous) {
        evidence[@"firstEvidenceAt"] = previous[@"firstEvidenceAt"] ?: previous[@"responseAt"] ?: @0;
        evidence[@"firstObservationBaselineRow"] = previous[@"firstObservationBaselineRow"] ?: previous[@"baselineRow"] ?: @NO;
        evidence[@"firstObservationNewOwnRootCandidate"] = previous[@"firstObservationNewOwnRootCandidate"] ?: previous[@"newOwnRootAfterBaselineCandidate"] ?: @NO;
        evidence[@"baselineRow"] = previous[@"baselineRow"] ?: row[@"baselineRow"];
        evidence[@"newOwnRootAfterBaselineCandidate"] = previous[@"newOwnRootAfterBaselineCandidate"] ?: row[@"newOwnRootAfterBaselineCandidate"];
    } else {
        evidence[@"firstEvidenceAt"] = row[@"responseAt"] ?: @0;
        evidence[@"firstObservationBaselineRow"] = row[@"baselineRow"] ?: @NO;
        evidence[@"firstObservationNewOwnRootCandidate"] = row[@"newOwnRootAfterBaselineCandidate"] ?: @NO;
    }
    gLI24IndependentEvidence[evidenceKey] = evidence.copy;
    [gLI24IndependentCommentKeys addObject:identityKey];
    gLI24Stats[@"pageIndependentCompleteRowCount"] = @(gLI24IndependentCommentKeys.count);
}

static void XCAListIdentityObservePayloadV33(NSDictionary *payload, NSDictionary *capture) {
    if (!NSThread.isMainThread || ![payload isKindOfClass:NSDictionary.class] ||
        ![capture isKindOfClass:NSDictionary.class]) return;
    BOOL observedHTTPRoute = XCAL24ExactRoute(capture);
    BOOL observedNativeScope = XCAL24NativeReadScope(capture);
    if (!observedHTTPRoute && !observedNativeScope) return;
    @synchronized (gLI24Lock) {
        XCARuntime *runtime = gLI24Runtime;
        double capturedAt = [capture[@"capturedAt"] doubleValue], responseAt = [capture[@"responseAt"] doubleValue];
        if (!XCAActive(runtime) || !runtime.backendArrivalAnalysisEnabled || !gLI24Run.count ||
            ![gLI24Run[@"runID"] isEqual:runtime.runID] || ![gLI24Run[@"accountID"] isEqual:runtime.runAccountID] ||
            ![capture[@"runID"] isEqual:gLI24Run[@"runID"]] || ![capture[@"accountID"] isEqual:gLI24Run[@"accountID"]] ||
            !isfinite(capturedAt) || capturedAt < [gLI24Run[@"runStart"] doubleValue] ||
            !isfinite(responseAt) || responseAt < capturedAt) return;
        NSArray *messages = XCAMentionsMessagesV33(payload);
        NSDictionary *normalization = XCAL24Dict(payload[@"mentionsResponseNormalization"]);
        if (!normalization.count) normalization = XCAMentionsDescribeResponseV33(payload);
        BOOL serverSuccess = [normalization[@"explicitServerSuccessObserved"] boolValue];
        BOOL observedHTTP200 = observedHTTPRoute && [capture[@"statusCode"] integerValue] == 200;
        XCAM27ResponseAcceptance accepted = XCAM27AcceptResponse(messages != nil,
            [normalization[@"schemaConflict"] boolValue],
            [normalization[@"successFieldPresent"] boolValue] || [normalization[@"codeFieldPresent"] boolValue],
            [normalization[@"explicitFailureObserved"] boolValue], serverSuccess,
            observedNativeScope, observedHTTPRoute, observedHTTP200, [capture[@"errorPresent"] boolValue]);
        if (accepted == XCAM27ResponseRejected) {
            XCAL24Count(@"invalidResponseCount", 1); return;
        }
        NSString *operationID = XCAL24ID(capture[@"readProbeOperationID"]);
        BOOL verifiedProbe = [capture[@"pluginReadProbe"] boolValue] && [capture[@"probeOriginVerified"] boolValue] && operationID.length > 0;
        NSString *responseKey = verifiedProbe ? [@"operation/" stringByAppendingString:operationID] :
            [NSString stringWithFormat:@"observed_request/%.6f", capturedAt];
        NSDictionary *previousResponse = gLI27ResponseSummaries[responseKey];
        BOOL distinctResponse = previousResponse == nil;
        BOOL nativeDecoded = accepted == XCAM27NativeDecodedMessages;
        NSString *origin = [capture[@"originPage"] isKindOfClass:NSString.class] ? capture[@"originPage"] : @"unknown";
        BOOL independentOperation = [capture[@"wasReadPageIndependent"] boolValue] || verifiedProbe;
        BOOL cleanVerifiedProbe = verifiedProbe && (observedNativeScope || observedHTTPRoute) &&
            [capture[@"pageContextVerified"] boolValue];
        BOOL pageIndependentRead = XCAL28IndependentRead(verifiedProbe, observedNativeScope, observedHTTPRoute,
            [capture[@"pageContextVerified"] boolValue], [capture[@"pageContaminated"] boolValue],
            [origin containsString:@"InteractCommentAndATViewConroller"], runtime.backendEvidenceContaminated, independentOperation);
        BOOL diagnosticOnly = !pageIndependentRead || (!cleanVerifiedProbe &&
            (runtime.backendEvidenceContaminated || [capture[@"diagnosticOnly"] boolValue]));
        NSDictionary *projection = XCAL24Dict(capture[@"mentionsListProjection"]);
        BOOL truncated = [projection[@"projectionTruncated"] boolValue] ||
            [capture[@"responseBodyOverLimit"] boolValue] ||
            (!projection.count && [capture[@"bodyParseTruncated"] boolValue]);
        BOOL diagnosticRowsTruncated = messages.count > XCAL27RowsPerPageLimit;
        BOOL first = !gLI24BaselineObserved;
        BOOL explicitBaseline = [capture[@"baseline"] boolValue] || [capture[@"readProbeBaseline"] boolValue];
        BOOL baselineResponse = previousResponse ? [previousResponse[@"baselineResponse"] boolValue] : explicitBaseline || first;
        BOOL baselinePartial = YES;
        id requestedSizeRaw = capture[@"requestedSize"] ?: XCAL24Dict(capture[@"requestFieldPresence"])[@"publicSize"];
        NSUInteger requestedSize = XCAL24Number(requestedSizeRaw) && [requestedSizeRaw doubleValue] == floor([requestedSizeRaw doubleValue]) &&
            [requestedSizeRaw doubleValue] >= 1 && [requestedSizeRaw doubleValue] <= 50 ? [requestedSizeRaw unsignedIntegerValue] : 0;
        NSUInteger sourceRowCount = XCAL24Number(projection[@"sourceRowCount"]) ? [projection[@"sourceRowCount"] unsignedIntegerValue] : messages.count;
        BOOL windowFilled = XCAL28FullReturnedWindow(sourceRowCount, requestedSize);
        NSMutableArray *normalizedRows = [NSMutableArray arrayWithCapacity:messages.count];
        for (id item in messages) {
            if (![item isKindOfClass:NSDictionary.class]) continue;
            NSMutableDictionary *capturedRow = [XCAL24Row(item, capture, baselineResponse, baselineResponse, diagnosticOnly, pageIndependentRead) mutableCopy];
            capturedRow[@"actualHTTP200Observed"] = @(observedHTTP200);
            capturedRow[@"nativeReadCallbackVerified"] = @(observedNativeScope);
            capturedRow[@"nativeDecodedMessagesObserved"] = @(nativeDecoded);
            capturedRow[@"explicitServerSuccessObserved"] = @(serverSuccess);
            capturedRow[@"readProbeOperationID"] = operationID;
            [normalizedRows addObject:capturedRow.copy];
        }
        NSMutableDictionary *durableCapture = capture.mutableCopy;
        durableCapture[@"requestOriginVerified"] = @(verifiedProbe);
        durableCapture[@"pageIndependentRead"] = @(pageIndependentRead);
        durableCapture[@"diagnosticOnly"] = @(diagnosticOnly);
        durableCapture[@"actualHTTP200Observed"] = @(observedHTTP200);
        durableCapture[@"nativeReadCallbackVerified"] = @(observedNativeScope);
        durableCapture[@"explicitServerSuccessObserved"] = @(serverSuccess);
        durableCapture[@"sourceRowCount"] = @(sourceRowCount);
        durableCapture[@"effectiveWindowCount"] = @(sourceRowCount);
        durableCapture[@"requestedSize"] = @(requestedSize);
        durableCapture[@"fullReturnedWindow"] = @(windowFilled);
        durableCapture[@"projectionOrBodyTruncated"] = @(truncated);
        NSError *durableError = nil;
        BOOL stored = [XCADurableInboxV33.shared observeMentionsRows:normalizedRows.copy capture:durableCapture.copy
            baseline:explicitBaseline error:&durableError];
        XCAL24Count(stored ? @"durableObservationCommittedCount" : @"durableObservationNotCommittedCount", 1);
        if (!stored && durableError) {
            gLI24Stats[@"latestDurableErrorCode"] = @(durableError.code);
            [[XCAStore shared] appendEvent:@"durable_mentions_write_failed_v28" detail:@{
                @"operationID":operationID, @"errorCode":@(durableError.code), @"accountID":runtime.runAccountID ?: @"" }];
        }
        /* Diagnostics may rotate or fill; the durable inbox must receive every accepted row first. */
        if ((distinctResponse && [gLI24Stats[@"responseCount"] unsignedIntegerValue] >= XCAL24ResponseLimit) ||
            [gLI24Stats[@"acceptedResponseObservationCount"] unsignedIntegerValue] >= XCAL27ResponseObservationLimit) {
            XCAL24Count(@"responseCapacityDrops", 1); return;
        }
        if (distinctResponse) XCAL24Count(@"responseCount", 1);
        else XCAL24Count(@"duplicateResponseEvidenceCount", 1);
        XCAL24Count(@"acceptedResponseObservationCount", 1);
        XCAL24Count(observedHTTP200 ? @"http200ListResponseCount" : @"nativeCallbackListResponseCount", 1);
        if (nativeDecoded) XCAL24Count(@"nativeDecodedListResponseCount", 1);
        if (truncated) XCAL24Count(@"truncatedResponseCount", 1);
        if (diagnosticRowsTruncated) XCAL24Count(@"diagnosticRowsTruncatedResponseCount", 1);
        NSUInteger complete = 0, ownRoot = 0, duplicates = 0, newCandidates = 0;
        NSMutableSet *currentPageKeys = [NSMutableSet set];
        for (NSDictionary *normalizedRow in [normalizedRows subarrayWithRange:NSMakeRange(0, MIN(normalizedRows.count, XCAL27RowsPerPageLimit))]) {
            NSMutableDictionary *diagnosticRow = normalizedRow.mutableCopy;
            if ([diagnosticRow[@"observationDedupKey"] length] && [gLI24CommentKeys containsObject:diagnosticRow[@"observationDedupKey"]]) {
                diagnosticRow[@"duplicateCommentObservation"] = @YES;
                diagnosticRow[@"newSinceFirstObservedListCandidate"] = @NO;
                diagnosticRow[@"newOwnRootAfterBaselineCandidate"] = @NO;
            }
            if ([diagnosticRow[@"ownRootStructuralCandidate"] boolValue] && [diagnosticRow[@"userDedupKey"] length])
                diagnosticRow[@"duplicateEligibleUserObservation"] = @([gLI24UserKeys containsObject:diagnosticRow[@"userDedupKey"]]);
            NSDictionary *row = diagnosticRow.copy;
            NSString *identityKey = row[@"observationDedupKey"];
            if (identityKey.length) [currentPageKeys addObject:identityKey];
            XCAL24KeepIndependentEvidence(row, capture);
            BOOL duplicate = [row[@"duplicateCommentObservation"] boolValue];
            if (baselineResponse && [row[@"observationDedupKey"] length] && gLI24BaselineKeys.count < XCAL24RowLimit)
                [gLI24BaselineKeys addObject:row[@"observationDedupKey"]];
            if ([row[@"identityComplete"] boolValue]) {
                complete++;
                XCAL24Count(pageIndependentRead ? @"pageIndependentCompleteObservationCount" : @"diagnosticOnlyCompleteObservationCount", 1);
            }
            if ([row[@"ownRootStructuralCandidate"] boolValue]) ownRoot++;
            if ([row[@"newOwnRootAfterBaselineCandidate"] boolValue]) newCandidates++;
            if (duplicate) {
                duplicates++; XCAL24Count(@"duplicateCommentObservationCount", 1);
                NSNumber *index = gLI27RowIndexes[identityKey];
                if (index && index.unsignedIntegerValue < gLI24Rows.count) {
                    NSMutableDictionary *merged = [gLI24Rows[index.unsignedIntegerValue] mutableCopy];
                    for (NSString *key in @[@"actualHTTP200Observed", @"nativeReadCallbackVerified", @"nativeDecodedMessagesObserved", @"explicitServerSuccessObserved"])
                        merged[key] = @([merged[key] boolValue] || [row[key] boolValue]);
                    merged[@"mergedEvidenceDoesNotAlterFreshness"] = @YES;
                    gLI24Rows[index.unsignedIntegerValue] = merged.copy;
                }
                continue;
            }
            if (gLI24Rows.count >= XCAL24RowLimit) { XCAL24Count(@"rowCapacityDrops", 1); continue; }
            [gLI24Rows addObject:row];
            if ([row[@"observationDedupKey"] length]) {
                [gLI24CommentKeys addObject:row[@"observationDedupKey"]];
                gLI27RowIndexes[row[@"observationDedupKey"]] = @(gLI24Rows.count - 1);
            }
            if ([row[@"ownRootStructuralCandidate"] boolValue]) {
                XCAL24Count(@"ownRootCandidateRowCount", 1);
                if ([row[@"duplicateEligibleUserObservation"] boolValue]) XCAL24Count(@"duplicateEligibleUserObservationCount", 1);
                else if ([row[@"userDedupKey"] length]) [gLI24UserKeys addObject:row[@"userDedupKey"]];
            }
            if ([row[@"identityComplete"] boolValue]) {
                XCAL24Count(@"completeIdentityRowCount", 1);
                if (!pageIndependentRead) XCAL24Count(@"diagnosticOnlyCompleteRowCount", 1);
            }
            if ([row[@"referencePresent"] boolValue]) XCAL24Count(@"referencePresentRowCount", 1);
            if (![row[@"referenceFieldPresenceVerified"] boolValue]) XCAL24Count(@"unknownReferenceRowCount", 1);
            if ([row[@"timestampAfterRunStartCandidate"] boolValue]) XCAL24Count(@"timestampAfterStartCandidateCount", 1);
            if ([row[@"newOwnRootAfterBaselineCandidate"] boolValue]) XCAL24Count(@"newSinceFirstListCandidateCount", 1);
            if ([row[@"freshnessState"] isEqual:@"timestamp_before_run_candidate"]) XCAL24Count(@"historicalTimestampCandidateCount", 1);
            if (![row[@"timestampAfterRunStartCandidate"] boolValue] &&
                ![row[@"freshnessState"] isEqual:@"timestamp_before_run_candidate"]) XCAL24Count(@"ambiguousFreshnessCount", 1);
        }
        gLI24BaselineObserved = YES;
        gLI24Stats[@"baselinePartial"] = @(baselinePartial);
        gLI24Stats[@"uniqueRowCount"] = @(gLI24Rows.count);
        gLI24Stats[@"distinctEligibleUserCount"] = @(gLI24UserKeys.count);
        NSMutableSet *overlap = currentPageKeys.mutableCopy;
        [overlap intersectSet:gLI27PreviousPageKeys ?: [NSSet set]];
        BOOL noOverlap = XCAM27NoOverlapCoverageUnknown(distinctResponse, baselineResponse,
            currentPageKeys.count, gLI27PreviousPageKeys.count, overlap.count);
        if (noOverlap) XCAL24Count(@"noOverlapAfterBaselineResponseCount", 1);
        if (distinctResponse && !baselineResponse && windowFilled) XCAL24Count(@"fullWindowAfterBaselineResponseCount", 1);
        if (noOverlap && windowFilled) XCAL24Count(@"noOverlapFullWindowResponseCount", 1);
        if (distinctResponse) gLI27PreviousPageKeys = currentPageKeys.copy;
        NSMutableDictionary *summary = [@{ @"responseIndex":previousResponse[@"responseIndex"] ?: gLI24Stats[@"responseCount"],
            @"responseObservationIndex":gLI24Stats[@"acceptedResponseObservationCount"],
            @"distinctResponse":@(distinctResponse), @"nativeAndHTTPCallbackEvidenceMerged":@(!distinctResponse),
            @"responseEvidenceKey":responseKey, @"retainedPayloadRowCount":@(messages.count),
            @"completeIdentityObservedCount":@(complete), @"ownRootStructuralObservedCount":@(ownRoot),
            @"duplicateCommentObservedCount":@(duplicates), @"newOwnRootAfterBaselineCandidateCount":@(newCandidates),
            @"firstObservedListBaseline":@(first), @"diagnosticOnly":@(diagnosticOnly),
            @"pageIndependentRead":@(pageIndependentRead), @"baselineResponse":@(baselineResponse),
            @"baselinePartial":@(baselinePartial), @"projectionOrBodyTruncated":@(truncated), @"paginationCompleteProven":@NO,
            @"diagnosticRowsTruncated":@(diagnosticRowsTruncated), @"durableObservationCommitted":@(stored),
            @"durableObservedRowCount":@(normalizedRows.count),
            @"requestInvokedByParser":@NO, @"requestOriginVerified":@(verifiedProbe),
            @"pluginInitiatedReadProbe":@(verifiedProbe), @"readProbeOperationID":XCAL24ID(capture[@"readProbeOperationID"]),
            @"actualHTTP200Observed":@(observedHTTP200), @"nativeReadCallbackVerified":@(observedNativeScope),
            @"nativeDecodedMessagesObserved":@(nativeDecoded), @"explicitServerSuccessObserved":@(serverSuccess),
            @"nativeCallbackDoesNotEstablishHTTPStatus":@YES, @"responseNormalization":normalization,
            @"responseEvidenceSource":observedHTTP200 ? @"observed_http200_exact_mentions_route" :
                (nativeDecoded ? @"verified_native_read_callback_decoded_messages" : @"verified_native_read_callback_server_success_payload"),
            @"uniqueCompleteIdentityCountInResponse":@(currentPageKeys.count),
            @"requestedPageSizeKnown":@(requestedSize > 0), @"requestedPageSize":@(requestedSize),
            @"sourceRowCount":@(sourceRowCount), @"effectiveWindowCount":@(sourceRowCount),
            @"requestedWindowFilled":@(XCAM27WindowFilled(sourceRowCount, requestedSize)),
            @"windowFilled":@(windowFilled), @"fullReturnedWindow":@(windowFilled),
            @"fullReturnedWindowUsesObservedTwentyRowCap":@YES, @"fullWindowDoesNotProveMoreOrMissingComments":@YES,
            @"overlapWithPreviousDistinctResponseCount":@(overlap.count),
            @"coverageUnknownBecauseNoOverlap":@(noOverlap), @"missedCommentsProven":@NO,
            @"continuousOrCompleteCoverageProven":@NO,
            @"coverageState":noOverlap ? @"no_overlap_between_observed_windows_coverage_unknown" : @"observed_window_only_complete_coverage_unknown",
            @"businessActionsEnabled":@NO,
            @"responseAt":@(responseAt), @"runID":runtime.runID ?: @"", @"accountID":runtime.runAccountID ?: @"" } mutableCopy];
        for (NSString *key in @[@"sourceRowCount", @"observedRowCount", @"cursorKeyNames", @"cursorValues", @"cursorValuePresence", @"hasMoreCandidate", @"paginationCandidate"])
            if (projection[key]) summary[key] = projection[key];
        summary[@"observationCountForResponse"] = @([previousResponse[@"observationCountForResponse"] unsignedIntegerValue] + 1);
        if (previousResponse) {
            for (NSString *key in @[@"actualHTTP200Observed", @"nativeReadCallbackVerified", @"nativeDecodedMessagesObserved", @"explicitServerSuccessObserved", @"projectionOrBodyTruncated"])
                summary[key] = @([previousResponse[key] boolValue] || [summary[key] boolValue]);
            for (NSString *key in @[@"firstObservedListBaseline", @"overlapWithPreviousDistinctResponseCount",
                @"coverageUnknownBecauseNoOverlap", @"coverageState", @"duplicateCommentObservedCount",
                @"requestedPageSizeKnown", @"requestedPageSize", @"requestedWindowFilled", @"windowFilled",
                @"sourceRowCount", @"effectiveWindowCount", @"fullReturnedWindow"])
                if (previousResponse[key] != nil) summary[key] = previousResponse[key];
            summary[@"newOwnRootAfterBaselineCandidateCount"] = @(MAX(newCandidates,
                [previousResponse[@"newOwnRootAfterBaselineCandidateCount"] unsignedIntegerValue]));
            summary[@"firstResponseAt"] = previousResponse[@"firstResponseAt"] ?: previousResponse[@"responseAt"] ?: @0;
            summary[@"retainedPageIndex"] = previousResponse[@"retainedPageIndex"] ?: @0;
        } else {
            summary[@"firstResponseAt"] = @(responseAt);
            summary[@"retainedPageIndex"] = @(gLI24Pages.count);
        }
        if ([summary[@"actualHTTP200Observed"] boolValue] && [summary[@"nativeReadCallbackVerified"] boolValue])
            summary[@"responseEvidenceSource"] = @"merged_observed_http200_and_verified_native_callback";
        gLI27ResponseSummaries[responseKey] = summary.copy;
        gLI24Stats[@"latestResponseSummary"] = summary.copy;
        if (distinctResponse && gLI24Pages.count < XCAL24PageLimit) [gLI24Pages addObject:summary.copy];
        else if ([summary[@"retainedPageIndex"] unsignedIntegerValue] < gLI24Pages.count)
            gLI24Pages[[summary[@"retainedPageIndex"] unsignedIntegerValue]] = summary.copy;
        [[XCAStore shared] appendEvent:@"backend_mentions_identity_response_v28" detail:summary.copy];
    }
}

static void XCAInstallListIdentityV33(XCARuntime *runtime) {
    gLI24Runtime = runtime;
    if (!gLI24Lock) gLI24Lock = [NSObject new];
    gLI24Installed = YES;
}
