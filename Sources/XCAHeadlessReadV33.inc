/* Push-triggered foreground reads with durable intake and a watchdog. */
#include "XCAHeadlessPolicyV33.h"
#import "XCAMentionsResponseV33.h"
#include "XCAHistoryProbePolicyV33.h"
#import "XCAReaderGuardV47.h"
#import "XCATimingSettingsV48.h"
typedef id (*XCAH25Obj0IMP)(id, SEL);
typedef id (*XCAH25Obj1IMP)(id, SEL, id);
typedef id (*XCAH25Obj2IMP)(id, SEL, id, id);
typedef void (*XCAH25ShipGetIMP)(id, SEL, id, id, void (^)(id), void (^)(id), id);
typedef id (*XCAH25InitURLIMP)(id __attribute__((ns_consumed)), SEL, id) __attribute__((ns_returns_retained));
typedef id (*XCAH25SubscribeIMP)(id, SEL, void (^)(id), void (^)(NSError *), void (^)(void));

static XCAH25InitURLIMP gH25WSRInit;
static XCAH25Obj0IMP gH25WSRData, gH25PMData, gH25WSRRaw, gH25RACJSON;
static XCAH25Obj1IMP gH25RouterBuild, gH25SessionData, gH25RACJSONKey;
static XCAH25Obj2IMP gH25ShipURLRequest;
static XCAH25ShipGetIMP gH25ShipGet;
static NSObject *gH25Lock;
static NSMutableDictionary *gH25Coverage, *gH25Counts;
static NSDictionary *gH25Run;
static NSMutableSet *gH25Operations, *gH25PushKeys;
static NSMutableDictionary *gH25LiveOperations;
static NSTimeInterval gH25LastTrigger;
static NSDictionary *gH25PendingPush;
static NSString *gH25PendingPushSource;
static NSTimer *gH27PollTimer;
static BOOL gH27BaselineAccepted;
static NSMutableDictionary *gH27Pages;
static NSString *gH27LastPausedPage;
static NSUInteger gH27ReadSize = XCAH27_READ_SIZE;
static NSUInteger gH28DiagnosticWindowIndex;
static BOOL gH28ForceRead;
static NSUInteger gH28PostPushReads;
static NSMutableDictionary *gH30HistoryStats;
static NSMutableSet *gH30HistoryMessageIDs;
static NSMutableArray *gH30HistoryPages;
static NSString *gH30HistoryNextStart;
static BOOL gH30HistoryPending;
static NSDictionary *gH31PagingState;
static NSUInteger gH31SlicePages, gH31HeadReadsSinceHistory, gH31RetryFailures, gH31HistoryRetryFailures;
static NSTimeInterval gH31RetryAt;
static NSTimeInterval gH31HistoryRetryAt;
static BOOL gH25Installed;
static NSMutableDictionary *gH40ReadDiagnostics;
static NSUInteger gH40ReadEvents, gH40ReadFailureEvents;
static NSString *gH40PauseReason;
static NSString *gH47CountersRunID, *gH47CountersAccount;
static __thread NSUInteger gH25Depth;
static void XCAH25Finish(NSDictionary *operation);
static void XCAH27Tick(void);
static void XCAH40ReadEvent(NSDictionary *operation, NSString *stage, NSDictionary *extra);
static void XCAResetHeadlessReadV33(void);
static void XCAHeadlessReadResumeV33(void);

static BOOL XCAH25Scenario(void) {
    return gRuntime.backendArrivalAnalysisEnabled &&
        [gRuntime.analysisScenario hasPrefix:@"backend_arrival_headless"];
}

static NSString *XCAH25Screen(void) {
    if (!NSThread.isMainThread) return @"off_main_thread";
    return NSStringFromClass(XCATopController().class) ?: @"unknown";
}

static BOOL XCAH25RestrictedScreen(NSString *screen) {
    return !screen.length || [screen isEqual:@"unknown"] || [screen isEqual:@"off_main_thread"];
}

static NSString *XCAH30MessageID(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length] > 192) return @"";
    NSCharacterSet *invalid = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-"].invertedSet;
    return [value rangeOfCharacterFromSet:invalid].location == NSNotFound ? value : @"";
}

static double XCAH31MessageTime(id value) {
    if (![value isKindOfClass:NSNumber.class]) return 0;
    double raw = [value doubleValue];
    if (!isfinite(raw) || raw <= 0) return 0;
    if (raw >= 1000000000000.0) raw /= 1000.0;
    return raw >= 946684800.0 && raw <= 4102444800.0 ? raw : 0;
}

static void XCAH31Retry(NSString *reason) {
    gH31RetryFailures++;
    gH31RetryAt = NSDate.date.timeIntervalSince1970 + MIN(60.0, 5.0 * pow(2.0, MIN(gH31RetryFailures - 1, 4U)));
    gH30HistoryStats[@"lastReason"] = reason ?: @"adaptive_read_retry";
    gH30HistoryStats[@"retryCount"] = @([gH30HistoryStats[@"retryCount"] unsignedIntegerValue] + 1);
    gH30HistoryPending = [gH31PagingState[@"inProgress"] boolValue];
    gH30HistoryNextStart = gH30HistoryPending ? gH31PagingState[@"nextStart"] : nil;
    gH28ForceRead = YES;
    XCAH40ReadEvent(nil, @"retry", @{ @"reason":reason ?: @"read_retry_failed",
        @"retryCount":@(gH31RetryFailures), @"retryAt":@(gH31RetryAt) });
#if XCA_PRODUCTION_AUTOMATION
    if (gH31RetryFailures == 5 || (gH31RetryFailures > 5 && gH31RetryFailures % 30 == 0))
        XCAEvent(gRuntime, @"automation_read_gap_failure", @{ @"reason":reason ?: @"read_retry_failed",
            @"persistentFailure":@YES, @"retryCount":@(gH31RetryFailures) });
#endif
}
static void XCAH31HistoryRetry(NSString *reason) {
    gH31HistoryRetryFailures++;
    gH31HistoryRetryAt = NSDate.date.timeIntervalSince1970 + MIN(60.0, 5.0 * pow(2.0, MIN(gH31HistoryRetryFailures - 1, 4U)));
    gH30HistoryStats[@"lastReason"] = reason ?: @"adaptive_history_retry";
    gH30HistoryStats[@"retryCount"] = @([gH30HistoryStats[@"retryCount"] unsignedIntegerValue] + 1);
    gH30HistoryPending = [gH31PagingState[@"inProgress"] boolValue];
    gH30HistoryNextStart = gH31PagingState[@"nextStart"] ?: gH30HistoryNextStart;
    XCAH40ReadEvent(nil, @"history_retry", @{ @"reason":reason ?: @"history_retry_failed",
        @"retryCount":@(gH31HistoryRetryFailures), @"retryAt":@(gH31HistoryRetryAt) });
#if XCA_PRODUCTION_AUTOMATION
    if (gH31HistoryRetryFailures == 5 || (gH31HistoryRetryFailures > 5 && gH31HistoryRetryFailures % 30 == 0))
        XCAEvent(gRuntime, @"automation_read_gap_failure", @{ @"reason":reason ?: @"history_retry_failed",
            @"persistentFailure":@YES, @"retryCount":@(gH31HistoryRetryFailures) });
#endif
}
static void XCAH31RetryOperation(NSString *reason, NSDictionary *operation) {
    if ([operation[@"historyReadProbe"] boolValue]) XCAH31HistoryRetry(reason);
    else XCAH31Retry(reason);
}

static BOOL XCAH31Persist(NSMutableDictionary *state, NSDictionary *operation, NSString *reason) {
    state[@"schemaVersion"] = @1;
    state[@"lastCommittedOperationID"] = operation[@"operationID"] ?: @"";
    state[@"lastReason"] = reason ?: @"adaptive_page_saved";
    state[@"updatedAt"] = @(NSDate.date.timeIntervalSince1970);
    NSError *failure = nil;
    if (![XCADurableInboxV33.shared persistPagingState:state.copy forAccount:operation[@"accountID"] error:&failure]) {
        gH30HistoryStats[@"latestPagingWriteErrorCode"] = @(failure.code);
        XCAH31RetryOperation(@"durable_paging_state_write_failed", operation); return NO;
    }
    gH31PagingState = state.copy;
    gH30HistoryPending = [state[@"inProgress"] boolValue];
    gH30HistoryNextStart = gH30HistoryPending ? state[@"nextStart"] : nil;
    if ([operation[@"historyReadProbe"] boolValue]) { gH31HistoryRetryAt = 0; gH31HistoryRetryFailures = 0; }
    else { gH31RetryAt = 0; gH31RetryFailures = 0; }
    gH30HistoryStats[@"lastReason"] = reason;
    XCAEvent(gRuntime, @"backend_adaptive_paging_state_v33", @{ @"operationID":operation[@"operationID"] ?: @"",
        @"accountID":operation[@"accountID"] ?: @"", @"reason":reason ?: @"",
        @"historyRead":@([operation[@"historyReadProbe"] boolValue]), @"inProgress":state[@"inProgress"] ?: @NO,
        @"pageCount":state[@"pageCount"] ?: @0, @"confirmedHeadMessageID":state[@"confirmedHeadMessageID"] ?: @"",
        @"targetBoundaryMessageID":state[@"targetBoundaryMessageID"] ?: @"", @"nextStart":state[@"nextStart"] ?: @"",
        @"durablePageCommitRequired":@YES, @"completeCoverageClaimed":@NO });
    return YES;
}

static NSMutableDictionary *XCAH31State(void) {
    NSMutableDictionary *state = [@{ @"schemaVersion":@1, @"confirmedHeadMessageID":@"", @"targetBoundaryMessageID":@"",
        @"headMessageID":@"", @"nextStart":@"", @"inProgress":@NO, @"pageCount":@0,
        @"visitedStarts":@[], @"needsHeadRecheck":@NO } mutableCopy];
    if (gH31PagingState.count) [state addEntriesFromDictionary:gH31PagingState];
    return state;
}

static BOOL XCAH31AdaptiveResponse(NSDictionary *operation, id value, BOOL valid) {
    BOOL history = [operation[@"historyReadProbe"] boolValue];
    NSArray *messages = XCAMentionsMessagesV33(value);
    NSMutableArray *ids = [NSMutableArray array]; BOOL malformed = NO;
    for (id row in messages) {
        NSString *identifier = [row isKindOfClass:NSDictionary.class] ? XCAH30MessageID(row[@"id"]) : @"";
        if (!identifier.length) { malformed = YES; continue; }
        [ids addObject:identifier];
    }
    BOOL responseTooLarge = messages.count > 128;
    BOOL committed = valid && [XCADurableInboxV33.shared hasCommittedOperation:operation[@"operationID"] forAccount:operation[@"accountID"]];
    if (!valid || !committed || malformed || responseTooLarge) {
        XCAH31RetryOperation(!valid ? @"native_response_not_accepted" : (!committed ? @"page_intake_not_durably_committed" :
            (responseTooLarge ? @"response_row_limit" : @"message_id_missing_or_invalid")), operation);
        return NO;
    }
    NSMutableDictionary *state = XCAH31State();
    NSString *first = ids.firstObject ?: @"", *next = ids.lastObject ?: @"";
    NSString *boundary = state[@"targetBoundaryMessageID"] ?: @"";
    BOOL boundaryFound = boundary.length && [ids containsObject:boundary];
    BOOL bootstrap = [state[@"bootstrapMode"] boolValue] && ![state[@"confirmedHeadMessageID"] length];
    double bootstrapCutoff = [state[@"bootstrapCutoffAt"] doubleValue];
    BOOL bootstrapPageAtOrBeforeCutoff = bootstrap && bootstrapCutoff > 0 && messages.count == 20;
    for (id row in messages) {
        double timestamp = [row isKindOfClass:NSDictionary.class] ? XCAH31MessageTime(row[@"timestamp"]) : 0;
        if (!timestamp || timestamp >= floor(bootstrapCutoff)) { bootstrapPageAtOrBeforeCutoff = NO; break; }
    }
    if (bootstrapPageAtOrBeforeCutoff) boundaryFound = YES;
    NSUInteger newlySeen = 0;
    for (NSString *identifier in ids) if (![gH30HistoryMessageIDs containsObject:identifier]) newlySeen++;
    NSString *reason = @"";
    if (!history) {
        gH31HeadReadsSinceHistory++;
        if ([state[@"inProgress"] boolValue]) {
            // A live-head refresh must not replace the older scan's immutable target.
            reason = @"latest_page_saved_while_history_scan_pending";
            if (boundaryFound && !bootstrap) {
                state[@"confirmedHeadMessageID"] = first; state[@"headMessageID"] = @"";
                state[@"targetBoundaryMessageID"] = @""; state[@"nextStart"] = @"";
                state[@"inProgress"] = @NO; state[@"visitedStarts"] = @[];
                state[@"needsHeadRecheck"] = @NO;
                [state removeObjectForKey:@"unresolvedBoundaryMessageID"];
                [state removeObjectForKey:@"unresolvedBoundaryDetectedAt"];
                reason = @"latest_page_resolves_pending_confirmed_boundary";
            } else if ([state[@"unresolvedBoundaryMessageID"] length] && [state[@"needsHeadRecheck"] boolValue] && first.length) {
                state[@"headMessageID"] = first; state[@"nextStart"] = next;
                state[@"visitedStarts"] = @[]; state[@"pageCount"] = @1;
                state[@"needsHeadRecheck"] = @NO;
                gH31SlicePages = 0; [gH30HistoryMessageIDs removeAllObjects];
                [gH30HistoryMessageIDs addObjectsFromArray:ids];
                reason = @"unresolved_history_gap_restart_from_latest_saved_page";
            }
        } else if (!first.length) {
            reason = @"empty_latest_page_preserves_confirmed_boundary";
            state[@"needsHeadRecheck"] = @NO;
        } else if (bootstrap && bootstrapPageAtOrBeforeCutoff) {
            state[@"confirmedHeadMessageID"] = first;
            state[@"bootstrapMode"] = @NO; state[@"needsHeadRecheck"] = @NO;
            reason = @"bootstrap_cutoff_already_reached";
        } else if (bootstrap) {
            state[@"headMessageID"] = first; state[@"targetBoundaryMessageID"] = @"";
            state[@"nextStart"] = next; state[@"inProgress"] = @YES;
            state[@"pageCount"] = @1; state[@"visitedStarts"] = @[];
            state[@"needsHeadRecheck"] = @YES; gH31SlicePages = 0;
            [gH30HistoryMessageIDs removeAllObjects]; [gH30HistoryMessageIDs addObjectsFromArray:ids];
            reason = @"bootstrap_follow_history_until_cutoff";
        } else if (![state[@"confirmedHeadMessageID"] length]) {
            state[@"confirmedHeadMessageID"] = first;
            state[@"needsHeadRecheck"] = @NO;
            reason = @"initial_confirmed_boundary_established";
        } else if ([ids containsObject:state[@"confirmedHeadMessageID"]]) {
            state[@"confirmedHeadMessageID"] = first;
            state[@"needsHeadRecheck"] = @NO;
            reason = @"latest_page_reaches_confirmed_boundary";
        } else {
            state[@"headMessageID"] = first;
            state[@"targetBoundaryMessageID"] = state[@"confirmedHeadMessageID"];
            state[@"nextStart"] = next; state[@"inProgress"] = @YES;
            state[@"pageCount"] = @1; state[@"visitedStarts"] = @[];
            state[@"needsHeadRecheck"] = @YES;
            gH31SlicePages = 0; [gH30HistoryMessageIDs removeAllObjects];
            [gH30HistoryMessageIDs addObjectsFromArray:ids];
            reason = @"confirmed_boundary_absent_follow_history";
        }
        if (!XCAH31Persist(state, operation, reason)) return NO;
        gH30HistoryStats[@"latestPageCommittedCount"] = @([gH30HistoryStats[@"latestPageCommittedCount"] unsignedIntegerValue] + 1);
        return YES;
    }
    NSMutableArray *visited = [state[@"visitedStarts"] mutableCopy] ?: [NSMutableArray array];
    NSString *requested = operation[@"historyStart"] ?: @"";
    if (![state[@"inProgress"] boolValue] || ![requested isEqual:state[@"nextStart"]]) {
            XCAH31HistoryRetry(@"history_response_cursor_does_not_match_durable_state"); return NO;
    }
    if (requested.length && ![visited containsObject:requested]) [visited addObject:requested];
    BOOL nextRepeated = [visited containsObject:next];
    gH31SlicePages++;
    XCAHistoryDecisionV33 decision = XCAHistoryDecisionForPageV33(valid, committed, !malformed, messages.count,
        boundaryFound, newlySeen, next.length > 0, nextRepeated, gH31SlicePages);
    if (decision == XCAHistoryCursorStalledV33 || decision == XCAHistoryRetryV33) {
        XCAH31HistoryRetry(@"history_cursor_stalled_unresolved_gap"); return NO;
    }
    BOOL ended = decision == XCAHistoryBoundaryReachedV33 || (bootstrap && decision == XCAHistoryEndedV33);
    BOOL unresolvedEnd = !bootstrap && decision == XCAHistoryEndedV33;
    state[@"pageCount"] = @([state[@"pageCount"] unsignedIntegerValue] + 1);
    if (ended) {
        state[@"confirmedHeadMessageID"] = state[@"headMessageID"] ?: @"";
        state[@"bootstrapMode"] = @NO;
        state[@"headMessageID"] = @""; state[@"targetBoundaryMessageID"] = @"";
        state[@"nextStart"] = @""; state[@"inProgress"] = @NO;
        state[@"visitedStarts"] = @[]; state[@"needsHeadRecheck"] = @YES;
        [state removeObjectForKey:@"unresolvedBoundaryMessageID"];
        [state removeObjectForKey:@"unresolvedBoundaryDetectedAt"];
        reason = bootstrap ? (boundaryFound ? @"bootstrap_cutoff_reached_recheck_latest" : @"bootstrap_history_endpoint_reached_recheck_latest") :
            @"confirmed_boundary_reached_recheck_latest";
    } else if (unresolvedEnd) {
        state[@"unresolvedBoundaryMessageID"] = boundary;
        state[@"unresolvedBoundaryDetectedAt"] = @(NSDate.date.timeIntervalSince1970);
        state[@"needsHeadRecheck"] = @YES;
        // Keep the original confirmed boundary and cursor until a later read resolves the gap.
        reason = @"history_ended_without_boundary_gap_retained";
    } else {
        state[@"nextStart"] = next;
        if (visited.count > 1024) [visited removeObjectsInRange:NSMakeRange(0, visited.count - 1024)];
        state[@"visitedStarts"] = visited.copy;
        reason = decision == XCAHistorySliceYieldV33 ? @"scheduling_slice_yield_cursor_saved" : @"history_next_cursor_saved";
    }
    if (!XCAH31Persist(state, operation, reason)) return NO;
    if (gH30HistoryMessageIDs.count + ids.count > 4096) [gH30HistoryMessageIDs removeAllObjects];
    [gH30HistoryMessageIDs addObjectsFromArray:ids];
    gH31HeadReadsSinceHistory = 0;
    if (ended || unresolvedEnd || decision == XCAHistorySliceYieldV33) {
        gH31SlicePages = 0; gH28ForceRead = YES;
        if (decision == XCAHistorySliceYieldV33) {
            gH31HeadReadsSinceHistory = 0;
            gH28PostPushReads = MAX(1U, gH28PostPushReads);
        }
    }
    if (unresolvedEnd) gH31HistoryRetryAt = NSDate.date.timeIntervalSince1970 + 30.0;
    else if (ended) gH31HistoryRetryAt = 0;
    NSMutableDictionary *page = [@{ @"pageIndex":operation[@"historyReadPageIndex"] ?: @0,
        @"operationID":operation[@"operationID"] ?: @"", @"requestedStart":operation[@"historyStart"] ?: @"",
        @"returnedMessageCount":@(messages.count), @"distinctNewMessageIDCount":@(newlySeen),
        @"responseDecodedByHost":@(valid), @"reason":reason, @"actualHTTPStatusClaimed":@NO,
        @"durableIntakeCommitted":@(committed), @"confirmedBoundaryFound":@(boundaryFound),
        @"scanPageCount":state[@"pageCount"] ?: @0,
        @"commentIdentityNotInferredFromMessageID":@YES } mutableCopy];
    if (ids.count) { page[@"firstMessageID"] = ids.firstObject; page[@"lastMessageID"] = ids.lastObject; }
    [gH30HistoryPages addObject:page.copy];
    if (gH30HistoryPages.count > 128) [gH30HistoryPages removeObjectAtIndex:0];
    gH30HistoryStats[@"acceptedPageCount"] = @([gH30HistoryStats[@"acceptedPageCount"] unsignedIntegerValue] + (valid ? 1 : 0));
    gH30HistoryStats[@"uniqueObservedMessageIDCount"] = @(gH30HistoryMessageIDs.count);
    gH30HistoryStats[@"lastReason"] = reason;
    if (ended) gH30HistoryStats[@"completedScanCount"] = @([gH30HistoryStats[@"completedScanCount"] unsignedIntegerValue] + 1);
    if (unresolvedEnd) gH30HistoryStats[@"boundaryMissingAtEndCount"] = @([gH30HistoryStats[@"boundaryMissingAtEndCount"] unsignedIntegerValue] + 1);
    return YES;
}

static NSDictionary *XCAH25Capture(void) {
    if (!XCAH25Scenario() || gH25Depth || gQ25Depth || gRuntime.probing) return nil;
    return @{ @"runID":gRuntime.runID ?: @"", @"accountID":gRuntime.runAccountID ?: @"",
        @"capturedAt":@(NSDate.date.timeIntervalSince1970), @"originPage":XCAH25Screen() };
}

static BOOL XCAH25Current(NSDictionary *context) {
    if (!NSThread.isMainThread) return NO;
    return context && XCAH25Scenario() &&
        [context[@"runID"] isEqual:gRuntime.runID] && [context[@"accountID"] isEqual:gRuntime.runAccountID] &&
        [context[@"accountID"] isEqual:XCAAccountID()] &&
        [context[@"runID"] isEqual:gH25Run[@"runID"]] &&
        [context[@"capturedAt"] doubleValue] >= gRuntime.runStart;
}

static NSDictionary *XCAH25Route(id request) {
    NSURLRequest *urlRequest = nil;
    if ([request isKindOfClass:NSURLRequest.class]) urlRequest = request;
    else {
        Class allowed = NSClassFromString(@"_TtC12XYWorldSnake5WSURL");
        if (!request || !allowed || ![request isKindOfClass:allowed]) return @{};
        Class cls = object_getClass(request); Method m = cls ? class_getInstanceMethod(cls, @selector(urlRequest)) : NULL;
        if (m && !strcmp(method_getTypeEncoding(m), "@16@0:8"))
            @try { urlRequest = ((id (*)(id, SEL))objc_msgSend)(request, @selector(urlRequest)); } @catch (__unused NSException *exception) {}
        if (![urlRequest isKindOfClass:NSURLRequest.class]) {
            m = cls ? class_getInstanceMethod(cls, @selector(asMutableURLRequest)) : NULL;
            if (m && !strcmp(method_getTypeEncoding(m), "@16@0:8"))
                @try { urlRequest = ((id (*)(id, SEL))objc_msgSend)(request, @selector(asMutableURLRequest)); } @catch (__unused NSException *exception) {}
        }
    }
    NSURL *url = urlRequest.URL;
    if (!url.host.length || !url.path.length) return @{};
    NSMutableDictionary *out = [@{ @"host":url.host.lowercaseString, @"path":url.path,
        @"method":urlRequest.HTTPMethod.uppercaseString ?: @"GET", @"queryPresent":@(url.query.length > 0),
        @"queryRecorded":@NO, @"headersRecorded":@NO, @"bodyRecorded":@NO } mutableCopy];
    NSMutableArray *keys = [NSMutableArray array];
    for (NSURLQueryItem *item in [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].queryItems)
        if (item.name.length && item.name.length < 80) [keys addObject:item.name];
    out[@"queryKeyNames"] = keys.copy;
    BOOL route = [url.scheme.lowercaseString isEqual:@"https"] && !url.user.length && !url.password.length &&
        !url.port && !url.fragment.length && !urlRequest.HTTPBody.length && !urlRequest.HTTPBodyStream &&
        [out[@"host"] isEqual:@"edith.xiaohongshu.com"] &&
        [@[@"/api/sns/v3/message/you/mentions", @"/api/sns/v2/message/you/mentions"] containsObject:out[@"path"]] &&
        [out[@"method"] isEqual:@"GET"];
    out[@"allowlistedMentionsReadRoute"] = @(route);
    BOOL cleanQuery = YES; NSUInteger sizeCount = 0, startCount = 0;
    BOOL historyRoute = [out[@"path"] isEqual:@"/api/sns/v2/message/you/mentions"];
    for (NSURLQueryItem *item in [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].queryItems) {
        NSString *size = item.value ?: @"";
        NSCharacterSet *nonDigits = NSCharacterSet.decimalDigitCharacterSet.invertedSet;
        if ([item.name isEqual:@"start"]) {
            startCount++; if (!XCAH30MessageID(item.value).length) cleanQuery = NO;
            continue;
        }
        if (![item.name isEqual:historyRoute ? @"num" : @"size"] || !size.length || size.length > 3 ||
            [size rangeOfCharacterFromSet:nonDigits].location != NSNotFound || size.integerValue < 1 || size.integerValue > 50) cleanQuery = NO;
        else { sizeCount++; out[@"publicSize"] = @(size.integerValue); }
    }
    cleanQuery = cleanQuery && sizeCount == 1 && startCount <= 1U;
    out[@"cleanBoundedReadQuery"] = @(cleanQuery);
    return out.copy;
}

static BOOL XCAH25ABI(id object, NSString *selectorName, const char *expected, BOOL classMethod) {
    Class target = classMethod ? object_getClass(object) : object_getClass(object);
    Method method = object ? class_getInstanceMethod(target, NSSelectorFromString(selectorName)) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    return actual && strcmp(actual, expected) == 0;
}

static NSDictionary *XCAH25Readiness(void) {
    Class urlClass = NSClassFromString(@"_TtC12XYWorldSnake6WSRURL");
    Class sessionClass = NSClassFromString(@"_TtC12XYWorldSnake19XYWorldSnakeSession");
    Class requestClass = NSClassFromString(@"_TtC12XYWorldSnake21WorldSnakeDataRequest");
    Class signalClass = NSClassFromString(@"RACSignal");
    NSMutableArray *missing = [NSMutableArray array];
    for (NSDictionary *item in @[
        @{ @"class":@"_TtC12XYWorldSnake6WSRURL", @"selector":@"initWithUrlRequest:", @"abi":@"@24@0:8@16" },
        @{ @"class":@"_TtC12XYWorldSnake6WSRURL", @"selector":@"asMutableURLRequest", @"abi":@"@16@0:8" },
        @{ @"class":@"_TtC12XYWorldSnake6WSRURL", @"selector":@"xypm_data", @"abi":@"@16@0:8" },
        @{ @"class":@"WorldSnakeRouter", @"selector":@"buildURLWithURLRequest:", @"abi":@"@24@0:8@16" },
        @{ @"class":@"_TtC12XYWorldSnake21WorldSnakeDataRequest", @"selector":@"rac_signalForJSONResponse", @"abi":@"@16@0:8" },
        @{ @"class":@"RACSignal", @"selector":@"subscribeNext:error:completed:", @"abi":@"@40@0:8@?16@?24@?32" } ]) {
        Class cls = NSClassFromString(item[@"class"]);
        Method method = cls ? class_getInstanceMethod(cls, NSSelectorFromString(item[@"selector"])) : NULL;
        const char *abi = method ? method_getTypeEncoding(method) : NULL;
        if (!abi || strcmp(abi, [item[@"abi"] UTF8String])) [missing addObject:[item[@"class"] stringByAppendingFormat:@".%@", item[@"selector"]]];
    }
    Class dedicatedRouterClass = NSClassFromString(@"_TtC10XYAPIRoute16XYAPIEdithRouter");
    if (!XCAH25ABI((id)dedicatedRouterClass,@"shared","@16@0:8",YES)) [missing addObject:@"XYAPIEdithRouter.shared"];
    if (!XCAH25ABI((id)dedicatedRouterClass,@"configurationHost","@16@0:8",YES)) [missing addObject:@"XYAPIEdithRouter.configurationHost"];
    if (!urlClass || !sessionClass || !requestClass || !signalClass) [missing addObject:@"required_native_class_missing"];
    return @{ @"ready":@(missing.count == 0), @"missingABI":missing.copy,
        @"signedRequestReplayRequired":@NO, @"nativeAuthenticationSuccessProven":@NO };
}

static NSDictionary *XCAH25OperationContext(BOOL baseline, NSString *source) {
    NSString *screen = XCAH25Screen();
#if XCA_PRODUCTION_AUTOMATION || XCA_AUTOMATION_TEST_V40
    BOOL screenUnavailable = NO;
#else
    BOOL screenUnavailable = XCAH25RestrictedScreen(screen);
#endif
    if (!XCADurableInboxV33.shared.monitoringEnabled) return nil;
    if (!XCAH25Scenario() || ![gH25Run[@"runID"] isEqual:gRuntime.runID] ||
        !NSThread.isMainThread || UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
        screenUnavailable || !gRuntime.runAccountID.length || ![gRuntime.runAccountID isEqual:XCAAccountID()]) {
        XCAH40ReadEvent(nil, @"paused", @{ @"reason":@"operation_context_not_current" }); return nil;
    }
    @synchronized (gH25Lock) {
        if (gH25LiveOperations.count) { gH25Counts[@"triggerWhileBusyCount"] = @([gH25Counts[@"triggerWhileBusyCount"] unsignedIntegerValue] + 1); return nil; }
        if (!XCAH27BudgetAvailable(gH25Operations.count, [gH25Run[@"runStart"] doubleValue], NSDate.date.timeIntervalSince1970)) return nil;
        NSString *operation = NSUUID.UUID.UUIDString;
        NSMutableDictionary *out = [@{ @"runID":gRuntime.runID ?: @"", @"accountID":gRuntime.runAccountID ?: @"",
            @"operationID":operation, @"capturedAt":@(NSDate.date.timeIntervalSince1970), @"baseline":@(baseline),
            @"source":source ?: @"headless_trigger", @"originPage":screen, @"requestedPageKnown":@YES,
            @"pageContaminated":@NO, @"headlessRead":@YES, @"wasReadPageIndependent":@YES,
            @"pluginReadProbe":@YES, @"probeOriginVerified":@YES, @"readProbeOperationID":operation,
            @"readProbeBaseline":@(baseline), @"pageContextVerified":@YES } mutableCopy];
        out[@"readMode"] = @"fresh_shared_edith_router_xypm_data";
        out[@"requestedSize"] = @(baseline ? 20U : gH27ReadSize);
        out[@"routePath"] = @"/api/sns/v3/message/you/mentions";
        out[@"adaptivePaginationRead"] = @YES;
        if ([source isEqual:@"adaptive_history_pagination"]) {
            out[@"historyReadProbe"] = @YES;
            out[@"historyReadPageIndex"] = @([gH30HistoryStats[@"attemptedPageCount"] unsignedIntegerValue] + 1);
            out[@"historyStart"] = gH30HistoryNextStart ?: @"";
            out[@"requestedSize"] = @20;
            out[@"routePath"] = @"/api/sns/v3/message/you/mentions";
            out[@"readMode"] = @"fresh_shared_edith_v3_mentions_dynamic_history_v33";
            gH30HistoryStats[@"attemptedPageCount"] = out[@"historyReadPageIndex"];
            gH30HistoryPending = NO;
        }
        out[@"triggerSource"] = source ?: @"foreground_poll";
        [gH25Operations addObject:operation];
        gH25Counts[@"operationCount"] = @([gH25Counts[@"operationCount"] unsignedLongLongValue] + 1);
        gH25LastTrigger = NSDate.date.timeIntervalSince1970;
        NSMutableDictionary *page = gH27Pages[screen];
        if (!page) { page = [NSMutableDictionary dictionary]; gH27Pages[screen] = page; }
        page[@"operationCount"] = @([page[@"operationCount"] unsignedIntegerValue] + 1);
        return out.copy;
    }
}

static id XCAH25ScopePush(NSDictionary *operation) {
    NSMutableDictionary *thread = NSThread.currentThread.threadDictionary;
    id previous = thread[@"XCAHeadlessReadOperationV24"];
    thread[@"XCAHeadlessReadOperationV24"] = operation ?: @{};
    return previous;
}
static void XCAH25ScopePop(id previous) {
    NSMutableDictionary *thread = NSThread.currentThread.threadDictionary;
    if (previous) thread[@"XCAHeadlessReadOperationV24"] = previous;
    else [thread removeObjectForKey:@"XCAHeadlessReadOperationV24"];
}

static void XCAH40ReadEvent(NSDictionary *operation, NSString *stage, NSDictionary *extra) {
#if XCA_AUTOMATION_TEST_V40
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ XCAH40ReadEvent(operation,stage,extra); }); return; }
    if (!gH40ReadDiagnostics) gH40ReadDiagnostics = [NSMutableDictionary dictionary];
    NSString *reason = [extra[@"reason"] isKindOfClass:NSString.class] ? extra[@"reason"] : @"";
    BOOL failure = ![stage isEqual:@"paused"] && (reason.length || [stage containsString:@"error"] ||
        [stage containsString:@"rejected"] || [stage containsString:@"timeout"] || [stage containsString:@"invalid"]);
    gH40ReadDiagnostics[@"lastStage"] = stage ?: @"unknown";
    gH40ReadDiagnostics[@"lastAt"] = @(NSDate.date.timeIntervalSince1970);
    gH40ReadDiagnostics[@"lastReason"] = reason.length ? reason : stage ?: @"unknown";
    if (failure) gH40ReadDiagnostics[@"lastFailureReason"] = reason.length ? reason : stage ?: @"unknown";
    for (NSString *field in @[@"errorDomain", @"errorCode", @"retainedMessageCount", @"schemaConflict", @"messagesArrayPresent",
        @"explicitFailureObserved", @"explicitServerSuccessObserved", @"decodedMessagesOnly"])
        if (extra[field]) gH40ReadDiagnostics[field] = extra[field];
    NSString *count = [(stage ?: @"unknown") stringByAppendingString:@"Count"];
    gH40ReadDiagnostics[count] = @([gH40ReadDiagnostics[count] unsignedIntegerValue] + 1);
    if ([stage isEqual:@"paused"]) {
        gH40ReadDiagnostics[@"pauseReason"] = reason;
        if ([gH40PauseReason isEqual:reason]) return;
        gH40PauseReason = reason;
    }
    if (!gRuntime.analyzing || !gRuntime.runID.length || (operation && ![operation[@"runID"] isEqual:gRuntime.runID])) return;
#if !XCA_FULL_COMMENT_AUDIT_V47
    if (failure ? gH40ReadFailureEvents >= 128 : gH40ReadEvents >= 160) {
        gH40ReadDiagnostics[@"eventLogBoundReached"] = @YES; return;
    }
#endif
    if (failure) gH40ReadFailureEvents++; else gH40ReadEvents++;
    NSMutableDictionary *detail = [@{ @"stage":stage ?: @"unknown", @"operationID":operation[@"operationID"] ?: @"",
        @"source":operation[@"triggerSource"] ?: operation[@"source"] ?: @"reader",
        @"runID":gRuntime.runID, @"accountID":gRuntime.runAccountID ?: @"", @"rawPayloadRecorded":@NO,
        @"headersRecorded":@NO, @"authRecorded":@NO } mutableCopy];
    for (NSString *field in @[@"reason", @"errorDomain", @"errorCode", @"retainedMessageCount", @"schemaConflict",
        @"messagesArrayPresent", @"explicitFailureObserved", @"explicitServerSuccessObserved", @"decodedMessagesOnly",
        @"responseClass", @"requestClass", @"signalClass", @"returnedClass", @"exceptionClass", @"readiness",
        @"observerRegistered", @"observerDelivered", @"retryCount", @"retryAt", @"nativeDisposablePresent"])
        if (extra[field]) detail[field] = extra[field];
    XCAEvent(gRuntime, [@"automation_test_read_" stringByAppendingString:stage ?: @"unknown"], detail.copy);
#else
    (void)operation; (void)stage; (void)extra;
#endif
}

static void XCAH25Record(NSDictionary *operation, NSString *kind, NSDictionary *extra) {
#if XCA_AUTOMATION_TEST_V40
    NSString *stage = [kind hasPrefix:@"backend_headless_read_"] ? [kind substringFromIndex:[@"backend_headless_read_" length]] : @"observed";
    XCAH40ReadEvent(operation,stage,extra ?: @{}); return;
#endif
#if XCA_PRODUCTION_AUTOMATION
    if ([extra[@"reason"] isEqual:@"durable_arrival_write_failed"])
        XCAEvent(gRuntime, @"automation_arrival_storage_failure", extra);
    return;
#endif
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ XCAH25Record(operation, kind, extra); }); return;
    }
    if (!XCAH25Current(operation)) return;
    NSMutableDictionary *detail = [@{ @"eventSource":@"headless_read_probe_v27", @"headlessRead":@YES,
        @"operationID":operation[@"operationID"] ?: @"", @"baseline":operation[@"baseline"] ?: @NO,
        @"originPage":operation[@"originPage"] ?: @"unknown", @"requestedPageKnown":@YES,
        @"triggerSource":operation[@"triggerSource"] ?: operation[@"source"] ?: @"unknown",
        @"requestedSize":operation[@"requestedSize"] ?: @20,
        @"historyReadProbe":operation[@"historyReadProbe"] ?: @NO,
        @"historyReadPageIndex":operation[@"historyReadPageIndex"] ?: @0,
        @"routePath":operation[@"routePath"] ?: @"/api/sns/v3/message/you/mentions",
        @"pageContaminated":@NO, @"wasReadPageIndependent":@YES, @"pluginRequestedNetwork":@YES,
        @"navigationByAnalysis":@NO, @"businessActionsEnabled":@NO, @"headersRecorded":@NO,
        @"authRecorded":@NO, @"signedRequestRetained":@NO } mutableCopy];
    detail[@"readMode"] = operation[@"readMode"] ?: @"host_existing_construction";
    if (extra) [detail addEntriesFromDictionary:extra];
    if (![operation[@"operationID"] length]) {
        detail[@"pluginRequestedNetwork"] = @NO; detail[@"headlessRead"] = @NO;
        detail[@"pageContaminated"] = @(XCAH25RestrictedScreen(operation[@"originPage"] ?: @"unknown"));
        detail[@"wasReadPageIndependent"] = @NO;
    }
    XCAEvent(gRuntime, kind ?: @"backend_headless_read_observed", detail.copy);
}

static NSDictionary *XCAH25ResponsePayload(id value) {
    return XCAMentionsDescribeResponseV33(value);
}

static void XCAH25ObserveNext(NSDictionary *operation, id value) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ XCAH25ObserveNext(operation, value); }); return; }
    if (!XCAH25Current(operation)) return;
    NSDictionary *projection = XCAH25ResponsePayload(value);
    BOOL verified = [projection[@"messagesArrayPresent"] boolValue] &&
        ![projection[@"explicitFailureObserved"] boolValue] && ![projection[@"schemaConflict"] boolValue] &&
        ([projection[@"explicitServerSuccessObserved"] boolValue] || [projection[@"decodedMessagesOnly"] boolValue]);
    @synchronized (gH25Lock) {
        if (!gH25LiveOperations[operation[@"operationID"]] || [gH25LiveOperations[operation[@"operationID"]][@"nextSeen"] boolValue]) return;
        gH25Counts[@"responseCount"] = @([gH25Counts[@"responseCount"] unsignedIntegerValue] + 1);
        if (verified) {
            gH25Counts[@"successfulReadCount"] = @([gH25Counts[@"successfulReadCount"] unsignedIntegerValue] + 1);
            if (![operation[@"historyReadProbe"] boolValue]) gH27BaselineAccepted = YES;
            NSMutableDictionary *page = gH27Pages[operation[@"originPage"]];
            page[@"decodedReadCount"] = @([page[@"decodedReadCount"] unsignedIntegerValue] + 1);
            page[@"lastReturnedMessageCount"] = projection[@"retainedMessageCount"] ?: @0;
            if (![operation[@"historyReadProbe"] boolValue]) {
                if (gH28PostPushReads > 0) gH28PostPushReads--;
                gH28ForceRead = gH28PostPushReads > 0;
            }
        } else {
            gH28ForceRead = NO; gH28PostPushReads = 0;
            gH25Counts[@"invalidDecodedResponseCount"] = @([gH25Counts[@"invalidDecodedResponseCount"] unsignedIntegerValue] + 1);
        }
    }
    XCAH25Record(operation, @"backend_headless_read_response", @{ @"responsePayloadProjection":projection,
        @"responseClass":XCAAIClass(value), @"responseDecodedByHostSignal":@YES,
        @"responseIdentityJoinedWithRequest":@NO, @"HTTPStatusObserved":@NO });
    void (^observer)(id, NSDictionary *) = objc_getAssociatedObject(gH25Lock, "XCAHeadlessPayloadObserverV33");
#if XCA_AUTOMATION_TEST_V40
    NSMutableDictionary *shape = [projection mutableCopy]; shape[@"observerRegistered"] = @(observer != nil);
    if (!verified) shape[@"reason"] = [projection[@"schemaConflict"] boolValue] ? @"response_schema_conflict" : @"response_messages_or_success_unverified";
    XCAH40ReadEvent(operation,verified ? @"validated_response" : @"invalid_response",shape.copy);
#endif
    if (observer) {
        NSMutableDictionary *metadata = [operation mutableCopy]; metadata[@"responsePayloadProjection"] = projection;
        metadata[@"responseAt"] = @(NSDate.date.timeIntervalSince1970); metadata[@"errorPresent"] = @NO;
        metadata[@"HTTPStatusObserved"] = @NO; metadata[@"statusCode"] = @0;
        metadata[@"nativeReadCallbackVerified"] = @YES; metadata[@"nativeRequestRouteVerified"] = @YES;
        metadata[@"requestedRoute"] = @{ @"method":@"GET", @"host":@"edith.xiaohongshu.com", @"path":operation[@"routePath"] ?: @"/api/sns/v3/message/you/mentions" };
        @try {
            observer(value, metadata.copy);
            XCAH40ReadEvent(operation,@"observer_delivered",@{ @"observerDelivered":@YES });
        } @catch (NSException *exception) {
            XCAH40ReadEvent(operation,@"observer_exception",@{ @"reason":@"payload_observer_exception", @"exceptionClass":NSStringFromClass(exception.class) ?: @"NSException" });
        }
    }
    else XCAH40ReadEvent(operation,@"observer_missing",@{ @"reason":@"payload_observer_not_registered", @"observerRegistered":@NO });
    // Frontier advancement follows the synchronous durable row commit, never a decoded callback alone.
    BOOL adaptiveAccepted = XCAH31AdaptiveResponse(operation, value, verified);
    if (adaptiveAccepted) [XCAReaderGuardV47.shared recordCommittedPageForAccount:operation[@"accountID"]];
    @synchronized (gH25Lock) {
        NSMutableDictionary *live = gH25LiveOperations[operation[@"operationID"]];
        if (live) { live[@"nextSeen"] = @YES; live[@"adaptiveAccepted"] = @(adaptiveAccepted); }
    }
    XCASetPhase(gRuntime, XCAAnalysisPhaseComment, nil);
}

static void XCAH25ObserveError(NSDictionary *operation, id error) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ XCAH25ObserveError(operation, error); }); return; }
    BOOL current = XCAH25Current(operation);
    // A dispatched native error may arrive after reader disposal or an account
    // switch. Retain that account's restriction without touching a newer run.
    if ([error isKindOfClass:NSError.class] && [XCAReaderGuardV47 isSecurityError:error]) {
        BOOL guardSaved = [XCAReaderGuardV47.shared recordSecurityError:error account:operation[@"accountID"]
            scope:operation[@"operationID"] ?: @"reader"];
        if (current) {
            gH30HistoryPending = [gH31PagingState[@"inProgress"] boolValue];
            gH30HistoryNextStart = gH30HistoryPending ? gH31PagingState[@"nextStart"] : nil;
            @synchronized (gH25Lock) {
                gH25LiveOperations[operation[@"operationID"]][@"readerRestrictionRecordedV47"] = @YES;
            }
        }
        NSMutableDictionary *diagnostic = [[XCAReaderGuardV47.shared diagnosticsForAccount:operation[@"accountID"]] mutableCopy];
        diagnostic[@"guardSaved"] = @(guardSaved); diagnostic[@"accountID"] = operation[@"accountID"];
        diagnostic[@"originRunID"] = operation[@"runID"] ?: @"";
        diagnostic[@"lateAfterReaderStopV47"] = @(!current);
        XCAEvent(gRuntime, @"automation_read_security_pause_v47", diagnostic.copy);
        XCAChanged(gRuntime);
    }
    if (!XCAH25Current(operation)) return;
    @synchronized (gH25Lock) {
        if (!gH25LiveOperations[operation[@"operationID"]]) return;
        gH25Counts[@"errorCount"] = @([gH25Counts[@"errorCount"] unsignedIntegerValue] + 1);
    }
    XCAH25Record(operation, @"backend_headless_read_error", @{ @"errorPresent":@YES,
        @"errorDomain":[error isKindOfClass:NSError.class] ? [error domain] ?: @"" : @"unknown",
        @"errorCode":[error isKindOfClass:NSError.class] ? @([error code]) : @0 });
    gH28ForceRead = NO;
    gH28PostPushReads = 0;
}

static void XCAHeadlessReadPushTriggerV33(NSDictionary *context, NSString *source);
static void XCAH25Finish(NSDictionary *operation) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ XCAH25Finish(operation); }); return; }
    @synchronized (gH25Lock) {
        if (![operation[@"runID"] isEqual:gH25Run[@"runID"]] || ![operation[@"accountID"] isEqual:gH25Run[@"accountID"]]) return;
        NSDictionary *live = gH25LiveOperations[operation[@"operationID"]];
        if (!live || ![live[@"context"][@"runID"] isEqual:operation[@"runID"]]) return;
        if (![live[@"nextSeen"] boolValue] && ![live[@"readerRestrictionRecordedV47"] boolValue])
            XCAH31RetryOperation(@"native_request_finished_without_committed_page", operation);
        [gH25LiveOperations removeObjectForKey:operation[@"operationID"]];
    }
    XCAH27Tick();
}

static id XCAH25InvokeFresh(NSDictionary *operation) {
    if (!XCAH25Current(operation)) return nil;
    NSDictionary *readiness = XCAH25Readiness();
#if XCA_AUTOMATION_TEST_V40
    gH40ReadDiagnostics[@"readiness"] = readiness;
    XCAH40ReadEvent(operation,@"preflight",@{ @"readiness":readiness });
#endif
    if (![readiness[@"ready"] boolValue]) {
        XCAH25Record(operation, @"backend_headless_read_rejected", @{ @"reason":@"exact_native_api_unavailable", @"readiness":readiness });
        XCAH31RetryOperation(@"exact_native_api_unavailable", operation); return nil;
    }
    // Reserve the read slot before building or invoking a native request. The
    // account guard survives foreground reset, stop/start and process restart.
    if (![XCAReaderGuardV47.shared markReadScheduledForAccount:operation[@"accountID"]]) {
        gH28ForceRead = YES;
        gH30HistoryPending = [gH31PagingState[@"inProgress"] boolValue];
        gH30HistoryNextStart = gH30HistoryPending ? gH31PagingState[@"nextStart"] : nil;
        XCAH40ReadEvent(operation, @"paused", @{ @"reason":@"account_read_guard_wait_v47" });
        return nil;
    }
    NSURLComponents *components = [NSURLComponents componentsWithString:@"https://edith.xiaohongshu.com"];
    components.path = operation[@"routePath"] ?: @"/api/sns/v3/message/you/mentions";
    NSMutableArray *query = [NSMutableArray arrayWithObject:[NSURLQueryItem queryItemWithName:@"size" value:[operation[@"requestedSize"] stringValue]]];
    if ([operation[@"historyReadProbe"] boolValue] && [operation[@"historyStart"] length])
        [query addObject:[NSURLQueryItem queryItemWithName:@"start" value:operation[@"historyStart"]]];
    components.queryItems = query.copy;
    NSURL *url = components.URL;
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url]; request.HTTPMethod = @"GET";
    Class urlClass = NSClassFromString(@"_TtC12XYWorldSnake6WSRURL");
    id urlObject = nil; id nativeRequest = nil; id signal = nil; id disposable = nil;
    id dedicatedRouter = nil;
    id previousScope = XCAH25ScopePush(operation);
    @synchronized (gH25Lock) { gH25LiveOperations[operation[@"operationID"]] = [NSMutableDictionary dictionaryWithDictionary:@{ @"context":operation, @"state":@"constructing" }]; }
    gH25Depth++;
    @try {
        Class routerClass = NSClassFromString(@"_TtC10XYAPIRoute16XYAPIEdithRouter");
        id configuredHost = ((id (*)(id,SEL))objc_msgSend)((id)routerClass,@selector(configurationHost));
        if (![configuredHost isKindOfClass:NSString.class] || ![configuredHost isEqual:@"edith.xiaohongshu.com"]) {
            XCAH25Record(operation,@"backend_headless_read_rejected",@{ @"reason":@"dedicated_router_host_unverified" });
            XCAH25Finish(operation); return nil;
        }
        dedicatedRouter = ((id (*)(id,SEL))objc_msgSend)((id)routerClass,@selector(shared));
        if (!dedicatedRouter || ![dedicatedRouter isKindOfClass:routerClass] ||
            !XCAH25ABI(dedicatedRouter,@"buildURLWithURLRequest:","@24@0:8@16",NO)) {
            XCAH25Record(operation,@"backend_headless_read_rejected",@{ @"reason":@"dedicated_router_unavailable" });
            XCAH25Finish(operation); return nil;
        }
        urlObject = ((id (*)(id,SEL,id))objc_msgSend)(dedicatedRouter,@selector(buildURLWithURLRequest:),request);
        if (!urlObject || ![urlObject isKindOfClass:urlClass] ||
            !XCAH25ABI(urlObject,@"asMutableURLRequest","@16@0:8",NO) ||
            !XCAH25ABI(urlObject,@"router","@16@0:8",NO)) {
            XCAH25Record(operation,@"backend_headless_read_rejected",@{ @"reason":@"dedicated_router_url_object_unverified",
                @"returnedClass":XCAAIClass(urlObject) });
            XCAH25Finish(operation); return nil;
        }
        id attachedRouter = ((id (*)(id,SEL))objc_msgSend)(urlObject,@selector(router));
        if (attachedRouter != dedicatedRouter) {
            XCAH25Record(operation,@"backend_headless_read_rejected",@{ @"reason":@"dedicated_router_not_attached",
                @"attachedRouterClass":XCAAIClass(attachedRouter) });
            XCAH25Finish(operation); return nil;
        }
        id effectiveRequest = ((id (*)(id, SEL))objc_msgSend)(urlObject, @selector(asMutableURLRequest));
        NSDictionary *route = XCAH25Route(effectiveRequest);
        NSURLComponents *effective = [effectiveRequest isKindOfClass:NSURLRequest.class] ?
            [NSURLComponents componentsWithURL:[effectiveRequest URL] resolvingAgainstBaseURL:NO] : nil;
        NSString *effectiveStart = @"";
        for (NSURLQueryItem *item in effective.queryItems) if ([item.name isEqual:@"start"]) effectiveStart = item.value ?: @"";
        if (![route[@"allowlistedMentionsReadRoute"] boolValue] || ![route[@"cleanBoundedReadQuery"] boolValue] ||
            [route[@"publicSize"] unsignedIntegerValue] != [operation[@"requestedSize"] unsignedIntegerValue] ||
            ![effective.path isEqual:operation[@"routePath"]] ||
            ![effectiveStart isEqual:operation[@"historyStart"] ?: @""]) {
            XCAH25Record(operation, @"backend_headless_read_rejected", @{ @"reason":@"fresh_url_route_not_allowlisted", @"route":route ?: @{} });
            XCAH25Finish(operation); return nil;
        }
        @synchronized (gH25Lock) { gH25Counts[@"nativeRequestInvocationCount"] = @([gH25Counts[@"nativeRequestInvocationCount"] unsignedIntegerValue] + 1); }
#if !XCA_PRODUCTION_AUTOMATION
        XCARequestConstructionObserveResultV33(effectiveRequest,nil,@"probe_before_xypm_data",urlObject);
#endif
        nativeRequest = ((id (*)(id, SEL))objc_msgSend)(urlObject, @selector(xypm_data));
#if !XCA_PRODUCTION_AUTOMATION
        XCARequestConstructionObserveResultV33(effectiveRequest,nativeRequest,@"probe_after_xypm_data",urlObject);
#endif
        Class nativeRequestClass = NSClassFromString(@"_TtC12XYWorldSnake21WorldSnakeDataRequest");
        Class signalClass = NSClassFromString(@"RACSignal");
        BOOL returnedSignal = nativeRequest && signalClass && [nativeRequest isKindOfClass:signalClass];
        if (!returnedSignal && (!nativeRequest || ![nativeRequest isKindOfClass:nativeRequestClass] ||
            !XCAH25ABI(nativeRequest, @"rac_signalForJSONResponse", "@16@0:8", NO))) {
            XCAH25Record(operation, @"backend_headless_read_rejected", @{ @"reason":@"native_request_unavailable", @"returnedClass":XCAAIClass(nativeRequest) }); XCAH25Finish(operation); return nil;
        }
        signal = returnedSignal ? nativeRequest : ((id (*)(id, SEL))objc_msgSend)(nativeRequest, @selector(rac_signalForJSONResponse));
        if (!signal || ![signal isKindOfClass:NSClassFromString(@"RACSignal")]) {
            XCAH25Record(operation, @"backend_headless_read_rejected", @{ @"reason":@"native_json_signal_unavailable" }); XCAH25Finish(operation); return nil;
        }
        if (!XCAH25ABI(signal, @"subscribeNext:error:completed:", "@40@0:8@?16@?24@?32", NO)) { XCAH25Record(operation, @"backend_headless_read_rejected", @{ @"reason":@"native_subscription_abi_mismatch" }); XCAH25Finish(operation); return nil; }
        void (^next)(id) = ^(id value) { XCAH25ObserveNext(operation, value); };
        __block BOOL nativeErrorHandledV47 = NO;
        void (^error)(NSError *) = ^(NSError *value) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (nativeErrorHandledV47) return;
                nativeErrorHandledV47 = YES;
                XCAH25ObserveError(operation, value); XCAH25Finish(operation);
            });
        };
        void (^completed)(void) = ^{
            dispatch_async(dispatch_get_main_queue(), ^{
                if (XCAH25Current(operation)) { @synchronized (gH25Lock) { gH25Counts[@"completedCount"] = @([gH25Counts[@"completedCount"] unsignedIntegerValue] + 1); } XCAH25Record(operation, @"backend_headless_read_completed", nil); }
                XCAH25Finish(operation);
            });
        };
        XCAH25Record(operation, @"backend_headless_read_started", @{ @"route":route, @"requestClass":XCAAIClass(nativeRequest),
            @"routerClass":XCAAIClass(dedicatedRouter), @"currentSharedRouterUsed":@YES,
            @"signalClass":XCAAIClass(signal), @"querySizeSource":@"observed_server_window_20", @"HTTPStatusObserved":@NO });
        @synchronized (gH25Lock) { gH25Counts[@"nativeSubscriptionInvocationCount"] = @([gH25Counts[@"nativeSubscriptionInvocationCount"] unsignedIntegerValue] + 1); }
        disposable = ((XCAH25SubscribeIMP)objc_msgSend)(signal, @selector(subscribeNext:error:completed:), next, error, completed);
        XCAH40ReadEvent(operation,@"subscribed",@{ @"nativeDisposablePresent":@(disposable != nil) });
        @synchronized (gH25Lock) {
            NSMutableDictionary *live = gH25LiveOperations[operation[@"operationID"]];
            if (live) {
                live[@"state"] = @"subscribed";
                live[@"request"] = nativeRequest; live[@"signal"] = signal;
                if (disposable) live[@"disposable"] = disposable;
            }
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!XCAH25Current(operation)) return;
            id activeDisposable = nil; BOOL stillLive = NO;
            @synchronized (gH25Lock) { stillLive = gH25LiveOperations[operation[@"operationID"]] != nil; activeDisposable = gH25LiveOperations[operation[@"operationID"]][@"disposable"]; }
            if (!stillLive) return;
            @synchronized (gH25Lock) {
                gH25Counts[@"timeoutCount"] = @([gH25Counts[@"timeoutCount"] unsignedIntegerValue] + 1);
            }
            XCAH25Record(operation, @"backend_headless_read_timeout", @{ @"reason":@"native_probe_15s_timeout", @"nativeDisposablePresent":@(activeDisposable != nil) });
            if (XCAH25ABI(activeDisposable, @"dispose", "v16@0:8", NO))
                @try { ((void (*)(id, SEL))objc_msgSend)(activeDisposable, @selector(dispose)); } @catch (__unused NSException *exception) {}
            XCAH25Finish(operation);
        });
        return disposable;
    } @catch (NSException *exception) {
        XCAH25Record(operation, @"backend_headless_read_rejected", @{ @"reason":@"host_native_exception", @"exceptionClass":NSStringFromClass(exception.class) ?: @"NSException" });
        XCAH25Finish(operation); return nil;
    } @finally { XCAH25ScopePop(previousScope); gH25Depth--; }
}

static void XCAHeadlessReadPushTriggerV33(NSDictionary *context, NSString *source) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!XCAH25Current(context)) return;
        NSString *messageID = [context[@"pushMessageID"] respondsToSelector:@selector(stringValue)] ? [context[@"pushMessageID"] stringValue] : context[@"pushMessageID"];
        NSString *arrivalKey = [messageID isKindOfClass:NSString.class] && messageID.length && ![messageID isEqual:@"0"] ?
            [@"push_" stringByAppendingString:messageID] : [NSString stringWithFormat:@"push_%.6f", [context[@"capturedAt"] doubleValue]];
        NSError *storageError = nil;
        if (![XCADurableInboxV33.shared observeArrivalForAccount:gRuntime.runAccountID key:arrivalKey
            at:[context[@"capturedAt"] doubleValue] error:&storageError]) {
            XCAH25Record(context, @"backend_headless_read_pending", @{ @"reason":@"durable_arrival_write_failed", @"errorCode":@(storageError.code) });
        }
        @synchronized (gH25Lock) {
            NSString *key = arrivalKey;
            if ([gH25PushKeys containsObject:key]) return;
            if (gH25PushKeys.count >= 512) [gH25PushKeys removeAllObjects];
            [gH25PushKeys addObject:key];
            gH28PostPushReads = 1;
            gH25Counts[@"pushTriggerCount"] = @([gH25Counts[@"pushTriggerCount"] unsignedIntegerValue] + 1);
            if (gH25PendingPush) gH25Counts[@"pendingPushCoalescedCount"] = @([gH25Counts[@"pendingPushCoalescedCount"] unsignedIntegerValue] + 1);
            gH25PendingPush = context; gH25PendingPushSource = source ?: @"native_push";
        }
        XCAH27Tick();
    });
}

static void XCAH27Tick(void) {
    if (!NSThread.isMainThread || !XCAH25Scenario() || ![gH25Run[@"runID"] isEqual:gRuntime.runID] ||
        ![gH25Run[@"accountID"] isEqual:gRuntime.runAccountID]) {
        XCAH40ReadEvent(nil,@"paused",@{ @"reason":@"reader_run_or_scenario_unbound" });
        [gH27PollTimer invalidate]; gH27PollTimer = nil; return;
    }
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    if (!XCADurableInboxV33.shared.monitoringEnabled) {
        XCAH40ReadEvent(nil,@"paused",@{ @"reason":@"monitoring_disabled" }); return;
    }
    if (gH31RetryAt > now) {
        XCAH40ReadEvent(nil,@"paused",@{ @"reason":@"read_retry_backoff", @"retryAt":@(gH31RetryAt) }); return;
    }
    if (!XCAH27BudgetAvailable(gH25Operations.count, [gH25Run[@"runStart"] doubleValue], now)) return;
    NSString *screen = XCAH25Screen();
    BOOL active = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
#if XCA_PRODUCTION_AUTOMATION || XCA_AUTOMATION_TEST_V40
    BOOL pageAllowed = YES;
#else
    BOOL pageAllowed = !XCAH25RestrictedScreen(screen);
#endif
    if (!active || !pageAllowed) {
        NSString *reason = active ? screen : @"application_not_active";
        XCAH40ReadEvent(nil,@"paused",@{ @"reason":reason });
        if (![gH27LastPausedPage isEqual:reason]) {
            gH27LastPausedPage = reason;
            gH25Counts[@"foregroundOrPanelPauseCount"] = @([gH25Counts[@"foregroundOrPanelPauseCount"] unsignedIntegerValue] + 1);
        }
        return;
    }
    gH27LastPausedPage = nil;
    BOOL account = [gRuntime.runAccountID isEqual:XCAAccountID()];
    NSDictionary *guard = [XCAReaderGuardV47.shared stateForAccount:gRuntime.runAccountID];
    if (![guard[@"readAllowed"] boolValue]) {
        XCAH40ReadEvent(nil, @"paused", @{ @"reason":[guard[@"persistenceBlocked"] boolValue] ?
            @"reader_guard_storage_blocked_v47" : ([guard[@"securityPaused"] boolValue] ?
                @"security_read_cooldown_v47" : @"coalesced_read_spacing_v47"),
            @"retryAt":guard[@"nextSecurityRetryAt"] ?: @0 });
        return;
    }
    if (!gH25LiveOperations.count && gH25Operations.count >= XCAH28_DIAGNOSTIC_WINDOW) {
        gH28DiagnosticWindowIndex++;
        [gH25Operations removeAllObjects];
#if XCA_PRODUCTION_AUTOMATION
        [gRuntime.ingressIdentityKeys removeAllObjects];
#else
        XCAResetListIdentityV33(); XCAResetRequestConstructionV33();
        [XCANetworkObservationV33.shared startRun:@{ @"runID":gRuntime.runID, @"accountID":gRuntime.runAccountID,
            @"runStart":@(gRuntime.runStart), @"scenario":gRuntime.analysisScenario, @"calibrating":@(!gRuntime.lightweightIntakeEnabled) }];
        XCAEvent(gRuntime, @"backend_monitor_diagnostics_rotated_v28", @{ @"windowIndex":@(gH28DiagnosticWindowIndex), @"durableInboxRetained":@YES });
#endif
    }
    BOOL historyReady = gH30HistoryPending && now >= gH31HistoryRetryAt;
    double readInterval = XCATimingSettingsV48.shared.readIntervalSeconds;
    if (!XCAH27ReadDueWithIntervalsV48(active, account, pageAllowed, gH25LiveOperations.count > 0,
        gH27BaselineAccepted, gH25PendingPush != nil || gH28ForceRead || historyReady,
        gH25LastTrigger, now, readInterval, readInterval)) return;
    BOOL historyTurn = historyReady && gH27BaselineAccepted &&
        (gH31HeadReadsSinceHistory >= 2 || (!gH25PendingPush && !gH28PostPushReads && !gH28ForceRead));
    NSString *source = !gH27BaselineAccepted ? @"initial_baseline" :
        (historyTurn ? @"adaptive_history_pagination" :
        (gH25PendingPush ? gH25PendingPushSource :
        (gH28PostPushReads > 0 ? @"post_push_verification" : @"foreground_poll")));
    NSDictionary *operation = XCAH25OperationContext(!gH27BaselineAccepted, source);
    if (!operation) return;
    if (!historyTurn) { gH25PendingPush = nil; gH25PendingPushSource = nil; gH28ForceRead = NO; }
    if ([source isEqual:@"foreground_poll"]) gH25Counts[@"pollReadCount"] = @([gH25Counts[@"pollReadCount"] unsignedIntegerValue] + 1);
    XCAH25InvokeFresh(operation);
}
static void XCAHeadlessReadInitialProbeV33(void) {
    if (!NSThread.isMainThread || !XCAH25Scenario() || !gRuntime.runID.length ||
        ![gH25Run[@"runID"] isEqual:gRuntime.runID] || ![gH25Run[@"accountID"] isEqual:gRuntime.runAccountID] ||
        ![gRuntime.runAccountID isEqual:XCAAccountID()]) return;
    [gH27PollTimer invalidate];
    gH27PollTimer = [NSTimer timerWithTimeInterval:1.0 repeats:YES block:^(__unused NSTimer *timer) { XCAH27Tick(); }];
    [NSRunLoop.mainRunLoop addTimer:gH27PollTimer forMode:NSRunLoopCommonModes];
    XCAH40ReadEvent(nil,@"timer_started",@{});
}

static void XCAH44RestoreReaderAndTick(BOOL readerBound, BOOL timerActive) {
    // Stop clears the read run; reset reloads its durable paging frontier. The
    // execution queue is intentionally outside this reader lifecycle.
    if (!readerBound) XCAResetHeadlessReadV33();
    // Re-arm a bound reader without a timer, then coalesce pending arrivals.
    if (!readerBound || !timerActive) XCAHeadlessReadInitialProbeV33();
    gH28ForceRead = YES;
    gH28PostPushReads = 1;
    XCAH27Tick();
}

static void XCAHeadlessReadResumeV33(void) {
    if (!NSThread.isMainThread || !gRuntime.analyzing || !XCAH25Scenario() ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
        !gRuntime.runID.length || !gRuntime.runAccountID.length ||
        ![gRuntime.runAccountID isEqual:XCAAccountID()]) return;
    BOOL readerBound = [gH25Run[@"runID"] isEqual:gRuntime.runID] &&
        [gH25Run[@"accountID"] isEqual:gRuntime.runAccountID];
    XCAH44RestoreReaderAndTick(readerBound, gH27PollTimer.valid);
}

static void XCAHeadlessReadSetPayloadObserverV33(void (^observer)(id, NSDictionary *)) {
    @synchronized (gH25Lock) { objc_setAssociatedObject(gH25Lock, "XCAHeadlessPayloadObserverV33", [observer copy], OBJC_ASSOCIATION_COPY_NONATOMIC); }
}

static void XCAH25PassiveRoute(NSDictionary *context, NSString *source, NSDictionary *route) {
    if (!context) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!XCAH25Current(context)) return;
        @synchronized (gH25Lock) {
            NSString *key = [@"factory/" stringByAppendingString:source ?: @"unknown"];
            NSUInteger count = [gH25Counts[key] unsignedIntegerValue];
            if (count >= 16) { gH25Counts[@"factoryObservationLimited"] = @YES; return; }
            gH25Counts[key] = @(count + 1);
        }
        NSDictionary *safeRoute = [route[@"allowlistedMentionsReadRoute"] boolValue] ? route :
            @{ @"allowlistedMentionsReadRoute":@NO, @"unrelatedRouteRecorded":@NO,
                @"returnedClass":route[@"returnedClass"] ?: @"unrecorded" };
        XCAH25Record(context, @"backend_headless_factory_observed", @{ @"factorySource":source ?: @"", @"route":safeRoute, @"activeProbeFactory":@NO });
    });
}
#define XCA_H25_GETTER(NAME, ORIGINAL, SOURCE) \
static id NAME(id self, SEL selector) { \
    NSDictionary *context = nil; @try { context = XCAH25Capture(); } @catch (__unused NSException *exception) {} \
    id result = ORIGINAL ? ORIGINAL(self, selector) : nil; \
    @try { if (context) { XCAH25PassiveRoute(context, SOURCE, @{@"returnedClass":XCAAIClass(result)}); \
        XCARequestConstructionObserveResultV33(self,result,SOURCE,self); } } @catch (__unused NSException *exception) {} return result; \
}
XCA_H25_GETTER(XCAH25WSRData, gH25WSRData, @"WSRURL.data")
XCA_H25_GETTER(XCAH25PMData, gH25PMData, @"WSRURL.xypm_data")
XCA_H25_GETTER(XCAH25WSRRaw, gH25WSRRaw, @"WSRURL.rawURLString")
XCA_H25_GETTER(XCAH25RACJSON, gH25RACJSON, @"WorldSnakeDataRequest.rac_signalForJSONResponse")
#undef XCA_H25_GETTER

static id XCAH25WSRInit(id self __attribute__((ns_consumed)), SEL selector, id request) __attribute__((ns_returns_retained)) {
    NSDictionary *context = nil; @try { context = XCAH25Capture(); } @catch (__unused NSException *exception) {}
    id result = gH25WSRInit ? gH25WSRInit(self, selector, request) : nil;
    @try { if (context) XCAH25PassiveRoute(context, @"WSRURL.initWithUrlRequest:", XCAH25Route(request)); } @catch (__unused NSException *exception) {} return result;
}
static id XCAH25RouterBuild(id self, SEL selector, id request) {
    NSDictionary *context = XCAH25Capture(); id result = gH25RouterBuild ? gH25RouterBuild(self, selector, request) : nil;
    @try { if (context) { XCAH25PassiveRoute(context, @"WorldSnakeRouter.buildURLWithURLRequest:", XCAH25Route(result));
        XCARequestConstructionObserveResultV33(request,result,@"WorldSnakeRouter.buildURLWithURLRequest:",self); } }
    @catch (__unused NSException *exception) {} return result;
}
static id XCAH25SessionData(id self, SEL selector, id request) {
    NSDictionary *context = XCAH25Capture(); id result = gH25SessionData ? gH25SessionData(self, selector, request) : nil;
    @try { if (context) { XCAH25PassiveRoute(context, @"WorldSnakeSession.dataWithURLRequestConvertible:", XCAH25Route(request));
        XCARequestConstructionObserveResultV33(request,result,@"WorldSnakeSession.dataWithURLRequestConvertible:",self); } }
    @catch (__unused NSException *exception) {} return result;
}
static id XCAH25RACJSONKey(id self, SEL selector, id keyPath) {
    NSDictionary *context = XCAH25Capture(); id result = gH25RACJSONKey ? gH25RACJSONKey(self, selector, keyPath) : nil;
    if (context) XCAH25PassiveRoute(context, @"WorldSnakeDataRequest.rac_signalForJSONResponseWithKeyPath:", @{@"keyPathRecorded":@NO, @"returnedClass":XCAAIClass(result)}); return result;
}
static id XCAH25ShipURLRequest(id self, SEL selector, id url, id queries) {
    NSDictionary *context = XCAH25Capture(); id result = gH25ShipURLRequest ? gH25ShipURLRequest(self, selector, url, queries) : nil;
    @try { if (context) { XCAH25PassiveRoute(context, @"XYShipURLSession.p_getURLRequestWithURLString:queries:", XCAH25Route(result));
        XCARequestConstructionObserveResultV33(nil,result,@"XYShipURLSession.p_getURLRequestWithURLString:queries:",self); } }
    @catch (__unused NSException *exception) {} return result;
}
static void XCAH25ShipGet(id self, SEL selector, id url, id queries, void (^success)(id), void (^failure)(id), id retry) {
    NSDictionary *context = XCAH25Capture(); if (gH25ShipGet) gH25ShipGet(self, selector, url, queries, success, failure, retry);
    if (context) XCAH25PassiveRoute(context, @"XYShipURLSession.get:queries:success:failure:retryConfig:", @{@"urlClass":XCAAIClass(url), @"queriesClass":XCAAIClass(queries), @"callbacksForwardedUnchanged":@YES});
}

static void XCAH25InstallHook(XCARuntime *runtime, NSString *className, NSString *selector, const char *encoding, IMP wrapper, IMP *original) {
    Class cls = NSClassFromString(className); Method method = cls ? class_getInstanceMethod(cls, NSSelectorFromString(selector)) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL; BOOL valid = actual && !strcmp(actual, encoding);
    NSString *key = [NSString stringWithFormat:@"-[%@ %@]", className, selector];
    if (valid) XCAEvidenceHook(cls, selector, encoding, wrapper, original, NO, runtime);
    gH25Coverage[key] = @{ @"class":className, @"selector":selector, @"expectedEncoding":[NSString stringWithUTF8String:encoding], @"actualEncoding":actual ? [NSString stringWithUTF8String:actual] : @"missing", @"installed":@(valid && original && *original), @"readOnly":@YES };
}

static void XCAResetHeadlessReadV33(void) {
    if (!NSThread.isMainThread) return;
    BOOL preserveCounters = [gH47CountersRunID isEqual:gRuntime.runID] &&
        [gH47CountersAccount isEqual:gRuntime.runAccountID];
    NSDictionary *previousCounts = preserveCounters ? gH25Counts.copy : nil;
    NSDictionary *previousDiagnostics = preserveCounters ? gH40ReadDiagnostics.copy : nil;
    NSString *previousPause = preserveCounters ? gH40PauseReason : nil;
    NSUInteger previousEvents = preserveCounters ? gH40ReadEvents : 0;
    NSUInteger previousFailureEvents = preserveCounters ? gH40ReadFailureEvents : 0;
    NSUInteger previousRetryFailures = preserveCounters ? gH31RetryFailures : 0;
    NSUInteger previousHistoryRetryFailures = preserveCounters ? gH31HistoryRetryFailures : 0;
    NSTimeInterval previousRetryAt = preserveCounters ? gH31RetryAt : 0;
    NSTimeInterval previousHistoryRetryAt = preserveCounters ? gH31HistoryRetryAt : 0;
    [gH27PollTimer invalidate]; gH27PollTimer = nil;
    gH27BaselineAccepted = NO; gH27ReadSize = XCAH27_READ_SIZE;
    gH28DiagnosticWindowIndex = 1; gH28ForceRead = NO; gH28PostPushReads = 0;
    gH30HistoryStats = [@{ @"attemptedPageCount":@0, @"acceptedPageCount":@0, @"uniqueObservedMessageIDCount":@0,
        @"serverPaginationConfirmed":@NO, @"completeHistoryCoverageProven":@NO } mutableCopy];
    gH30HistoryMessageIDs = [NSMutableSet set];
    gH30HistoryPages = [NSMutableArray array];
    gH31PagingState = [XCADurableInboxV33.shared pagingStateForAccount:gRuntime.runAccountID];
    gH31SlicePages = 0; gH31HeadReadsSinceHistory = 0;
    gH31RetryFailures = previousRetryFailures; gH31RetryAt = previousRetryAt;
    gH31HistoryRetryAt = previousHistoryRetryAt; gH31HistoryRetryFailures = previousHistoryRetryFailures;
    gH30HistoryPending = [gH31PagingState[@"inProgress"] boolValue];
    gH30HistoryNextStart = gH30HistoryPending ? gH31PagingState[@"nextStart"] : nil;
    gH30HistoryStats[@"resumedPersistedScan"] = @(gH30HistoryPending);
    gH27Pages = [NSMutableDictionary dictionary]; gH27LastPausedPage = nil;
    gH40ReadDiagnostics = [NSMutableDictionary dictionary]; gH40ReadEvents = 0; gH40ReadFailureEvents = 0; gH40PauseReason = nil;
    @synchronized (gH25Lock) { gH25Run = XCAH25Scenario() ? @{ @"runID":gRuntime.runID ?: @"", @"accountID":gRuntime.runAccountID ?: @"", @"runStart":@(gRuntime.runStart) } : @{}; gH25Counts = [@{ @"operationCount":@0, @"responseCount":@0, @"successfulReadCount":@0, @"nativeRequestInvocationCount":@0, @"nativeSubscriptionInvocationCount":@0, @"errorCount":@0, @"completedCount":@0, @"operationLimitReached":@NO } mutableCopy]; gH25Operations = [NSMutableSet set]; gH25PushKeys = [NSMutableSet set]; gH25LiveOperations = [NSMutableDictionary dictionary]; gH25PendingPush = nil; gH25PendingPushSource = nil; gH25LastTrigger = 0; }
    if (preserveCounters) {
        [gH25Counts addEntriesFromDictionary:previousCounts ?: @{}];
        [gH40ReadDiagnostics addEntriesFromDictionary:previousDiagnostics ?: @{}];
        gH40ReadEvents = previousEvents; gH40ReadFailureEvents = previousFailureEvents; gH40PauseReason = previousPause;
    }
    gH47CountersRunID = gRuntime.runID.copy; gH47CountersAccount = gRuntime.runAccountID.copy;
    gH40ReadDiagnostics[@"runTotalsRetainedAcrossForegroundV47"] = @YES;
}
static void XCAStopHeadlessReadV33(void) {
    if (!NSThread.isMainThread) return;
    [gH27PollTimer invalidate]; gH27PollTimer = nil;
    NSArray *live = nil;
    @synchronized (gH25Lock) {
        gH25Run = @{}; live = gH25LiveOperations.allValues.copy;
        [gH25LiveOperations removeAllObjects]; gH25PendingPush = nil; gH25PendingPushSource = nil;
    }
    for (NSDictionary *item in live) {
        id disposable = item[@"disposable"];
        if (XCAH25ABI(disposable, @"dispose", "v16@0:8", NO))
            @try { ((void (*)(id, SEL))objc_msgSend)(disposable, @selector(dispose)); } @catch (__unused NSException *exception) {}
    }
}
static NSDictionary *XCAHeadlessReadDiagnosticsV33(void) {
#if XCA_AUTOMATION_TEST_V40
    if (!NSThread.isMainThread) return @{ @"feature":@"XCA_AUTOMATION_TEST_READER_V40", @"requiresMainThread":@YES };
    NSMutableDictionary *out = [gH40ReadDiagnostics mutableCopy] ?: [NSMutableDictionary dictionary];
    out[@"feature"] = @"XCA_AUTOMATION_TEST_READER_V40";
    out[@"readiness"] = out[@"readiness"] ?: XCAH25Readiness();
    out[@"runID"] = gH25Run[@"runID"] ?: @"";
    out[@"timerActive"] = @(gH27PollTimer.valid);
    out[@"observerRegistered"] = @(objc_getAssociatedObject(gH25Lock, "XCAHeadlessPayloadObserverV33") != nil);
    out[@"operations"] = gH25Counts[@"operationCount"] ?: @0;
    out[@"requests"] = gH25Counts[@"nativeRequestInvocationCount"] ?: @0;
    out[@"subscriptions"] = gH25Counts[@"nativeSubscriptionInvocationCount"] ?: @0;
    out[@"responses"] = gH25Counts[@"responseCount"] ?: @0;
    out[@"validResponses"] = gH25Counts[@"successfulReadCount"] ?: @0;
    out[@"inflight"] = @(gH25LiveOperations.count);
    out[@"retryAt"] = @(gH31RetryAt);
    out[@"minimumReadIntervalSecondsV47"] = @(XCATimingSettingsV48.shared.readIntervalSeconds);
    out[@"timingSettingsV48"] = XCATimingSettingsV48.shared.diagnostics;
    out[@"postArrivalReadTargetV47"] = @1;
    out[@"readGuardV47"] = [XCAReaderGuardV47.shared diagnosticsForAccount:gRuntime.runAccountID ?: @""];
    out[@"historyReadCount"] = gH30HistoryStats[@"acceptedPageCount"] ?: @0;
    out[@"historyPending"] = @(gH30HistoryPending);
    out[@"rawPayloadRecorded"] = @NO;
    return out.copy;
#endif
    @synchronized (gH25Lock) {
        NSMutableDictionary *out = [gH25Counts mutableCopy] ?: [NSMutableDictionary dictionary];
        NSUInteger installed = 0; for (NSDictionary *entry in gH25Coverage.allValues) if ([entry[@"installed"] boolValue]) installed++;
        out[@"mode"] = @"persistent_foreground_arrival_monitor_v28"; out[@"installed"] = @(gH25Installed);
        out[@"activeRun"] = gH25Run ?: @{}; out[@"coverage"] = gH25Coverage.copy ?: @{};
        out[@"installedHookCount"] = @(installed); out[@"readiness"] = XCAH25Readiness();
        out[@"inflightOperationCount"] = @(gH25LiveOperations.count); out[@"pendingPushPresent"] = @(gH25PendingPush != nil);
        out[@"noTimeOrOperationStopLimit"] = @YES; out[@"freshRequestOnly"] = @YES;
        out[@"postPushReadBurstLimit"] = @1; out[@"postPushReadsRemaining"] = @(gH28PostPushReads);
        out[@"readGuardV47"] = [XCAReaderGuardV47.shared diagnosticsForAccount:gRuntime.runAccountID ?: @""];
        out[@"diagnosticWindowIndex"] = @(gH28DiagnosticWindowIndex);
        out[@"diagnosticOperationsPerWindow"] = @(XCAH28_DIAGNOSTIC_WINDOW);
        out[@"pollIntervalSeconds"] = @(XCATimingSettingsV48.shared.readIntervalSeconds);
        out[@"minimumReadIntervalSeconds"] = @(XCATimingSettingsV48.shared.readIntervalSeconds);
        out[@"baselineAccepted"] = @(gH27BaselineAccepted); out[@"baselineRequestedSize"] = @20;
        out[@"nextRequestedSize"] = @(gH27ReadSize); out[@"actualKnownServerWindow"] = @20;
        out[@"perPageReadDiagnostics"] = gH27Pages.copy ?: @{};
        out[@"continuousReadTimerActive"] = @(gH27PollTimer.valid);
        out[@"successfulReadCountMeaning"] = @"host_decoded_valid_messages_callback_not_HTTP_confirmation";
        out[@"paginationRequestsInvoked"] = @NO; out[@"missFreeCoverageProven"] = @NO;
        out[@"paginationRequestsInvoked"] = @([gH30HistoryStats[@"attemptedPageCount"] unsignedIntegerValue] > 0);
        NSMutableDictionary *history = [gH30HistoryStats mutableCopy] ?: [NSMutableDictionary dictionary];
        history[@"route"] = @"GET /api/sns/v3/message/you/mentions";
        history[@"nativeParameterEvidence"] = @"size_and_start_from_last_InteractMessageCellModel_raw_id";
        history[@"dynamicPagesUntilConfirmedBoundary"] = @YES;
        history[@"totalHistoryPageLimit"] = @0;
        history[@"pagesPerSchedulingSlice"] = @(XCAH31_PAGES_PER_SLICE);
        history[@"slicePagesRead"] = @(gH31SlicePages);
        history[@"requestedPageSize"] = @20;
        history[@"durablePagingState"] = gH31PagingState ?: @{};
        history[@"historyPending"] = @(gH30HistoryPending);
        history[@"headReadsSinceLastHistoryRead"] = @(gH31HeadReadsSinceHistory);
        history[@"maximumConsecutiveHeadReadsDuringScan"] = @2;
        history[@"retryAfter"] = @(gH31RetryAt);
        history[@"historyGapRetryAfter"] = @(gH31HistoryRetryAt);
        history[@"uniqueObservedMessageIDCountScope"] = @"bounded_current_scan_diagnostic_set_max4096";
        history[@"pages"] = gH30HistoryPages.copy ?: @[];
        out[@"historyReadDiagnostics"] = history.copy;
        out[@"durableInbox"] = XCADurableInboxV33.shared.snapshot;
        out[@"activeReadInvoked"] = @([gH25Counts[@"nativeRequestInvocationCount"] unsignedIntegerValue] > 0);
        out[@"requestInvokedByAnalysis"] = out[@"activeReadInvoked"];
        out[@"subscriptionInvokedByAnalysis"] = @([gH25Counts[@"nativeSubscriptionInvocationCount"] unsignedIntegerValue] > 0);
        out[@"fallbackNSURLSession"] = @NO; out[@"signedRequestRetained"] = @NO;
        out[@"headersRecorded"] = @NO; out[@"authRecorded"] = @NO; out[@"pageIndependentIdentityProven"] = @NO;
        return out.copy;
    }
}

static void XCAInstallHeadlessReadV33(XCARuntime *runtime) {
    if (gH25Installed) return;
    gH25Lock = [[NSObject alloc] init]; gH25Coverage = [NSMutableDictionary dictionary]; gH25Counts = [NSMutableDictionary dictionary]; gH25Operations = [NSMutableSet set]; gH25PushKeys = [NSMutableSet set]; gH25LiveOperations = [NSMutableDictionary dictionary];
#if XCA_PRODUCTION_AUTOMATION
    gH25Installed = YES;
    return;
#else
#define XCA_H25_INSTALL(CLASS, SELECTOR, ENCODING, WRAPPER, ORIGINAL) XCAH25InstallHook(runtime, CLASS, SELECTOR, ENCODING, (IMP)WRAPPER, (IMP *)&ORIGINAL)
    XCA_H25_INSTALL(@"_TtC12XYWorldSnake6WSRURL", @"initWithUrlRequest:", "@24@0:8@16", XCAH25WSRInit, gH25WSRInit);
    XCA_H25_INSTALL(@"_TtC12XYWorldSnake6WSRURL", @"data", "@16@0:8", XCAH25WSRData, gH25WSRData);
    XCA_H25_INSTALL(@"_TtC12XYWorldSnake6WSRURL", @"xypm_data", "@16@0:8", XCAH25PMData, gH25PMData);
    XCA_H25_INSTALL(@"_TtC12XYWorldSnake6WSRURL", @"rawURLString", "@16@0:8", XCAH25WSRRaw, gH25WSRRaw);
    XCA_H25_INSTALL(@"WorldSnakeRouter", @"buildURLWithURLRequest:", "@24@0:8@16", XCAH25RouterBuild, gH25RouterBuild);
    XCA_H25_INSTALL(@"_TtC12XYWorldSnake19XYWorldSnakeSession", @"dataWithURLRequestConvertible:", "@24@0:8@16", XCAH25SessionData, gH25SessionData);
    XCA_H25_INSTALL(@"_TtC12XYWorldSnake21WorldSnakeDataRequest", @"rac_signalForJSONResponse", "@16@0:8", XCAH25RACJSON, gH25RACJSON);
    XCA_H25_INSTALL(@"_TtC12XYWorldSnake21WorldSnakeDataRequest", @"rac_signalForJSONResponseWithKeyPath:", "@24@0:8@16", XCAH25RACJSONKey, gH25RACJSONKey);
    XCA_H25_INSTALL(@"XYShipURLSession", @"p_getURLRequestWithURLString:queries:", "@32@0:8@16@24", XCAH25ShipURLRequest, gH25ShipURLRequest);
    XCA_H25_INSTALL(@"XYShipURLSession", @"get:queries:success:failure:retryConfig:", "v56@0:8@16@24@?32@?40@48", XCAH25ShipGet, gH25ShipGet);
#undef XCA_H25_INSTALL
    gH25Installed = YES; runtime.diag[@"XCA_HEADLESS_READ_V33"] = @YES; runtime.diag[@"V33HeadlessReadHookTargets"] = @(gH25Coverage.count);
#endif
}
