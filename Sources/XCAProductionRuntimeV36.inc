#include "XCAAutomationRestorePolicyV44.h"

static NSDictionary *XCACommentReadAuditV47(NSDictionary *row, NSDictionary *capture, NSDictionary *context, id raw) {
    NSMutableDictionary *detail = [row mutableCopy];
    detail[@"runID"] = context[@"runID"] ?: @"";
    detail[@"operationID"] = capture[@"operationID"] ?: @"";
    detail[@"enableEpoch"] = context[@"enableEpoch"] ?: @0;
    detail[@"cutoffAt"] = context[@"cutoffAt"] ?: @0;
    detail[@"responseAt"] = capture[@"responseAt"] ?: @0;
    detail[@"historyRead"] = capture[@"historyReadProbe"] ?: @NO;
    double cutoff = [context[@"cutoffAt"] doubleValue], time = [row[@"timestampSecondsCandidate"] doubleValue];
    XCAD28Disposition decision = XCAD28Classify([row[@"ownRootStructuralCandidate"] boolValue], time, cutoff, [capture[@"responseAt"] doubleValue]);
    detail[@"eligibleByCurrentReadEvidence"] = @(decision == XCAD28PendingAnalysis && [row[@"identityComplete"] boolValue]);
    NSString *reason = ![row[@"identityComplete"] boolValue] ? @"comment_identity_incomplete" :
        (decision == XCAD28StructureExcluded ? (row[@"classification"] ?: @"structure_excluded") :
        (decision == XCAD28FreshnessUnresolved ? @"comment_time_missing_or_unverified" :
        (decision == XCAD28Historical ? @"comment_at_or_before_saved_enable_cutoff" : @"fresh_own_note_root_comment")));
    detail[@"reason"] = reason;
    if ([raw isKindOfClass:NSDictionary.class]) {
        NSDictionary *user = [raw[@"user_info"] isKindOfClass:NSDictionary.class] ? raw[@"user_info"] : @{};
        NSDictionary *content = [raw[@"main_content_info"] isKindOfClass:NSDictionary.class] ? raw[@"main_content_info"] : @{};
        id name = user[@"nickname"] ?: user[@"nick_name"], preview = content[@"content"];
        if ([name isKindOfClass:NSString.class]) detail[@"displayNameV47"] = XCAString(name,256) ?: @"";
        if ([preview isKindOfClass:NSString.class]) {
            detail[@"commentPreviewV47"] = XCAString(preview,256) ?: @"";
            detail[@"commentPreviewTruncatedV47"] = @([preview length] > 256);
        }
    }
    detail[@"actionsInvokedByAudit"] = @NO;
    return detail.copy;
}

- (void)recordProductionPendingV44:(NSError *)error {
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    NSDictionary *prior = self.diag[@"productionStartPendingV44"];
    NSString *account = XCAAccountID() ?: @"";
    NSInteger code = error ? error.code : 0;
    if ([prior[@"accountID"] isEqual:account] && [prior[@"errorCode"] integerValue] == code &&
        now - [prior[@"at"] doubleValue] < 30.0) return;
    NSDictionary *pending = @{ @"accountID":account, @"at":@(now), @"errorCode":@(code),
        @"reason":error.localizedDescription ?: @"native_start_waiting",
        @"enabledPreferenceRetained":@YES, @"retryScheduled":@YES };
    self.diag[@"productionStartPendingV44"] = pending;
    XCAEvent(self, @"automation_start_pending_v44", pending);
    XCAChanged(self);
}

- (void)compactProductionInboxV36 {
    if (!NSThread.isMainThread || !self.analyzing || !self.runAccountID.length) return;
    NSMutableArray *keys = [NSMutableArray array];
    for (NSDictionary *record in [XCADurableInboxV33.shared compactableRecordsForAccount:self.runAccountID])
        if ([XCANativeTestQueueV33.shared hasCompleteExecutionReceiptForRecord:record] && [record[@"ledgerKey"] length])
            [keys addObject:record[@"ledgerKey"]];
    NSError *error = nil;
    if (![XCADurableInboxV33.shared compactLedgerKeys:keys account:self.runAccountID error:&error])
        XCAEvent(self, @"automation_inbox_storage_failure", @{ @"reason":@"inbox_compaction_save_failed", @"errorCode":@(error.code) });
}

- (void)receiveProductionPayloadV36:(id)payload capture:(NSDictionary *)capture {
    if (!NSThread.isMainThread || !self.automationEnabled || !XCAActive(self) ||
        ![capture[@"runID"] isEqual:self.runID] || ![capture[@"accountID"] isEqual:self.runAccountID] ||
        ![capture[@"nativeReadCallbackVerified"] boolValue] || ![capture[@"nativeRequestRouteVerified"] boolValue]) return;
    NSDictionary *description = XCAMentionsDescribeResponseV33(payload);
    if (![description[@"messagesArrayPresent"] boolValue] || [description[@"schemaConflict"] boolValue] ||
        [description[@"explicitFailureObserved"] boolValue] ||
        (![description[@"decodedMessagesOnly"] boolValue] && ![description[@"explicitServerSuccessObserved"] boolValue])) return;
    NSError *error = nil;
    NSArray *rows = XCAProductionMentionsV36(payload, self.runAccountID, &error);
    if (!rows) {
        XCAEvent(self,@"automation_test_intake_rejected_v40",@{ @"reason":error.localizedDescription ?: @"mentions_parser_rejected",
            @"errorCode":@(error.code), @"operationID":capture[@"operationID"] ?: @"" });
        return; // The read watchdog retries without advancing the cursor.
    }
    NSArray *messages = XCAMentionsMessagesV33(payload);
#if XCA_AUTOMATION_TEST_V40
    NSMutableDictionary *admission = [self.diag[@"testAdmissionV40"] mutableCopy] ?: [NSMutableDictionary dictionary];
    admission[@"responseCount"] = @([admission[@"responseCount"] unsignedIntegerValue] + 1);
    admission[@"returnedRowCount"] = @(rows.count);
    admission[@"responseAt"] = capture[@"responseAt"] ?: @0;
    NSMutableDictionary *classified = [NSMutableDictionary dictionary];
    NSUInteger eligibleFresh = 0;
    for (NSDictionary *row in rows) {
        NSString *kind = row[@"classification"] ?: @"unknown";
        classified[kind] = @([classified[kind] unsignedIntegerValue] + 1);
        if ([row[@"ownRootStructuralCandidate"] boolValue] &&
            [row[@"timestampSecondsCandidate"] doubleValue] > [self.nativeTestContext[@"cutoffAt"] doubleValue]) eligibleFresh++;
    }
    admission[@"classifications"] = classified.copy;
    admission[@"eligibleFreshReturnedCount"] = @(eligibleFresh);
    self.diag[@"testAdmissionV40"] = admission.copy;
#endif
    NSMutableDictionary *scope = [capture mutableCopy];
    scope[@"readProbeOperationID"] = capture[@"operationID"] ?: @"";
    scope[@"pageIndependentRead"] = @YES;
    scope[@"requestOriginVerified"] = @YES;
    scope[@"diagnosticOnly"] = @NO;
    scope[@"sourceRowCount"] = @(messages.count);
    scope[@"effectiveWindowCount"] = @(messages.count);
    scope[@"rowsTruncated"] = @NO;
    scope[@"fullReturnedWindow"] = @(messages.count >= [scope[@"requestedSize"] unsignedIntegerValue]);
#if XCA_FULL_COMMENT_AUDIT_V47
    @try {
    for (NSUInteger index = 0; index < rows.count; index++) {
        NSMutableDictionary *audit = [XCACommentReadAuditV47(rows[index],scope,self.nativeTestContext,index < messages.count ? messages[index] : nil) mutableCopy];
        audit[@"rowIndex"] = @(index);
        XCAEvent(self,@"automation_comment_read_v47",audit.copy);
    }
    } @catch (__unused NSException *auditException) {
        self.diag[@"commentAuditCaptureFailuresV47"] = @([self.diag[@"commentAuditCaptureFailuresV47"] unsignedIntegerValue] + 1);
    }
#endif
    [self compactProductionInboxV36];
    BOOL pageSaved = [XCADurableInboxV33.shared observeMentionsRows:rows capture:scope
        baseline:[scope[@"baseline"] boolValue] error:&error];
#if XCA_FULL_COMMENT_AUDIT_V47
    @try {
    for (NSDictionary *row in rows) {
        NSMutableDictionary *audit = [XCACommentReadAuditV47(row,scope,self.nativeTestContext,nil) mutableCopy];
        audit[@"pageSaved"] = @(pageSaved); audit[@"errorCode"] = @(error.code);
        audit[@"errorDomain"] = error.domain ?: @"";
        audit[@"pagingFrontierAdvanceAllowed"] = @NO;
        XCAEvent(self,@"automation_comment_page_save_v47",audit.copy);
    }
    } @catch (__unused NSException *auditException) {
        self.diag[@"commentAuditCaptureFailuresV47"] = @([self.diag[@"commentAuditCaptureFailuresV47"] unsignedIntegerValue] + 1);
    }
#endif
    if (!pageSaved) {
        XCAEvent(self, @"automation_inbox_storage_failure", @{ @"reason":@"comment_page_not_saved",
            @"operationID":scope[@"operationID"] ?: @"", @"errorCode":@(error.code) });
        return;
    }
    NSMutableArray *ids = [NSMutableArray arrayWithCapacity:rows.count];
    for (NSDictionary *row in rows) [ids addObject:row[@"interactionID"]];
    NSString *operation = scope[@"operationID"] ?: @"";
    NSArray *records = [XCADurableInboxV33.shared committedRecordsForMessageIDs:ids account:self.runAccountID operation:operation];
#if XCA_AUTOMATION_TEST_V40
    admission[@"lastCommittedRecordCount"] = @(records.count);
#endif
    [XCANativeTestQueueV33.shared setTemplates:XCAStore.shared.templates];
    [XCANativeTestQueueV33.shared offerCommittedRows:records rawMessages:messages context:self.nativeTestContext];
#if XCA_FULL_COMMENT_AUDIT_V47
    @try {
    NSMutableDictionary *eligibleRecords = [NSMutableDictionary dictionary];
    for (NSDictionary *record in records) eligibleRecords[record[@"identity"][@"interactionID"] ?: @""] = record;
    for (NSDictionary *row in rows) {
        NSMutableDictionary *audit = [XCACommentReadAuditV47(row,scope,self.nativeTestContext,nil) mutableCopy];
        NSDictionary *record = eligibleRecords[row[@"interactionID"]];
        BOOL hasReceipt = record && [XCANativeTestQueueV33.shared hasDurableReceiptForRecord:record];
        audit[@"executionCandidateOffered"] = @(record != nil);
        audit[@"durableExecutionReceiptPresent"] = @(hasReceipt);
        audit[@"executionCompleteClaimedByIntake"] = @NO;
        if (record) audit[@"reason"] = hasReceipt ? @"execution_intent_or_existing_receipt_saved" : @"execution_admission_not_saved_will_reread";
        else if ([audit[@"eligibleByCurrentReadEvidence"] boolValue]) audit[@"reason"] = @"no_current_pending_record_existing_scope_or_completed_record_requires_ledger_check";
        XCAEvent(self,@"automation_comment_admission_v47",audit.copy);
    }
    } @catch (__unused NSException *auditException) {
        self.diag[@"commentAuditCaptureFailuresV47"] = @([self.diag[@"commentAuditCaptureFailuresV47"] unsignedIntegerValue] + 1);
    }
#endif
    NSUInteger missingReceipts = 0;
    for (NSDictionary *record in records) if (![XCANativeTestQueueV33.shared hasDurableReceiptForRecord:record]) {
        missingReceipts++;
        [XCADurableInboxV33.shared deferCommittedOperation:operation account:self.runAccountID];
        XCAEvent(self, @"automation_admission_storage_failure", @{ @"reason":@"execution_admission_not_saved",
            @"operationID":operation, @"commentID":record[@"identity"][@"commentID"] ?: @"",
            @"pagingFrontierAdvanceAllowed":@NO });
        break;
    }
#if XCA_AUTOMATION_TEST_V40
    admission[@"admissionGapDetected"] = @(missingReceipts > 0);
    self.diag[@"testAdmissionV40"] = admission.copy;
    XCAChanged(self);
#else
    (void)missingReceipts;
#endif
}

- (void)installProductionV36 {
    if (!NSThread.isMainThread || self.productionInstalled) return;
    self.productionInstalled = YES;
    XCAInstallArrivalV8(self);
    XCAInstallEvidenceHooks(self);
    XCAInstallHeadlessReadV33(self);
    __weak XCARuntime *weakRuntime = self;
    XCAHeadlessReadSetPayloadObserverV33(^(id payload, NSDictionary *capture) {
        [weakRuntime receiveProductionPayloadV36:payload capture:capture];
    });
    XCAV33ExecutionContextValidator receiptScopeV44 = ^BOOL(NSDictionary *context) {
        XCARuntime *runtime = weakRuntime;
        NSDictionary *monitor = XCADurableInboxV33.shared.monitoringContext;
        return runtime.automationEnabled && runtime.analyzing &&
            [context[@"accountID"] isEqual:XCAAccountID()] &&
            [context[@"accountID"] isEqual:runtime.runAccountID] && [context[@"runID"] isEqual:runtime.runID] &&
            [context[@"enableEpoch"] isEqual:monitor[@"enableEpoch"]] && ![monitor[@"storageFailure"] boolValue];
    };
    XCANativeTestQueueV33.shared.receiptContextValidatorV44 = receiptScopeV44;
    XCANativeTestQueueV33.shared.contextValidator = ^BOOL(NSDictionary *context) {
        return UIApplication.sharedApplication.applicationState == UIApplicationStateActive && receiptScopeV44(context);
    };
    XCANativeTestQueueV33.shared.eventObserver = ^(NSString *kind, NSDictionary *detail) {
        XCAEvent(weakRuntime, kind, detail);
    };
    [self.durableRestoreTimer invalidate];
    self.durableRestoreTimer = [NSTimer timerWithTimeInterval:2.0 repeats:YES block:^(__unused NSTimer *timer) {
        XCARuntime *runtime = weakRuntime;
        if (!runtime) return;
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSString *account = XCAAccountID();
        NSString *bound = [defaults stringForKey:XCAAutomationAccountKey];
        XCAR44RestoreAction action = XCAR44RestoreDecision([defaults boolForKey:XCAAutomationEnabledKey],
            runtime.analyzing, UIApplication.sharedApplication.applicationState == UIApplicationStateActive,
            account.length > 0, [bound isEqual:account]);
        if (action == XCAR44RestoreWait) return;
        if (action == XCAR44RestoreRebind) {
            [runtime rebindAutomationToAccountV43:account]; return;
        }
        NSError *error = nil;
        if (!XCADurableInboxV33.shared.monitoringEnabled &&
            ![XCADurableInboxV33.shared setMonitoringEnabled:YES error:&error]) {
            [runtime recordProductionPendingV44:error]; return;
        }
        if (![runtime startProductionV36:&error]) [runtime recordProductionPendingV44:error];
    }];
    [NSRunLoop.mainRunLoop addTimer:self.durableRestoreTimer forMode:NSRunLoopCommonModes];
    XCAChanged(self);
}

- (BOOL)startProductionV36:(NSError **)error {
    if (self.analyzing) return [self.runAccountID isEqual:XCAAccountID()];
    if (!NSThread.isMainThread || !self.automationEnabled || !XCAStore.shared.templates.count ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
        ![XCAAccountID() isEqual:[NSUserDefaults.standardUserDefaults stringForKey:XCAAutomationAccountKey]]) return NO;
    NSDictionary *readiness = XCAH25Readiness();
    BOOL ack = self.diag[@"+[XYPMMessageSendArriveAPM trackSendMessageAckWithMessage:triggerSource:success:channel:error:]"] &&
        [self.diag[@"+[XYPMMessageSendArriveAPM trackSendMessageAckWithMessage:triggerSource:success:channel:error:]"] boolValue];
    BOOL failure = [self.diag[@"+[XYPMMessageSendArriveAPM trackSendMessageFailureWith:triggerSource:scene:error:]"] boolValue];
    if (![readiness[@"ready"] boolValue] || !ack || !failure) {
        if (error) *error = [NSError errorWithDomain:@"XCAAutomationV36" code:5 userInfo:@{NSLocalizedDescriptionKey:@"当前小红书版本的原生入口不匹配"}];
        return NO;
    }
    if (![XCADurableInboxV33.shared beginAccount:XCAAccountID() now:NSDate.date.timeIntervalSince1970]) {
        if (error) *error = [NSError errorWithDomain:@"XCAAutomationV36" code:6 userInfo:@{NSLocalizedDescriptionKey:@"评论监听状态保存失败"}];
        return NO;
    }
    self.runID = NSUUID.UUID.UUIDString;
    self.runAccountID = XCAAccountID();
    self.runStart = NSDate.date.timeIntervalSince1970;
    _analysisScenario = @"backend_arrival_headless_read";
    self.analyzing = YES;
    self.backendSuspended = NO;
    [self.ingressIdentityKeys removeAllObjects];
    [self.noteOwners removeAllObjects];
    [self.noteMedia removeAllObjects];
    [self.verifiedOwnerNoteKeys removeAllObjects];
    [self.conflictedNoteIDs removeAllObjects];
    [self.seenCommentIDs removeAllObjects];
    [self.filteredCandidateKeys removeAllObjects];
    [self.seenIngressKeys removeAllObjects];
    [self.diag removeObjectForKey:@"testAdmissionV40"];
    XCAResetHeadlessReadV33();
    [XCANativeTestQueueV33.shared setTemplates:XCAStore.shared.templates];
    if (![XCANativeTestQueueV33.shared startWithContext:self.nativeTestContext]) {
        [self stopProductionV36];
        if (error) *error = [NSError errorWithDomain:@"XCAAutomationV36" code:7 userInfo:@{NSLocalizedDescriptionKey:@"执行任务状态无法恢复，请查看日志"}];
        return NO;
    }
    [self beginForegroundGuard];
    [self.diag removeObjectForKey:@"productionStartPendingV44"];
    XCAEvent(self,@"automation_test_started_v40",@{ @"headlessOnly":@YES, @"pluginInitiatedNavigation":@NO,
        @"cutoffAt":self.nativeTestContext[@"cutoffAt"] ?: @0, @"newCommentsOnly":@YES });
    XCAHeadlessReadInitialProbeV33();
    XCAHeadlessReadResumeV33();
    XCAChanged(self); return YES;
}

- (void)rebindAutomationToAccountV43:(NSString *)accountID {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self rebindAutomationToAccountV43:accountID]; }); return; }
    if (!accountID.length || ![accountID isEqual:XCAAccountID()]) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (![defaults boolForKey:XCAAutomationEnabledKey]) return;
    [self stopProductionV36];
    NSError *error = nil;
    if (![XCADurableInboxV33.shared setMonitoringEnabled:NO error:&error]) {
        [self recordProductionPendingV44:error]; return;
    }
    NSString *previousAccount = [defaults stringForKey:XCAAutomationAccountKey];
    [defaults setObject:accountID forKey:XCAAutomationAccountKey];
    [defaults setBool:YES forKey:XCAAutomationEnabledKey];
    if (![defaults synchronize]) {
        if (previousAccount) [defaults setObject:previousAccount forKey:XCAAutomationAccountKey];
        else [defaults removeObjectForKey:XCAAutomationAccountKey];
        [self recordProductionPendingV44:[NSError errorWithDomain:@"XCAAutomationV36" code:4
            userInfo:@{NSLocalizedDescriptionKey:@"账号绑定保存失败，等待重试"}]];
        return;
    }
    if (![XCADurableInboxV33.shared setMonitoringEnabled:YES error:&error]) {
        [self recordProductionPendingV44:error]; return;
    }
    XCAEvent(self, @"automation_account_rebind_waiting_v43", @{
        @"accountID":accountID, @"readinessWait":@YES, @"oldRunDiscarded":@YES,
        @"mutationReplayAllowed":@NO });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.75 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self.automationEnabled && [accountID isEqual:XCAAccountID()] && !self.analyzing) {
            NSError *error = nil;
            if (![self startProductionV36:&error]) [self recordProductionPendingV44:error];
        }
    });
}

- (NSDictionary *)readingStatusV47 {
    NSMutableDictionary *status = [[XCAReaderGuardV47.shared diagnosticsForAccount:XCAAccountID() ?: @""] mutableCopy];
    NSDictionary *reader = XCAHeadlessReadDiagnosticsV33();
    status[@"readerRunning"] = @(self.analyzing);
    status[@"enabledPreference"] = @(self.nativeExecutionTestEnabled);
    status[@"successfulPagesThisRun"] = reader[@"validResponses"] ?: @0;
    status[@"requestsThisRun"] = reader[@"requests"] ?: @0;
    return status.copy;
}

- (void)timingSettingsChangedV48 {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self timingSettingsChangedV48]; }); return; }
    [XCANativeTestQueueV33.shared timingSettingsChangedV48];
    XCAEvent(self,@"automation_timing_settings_changed_v48",@{
        @"timingSettingsV48":XCATimingSettingsV48.shared.diagnostics,
        @"cutoffPreserved":@YES,@"executionQueueRetained":@YES,@"securityCooldownBypassed":@NO });
    XCAChanged(self);
}

- (BOOL)resumeCommentReadingV47:(NSError **)error {
    if (!NSThread.isMainThread || !self.automationEnabled || !self.analyzing ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
        !self.runAccountID.length || ![self.runAccountID isEqual:XCAAccountID()]) {
        if (error) *error = [NSError errorWithDomain:@"XCAReaderV47" code:1 userInfo:@{
            NSLocalizedDescriptionKey:@"请保持原账号前台且总开关开启；等待原生连接恢复后再补读"}];
        return NO;
    }
    if (![XCAReaderGuardV47.shared resumeAfterCooldownForAccount:self.runAccountID]) {
        NSDictionary *status = self.readingStatusV47;
        NSString *reason = ([status[@"persistenceBlocked"] boolValue] || [status[@"requiresReview"] boolValue]) ? @"读取状态异常，请先导出日志核验" :
            [NSString stringWithFormat:@"读取仍在等待期，请约 %.0f 秒后再试；如小红书有验证提示，请先完成", ceil([status[@"remainingSeconds"] doubleValue])];
        if (error) *error = [NSError errorWithDomain:@"XCAReaderV47" code:2 userInfo:@{NSLocalizedDescriptionKey:reason}];
        return NO;
    }
    // Wake the retained scope and durable frontier; never start a new enable
    // epoch merely to recover an unavailable read request.
    XCAHeadlessReadResumeV33();
    XCAEvent(self, @"automation_read_resume_requested_v47", @{
        @"accountID":self.runAccountID, @"enableEpoch":self.nativeTestContext[@"enableEpoch"] ?: @0,
        @"cutoffAt":self.nativeTestContext[@"cutoffAt"] ?: @0, @"cutoffPreserved":@YES,
        @"securityCooldownBypassed":@NO, @"executionQueueRetained":@YES });
    XCAChanged(self);
    return YES;
}

- (void)stopProductionV36 {
    self.analyzing = NO;
    XCAStopHeadlessReadV33();
    [XCANativeTestQueueV33.shared stop];
    [self.foregroundGuard invalidate]; self.foregroundGuard = nil;
    XCAChanged(self);
}

- (void)pauseProductionV36 {
    // Keep the production run and in-memory queue alive across a temporary
    // inactive transition. Queue actions remain context-gated and resume only
    // after the app is active again, so a confirmed card cannot strand text.
    self.backendSuspended = YES;
    XCAStopHeadlessReadV33();
    [self.foregroundGuard invalidate]; self.foregroundGuard = nil;
    XCAEvent(self, @"automation_foreground_paused_v42", @{
        @"queueRetainedInMemory":@YES, @"queuedActionsRetained":@YES,
        @"mutationReplayAllowed":@NO, @"applicationState":@(UIApplication.sharedApplication.applicationState) });
    XCAChanged(self);
}
