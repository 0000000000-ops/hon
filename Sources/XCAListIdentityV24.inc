/* Parse an observed list response only; row identity never comes from a request. */
#import <CoreFoundation/CoreFoundation.h>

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
/* XCA_LI24_PORTABLE_END */

static __weak XCARuntime *gLI24Runtime;
static NSObject *gLI24Lock;
static NSDictionary *gLI24Run;
static NSMutableDictionary *gLI24Stats;
static NSMutableDictionary *gLI24IndependentEvidence;
static NSMutableArray *gLI24Rows, *gLI24Pages;
static NSMutableSet *gLI24CommentKeys, *gLI24BaselineKeys, *gLI24UserKeys;
static NSMutableSet *gLI24IndependentCommentKeys;
static BOOL gLI24Installed, gLI24BaselineObserved;
static const NSUInteger XCAL24ResponseLimit = 64;
static const NSUInteger XCAL24RowLimit = 512;
static const NSUInteger XCAL24PageLimit = 32;
static const NSUInteger XCAL24IndependentEvidenceLimit = 128;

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

static void XCAResetListIdentityV24(void) {
    if (!NSThread.isMainThread) return;
    @synchronized (gLI24Lock) {
        XCARuntime *runtime = gLI24Runtime;
        gLI24Run = runtime.backendArrivalAnalysisEnabled && runtime.analyzing ?
            @{ @"runID":runtime.runID ?: @"", @"accountID":runtime.runAccountID ?: @"",
               @"runStart":@(runtime.runStart) } : @{};
        gLI24Stats = [@{ @"responseCount":@0, @"uniqueRowCount":@0, @"completeIdentityRowCount":@0,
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
        gLI24IndependentCommentKeys = [NSMutableSet set];
        gLI24BaselineObserved = NO;
    }
}
static void XCAStopListIdentityV24(void) {
    if (!NSThread.isMainThread) return;
    @synchronized (gLI24Lock) { gLI24Run = @{}; }
}
static NSDictionary *XCAListIdentityDiagnosticsV24(void) {
    @synchronized (gLI24Lock) {
        NSMutableDictionary *out = [gLI24Stats mutableCopy] ?: [NSMutableDictionary dictionary];
        out[@"mode"] = @"passive_observed_mentions_identity_boundary_v24";
        out[@"installed"] = @(gLI24Installed); out[@"activeRun"] = gLI24Run ?: @{};
        out[@"identityRows"] = gLI24Rows.copy ?: @[]; out[@"observedPages"] = gLI24Pages.copy ?: @[];
        out[@"pageIndependentIdentityObservations"] = gLI24IndependentEvidence.allValues.copy ?: @[];
        out[@"pageIndependentUniqueCommentCount"] = @(gLI24IndependentCommentKeys.count);
        out[@"pageIndependentDistinctOperationIdentityCount"] = @(gLI24IndependentEvidence.count);
        out[@"firstObservedListBaselineAvailable"] = @(gLI24BaselineObserved);
        out[@"maxResponsesPerRun"] = @(XCAL24ResponseLimit); out[@"maxUniqueRowsPerRun"] = @(XCAL24RowLimit);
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
    NSMutableDictionary *evidence = [row mutableCopy];
    evidence[@"independentEvidenceKey"] = evidenceKey;
    evidence[@"independentEvidenceScope"] = operation.length ? @"verified_read_operation" : @"observed_network_request_time";
    evidence[@"actualHTTP200Observed"] = @([row[@"actualHTTP200Observed"] boolValue] || [previous[@"actualHTTP200Observed"] boolValue]);
    evidence[@"nativeReadCallbackVerified"] = @([row[@"nativeReadCallbackVerified"] boolValue] || [previous[@"nativeReadCallbackVerified"] boolValue]);
    evidence[@"observationCountForIdentityOperation"] = @([previous[@"observationCountForIdentityOperation"] unsignedIntegerValue] + 1);
    evidence[@"executionReadinessChangedByIndependentEvidence"] = @NO;
    if (previous) {
        evidence[@"firstEvidenceAt"] = previous[@"firstEvidenceAt"] ?: previous[@"responseAt"] ?: @0;
        evidence[@"firstObservationBaselineRow"] = previous[@"firstObservationBaselineRow"] ?: previous[@"baselineRow"] ?: @NO;
        evidence[@"firstObservationNewOwnRootCandidate"] = previous[@"firstObservationNewOwnRootCandidate"] ?: previous[@"newOwnRootAfterBaselineCandidate"] ?: @NO;
    } else {
        evidence[@"firstEvidenceAt"] = row[@"responseAt"] ?: @0;
        evidence[@"firstObservationBaselineRow"] = row[@"baselineRow"] ?: @NO;
        evidence[@"firstObservationNewOwnRootCandidate"] = row[@"newOwnRootAfterBaselineCandidate"] ?: @NO;
    }
    gLI24IndependentEvidence[evidenceKey] = evidence.copy;
    [gLI24IndependentCommentKeys addObject:identityKey];
    gLI24Stats[@"pageIndependentCompleteRowCount"] = @(gLI24IndependentCommentKeys.count);
}

static void XCAListIdentityObservePayloadV24(NSDictionary *payload, NSDictionary *capture) {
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
        NSDictionary *data = XCAL24Dict(payload[@"data"]);
        NSArray *messages = [data[@"messages"] isKindOfClass:NSArray.class] ? data[@"messages"] : nil;
        BOOL successFlag = [payload[@"success"] isKindOfClass:NSNumber.class] && [payload[@"success"] boolValue];
        BOOL codeSuccess = XCAL24Number(payload[@"code"]) && [payload[@"code"] doubleValue] == 0;
        BOOL headerFailure = (payload[@"success"] != nil && !successFlag) ||
            (payload[@"code"] != nil && !codeSuccess);
        BOOL serverSuccess = (successFlag || codeSuccess) && !headerFailure;
        BOOL observedHTTP200 = observedHTTPRoute && [capture[@"statusCode"] integerValue] == 200;
        if ((!observedHTTP200 && !observedNativeScope) || [capture[@"errorPresent"] boolValue] || !messages || !serverSuccess) {
            XCAL24Count(@"invalidResponseCount", 1); return;
        }
        if ([gLI24Stats[@"responseCount"] unsignedIntegerValue] >= XCAL24ResponseLimit) {
            XCAL24Count(@"responseCapacityDrops", 1); return;
        }
        XCAL24Count(@"responseCount", 1);
        XCAL24Count(observedHTTP200 ? @"http200ListResponseCount" : @"nativeCallbackListResponseCount", 1);
        NSString *origin = [capture[@"originPage"] isKindOfClass:NSString.class] ? capture[@"originPage"] : @"unknown";
        BOOL verifiedProbe = [capture[@"pluginReadProbe"] boolValue] && [capture[@"probeOriginVerified"] boolValue] &&
            [XCAL24ID(capture[@"readProbeOperationID"]) length] > 0;
        BOOL independentOperation = [capture[@"wasReadPageIndependent"] boolValue] || verifiedProbe;
        BOOL pageIndependentRead = [capture[@"pageContextVerified"] boolValue] &&
            ![capture[@"pageContaminated"] boolValue] && ![origin containsString:@"InteractCommentAndATViewConroller"] &&
            (independentOperation || !runtime.backendEvidenceContaminated);
        BOOL diagnosticOnly = !pageIndependentRead || runtime.backendEvidenceContaminated || [capture[@"diagnosticOnly"] boolValue] ||
            [capture[@"pageContaminated"] boolValue] || ![capture[@"pageContextVerified"] boolValue] ||
            [origin containsString:@"InteractCommentAndATViewConroller"];
        NSDictionary *projection = XCAL24Dict(capture[@"mentionsListProjection"]);
        BOOL truncated = [projection[@"projectionTruncated"] boolValue] ||
            [capture[@"responseBodyOverLimit"] boolValue] || messages.count > 128 ||
            (!projection.count && [capture[@"bodyParseTruncated"] boolValue]);
        if (truncated) XCAL24Count(@"truncatedResponseCount", 1);
        BOOL first = !gLI24BaselineObserved;
        BOOL baselineResponse = [capture[@"baseline"] boolValue] || [capture[@"readProbeBaseline"] boolValue] || first;
        BOOL baselinePartial = YES;
        NSUInteger complete = 0, ownRoot = 0, duplicates = 0, newCandidates = 0;
        for (id item in [messages subarrayWithRange:NSMakeRange(0, MIN(messages.count, 128U))]) {
            if (![item isKindOfClass:NSDictionary.class]) continue;
            NSMutableDictionary *capturedRow = [XCAL24Row(item, capture, baselineResponse, baselineResponse, diagnosticOnly, pageIndependentRead) mutableCopy];
            capturedRow[@"actualHTTP200Observed"] = @(observedHTTP200);
            capturedRow[@"nativeReadCallbackVerified"] = @(observedNativeScope);
            capturedRow[@"readProbeOperationID"] = XCAL24ID(capture[@"readProbeOperationID"]);
            NSDictionary *row = capturedRow.copy;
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
            if (duplicate) { duplicates++; XCAL24Count(@"duplicateCommentObservationCount", 1); continue; }
            if (gLI24Rows.count >= XCAL24RowLimit) { XCAL24Count(@"rowCapacityDrops", 1); continue; }
            [gLI24Rows addObject:row];
            if ([row[@"observationDedupKey"] length]) {
                [gLI24CommentKeys addObject:row[@"observationDedupKey"]];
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
        NSMutableDictionary *summary = [@{ @"responseIndex":gLI24Stats[@"responseCount"], @"retainedPayloadRowCount":@(messages.count),
            @"completeIdentityObservedCount":@(complete), @"ownRootStructuralObservedCount":@(ownRoot),
            @"duplicateCommentObservedCount":@(duplicates), @"newOwnRootAfterBaselineCandidateCount":@(newCandidates),
            @"firstObservedListBaseline":@(first), @"diagnosticOnly":@(diagnosticOnly),
            @"pageIndependentRead":@(pageIndependentRead), @"baselineResponse":@(baselineResponse),
            @"baselinePartial":@(baselinePartial), @"projectionOrBodyTruncated":@(truncated), @"paginationCompleteProven":@NO,
            @"requestInvokedByParser":@NO, @"requestOriginVerified":@(verifiedProbe),
            @"pluginInitiatedReadProbe":@(verifiedProbe), @"readProbeOperationID":XCAL24ID(capture[@"readProbeOperationID"]),
            @"actualHTTP200Observed":@(observedHTTP200), @"nativeReadCallbackVerified":@(observedNativeScope),
            @"responseEvidenceSource":observedHTTP200 ? @"observed_http200_exact_mentions_route" : @"verified_native_read_callback_server_success_payload",
            @"businessActionsEnabled":@NO,
            @"responseAt":@(responseAt), @"runID":runtime.runID ?: @"", @"accountID":runtime.runAccountID ?: @"" } mutableCopy];
        for (NSString *key in @[@"sourceRowCount", @"observedRowCount", @"cursorKeyNames", @"cursorValues", @"hasMoreCandidate", @"paginationCandidate"])
            if (projection[key]) summary[key] = projection[key];
        gLI24Stats[@"latestResponseSummary"] = summary.copy;
        if (gLI24Pages.count < XCAL24PageLimit) [gLI24Pages addObject:summary.copy];
        [[XCAStore shared] appendEvent:@"backend_mentions_identity_response_v24" detail:summary.copy];
    }
}

static void XCAInstallListIdentityV24(XCARuntime *runtime) {
    gLI24Runtime = runtime;
    if (!gLI24Lock) gLI24Lock = [NSObject new];
    gLI24Installed = YES;
}
