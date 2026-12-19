#import "XCAStore.h"
#import "XCAVersion.h"
#import "XCARuntime.h"
#import "XCAFailureLogPolicyV36.h"
#import "XCACompactLogPolicyV46.h"
#import "XCAFollowRelationshipPolicyV46.h"
#import "XCAFullAuditV47.h"
#import "XCAExecutionLedgerV36.h"
#import <CoreFoundation/CoreFoundation.h>
#import <dispatch/dispatch.h>
#import <math.h>
#import <float.h>
#import <stdlib.h>

NSString * const XCAStoreDidChangeNotification = @"XCAStoreDidChangeNotification";
static NSString * const XCAErrorDomain = @"XHSCommentAssistant.Store";
// V42 keeps a durable event window large enough for burst testing. The byte
// limits are raised together so a valid 10k+ event archive is not rejected by
// a smaller import or state-file limit.
static const NSUInteger XCAMaxArchiveBytes = 512 * 1024 * 1024;
static const NSUInteger XCAMaxExportBytes = 512 * 1024 * 1024;
static const NSUInteger XCAMaxStateBytes = 256 * 1024 * 1024;
static const NSUInteger XCAMaxComments = 10000;
// Only the UI/state preview is bounded. The V47 append-only audit is exported in full.
static const NSUInteger XCAMaxEvents = 10000;
static char XCAQueueKey;

static NSError *XCAError(NSInteger code, NSString *description) {
    return [NSError errorWithDomain:XCAErrorDomain code:code userInfo:@{NSLocalizedDescriptionKey:description}];
}

static BOOL XCAFail(NSError **error, NSInteger code, NSString *description) {
    if (error) *error = XCAError(code, description);
    return NO;
}

static BOOL XCAIsBool(id value) {
    return [value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID();
}

static BOOL XCAIsTime(id value) {
    if (![value isKindOfClass:NSNumber.class] || XCAIsBool(value)) return NO;
    double seconds = [value doubleValue];
    return isfinite(seconds) && seconds >= 0 && seconds <= NSDate.date.timeIntervalSince1970 + 300;
}

static NSString *XCAIdentifier(id value) {
    if (![value isKindOfClass:NSString.class] || [value length] == 0 || [value length] > 256) return nil;
    NSCharacterSet *invalid = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    if ([value rangeOfCharacterFromSet:invalid].location != NSNotFound ||
        [value rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) return nil;
    return [value copy];
}

static NSString *XCABoundedText(id value, NSUInteger maximum) {
    if (![value isKindOfClass:NSString.class]) return nil;
    if ([value length] > maximum) {
        // Preserve composed characters and surrogate pairs at the truncation boundary.
        NSRange boundary = [value rangeOfComposedCharacterSequenceAtIndex:maximum];
        return [value substringToIndex:boundary.location];
    }
    return [value copy];
}

static BOOL XCAValidStatus(id value) {
    return [value isKindOfClass:NSString.class] && [@[@"pending", @"sent", @"failed", @"skipped"] containsObject:value];
}

static NSString *XCAEventKind(id value) {
    NSString *kind = XCAIdentifier(value);
    if (!kind || kind.length > 128) return nil;
#if XCA_FOLLOW_BACK_SUPPORT_V46
    return XCACompactKindValidV46(kind.UTF8String) ? kind : nil;
#else
    // A kind is a machine label. Dynamic text belongs in the redacted detail.
    NSArray *known = @[@"analysis_started", @"analysis_stopped", @"analysis_scan_requested",
        @"backend_arrival_analysis_started",@"backend_analysis_page_contaminated",
        @"backend_arrival_identity_observed",@"backend_arrival_gap_observed",
        @"backend_native_model_update",@"backend_native_read_observed",
        @"backend_arrival_request_observed",@"backend_arrival_response_observed",
        @"backend_native_request_observed",@"backend_native_response_observed",
        @"backend_system_notification_observed",@"backend_application_suspended",@"backend_application_resumed",
        @"backend_system_notification_resume",@"backend_system_notification_coverage",@"backend_native_path_limit_reached",
        @"backend_network_request_observed",@"backend_network_response_observed",@"backend_network_error_observed",
        @"backend_read_request_observed",@"backend_read_response_observed",@"backend_read_error_observed",
        @"backend_read_completed_observed",@"backend_read_signal_observed",@"backend_read_response_model_observed",
        @"backend_native_read_factory_registered",@"backend_native_read_signal_response",
        @"backend_native_existing_read_subscription",@"backend_native_typed_read_response",@"backend_native_read_factory_observed",
        @"backend_list_calibration_started",@"backend_list_calibration_request",@"backend_list_calibration_response",
        @"backend_list_calibration_model",@"backend_list_calibration_coverage",@"backend_list_calibration_observed",
        @"backend_network_request_catalog_observed",
        @"backend_headless_read_started", @"backend_headless_read_response", @"backend_headless_read_error",
        @"backend_headless_read_completed", @"backend_headless_read_unavailable", @"backend_headless_read_calibrated",
        @"backend_headless_read_skipped", @"backend_headless_read_factory_observed", @"backend_headless_read_timeout",
        @"backend_headless_read_rejected", @"backend_headless_factory_observed", @"backend_headless_read_pending",
        @"backend_headless_read_observed", @"backend_adaptive_paging_state_v33",
        @"native_test_queue_started_v33", @"native_test_queue_stopped_v33", @"native_test_queue_capacity_rejected_v33",
        @"native_test_card_preflight_v33", @"native_test_candidate_rejected_v33", @"native_test_candidate_duplicate_v33",
        @"native_test_candidate_queued_v33", @"native_test_job_started_v33", @"native_test_job_finished_v33",
        @"native_test_follow_state_v33", @"native_test_queue_restored_v33", @"native_test_journal_error_v33",
        @"native_test_follow_state_read_v33", @"native_test_queue_restore_unresolved_v33", @"native_test_queue_waiting_restored_v33",
        @"native_test_intake_deferred_v33", @"native_test_cached_follow_diagnostic_v35",
        @"native_test_follow_state_retry_scheduled_v35",
        @"backend_request_construction_stage", @"backend_request_construction_network", @"backend_request_construction_response",
        @"backend_list_identity_v24", @"backend_list_page_v24", @"backend_list_baseline_v24",
        @"backend_mentions_identity_response_v24", @"backend_mentions_identity_row_v24",
        @"backend_mentions_identity_response_v27", @"backend_mentions_identity_response_v28",
        @"durable_mentions_write_failed_v28", @"backend_monitor_diagnostics_rotated_v28",
        @"message_paging_native_v33", @"message_paging_network_v33", @"message_paging_response_v33",
        @"message_paging_catalog_v33", @"message_paging_state_v33",
        @"backend_arrival_api_model_observed",@"backend_chat_set_update",
        @"backend_message_buffer_update",@"backend_message_center_update",
        @"workflow_enabled", @"workflow_stopped", @"workflow_arrival_pending", @"workflow_comment_classified",
        @"workflow_comment_missing_identity",
        @"workflow_start_rejected", @"workflow_analysis_batch_completed", @"native_note_read_invocation_observed",
        @"manual_capture_started",@"manual_capture_target_rejected",@"native_explicit_follow_call_observed",
        @"manual_target_selection_ui",@"manual_capture_candidate_conflict",
        @"native_dependency_probe_observed",@"native_dependency_dry_run_plan",
        @"native_dependency_probe_rejected",@"native_dependency_plan_invalidated",
        @"native_card_calibration_observed",
        @"native_card_prepared_for_verification",@"verification_started",@"verification_skipped",@"verification_phase",@"verification_result",
        @"native_profile_origin_observed",@"native_profile_chat_action_observed",@"native_chat_route_context_observed",
        @"native_profile_follow_context_observed",@"native_send_service_context_observed",@"native_chat_user_constructor_observed",
        @"native_comment_card_field_observed",@"native_comment_card_serialization_observed",@"native_comment_card_lifecycle_observed",
        @"native_user_cache_lookup_observed",@"native_chat_cache_lookup_observed",@"native_capture_object_observed",@"native_capture_mapped_comment_observed",
        @"workflow_candidate_queue_observed", @"workflow_comment_list_bound", @"workflow_return_requested", @"workflow_return_confirmed",
        @"native_comment_card_constructor_observed", @"native_comment_card_model_observed", @"native_note_context_observed",
        @"workflow_user_deduplicated", @"workflow_list_retry", @"workflow_batch_empty", @"workflow_storage_failure",
        @"workflow_block_persistence_failed", @"workflow_user_blocked", @"workflow_user_completed", @"workflow_send_ack_confirmed",
        @"probe_snapshot", @"ingress_identity_observed", @"profile_follow_call", @"follow_state_changed",
        @"native_signal_event", @"send_call_snapshot", @"message_status_observed", @"message_ack_observed",
        @"message_failure_observed", @"analysis_chain_observed", @"candidate_selected",
        @"analysis_account_changed", @"analysis_background_stopped", @"arrival_track_observed", @"note_owner_conflict",
        @"ingress_native_observed", @"native_avatar_route_observed", @"ingress_payload_shape", @"ingress_scan_limited",
        @"arrival_transport_observed", @"arrival_protobuf_observed", @"arrival_navigation_observed",
        @"arrival_payload_decoded",
        @"details_request_observed", @"details_read_started", @"details_response_observed", @"details_read_error", @"details_read_completed", @"details_read_unavailable",
        @"comment_observed", @"comment_reply_filtered", @"comment_page_visible", @"profile_observed", @"private_chat_observed",
        @"chat_preload_observed", @"chat_model_observed", @"chat_route_context_observed", @"chat_route_build_observed", @"chat_data_lookup_observed", @"chat_user_model_observed", @"chat_service_send_observed",
        @"manual_text_send_observed", @"comment_arrival_candidate", @"message_arrival_source_candidate", @"comment_arrival_unparsed",
        @"comment_arrival_immediate_candidate", @"message_arrival_candidate", @"message_arrival_unparsed",
        @"inbox_comment_candidate", @"profile_candidate_observed", @"comment_card_candidate_observed",
        @"interact_cell_observed", @"message_center_observed", @"comment_badge_changed",
        @"note_owner_observed", @"note_ownership_verified",
        @"media_context_observed", @"media_outline_flag_observed", @"media_unbound_flag_observed",
        @"hook_installed", @"hook_missing", @"hook_rejected", @"hook_error", @"identity_unverified",
        @"observation_error", @"analysis_incomplete", @"profile_follow_observed",
        @"comment_card_send_observed", @"analysis_finished", @"persistence_error", @"archive_imported"];
    if (![known containsObject:kind] && ![kind hasPrefix:@"automation_"]) return nil;
    return kind;
#endif
}

static BOOL XCASensitiveKey(NSString *key) {
    NSString *lower = key.lowercaseString;
    if ([lower isEqualToString:@"signatureok"]) return NO;
    for (NSString *part in @[@"auth", @"token", @"header", @"cookie", @"phone", @"mobile", @"password", @"secret", @"device", @"session", @"credential", @"signature", @"privatekey", @"apikey", @"api_key", @"api-key"]) {
        BOOL isAuthorID = [@[@"author", @"authorid", @"noteauthorid", @"author_id", @"note_author_id"] containsObject:lower];
        if ([lower containsString:part] && !([part isEqual:@"auth"] && isAuthorID)) return YES;
    }
    return NO;
}

static NSString *XCARedactedString(NSString *value) {
    NSString *result = XCABoundedText(value, 4096);
    if (!result) return nil;
    // Diagnostic strings can contain inline authorization fields or phone numbers.
    NSArray<NSString *> *patterns = @[
        @"(?i)\\b(?:Bearer|Basic)\\s+[^\\s,;\\\"}]+",
        @"(?i)\\b(?:authorization|access[_-]?token|refresh[_-]?token|token|cookie|password|secret|session[_-]?id|device[_-]?id|api[_-]?key)[\\\"']?\\s*[:=]\\s*(?:\\\"[^\\\"]*\\\"|'[^']*'|[^\\s,;\\\"}]+)",
        @"(?<![0-9A-Za-z])(?:\\+?86[- ]?)?1[3-9][0-9]{9}(?![0-9A-Za-z])",
        @"(?<![0-9A-Za-z])\\+?[0-9](?:[ ()-]*[0-9]){7,14}(?![0-9A-Za-z])"
    ];
    static NSArray<NSRegularExpression *> *expressions;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableArray *compiled = [NSMutableArray array];
        for (NSString *pattern in patterns) {
            NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:NULL];
            if (regex) [compiled addObject:regex];
        }
        expressions = compiled.copy;
    });
    for (NSRegularExpression *regex in expressions) {
        result = [regex stringByReplacingMatchesInString:result options:0 range:NSMakeRange(0, result.length) withTemplate:@"[已隐藏]"];
    }
    return result;
}

static id XCASanitizeBudget(id value, NSUInteger depth, NSUInteger *nodes, NSUInteger *characters) {
    if (depth > 10 || !value || value == NSNull.null || !*nodes) return nil;
    (*nodes)--;
    if ([value isKindOfClass:NSString.class]) {
        NSString *text = XCARedactedString(value);
        text = XCABoundedText(text, *characters);
        *characters -= text.length;
        return text;
    }
    if ([value isKindOfClass:NSNumber.class]) return isfinite([value doubleValue]) ? value : nil;
    if ([value isKindOfClass:NSArray.class]) {
        NSMutableArray *items = [NSMutableArray array];
        for (id item in value) {
            id safe = XCASanitizeBudget(item, depth + 1, nodes, characters);
            if (safe) [items addObject:safe];
            if (items.count >= 100) break;
        }
        return [items copy];
    }
    if ([value isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary *items = [NSMutableDictionary dictionary];
        for (id key in value) {
            if (![key isKindOfClass:NSString.class] || [key length] > 128) continue;
            BOOL machineID = [@[@"runID", @"operationID", @"accountID", @"userID", @"commentID", @"noteID", @"ownerID",
                @"authorID", @"profileUserID", @"serverMessageID", @"messageKey"] containsObject:key];
            id safe;
            if (machineID && [value[key] isKindOfClass:NSString.class]) {
                NSString *identifier = XCABoundedText(value[key], MIN((NSUInteger)512, *characters));
                *characters -= identifier.length;
                safe = identifier;
            } else safe = XCASensitiveKey(key) ? @"[已隐藏]" : XCASanitizeBudget(value[key], depth + 1, nodes, characters);
            if (safe) items[XCARedactedString(key)] = safe;
            if (items.count >= 100) break;
        }
        return [items copy];
    }
    // Never evaluate description or archive arbitrary host-app objects.
    return nil;
}

static id XCASanitize(id value, NSUInteger depth) {
    NSUInteger nodes = 1536, characters = 24576;
    return XCASanitizeBudget(value, depth, &nodes, &characters);
}

#if XCA_AUTOMATION_TEST_V40
static BOOL XCAT40Kind(NSString *kind) {
#if XCA_FOLLOW_BACK_SUPPORT_V46
    return XCAEventKind(kind) != nil;
#else
    if (![kind isKindOfClass:NSString.class] || !kind.length || kind.length>128) return NO;
    return [kind hasPrefix:@"automation_"] || [kind hasPrefix:@"native_test_"] || [kind hasPrefix:@"verification_"] ||
        [@[
            // Keep the test archive useful for correlating intake with the
            // later action chain. XCAT40Detail still removes message bodies,
            // raw payloads, headers, and other content-bearing fields.
            @"inbox_comment_candidate", @"comment_observed", @"comment_reply_filtered",
            @"comment_arrival_candidate", @"comment_arrival_immediate_candidate",
            @"comment_arrival_unparsed", @"message_arrival_candidate", @"message_arrival_unparsed",
            @"message_arrival_source_candidate", @"message_center_observed", @"comment_badge_changed",
            @"ingress_identity_observed", @"ingress_payload_shape", @"ingress_native_observed",
            @"backend_adaptive_paging_state_v33", @"backend_mentions_identity_response_v28",
            @"backend_mentions_identity_response_v27", @"backend_mentions_identity_response_v24",
            @"backend_mentions_identity_row_v24", @"note_owner_observed", @"note_ownership_verified",
            @"comment_page_visible", @"profile_observed", @"private_chat_observed",
            @"chat_preload_observed", @"chat_route_context_observed", @"chat_route_build_observed",
            @"chat_data_lookup_observed", @"chat_user_model_observed", @"chat_service_send_observed",
            @"native_avatar_route_observed", @"native_profile_origin_observed",
            @"native_profile_chat_action_observed", @"native_profile_follow_context_observed",
            @"native_send_service_context_observed", @"native_chat_user_constructor_observed",
            @"profile_follow_observed", @"comment_card_send_observed", @"manual_text_send_observed",
            @"message_ack_observed", @"message_failure_observed", @"send_call_snapshot",
            @"profile_follow_call", @"follow_state_changed", @"native_signal_event",
            @"chat_model_observed", @"candidate_selected", @"persistence_error"
        ] containsObject:kind];
#endif
}
static id XCAT40Project(id value, NSUInteger depth, NSUInteger *budget) {
    if (!value || value==NSNull.null || depth>7 || !*budget) return nil;
    (*budget)--;
    if ([value isKindOfClass:NSString.class]) return XCABoundedText(XCARedactedString(value),512);
    if ([value isKindOfClass:NSNumber.class]) return isfinite([value doubleValue]) ? value : nil;
    if ([value isKindOfClass:NSArray.class]) {
        NSMutableArray *out=[NSMutableArray array];
        for(id item in value) { id safe=XCAT40Project(item,depth+1,budget); if(safe)[out addObject:safe]; if(out.count>=128||!*budget)break; }
        return out.copy;
    }
    if ([value isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary *out=[NSMutableDictionary dictionary];
        for(id key in value) {
            if(![key isKindOfClass:NSString.class] || [key length]>128)continue;
            NSString *l=[key lowercaseString];
            BOOL content=[@[@"text",@"content",@"comment",@"nickname",@"messagetext",@"rawcardrow",@"payload",@"raw",@"body",
                @"templates",@"comments",@"ledger",@"data",@"headers",@"request",@"responsebody",@"url",@"link",@"cover",@"image"] containsObject:l];
            if(([l containsString:@"text"]||[l containsString:@"content"]) && ![l containsString:@"context"] &&
                ![l hasSuffix:@"recorded"] && ![l hasSuffix:@"length"] && ![l hasSuffix:@"verified"] &&
                ![l hasSuffix:@"uuid"] && ![l hasSuffix:@"id"])content=YES;
            if ([@[@"textattempted", @"textsubmitted", @"textintentpersisted"] containsObject:l] &&
                [value[key] isKindOfClass:NSNumber.class]) content=NO;
            if(content || (XCASensitiveKey(key) && ![l hasSuffix:@".abi"]))continue;
            BOOL machineID=([l hasSuffix:@"id"]||[l hasSuffix:@"uuid"]||[l isEqual:@"jobkey"]);
            id safe=machineID&&[value[key] isKindOfClass:NSString.class]?XCABoundedText(value[key],256):XCAT40Project(value[key],depth+1,budget);
            if(safe)out[key]=safe;
            if(out.count>=100||!*budget)break;
        }
        return out.copy;
    }
    return nil;
}
static __attribute__((unused)) NSDictionary *XCAT40Detail(NSDictionary *value) {
    if (![value isKindOfClass:NSDictionary.class]) return nil;
    NSUInteger budget=2048; return XCAT40Project(value,0,&budget);
}

#if XCA_FULL_COMMENT_AUDIT_V47
static id XCAFullProjectV47(id value, NSUInteger depth, BOOL *limited) {
    if (!value || value == NSNull.null) return nil;
    if (depth > 24) { *limited = YES; return @{@"projectionDepthExceededV47":@YES}; }
    if ([value isKindOfClass:NSString.class]) {
        if ([value length] > 4096) *limited = YES;
        return XCARedactedString(value);
    }
    if ([value isKindOfClass:NSNumber.class]) return isfinite([value doubleValue]) ? value : nil;
    if ([value isKindOfClass:NSArray.class]) {
        NSMutableArray *out = [NSMutableArray array];
        for (id item in value) { id safe = XCAFullProjectV47(item, depth + 1, limited); if (safe) [out addObject:safe]; }
        return out.copy;
    }
    if ([value isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary *out = [NSMutableDictionary dictionary];
        for (id key in value) {
            if (![key isKindOfClass:NSString.class] || [key length] > 128) continue;
            NSString *lower = [key lowercaseString];
            BOOL raw = [@[@"text",@"content",@"comment",@"nickname",@"messagetext",@"rawcardrow",@"payload",@"raw",@"body",
                @"templates",@"comments",@"ledger",@"data",@"headers",@"request",@"responsebody",@"url",@"link",@"cover",@"image"] containsObject:lower];
            if (([lower containsString:@"text"] || [lower containsString:@"content"]) &&
                ![lower containsString:@"context"] && [value[key] isKindOfClass:NSString.class] &&
                ![lower hasSuffix:@"id"] && ![lower hasSuffix:@"uuid"] && ![lower hasSuffix:@"hash"] && ![lower hasSuffix:@"digest"])
                raw = YES;
            if (raw || (XCASensitiveKey(key) && ![lower hasSuffix:@".abi"])) continue;
            BOOL machineID = [lower hasSuffix:@"id"] || [lower hasSuffix:@"uuid"] || [lower isEqual:@"jobkey"];
            id safe = machineID && [value[key] isKindOfClass:NSString.class] ? XCABoundedText(value[key],256) :
                XCAFullProjectV47(value[key], depth + 1, limited);
            if (safe) out[key] = safe;
        }
        return out.copy;
    }
    return nil;
}
static NSDictionary *XCAFullDetailV47(NSDictionary *value) {
    BOOL limited = NO;
    NSMutableDictionary *out = [XCAFullProjectV47(value,0,&limited) mutableCopy] ?: [NSMutableDictionary dictionary];
    out[@"auditProjectionLimitedV47"] = @(limited);
    return out.copy;
}
#endif

static BOOL XCACompactCriticalV46(NSDictionary *detail) {
    NSDictionary *evidence = [detail[@"evidence"] isKindOfClass:NSDictionary.class] ? detail[@"evidence"] : @{};
    for (NSDictionary *facts in @[detail, evidence]) {
        NSString *reason = [facts[@"reason"] isKindOfClass:NSString.class] ? facts[@"reason"] : @"";
        if (XCACompactGapReasonV46(reason.UTF8String)) return YES;
        for (NSString *key in @[@"errorPresent", @"explicitFailureObserved", @"storageFailure", @"admissionGapDetected",
            @"coverageUnresolved", @"coverageUnknownBecauseNoOverlap", @"noOverlapCoverageUnknown", @"schemaConflict",
            @"needsReview", @"lateAfterTerminal", @"identityConflict", @"stateConflict", @"retryExhausted", @"persistentFailure",
            @"followSignalConflict", @"followSignalError"])
            if (facts[key] && (![facts[key] isKindOfClass:NSNumber.class] || [facts[key] boolValue])) return YES;
        for (NSString *key in @[@"success", @"rawSuccess", @"pipelineCommitSucceeded", @"nativeReadRouteVerified",
            @"nativeReadCallbackVerified", @"nativeRequestRouteVerified"])
            if (facts[key] && (![facts[key] isKindOfClass:NSNumber.class] || ![facts[key] boolValue])) return YES;
        for (NSString *key in @[@"errorCode", @"nativeErrorCode", @"storageErrorCode"])
            if (facts[key] && (![facts[key] isKindOfClass:NSNumber.class] || [facts[key] longLongValue] != 0)) return YES;
        NSDictionary *error = [facts[@"error"] isKindOfClass:NSDictionary.class] ? facts[@"error"] : @{};
        if ([error[@"code"] isKindOfClass:NSNumber.class] && [error[@"code"] longLongValue] != 0) return YES;
    }
    if ([detail[@"state"] isEqual:@"signal_next"]) {
        NSString *raw = [detail[@"nativeState"] isKindOfClass:NSString.class] ? detail[@"nativeState"] : @"";
        if (!XCAFollowRelationAlreadyFollowingV46(raw.UTF8String)) return YES;
    }
    return NO;
}

static BOOL XCACompactBoolV46(id value) {
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}

static __attribute__((unused)) BOOL XCAKeepCompactEventV46(NSString *kind, NSDictionary *detail, BOOL critical) {
    NSString *state = [detail[@"state"] isKindOfClass:NSString.class] ? detail[@"state"] : @"";
    NSString *fresh = [detail[@"freshFollowState"] isKindOfClass:NSString.class] ? detail[@"freshFollowState"] : @"";
    NSString *reason = [detail[@"reason"] isKindOfClass:NSString.class] ? detail[@"reason"] : @"";
    XCACompactLogInputV46 input = { .kind=kind.UTF8String, .state=state.UTF8String, .reason=reason.UTF8String, .critical=critical,
        .success=XCACompactBoolV46(detail[@"success"]), .freshResult=fresh.length > 0,
        .cardVerified=XCACompactBoolV46(detail[@"cardIdentityAndSerializationVerified"]),
        .receiptConfirmed=XCACompactBoolV46(detail[@"success"]) && !XCACompactBoolV46(detail[@"errorPresent"]) &&
            [detail[@"serverMessageID"] isKindOfClass:NSString.class] && [detail[@"serverMessageID"] length] > 0 };
    return XCACompactLogKeepV46(input);
}

static __attribute__((unused)) NSDictionary *XCACompactDetailV46(NSString *kind, NSDictionary *detail, BOOL critical) {
    BOOL relation = [kind isEqual:@"native_test_follow_state_read_v33"];
    BOOL chat = [kind isEqual:@"automation_test_chat_preparation_v40"] && XCACompactBoolV46(detail[@"prepared"]);
    if (critical || (!relation && !chat)) return detail;
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    for (NSString *key in @[@"accountID", @"userID", @"commentID", @"noteID", @"runID", @"jobKey", @"sequence",
        @"status", @"reason", @"freshFollowState", @"prepared", @"errorPresent"])
        if (detail[key]) out[key] = detail[key];
    NSDictionary *evidence = [detail[@"evidence"] isKindOfClass:NSDictionary.class] ? detail[@"evidence"] : @{};
    NSMutableDictionary *proof = [NSMutableDictionary dictionary];
    for (NSString *key in @[@"operationID", @"startedAt", @"finishedAt", @"success", @"signalCompleted", @"reason",
        @"nativeReadRouteVerified", @"nativeReadRouteUserIdentityBound", @"cachedFollowStatusUsed",
        @"nativeGetChatReturnedClass", @"chatSource", @"nativeUserInfoReadRequested", @"nativeUserInfoCallbackObserved",
        @"nativeChatIdentityVerified", @"nativeChatIDBoundFromFetchedUser", @"pluginOwnedChatObjectConstructed"])
        if (evidence[key]) proof[key] = evidence[key];
    if (relation) {
        NSMutableArray *states = [NSMutableArray array];
        NSArray *observations = [evidence[@"relationObservationsV46"] isKindOfClass:NSArray.class] ? evidence[@"relationObservationsV46"] : @[];
        for (NSDictionary *sample in observations) {
            if (![sample isKindOfClass:NSDictionary.class]) continue;
            NSMutableDictionary *state = [NSMutableDictionary dictionary];
            for (NSString *key in @[@"path", @"identityMatched", @"identityConflict", @"stateConflict", @"policyRecognized", @"stateFields"])
                if (sample[key]) state[key] = sample[key];
            [states addObject:state.copy];
        }
        proof[@"relationshipStates"] = states.copy;
    }
    out[@"evidence"] = proof.copy;
    out[@"compactDiagnosticSummary"] = @YES;
    return out.copy;
}
#endif

static NSDictionary *XCAF36FailureDetail(NSString *kind, NSDictionary *detail) {
    if (![kind isKindOfClass:NSString.class] || ![detail isKindOfClass:NSDictionary.class]) return nil;
    NSDictionary *verification = [detail[@"verification"] isKindOfClass:NSDictionary.class] ? detail[@"verification"] : @{};
    NSString *status = [detail[@"status"] isKindOfClass:NSString.class] ? detail[@"status"] : @"";
    NSString *reason = [detail[@"reason"] isKindOfClass:NSString.class] ? detail[@"reason"] : @"";
    BOOL terminal = [kind isEqual:@"native_test_job_finished_v33"] || [kind isEqual:@"verification_result"];
    if (!reason.length && [detail[@"result"] isKindOfClass:NSString.class]) reason = detail[@"result"];
    if (!reason.length && terminal) reason = status;
    if (!reason.length && [verification[@"status"] isKindOfClass:NSString.class]) reason = verification[@"status"];
    BOOL storage = [@[@"persistence_error", @"durable_mentions_write_failed_v28", @"workflow_storage_failure",
        @"workflow_block_persistence_failed", @"native_test_journal_error_v33", @"native_test_queue_capacity_rejected_v33"] containsObject:kind] ||
        ([kind hasPrefix:@"automation_"] && ([kind containsString:@"storage"] || [kind containsString:@"journal"]));
    if (!reason.length && storage) reason = @"storage_write_or_capacity_failed";
    BOOL persistentRead = [detail[@"persistentFailure"] boolValue] || [detail[@"retryExhausted"] boolValue];
    if (!XCAF36FailureMayRecord(kind.UTF8String, status.UTF8String, reason.UTF8String,
        [detail[@"skipped"] boolValue], [detail[@"success"] boolValue], persistentRead, terminal, storage)) return nil;
    NSMutableDictionary *safe = [@{@"reason":XCARedactedString(reason) ?: @"execution_failed",
        @"recipientDeliveryProven":@NO} mutableCopy];
    for (NSString *key in @[@"accountID", @"userID", @"commentID", @"noteID", @"runID", @"operationID", @"jobKey",
        @"phase", @"status", @"result", @"terminalPhase", @"terminalJournalSaved", @"sequence", @"enableEpoch",
        @"nativeErrorDomain", @"nativeErrorCode", @"errorCode",
        @"dependencyReason", @"lookupArgumentClass", @"lookupArgumentContract", @"dependencyStage",
        @"retryExhausted", @"persistentFailure", @"readRetryCount", @"nextAttemptAt", @"pendingIntentRetained",
        @"retryAdmissionWithoutMutationAllowed", @"terminalReceiptPersisted",
        @"followConfirmed", @"cardTransportVerified", @"textTransportVerified", @"actionsInvoked", @"actualActionsInvoked",
        @"noRetry", @"storageFailure", @"storageErrorCode"])
        if ([detail[key] isKindOfClass:NSString.class] || [detail[key] isKindOfClass:NSNumber.class]) safe[key] = detail[key];
    for (NSString *key in @[@"followConfirmed", @"cardTransportVerified", @"textTransportVerified", @"followOrSendInvoked",
        @"terminalPhase", @"terminalJournalSaved", @"cardUUID", @"textUUID", @"cardServerMessageID", @"textServerMessageID"])
        if ([verification[key] isKindOfClass:NSString.class] || [verification[key] isKindOfClass:NSNumber.class]) safe[key] = verification[key];
    NSDictionary *evidence = [detail[@"evidence"] isKindOfClass:NSDictionary.class] ? detail[@"evidence"] : @{};
    for (NSString *key in @[@"dependency", @"dependencyStage", @"lookupArgumentClass", @"lookupArgumentContract",
        @"nativeGetChatArgumentClass", @"nativeGetChatReturnedClass",
        @"nativeUserReturnedClass", @"nativeUserClassVerified", @"nativeUserOwnerIdentityBound",
        @"nativeBufferAccountIdentityBound", @"nativeChatConstructorABIVerified", @"nativeGetChatABIVerified",
        @"nativeChatIdentityVerified", @"nativeUserInfoReadRequested", @"nativeErrorDomain", @"nativeErrorCode"])
        if ([detail[key] isKindOfClass:NSString.class] || [detail[key] isKindOfClass:NSNumber.class]) safe[key] = detail[key];
        else if ([evidence[key] isKindOfClass:NSString.class] || [evidence[key] isKindOfClass:NSNumber.class]) safe[key] = evidence[key];
    if ([evidence[@"reason"] isKindOfClass:NSString.class]) safe[@"dependencyReason"] = evidence[@"reason"];
    safe[@"failureLogOnly"] = @YES;
    safe[@"pluginVersion"] = [detail[@"pluginVersion"] isKindOfClass:NSString.class] ? detail[@"pluginVersion"] : XCAPluginVersion;
    return XCASanitize(safe, 0);
}

static __attribute__((unused)) NSArray<NSDictionary *> *XCAF36Failures(NSArray<NSDictionary *> *events) {
    NSMutableArray *result = [NSMutableArray array];
    for (id value in events) {
        if (![value isKindOfClass:NSDictionary.class]) continue;
        NSDictionary *original = [value[@"detail"] isKindOfClass:NSDictionary.class] ? value[@"detail"] : @{};
        NSString *version = [original[@"pluginVersion"] isKindOfClass:NSString.class] ? original[@"pluginVersion"] : @"";
        if (!XCAF36StoredFailureBelongsToProduction(version.UTF8String, [original[@"failureLogOnly"] boolValue])) continue;
        NSDictionary *detail = XCAF36FailureDetail(value[@"kind"], value[@"detail"]);
        if (detail) [result addObject:@{@"kind":value[@"kind"], @"at":value[@"at"] ?: @0,
            @"source":value[@"source"] ?: @"runtime", @"detail":detail}];
    }
    return result.copy;
}

static BOOL XCAContainsNull(id value) {
    if (value == NSNull.null) return YES;
    if ([value isKindOfClass:NSArray.class]) {
        for (id item in value) if (XCAContainsNull(item)) return YES;
    } else if ([value isKindOfClass:NSDictionary.class]) {
        for (id key in value) if (![key isKindOfClass:NSString.class] || XCAContainsNull(value[key])) return YES;
    }
    return NO;
}

static NSData *XCAReadBounded(NSURL *url, NSError **error) {
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingFromURL:url error:error];
    if (!handle) return nil;
    NSData *data;
    @try {
        // Reading is bounded even if the file changes after the size check.
        data = [handle readDataOfLength:XCAMaxArchiveBytes + 1];
        [handle closeFile];
    } @catch (__unused NSException *exception) {
        @try { [handle closeFile]; } @catch (__unused NSException *closeException) {}
        XCAFail(error, 78, @"读取日志失败。");
        return nil;
    }
    if (data.length > XCAMaxArchiveBytes) {
        XCAFail(error, 79, @"日志超过 512 MiB 导入限制。");
        return nil;
    }
    return data;
}

static NSString *XCACommentKey(NSDictionary *comment) {
    // JSON encoding avoids collisions when an identifier itself contains a delimiter.
    NSData *data = [NSJSONSerialization dataWithJSONObject:@[comment[@"accountID"], comment[@"noteID"], comment[@"commentID"]] options:0 error:NULL];
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

static NSArray<NSString *> *XCANormalizeTemplates(id value, NSError **error) {
    if (![value isKindOfClass:NSArray.class]) {
        XCAFail(error, 20, @"话术必须是文字数组。");
        return nil;
    }
    NSMutableArray<NSString *> *result = [NSMutableArray array];
    for (id item in value) {
        if (![item isKindOfClass:NSString.class]) {
            XCAFail(error, 21, @"话术包含非文字项目。");
            return nil;
        }
        NSString *trimmed = [item stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (trimmed.length) [result addObject:trimmed];
    }
    // No count limit: bytes, rather than the number of templates, bound resources.
    NSData *serialized = [NSJSONSerialization dataWithJSONObject:result options:0 error:error];
    if (!serialized || serialized.length > XCAMaxStateBytes - 65536) {
        XCAFail(error, 22, @"话术总大小超过可保存的容量（约 8 MiB）。");
        return nil;
    }
    return [result copy];
}

static NSDictionary *XCANormalizeComment(NSDictionary *input, NSString *currentAccountID, BOOL imported, NSError **error) {
    if (![input isKindOfClass:NSDictionary.class]) {
        XCAFail(error, 30, @"评论记录必须是对象。");
        return nil;
    }
    NSString *account = XCAIdentifier(currentAccountID ?: input[@"accountID"]);
    NSString *note = XCAIdentifier(input[@"noteID"]);
    NSString *comment = XCAIdentifier(input[@"commentID"]);
    NSString *user = XCAIdentifier(input[@"userID"]);
    NSString *author = XCAIdentifier(input[@"authorID"]);
    if (!account || !note || !comment || !user || !author || ![author isEqualToString:account] || [user isEqualToString:account]) {
        XCAFail(error, 31, @"评论缺少有效标识，或作品作者与当前账号不匹配。");
        return nil;
    }
    if (!XCAIsTime(input[@"createdAt"])) {
        XCAFail(error, 32, @"评论时间无效。");
        return nil;
    }
    if ((!currentAccountID && !input[@"status"]) || (input[@"status"] && !XCAValidStatus(input[@"status"]))) {
        XCAFail(error, 33, @"评论状态无效。");
        return nil;
    }
    for (NSString *key in @[@"observedAt", @"updatedAt"]) {
        if (input[key] && !XCAIsTime(input[key])) {
            XCAFail(error, 34, @"评论观察时间无效。");
            return nil;
        }
    }
    if ((input[@"nickname"] && ![input[@"nickname"] isKindOfClass:NSString.class]) ||
        (input[@"text"] && ![input[@"text"] isKindOfClass:NSString.class])) {
        XCAFail(error, 35, @"评论昵称或内容不是文字。");
        return nil;
    }
    if (input[@"verified"] && !XCAIsBool(input[@"verified"])) {
        XCAFail(error, 36, @"评论验证标记无效。");
        return nil;
    }
    if (input[@"source"] && ![@[@"runtime", @"imported"] containsObject:input[@"source"]]) {
        XCAFail(error, 37, @"评论来源无效。");
        return nil;
    }
    NSNumber *now = @(NSDate.date.timeIntervalSince1970);
    NSMutableDictionary *result = [@{
        @"accountID":account, @"noteID":note, @"commentID":comment,
        @"userID":user, @"authorID":author,
        @"nickname":XCABoundedText(input[@"nickname"] ?: @"", 256),
        @"text":XCABoundedText(input[@"text"] ?: @"", 4096),
        @"createdAt":input[@"createdAt"],
        @"observedAt":currentAccountID ? now : (input[@"observedAt"] ?: now),
        @"updatedAt":now,
        @"status":(imported || currentAccountID) ? @"pending" : (input[@"status"] ?: @"pending"),
        @"source":imported ? @"imported" : (currentAccountID ? @"runtime" : (input[@"source"] ?: @"runtime")),
        @"verified":imported ? @NO : @YES
    } mutableCopy];
    NSString *mediaKind = [input[@"mediaKind"] isKindOfClass:NSString.class] ? input[@"mediaKind"] : nil;
    if ([mediaKind isEqualToString:@"photo"] || [mediaKind isEqualToString:@"video"] ||
        [mediaKind isEqualToString:@"mixed"] || [mediaKind isEqualToString:@"unknown"]) {
        result[@"mediaKind"] = mediaKind;
    }
    if (!currentAccountID && !imported) {
        result[@"verified"] = input[@"verified"] ?: @NO;
        result[@"updatedAt"] = input[@"updatedAt"] ?: now;
        if (![result[@"verified"] boolValue] || [result[@"source"] isEqual:@"imported"]) {
            result[@"verified"] = @NO;
            result[@"status"] = @"pending";
            result[@"source"] = @"imported";
        }
    }
    return [result copy];
}

static NSDictionary *XCANormalizeEvent(id input, BOOL imported, NSError **error) {
    if (![input isKindOfClass:NSDictionary.class] || !XCAEventKind(input[@"kind"]) ||
        !XCAIsTime(input[@"at"]) || ![input[@"detail"] isKindOfClass:NSDictionary.class]) {
        XCAFail(error, 40, @"分析事件的类型、时间或详情无效。");
        return nil;
    }
    if (input[@"source"] && ![@[@"runtime", @"imported", @"store"] containsObject:input[@"source"]]) {
        XCAFail(error, 41, @"分析事件来源无效。");
        return nil;
    }
    NSMutableDictionary *event = [@{@"kind":input[@"kind"], @"at":input[@"at"],
        @"detail":XCASanitize(input[@"detail"], 0) ?: @{},
        @"source":imported ? @"imported" : (input[@"source"] ?: @"runtime")} mutableCopy];
    if (!imported && [input[@"auditEventID"] isKindOfClass:NSString.class]) event[@"auditEventID"] = input[@"auditEventID"];
    return event.copy;
}

@implementation XCAStore {
    dispatch_queue_t _queue;
    NSURL *_directoryURL;
    NSURL *_stateURL;
    BOOL _autoAnalysisEnabled;
    NSArray<NSString *> *_templates;
    NSMutableArray<NSDictionary *> *_comments;
    NSMutableArray<NSDictionary *> *_events;
    BOOL _diagnosticDirty;
    BOOL _diagnosticFlushScheduled;
    NSUInteger _diagnosticEventCount;
    NSUInteger _diagnosticFlushCount;
    NSUInteger _diagnosticFlushFailureCount;
    NSUInteger _compactSuppressedEventsV46;
    NSUInteger _auditWriteFailuresV47;
    NSUInteger _auditProjectionLimitedV47;
}

+ (instancetype)shared {
    static XCAStore *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ store = [[self alloc] init]; });
    return store;
}

- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    _queue = dispatch_queue_create("xyz.xhs-comment-assistant.store", DISPATCH_QUEUE_SERIAL);
    dispatch_queue_set_specific(_queue, &XCAQueueKey, (__bridge void *)self, NULL);
    _templates = @[];
    _comments = [NSMutableArray array];
    _events = [NSMutableArray array];
    NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
#if XCA_AUTOMATION_TEST_V40
    _directoryURL = [support URLByAppendingPathComponent:@"XHSAutomationV46" isDirectory:YES];
#else
    _directoryURL = [support URLByAppendingPathComponent:@"XHSRequestComparisonAnalysisV33" isDirectory:YES];
#endif
    _stateURL = [_directoryURL URLByAppendingPathComponent:@"state.json"];
    [self sync:^{
        [self loadState];
        if (![NSFileManager.defaultManager fileExistsAtPath:self->_stateURL.path]) {
#if XCA_AUTOMATION_TEST_V40
            NSString *previousDirectory=@"XHSAutomationTestV40";
#else
            NSString *previousDirectory=@"XHSRequestComparisonAnalysisV32";
#endif
            NSURL *previous = [[support URLByAppendingPathComponent:previousDirectory isDirectory:YES]
                URLByAppendingPathComponent:@"state.json"];
            NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:previous.path error:nil];
            if ([attributes[NSFileSize] unsignedLongLongValue] > 0 &&
                [attributes[NSFileSize] unsignedLongLongValue] <= XCAMaxStateBytes) {
                NSData *data = [NSData dataWithContentsOfURL:previous options:0 error:nil];
                id decoded = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
                NSDictionary *old = [decoded isKindOfClass:NSDictionary.class] ? decoded : @{};
                NSArray *templates = XCANormalizeTemplates(old[@"templates"], nil);
                if (templates.count) { self->_templates = templates; [self persist:nil]; }
            }
        }
    }];
    return self;
}

- (void)sync:(dispatch_block_t)block {
    if (dispatch_get_specific(&XCAQueueKey) == (__bridge void *)self) block();
    else dispatch_sync(_queue, block);
}

- (void)notifyError:(NSError *)error {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:XCAStoreDidChangeNotification object:self userInfo:error ? @{@"error":error} : nil];
    });
}

- (NSDictionary *)archiveDictionary {
    NSMutableSet *accounts = [NSMutableSet set];
    for (NSDictionary *comment in _comments) [accounts addObject:comment[@"accountID"]];
    return @{@"schemaVersion":@1, @"app":@"xhs-comment-assistant", @"pluginVersion":XCAPluginVersion,
        @"generatedAt":@(NSDate.date.timeIntervalSince1970),
        @"accountIDs":[accounts.allObjects sortedArrayUsingSelector:@selector(compare:)],
        @"autoAnalysisEnabled":@(_autoAnalysisEnabled),
        @"templates":_templates, @"comments":[_comments copy], @"events":[_events copy],
        @"diagnosticStoreDiagnostics":@{@"feature":@"XCA_FAILURE_LOG_STORE_V43", @"asyncEventWrites":@YES,
            @"coalescingSeconds":@0.25, @"acceptedEventCount":@(_diagnosticEventCount),
            @"flushCount":@(_diagnosticFlushCount), @"flushFailureCount":@(_diagnosticFlushFailureCount),
            @"pendingDiagnosticWrite":@(_diagnosticDirty), @"durableInboxWrittenIndependently":@YES},
        @"retention":@{@"maxComments":@(XCAMaxComments), @"maxEvents":@(XCAMaxEvents), @"eventCountBound":@"disk_state_only",
            @"maxStateBytes":@(XCAMaxStateBytes), @"maxImportBytes":@(XCAMaxArchiveBytes),
            @"maxExportBytes":@(XCAMaxExportBytes), @"order":@"oldest observations removed first"},
        @"metadata":@{@"mode":@"foreground_native_automation_v36", @"failureLogOnly":@YES,
            @"internalExecutionJournalSeparate":@YES, @"recipientDeliveryProven":@NO}};
}

- (NSData *)serializedStateWithError:(NSError **)error {
    while (_comments.count > XCAMaxComments) [_comments removeObjectAtIndex:0];
    while (XCAMaxEvents && _events.count > XCAMaxEvents) [_events removeObjectAtIndex:0];
    NSData *data = [NSJSONSerialization dataWithJSONObject:[self archiveDictionary] options:0 error:error];
    while (data && data.length > XCAMaxStateBytes && (_comments.count || _events.count)) {
        // Compare observation times so retention does not preferentially discard logs.
        NSUInteger count = _comments.count + _events.count;
        NSUInteger removalCount = MAX((NSUInteger)1, (NSUInteger)ceil(count * (1.0 - (double)XCAMaxStateBytes / data.length) * 0.5));
        for (NSUInteger i = 0; i < removalCount; i++) {
            double commentTime = _comments.count ? [_comments.firstObject[@"observedAt"] doubleValue] : DBL_MAX;
            double eventTime = _events.count ? [_events.firstObject[@"at"] doubleValue] : DBL_MAX;
            if (commentTime <= eventTime) [_comments removeObjectAtIndex:0];
            else [_events removeObjectAtIndex:0];
        }
        data = [NSJSONSerialization dataWithJSONObject:[self archiveDictionary] options:0 error:error];
    }
    if (data.length > XCAMaxStateBytes) {
        XCAFail(error, 50, @"分析数据超过 256 MiB 保存容量，请先导出日志后再继续。");
        return nil;
    }
    return data;
}

- (BOOL)prepareDirectoryWithError:(NSError **)error {
    if (!_directoryURL) return XCAFail(error, 51, @"找不到应用的数据目录。");
    NSFileManager *manager = NSFileManager.defaultManager;
    if (![manager createDirectoryAtURL:_directoryURL withIntermediateDirectories:YES
        attributes:@{NSFileProtectionKey:NSFileProtectionCompleteUntilFirstUserAuthentication} error:error]) return NO;
    if (![manager setAttributes:@{NSFileProtectionKey:NSFileProtectionCompleteUntilFirstUserAuthentication}
        ofItemAtPath:_directoryURL.path error:error]) return NO;
    return [_directoryURL setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:error];
}

- (BOOL)writeData:(NSData *)data toURL:(NSURL *)url error:(NSError **)error {
    // Backup exclusion is applied to the parent directory before any files are
    // created. The protection option is applied to the atomic replacement file.
    return [data writeToURL:url options:NSDataWritingAtomic | NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:error];
}

- (BOOL)persist:(NSError **)error {
    NSArray *oldComments = [_comments copy];
    NSArray *oldEvents = [_events copy];
    NSData *data = [self serializedStateWithError:error];
    BOOL success = data && [self prepareDirectoryWithError:error] && [self writeData:data toURL:_stateURL error:error];
    if (!success) {
        _comments = [oldComments mutableCopy];
        _events = [oldEvents mutableCopy];
    }
    return success;
}

- (void)reportPersistenceFailure:(NSError *)error {
    NSError *failure = error ?: XCAError(52, @"保存分析日志失败。");
    [_events addObject:@{@"kind":@"persistence_error", @"at":@(NSDate.date.timeIntervalSince1970),
        @"source":@"store", @"detail":@{@"reason":@"failure_log_persistence_failed",
            @"nativeErrorDomain":failure.domain ?: @"", @"nativeErrorCode":@(failure.code),
            @"pluginVersion":XCAPluginVersion, @"failureLogOnly":@YES}}];
    if (XCAMaxEvents && _events.count > XCAMaxEvents) [_events removeObjectAtIndex:0];
    [self notifyError:failure];
}

- (NSDictionary *)validatedArchive:(NSData *)data imported:(BOOL)imported error:(NSError **)error {
    if (!data.length || data.length > XCAMaxArchiveBytes) {
        XCAFail(error, 60, @"日志为空或超过 512 MiB 导入限制。");
        return nil;
    }
    id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:error];
    if (![root isKindOfClass:NSDictionary.class] || XCAContainsNull(root)) {
        XCAFail(error, 61, @"日志根对象无效，不能包含 null。");
        return nil;
    }
    if (![root[@"schemaVersion"] isKindOfClass:NSNumber.class] || XCAIsBool(root[@"schemaVersion"]) ||
        [root[@"schemaVersion"] doubleValue] != 1 || ![root[@"app"] isEqual:@"xhs-comment-assistant"]) {
        XCAFail(error, 62, @"不支持的日志格式或版本。");
        return nil;
    }
    if (!XCAIsTime(root[@"generatedAt"]) || ![root[@"comments"] isKindOfClass:NSArray.class] ||
        ![root[@"events"] isKindOfClass:NSArray.class] || ![root[@"accountIDs"] isKindOfClass:NSArray.class] ||
        (root[@"autoAnalysisEnabled"] && !XCAIsBool(root[@"autoAnalysisEnabled"]))) {
        XCAFail(error, 63, @"日志时间、账号列表、评论或事件格式无效。");
        return nil;
    }
    if ([root[@"comments"] count] > XCAMaxComments || (XCAMaxEvents && [root[@"events"] count] > XCAMaxEvents)) {
        XCAFail(error, 64, @"日志超过 10000 条评论或设备保存容量。");
        return nil;
    }
    NSArray *templates = XCANormalizeTemplates(root[@"templates"], error);
    if (!templates) return nil;
    NSMutableSet *declaredAccounts = [NSMutableSet set];
    for (id account in root[@"accountIDs"]) {
        NSString *identifier = XCAIdentifier(account);
        if (!identifier || [declaredAccounts containsObject:identifier]) {
            XCAFail(error, 65, @"日志账号标识无效或重复。");
            return nil;
        }
        [declaredAccounts addObject:identifier];
    }
    NSMutableArray *comments = [NSMutableArray array];
    NSMutableSet *keys = [NSMutableSet set];
    NSMutableSet *seenAccounts = [NSMutableSet set];
    for (id input in root[@"comments"]) {
        NSDictionary *comment = XCANormalizeComment(input, nil, imported, error);
        if (!comment) return nil;
        NSString *key = XCACommentKey(comment);
        if ([keys containsObject:key]) {
            XCAFail(error, 66, @"日志包含重复的账号、作品和评论组合。");
            return nil;
        }
        [keys addObject:key];
        [seenAccounts addObject:comment[@"accountID"]];
        [comments addObject:comment];
    }
    if (![seenAccounts isEqualToSet:declaredAccounts]) {
        XCAFail(error, 67, @"日志账号列表与评论中的账号不一致。");
        return nil;
    }
    NSMutableArray *events = [NSMutableArray array];
    for (id input in root[@"events"]) {
        NSDictionary *event = XCANormalizeEvent(input, imported, error);
        if (!event) return nil;
        [events addObject:event];
    }
    [comments sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"observedAt"] compare:b[@"observedAt"]];
    }];
    [events sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"at"] compare:b[@"at"]];
    }];
    return @{@"templates":templates, @"comments":comments, @"events":events,
        @"autoAnalysisEnabled":imported ? @NO : (root[@"autoAnalysisEnabled"] ?: @NO)};
}

- (void)loadState {
    if (!_stateURL) {
        [self reportPersistenceFailure:XCAError(51, @"找不到应用的数据目录。")];
        return;
    }
    if (![NSFileManager.defaultManager fileExistsAtPath:_stateURL.path]) return;
    NSError *error;
    NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:_stateURL.path error:&error];
    if (!attributes || [attributes[NSFileSize] unsignedLongLongValue] > XCAMaxArchiveBytes) {
        [self reportPersistenceFailure:error ?: XCAError(68, @"保存的日志超过 512 MiB 读取容量；原文件已保留。")];
        return;
    }
    NSData *data = XCAReadBounded(_stateURL, &error);
    NSDictionary *state = data ? [self validatedArchive:data imported:NO error:&error] : nil;
    if (!state) {
        [self reportPersistenceFailure:error ?: XCAError(69, @"无法读取保存的日志；原文件已保留。")];
        return;
    }
    _templates = state[@"templates"];
    _comments = [state[@"comments"] mutableCopy];
    _events = [state[@"events"] mutableCopy];
    // Observation only. Import and relaunch never resume a monitoring session.
    _autoAnalysisEnabled = NO;
}

- (BOOL)autoAnalysisEnabled {
    __block BOOL value;
    [self sync:^{ value = self->_autoAnalysisEnabled; }];
    return value;
}

- (NSArray<NSString *> *)templates {
    __block NSArray *value;
    [self sync:^{ value = [self->_templates copy]; }];
    return value;
}

- (NSArray<NSDictionary *> *)comments {
    __block NSArray *value;
    [self sync:^{ value = [self->_comments copy]; }];
    return value;
}

- (NSArray<NSDictionary *> *)events {
    __block NSArray *value;
#if XCA_AUTOMATION_TEST_V40
    [self sync:^{ value=[self->_events copy]; }];
#else
    [self sync:^{ value = XCAF36Failures(self->_events); }];
#endif
    return value;
}

- (void)setAutoAnalysisEnabled:(BOOL)enabled {
    [self sync:^{
        BOOL previous = self->_autoAnalysisEnabled;
        self->_autoAnalysisEnabled = enabled;
        NSError *error;
        if (![self persist:&error]) {
            self->_autoAnalysisEnabled = previous;
            [self reportPersistenceFailure:error];
        } else [self notifyError:nil];
    }];
}

- (BOOL)saveTemplates:(NSArray<NSString *> *)templates error:(NSError **)error {
    NSArray *normalized = XCANormalizeTemplates(templates, error);
    if (!normalized) return NO;
    __block BOOL success;
    __block NSError *failure;
    [self sync:^{
        NSArray *old = self->_templates;
        NSArray *oldComments = [self->_comments copy];
        NSArray *oldEvents = [self->_events copy];
        self->_templates = normalized;
        success = [self persist:&failure];
        if (!success) {
            self->_templates = old;
            self->_comments = [oldComments mutableCopy];
            self->_events = [oldEvents mutableCopy];
            [self reportPersistenceFailure:failure];
        } else [self notifyError:nil];
    }];
    if (!success && error) *error = failure;
    return success;
}

- (NSString *)randomTemplate {
    __block NSString *value;
    [self sync:^{
        if (self->_templates.count) value = self->_templates[arc4random_uniform((uint32_t)self->_templates.count)];
    }];
    return value;
}

- (void)appendEvent:(NSString *)kind detail:(NSDictionary *)detail {
#if XCA_AUTOMATION_TEST_V40
    if(!XCAT40Kind(kind))return;
    if (![detail isKindOfClass:NSDictionary.class]) return;
    BOOL critical = XCACompactCriticalV46(detail);
#if XCA_FULL_COMMENT_AUDIT_V47
    (void)critical;
    NSDictionary *capturedDetail = XCAFullDetailV47(detail);
#else
    if (!XCAKeepCompactEventV46(kind, detail, critical)) {
        dispatch_async(_queue, ^{ self->_compactSuppressedEventsV46++; });
        return;
    }
    NSDictionary *capturedDetail=XCAT40Detail(XCACompactDetailV46(kind, detail, critical));
#endif
#else
    NSDictionary *capturedDetail = XCAF36FailureDetail(kind, detail);
#endif
    if (!capturedDetail) return;
    NSMutableDictionary *productionDetail = [capturedDetail mutableCopy];
    productionDetail[@"pluginVersion"] = XCAPluginVersion;
    capturedDetail = productionDetail.copy;
    NSString *safeKind = XCAEventKind(kind);
    if (!safeKind) return;
    NSTimeInterval observedAt = NSDate.date.timeIntervalSince1970;
    dispatch_async(_queue, ^{
        NSDictionary *event = @{@"kind":safeKind, @"detail":capturedDetail, @"at":@(observedAt), @"source":@"runtime"};
#if XCA_FULL_COMMENT_AUDIT_V47
        NSError *auditError = nil;
        NSDictionary *saved = [XCAFullAuditV47.shared appendEvent:event error:&auditError];
        if (saved) event = saved;
        else {
            NSMutableDictionary *unsaved = [event mutableCopy]; unsaved[@"auditAppendFailedV47"] = @YES;
            event = unsaved.copy;
            self->_auditWriteFailuresV47++;
            [self reportPersistenceFailure:auditError ?: XCAError(90,@"完整逐条日志保存失败，请导出核验")];
        }
        if ([capturedDetail[@"auditProjectionLimitedV47"] boolValue]) self->_auditProjectionLimitedV47++;
#endif
        [self->_events addObject:event];
        if (XCAMaxEvents && self->_events.count > XCAMaxEvents) [self->_events removeObjectAtIndex:0];
        self->_diagnosticEventCount++;
        self->_diagnosticDirty = YES;
        [self scheduleDiagnosticFlushV33];
    });
}

- (void)scheduleDiagnosticFlushV33 {
    if (_diagnosticFlushScheduled) return;
    _diagnosticFlushScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), _queue, ^{
        self->_diagnosticFlushScheduled = NO;
        [self flushDiagnosticEventsV33];
    });
}

- (void)flushDiagnosticEventsV33 {
    if (!_diagnosticDirty) return;
    NSError *error = nil;
    if ([self persist:&error]) {
        _diagnosticDirty = NO;
        _diagnosticFlushCount++;
        [self notifyError:nil];
    } else {
        _diagnosticFlushFailureCount++;
        [self reportPersistenceFailure:error];
    }
}

- (BOOL)recordComment:(NSDictionary *)comment currentAccountID:(NSString *)accountID {
    if (!XCAIdentifier(accountID)) return NO;
    NSError *normalizationError;
    NSDictionary *normalized = XCANormalizeComment(comment, accountID, NO, &normalizationError);
    if (!normalized) return NO;
    __block BOOL success = NO;
    [self sync:^{
        NSArray *oldComments = [self->_comments copy];
        NSArray *oldEvents = [self->_events copy];
        NSString *key = XCACommentKey(normalized);
        NSUInteger index = [self->_comments indexOfObjectPassingTest:^BOOL(NSDictionary *item, NSUInteger idx, BOOL *stop) {
            return [XCACommentKey(item) isEqualToString:key];
        }];
        if (index != NSNotFound) {
            NSDictionary *previous = self->_comments[index];
            NSMutableDictionary *updated = [normalized mutableCopy];
            if ([previous[@"verified"] boolValue] && [previous[@"source"] isEqual:@"runtime"]) {
                updated[@"status"] = previous[@"status"];
                updated[@"observedAt"] = previous[@"observedAt"];
            }
            self->_comments[index] = [updated copy];
        } else [self->_comments addObject:normalized];
        NSError *error;
        success = [self persist:&error];
        if (!success) {
            self->_comments = [oldComments mutableCopy];
            self->_events = [oldEvents mutableCopy];
            [self reportPersistenceFailure:error];
        } else [self notifyError:nil];
    }];
    return success;
}

- (void)markCommentID:(NSString *)commentID status:(NSString *)status {
    if (!XCAIdentifier(commentID) || !XCAValidStatus(status)) {
        [self notifyError:XCAError(71, @"评论标识或状态无效。")];
        return;
    }
    [self sync:^{
        NSIndexSet *matches = [self->_comments indexesOfObjectsPassingTest:^BOOL(NSDictionary *item, NSUInteger idx, BOOL *stop) {
            return [item[@"commentID"] isEqual:commentID];
        }];
        // The legacy method lacks account/note IDs. Fail closed for ambiguous IDs.
        if (matches.count != 1) {
            [self notifyError:XCAError(72, @"评论不存在或标识跨账号重复，未修改状态。")];
            return;
        }
        NSUInteger index = matches.firstIndex;
        NSDictionary *previous = self->_comments[index];
        if (![previous[@"verified"] boolValue] && ![status isEqual:@"pending"]) {
            [self notifyError:XCAError(73, @"导入的评论需要重新观察验证后才能修改处理状态。")];
            return;
        }
        NSArray *oldComments = [self->_comments copy];
        NSArray *oldEvents = [self->_events copy];
        NSMutableDictionary *updated = [previous mutableCopy];
        updated[@"status"] = status;
        updated[@"updatedAt"] = @(NSDate.date.timeIntervalSince1970);
        self->_comments[index] = [updated copy];
        NSError *error;
        if (![self persist:&error]) {
            self->_comments = [oldComments mutableCopy];
            self->_events = [oldEvents mutableCopy];
            [self reportPersistenceFailure:error];
        } else [self notifyError:nil];
    }];
}

- (NSURL *)exportArchiveWithError:(NSError **)error {
    __block NSURL *result;
    __block NSError *failure;
#if XCA_AUTOMATION_TEST_V40
    __block NSDictionary *runtimeDiagnostics;
    dispatch_block_t snapshot=^{
        NSDictionary *runtime=[XCARuntime.shared snapshotDiagnosticsForExport]; NSMutableDictionary *out=[NSMutableDictionary dictionary], *scalars=[NSMutableDictionary dictionary];
        for(NSString *key in runtime) {
            if ([key isEqual:@"executionReceiptsV44"] && [runtime[key] isKindOfClass:NSArray.class]) {
                // Give each receipt its own redaction budget. Never apply the
                // event-preview array limit to the complete execution ledger.
                NSMutableArray *receipts = [NSMutableArray array];
                for (NSDictionary *entry in runtime[key]) [receipts addObject:XCAFullDetailV47(entry) ?: @{}];
                out[key] = receipts.copy;
                out[@"executionReceiptCountV44"] = @(receipts.count);
                out[@"executionReceiptExportTruncatedV44"] = @NO;
            } else if([runtime[key] isKindOfClass:NSDictionary.class]) out[key]=XCAFullDetailV47(runtime[key])?:@{};
            else scalars[key]=runtime[key];
        }
        out[@"summary"]=XCAFullDetailV47(scalars)?:@{}; runtimeDiagnostics=out.copy;
    };
    if(NSThread.isMainThread)snapshot(); else dispatch_sync(dispatch_get_main_queue(),snapshot);
#endif
    [self sync:^{
        [self flushDiagnosticEventsV33];
        if (![self prepareDirectoryWithError:&failure]) return;
#if XCA_AUTOMATION_TEST_V40
#if XCA_FULL_COMMENT_AUDIT_V47
        NSArray *auditEvents = [XCAFullAuditV47.shared loadAllEventsWithError:&failure];
        if (!auditEvents) return;
        NSMutableArray *allEvents = [NSMutableArray array];
        for (NSDictionary *event in self->_events) if (!event[@"auditEventID"]) {
            NSMutableDictionary *safe = [event mutableCopy]; safe[@"detail"] = XCAFullDetailV47(event[@"detail"]);
            [allEvents addObject:safe.copy];
        }
        [allEvents addObjectsFromArray:auditEvents];
        NSMutableArray *allReceipts = [NSMutableArray array];
        for (NSDictionary *entry in [XCAExecutionLedgerV36.shared recoverableEntriesV44]) [allReceipts addObject:XCAFullDetailV47(entry)];
        if (!XCAExecutionLedgerV36.shared.ready) { failure = XCAError(91,@"执行账本读取失败，未导出不完整明细"); return; }
        NSArray *timelines = [XCAFullAuditV47 commentTimelinesForEvents:allEvents receipts:allReceipts];
        NSDictionary *export=@{@"schemaVersion":@1,@"app":@"xhs-comment-assistant",@"pluginVersion":XCAPluginVersion,
            @"generatedAt":@(NSDate.date.timeIntervalSince1970),@"events":allEvents,@"runtimeDiagnostics":runtimeDiagnostics?:@{},
            @"commentTimelinesV47":timelines,@"allExecutionReceiptsV47":allReceipts,
            @"fullAuditStoreV47":XCAFullAuditV47.shared.diagnostics,
            @"metadata":@{@"mode":@"automation_v47_full",@"executionReceiptsIncluded":@YES,@"recipientDeliveryProven":@NO,
                @"fullAuditAppliesToObservedV47Events":@YES,@"legacyV46SuppressedEventsRecoverable":@NO,
                @"observedEventsCompleteThisProcess":@(self->_auditWriteFailuresV47==0 && self->_auditProjectionLimitedV47==0 &&
                    [runtimeDiagnostics[@"summary"][@"commentAuditCaptureFailuresV47"] unsignedIntegerValue]==0),
                @"auditWriteFailuresThisProcess":@(self->_auditWriteFailuresV47),@"auditProjectionLimitedThisProcess":@(self->_auditProjectionLimitedV47),
                @"commentTimelineCount":@(timelines.count),@"allEpochExecutionReceiptCount":@(allReceipts.count),
                @"containsCommentPreviewAndDisplayName":@YES,
                @"containsRawText":@YES,@"containsMessageText":@NO,@"containsRawPayload":@NO,
                @"previewEventLimitOnly":@(XCAMaxEvents),@"fullJournalEventLimit":@0,
                @"eventOrder":@"legacy_and_unsaved_preview_prefix_then_durable_journal_append_order",
#else
        NSDictionary *export=@{@"schemaVersion":@1,@"app":@"xhs-comment-assistant",@"pluginVersion":XCAPluginVersion,
            @"generatedAt":@(NSDate.date.timeIntervalSince1970),@"events":[self->_events copy],@"runtimeDiagnostics":runtimeDiagnostics?:@{},
            @"metadata":@{@"mode":@"automation_v46_compact",@"executionReceiptsIncluded":@YES,@"recipientDeliveryProven":@NO,
                @"containsRawText":@NO,
#endif
                @"normalDiagnosticEventsSuppressedThisProcess":@(self->_compactSuppressedEventsV46),
                @"inboxAndExecutionLedgerUnaffectedByLogFilter":@YES,
                @"containsCredentials":@NO}};
#else
        NSArray *failures = XCAF36Failures(self->_events);
        NSDictionary *export = @{@"schemaVersion":@1, @"app":@"xhs-comment-assistant",
            @"pluginVersion":XCAPluginVersion, @"generatedAt":@(NSDate.date.timeIntervalSince1970),
            @"events":failures, @"metadata":@{@"mode":@"failure_log_only_v36",
                @"failureLogOnly":@YES, @"failureCount":@(failures.count),
                @"internalExecutionJournalSeparate":@YES, @"recipientDeliveryProven":@NO}};
#endif
        NSData *data = [NSJSONSerialization dataWithJSONObject:export options:NSJSONWritingPrettyPrinted error:&failure];
        if (!data || data.length > XCAMaxExportBytes) { failure = XCAError(80,@"导出记录过大"); return; }
        NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
        formatter.dateFormat = @"yyyyMMdd-HHmmss";
#if XCA_AUTOMATION_TEST_V40
        NSString *prefix=@"automation";
#else
        NSString *prefix=@"failures";
#endif
        NSString *name = [NSString stringWithFormat:@"%@-%@-%@.json",prefix,[formatter stringFromDate:NSDate.date],[NSUUID.UUID.UUIDString substringToIndex:8]];
        NSURL *url = [self->_directoryURL URLByAppendingPathComponent:name];
        if ([self writeData:data toURL:url error:&failure]) result = url;
    }];
    if (!result && error) *error = failure ?: XCAError(74, @"导出日志失败。");
    return result;
}

- (BOOL)importArchiveAtURL:(NSURL *)url error:(NSError **)error {
    if (![url isKindOfClass:NSURL.class] || !url.isFileURL) return XCAFail(error, 75, @"请选择本地 JSON 日志文件。");
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSError *failure;
    NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:url.path error:&failure];
    NSData *data;
    if (attributes && [attributes[NSFileSize] unsignedLongLongValue] <= XCAMaxArchiveBytes &&
        [attributes[NSFileType] isEqual:NSFileTypeRegular]) {
        data = XCAReadBounded(url, &failure);
    } else if (attributes) failure = XCAError(76, @"日志必须是大小不超过 512 MiB 的普通文件。");
    if (scoped) [url stopAccessingSecurityScopedResource];
    if (!data) {
        if (error) *error = failure ?: XCAError(77, @"无法读取日志。");
        return NO;
    }
    NSDictionary *imported = [self validatedArchive:data imported:YES error:&failure];
    if (!imported) {
        if (error) *error = failure;
        return NO;
    }
    __block BOOL success;
    __block NSError *writeError;
    [self sync:^{
        NSArray *oldTemplates = self->_templates;
        NSArray *oldComments = [self->_comments copy];
        NSArray *oldEvents = [self->_events copy];
        BOOL oldAnalysis = self->_autoAnalysisEnabled;
        self->_templates = imported[@"templates"];
        self->_autoAnalysisEnabled = NO;
        NSMutableSet *keys = [NSMutableSet set];
        for (NSDictionary *item in self->_comments) [keys addObject:XCACommentKey(item)];
        for (NSDictionary *item in imported[@"comments"]) {
            NSString *key = XCACommentKey(item);
            if (![keys containsObject:key]) {
                [self->_comments addObject:item];
                [keys addObject:key];
            }
        }
#if XCA_AUTOMATION_TEST_V40
        for(NSDictionary *event in imported[@"events"])if(XCAT40Kind(event[@"kind"]))[self->_events addObject:event];
#else
        [self->_events addObjectsFromArray:XCAF36Failures(imported[@"events"])];
#endif
        [self->_comments sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [a[@"observedAt"] compare:b[@"observedAt"]];
        }];
        [self->_events sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [a[@"at"] compare:b[@"at"]];
        }];
        success = [self persist:&writeError];
        if (!success) {
            self->_templates = oldTemplates;
            self->_comments = [oldComments mutableCopy];
            self->_events = [oldEvents mutableCopy];
            self->_autoAnalysisEnabled = oldAnalysis;
            [self reportPersistenceFailure:writeError];
        } else [self notifyError:nil];
    }];
    if (!success && error) *error = writeError;
    return success;
}

- (void)clearEvents {
    [self sync:^{
        NSArray *old = [self->_events copy];
        [self->_events removeAllObjects];
        NSError *error;
        if (![self persist:&error]) {
            self->_events = [old mutableCopy];
            [self reportPersistenceFailure:error];
        } else {
#if XCA_FULL_COMMENT_AUDIT_V47
            if (![XCAFullAuditV47.shared clearWithError:&error]) {
                self->_events = [old mutableCopy];
                NSError *rollbackError = nil;
                if (![self persist:&rollbackError]) [self reportPersistenceFailure:rollbackError];
                [self reportPersistenceFailure:error]; return;
            }
#endif
            [self notifyError:nil];
        }
    }];
}
@end
