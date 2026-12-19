#import "XCAWorkflowV11.h"
#import "XCARuntime.h"
#import "XCAClassificationV11.h"
#import "XCANavigation.h"
#import "XCANoteResolver.h"
#import "XCAStore.h"
#import "XCAVersion.h"
#import "XCAWorkflowPolicyV11.h"
#import "XCACandidateQueue.h"
#import "XCASingleVerification.h"
#import <objc/message.h>
#import <objc/runtime.h>

typedef NS_ENUM(NSUInteger, XCAReadState) { XCAReadWaiting, XCAReadEntering, XCAReadCollecting, XCAReadReturning };

static id XCAReadObject(id object, NSString *name) {
    SEL sel = NSSelectorFromString(name);
    Method method = object ? class_getInstanceMethod(object_getClass(object),sel) : NULL;
    if (!method || strcmp(method_getTypeEncoding(method),"@16@0:8")) return nil;
    @try { return ((id (*)(id,SEL))objc_msgSend)(object,sel); }
    @catch (__unused NSException *exception) { return nil; }
}

static NSDictionary *XCAReadTextField(id object, NSString *name) {
    Method method = object ? class_getInstanceMethod(object_getClass(object),NSSelectorFromString(name)) : NULL;
    if (!method || strcmp(method_getTypeEncoding(method),"@16@0:8")) return @{@"getterValid":@NO};
    @try {
        id value = ((id (*)(id,SEL))objc_msgSend)(object,NSSelectorFromString(name));
        NSString *text = [value isKindOfClass:NSAttributedString.class] ? [value string] :
            ([value isKindOfClass:NSString.class] ? value : nil);
        return @{@"getterValid":@YES,@"isNil":@(value == nil),@"isText":@(text != nil),
            @"text":text.length>512 ? [text substringToIndex:512] : (text ?: @"")};
    } @catch (__unused NSException *exception) { return @{@"getterValid":@YES,@"getterThrew":@YES}; }
}

@interface XCAWorkflowV11 ()
@property(nonatomic,readwrite) BOOL enabled;
@property(nonatomic,readwrite,copy) NSString *status;
@property(nonatomic,readwrite,copy) NSString *accountID;
@property(nonatomic,strong) XCAMessageRoute *route;
@property(nonatomic,weak) UIViewController *list, *listAnchor;
@property(nonatomic,weak) UINavigationController *listNavigation;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic) XCAReadState state;
@property(nonatomic) NSUInteger generation, loadedGeneration, processedGeneration, retry, batchRows;
@property(nonatomic) NSUInteger eligibleRows, excludedRows, unknownRows;
@property(nonatomic) NSTimeInterval startedAt, stateAt, lastRowAt, nextEntryAt;
@property(nonatomic,strong) NSMutableSet *arrivalKeys, *rowKeys;
@property(nonatomic,strong) XCACandidateQueue *candidateQueue;
@property(nonatomic,copy) NSDictionary *routeDiagnostics, *lastSummary;
@end

@implementation XCAWorkflowV11
+ (instancetype)shared { static id shared; static dispatch_once_t once; dispatch_once(&once,^{ shared=[self new]; }); return shared; }
- (instancetype)init { if ((self=[super init])) { _accountID=@""; _status=@"分析总开关已关闭"; } return self; }
- (NSDictionary *)diagnostics {
    BOOL execution=[XCARuntime.shared.analysisScenario isEqual:@"single_native_verification"];
    return @{@"mode":execution ? @"single_native_verification" : @"analysis_only",@"businessActionsEnabled":@(execution),@"enabled":@(self.enabled),
        @"state":@(self.state),@"accountID":self.accountID ?: @"",@"status":self.status ?: @"",
        @"pendingGeneration":@(self.generation),@"loadedGeneration":@(self.loadedGeneration),
        @"processedGeneration":@(self.processedGeneration),@"batchRows":@(self.batchRows),
        @"queuedDistinctUsers":@(self.candidateQueue.candidates.count),
        @"requestedFollowPolicy":@"already_followed_or_follow_failure_skips_all_private_messages",
        @"followPolicyExecuted":XCASingleVerification.sharedVerification.diagnostics[@"attemptConsumed"] ?: @NO,
        @"navigation":self.routeDiagnostics ?: @{},@"lastSummary":self.lastSummary ?: @{}};
}
- (void)change:(NSString *)status { self.status=status; if (self.changed) self.changed(); }
- (void)event:(NSString *)kind detail:(NSDictionary *)detail {
    NSMutableDictionary *safe=[detail mutableCopy] ?: [NSMutableDictionary dictionary];
    safe[@"pluginVersion"]=XCAPluginVersion; safe[@"accountID"]=self.accountID ?: @"";
    safe[@"runID"]=XCARuntime.shared.diagnostics[@"runID"] ?: @"";
    safe[@"scenario"]=XCARuntime.shared.analysisScenario ?: @"";
    safe[@"observedScreen"]=NSStringFromClass(XCATopController().class) ?: @"unknown";
    safe[@"applicationState"]=@(UIApplication.sharedApplication.applicationState);
    safe[@"businessActionsEnabled"]=@([XCARuntime.shared.analysisScenario isEqual:@"single_native_verification"]);
    [XCAStore.shared appendEvent:kind detail:safe];
}
- (BOOL)active {
    return self.enabled && UIApplication.sharedApplication.applicationState==UIApplicationStateActive &&
        self.currentAccount && self.accountID.length && [self.accountID isEqual:self.currentAccount()];
}
- (BOOL)ownsList {
    return self.listNavigation && XCANavigationPushedListController(self.route,self.list) == self.listNavigation;
}
- (void)startWithAccount:(NSString *)account {
    if (self.enabled) return;
    self.accountID=account ?: @""; NSDictionary *diagnostics=nil;
    self.route=XCAResolveMessagesRoute(&diagnostics); self.routeDiagnostics=diagnostics ?: @{};
    if (!self.route || ![self.route isVisible]) {
        self.routeDiagnostics=XCANavigationDiagnostics();
        [self event:@"workflow_start_rejected" detail:@{@"reason":@"visible_messages_route_unavailable",@"navigation":self.routeDiagnostics}];
        [self change:@"未识别到当前消息入口，请导出诊断日志"]; return;
    }
    if (!account.length || !self.currentAccount || ![account isEqual:self.currentAccount()] || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) {
        [self change:@"请在已登录的小红书前台开始分析"]; return;
    }
    self.arrivalKeys=[NSMutableSet set]; self.rowKeys=[NSMutableSet set];
    self.generation=self.loadedGeneration=self.processedGeneration=0; self.retry=0;
    self.startedAt=NSDate.date.timeIntervalSince1970; self.state=XCAReadWaiting; self.enabled=YES; self.lastSummary=@{};
    self.candidateQueue=[[XCACandidateQueue alloc] initWithAccountID:self.accountID startedAt:self.startedAt];
    __weak typeof(self) weakSelf=self; [self.timer invalidate];
    self.timer=[NSTimer scheduledTimerWithTimeInterval:0.25 repeats:YES block:^(__unused NSTimer *timer){ [weakSelf tick]; }];
    BOOL execution=[XCARuntime.shared.analysisScenario isEqual:@"single_native_verification"];
    [self event:@"workflow_enabled" detail:@{@"mode":execution ? @"single_native_verification" : @"analysis_only",@"cutoffTimestamp":@(self.startedAt),@"navigation":self.routeDiagnostics}];
    [self change:execution ? @"验证已开启，等待测试账号的新一级评论" : @"分析已开启，等待新评论通知"];
}
- (void)stopWithReason:(NSString *)reason {
    BOOL wasEnabled=self.enabled; self.enabled=NO; [self.timer invalidate]; self.timer=nil;
    if (wasEnabled) [self event:@"workflow_stopped" detail:@{@"reason":reason ?: @"user_stopped"}];
    [self change:[NSString stringWithFormat:@"分析已停止：%@",reason ?: @"总开关关闭"]];
}
- (void)observeArrivalKey:(NSString *)key at:(NSTimeInterval)at {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ [self observeArrivalKey:key at:at]; }); return; }
    if (![self active] || !XCAWorkflowArrivalFresh(at,self.startedAt,NSDate.date.timeIntervalSince1970) || !key.length || [self.arrivalKeys containsObject:key]) return;
    if (self.arrivalKeys.count>=2048) { [self stopWithReason:@"通知采集达到上限，请重新开始"]; return; }
    [self.arrivalKeys addObject:key]; self.generation=XCAWorkflowNextGeneration(self.generation); self.retry=0;
    self.nextEntryAt=NSDate.date.timeIntervalSince1970+0.7;
    [self event:@"workflow_arrival_pending" detail:@{@"generation":@(self.generation),@"duringBatch":@(self.state!=XCAReadWaiting)}];
}
- (void)requestBatch { if ([self active] && self.state==XCAReadWaiting) { self.generation=XCAWorkflowNextGeneration(self.generation); self.nextEntryAt=NSDate.date.timeIntervalSince1970+0.4; self.retry=0; } }
- (void)observeInteraction:(id)raw cellModel:(id)cell at:(NSTimeInterval)at {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ [self observeInteraction:raw cellModel:cell at:at]; }); return; }
    if (![self active] || at<self.startedAt || (self.state!=XCAReadEntering && self.state!=XCAReadCollecting)) return;
    Class cls=NSClassFromString(@"_TtC12XYMessageKit20InteractMessageModel");
    if (!raw || !cls || ![raw isKindOfClass:cls]) return;
    NSMutableDictionary *facts=[XCAClassifyInteractionV11(raw,cell,self.accountID) mutableCopy];
    facts[@"rawSemanticContent"]=XCAReadTextField(XCAReadObject(raw,@"descInfo"),@"content");
    facts[@"rawSemanticFootnote"]=XCAReadTextField(XCAReadObject(raw,@"descInfo"),@"footnote");
    facts[@"rawCommentContent"]=XCAReadTextField(XCAReadObject(raw,@"contentInfo"),@"content");
    facts[@"rawReferenceContent"]=XCAReadTextField(XCAReadObject(raw,@"referenceInfo"),@"content");
    NSMutableDictionary *rendered=[NSMutableDictionary dictionary];
    for (NSString *name in @[@"descAttribuedText",@"timeAttribuedText",@"footnoteAttribuedText",@"contentAttribuedText",@"referenceAttribuedText"]) rendered[name]=XCAReadTextField(cell,name);
    facts[@"renderedFields"]=rendered;
    facts[@"freshForRun"]=@(XCAWorkflowCommentFresh([facts[@"timestamp"] doubleValue],self.startedAt,NSDate.date.timeIntervalSince1970));
    facts[@"rawClass"]=NSStringFromClass([raw class]); facts[@"cellClass"]=cell ? NSStringFromClass([cell class]) : @"unavailable";
    facts[@"noteContext"]=[XCANoteResolver.shared diagnosticsForNoteID:facts[@"noteID"] ?: @"" accountID:self.accountID];
    NSData *key=[NSJSONSerialization dataWithJSONObject:facts options:NSJSONWritingSortedKeys error:NULL];
    if (!key || [self.rowKeys containsObject:key] || self.rowKeys.count>=256) return;
    [self.rowKeys addObject:key]; self.batchRows++; self.lastRowAt=NSDate.date.timeIntervalSince1970;
    NSString *label=facts[@"classification"];
    if ([label isEqual:@"eligible"]) {
        self.eligibleRows++;
    } else if ([label isEqual:@"excluded"]) self.excludedRows++; else self.unknownRows++;
    NSDictionary *queueResult=[self.candidateQueue observeFacts:facts];
    [self event:@"workflow_candidate_queue_observed" detail:queueResult];
    if ([queueResult[@"disposition"] isEqual:@"capacity"]) { [self stopWithReason:@"本轮候选用户达到上限，请停止导出后重新开始"]; return; }
    [self event:@"workflow_comment_classified" detail:facts]; [self change:@"正在记录评论身份、语义文案和父评论引用"];
}
- (void)tick {
    if (![self active]) { if (self.enabled) [self stopWithReason:@"已离开前台或切换账号"]; return; }
    NSString *name=NSStringFromClass(XCATopController().class);
    if ([name hasPrefix:@"XCA"] || [name isEqual:@"UIAlertController"]) return;
    NSTimeInterval now=NSDate.date.timeIntervalSince1970;
    if (self.state==XCAReadWaiting) {
        if (![self.route isVisible]) { [self stopWithReason:@"已手动离开消息主页面"]; return; }
        if (XCAWorkflowHasPendingGeneration(self.generation,self.processedGeneration) && now>=self.nextEntryAt && !self.route.navigationController.transitionCoordinator) {
            self.state=XCAReadEntering; self.stateAt=now; self.lastRowAt=0;
            self.loadedGeneration=self.generation; self.batchRows=self.eligibleRows=self.excludedRows=self.unknownRows=0;
            [self.rowKeys removeAllObjects]; self.list=nil; self.listAnchor=nil; self.listNavigation=nil; [self change:@"正在通过原生入口打开评论和 @"];
            if (![self.route openComments]) { [self event:@"workflow_start_rejected" detail:@{@"reason":@"native_comment_route_call_failed",@"navigation":XCANavigationDiagnostics()}]; [self stopWithReason:@"原生评论入口调用失败"]; }
        }
        return;
    }
    if (self.state==XCAReadEntering) {
        UIViewController *list=XCAResolveVisibleCommentList();
        self.list=list; self.listNavigation=XCANavigationPushedListController(self.route,list);
        self.listAnchor=list ? XCANavigationStackAnchor(list,self.listNavigation) : nil;
        if ([self ownsList] && !self.listNavigation.transitionCoordinator) {
            self.state=XCAReadCollecting; self.stateAt=now;
            [self event:@"workflow_comment_list_bound" detail:XCANavigationPushedListDiagnostics(self.route,list)];
            [self change:@"评论列表已打开，等待原生数据完成加载"];
        } else if (now-self.stateAt>7) {
            [self event:@"workflow_start_rejected" detail:@{@"reason":@"comment_list_or_owned_stack_not_observed",@"navigation":XCANavigationPushedListDiagnostics(self.route,list)}];
            [self stopWithReason:@"评论列表未按预期打开，请导出日志"];
        }
        return;
    }
    if (self.state==XCAReadReturning) {
        UINavigationController *navigation=self.listNavigation ?: self.route.navigationController;
        if ([self.route isVisible] && !navigation.transitionCoordinator) {
            self.state=XCAReadWaiting; self.nextEntryAt=now+1;
            [self event:@"workflow_return_confirmed" detail:@{@"navigation":XCANavigationDiagnostics(),@"queuedDistinctUsers":@(self.candidateQueue.candidates.count)}];
            [self change:XCAWorkflowHasPendingGeneration(self.generation,self.processedGeneration) ? @"又有新通知，准备下一轮分析" : @"已返回消息页，本轮记录可导出"];
        } else if (now-self.stateAt>7) [self stopWithReason:@"返回消息页未完成，请导出日志"];
        return;
    }
    if (![self ownsList]) { [self stopWithReason:@"已手动切换页面，停止自动读取"]; return; }
    BOOL readComplete=self.batchRows && now-self.stateAt>=3 && now-self.lastRowAt>=1.2;
    if (!readComplete && now-self.stateAt<12) return;
    if (self.executionStep && self.executionStep()) { [self change:@"正在验证原生关注和发送结果"]; return; }
    NSArray *candidates=self.candidateQueue.candidates;
    NSDictionary *executionResult=[XCARuntime.shared.analysisScenario isEqual:@"single_native_verification"] ? XCASingleVerification.sharedVerification.diagnostics : @{};
    BOOL performed=[executionResult[@"followSubmitted"] boolValue] || [executionResult[@"cardSubmitted"] boolValue] || [executionResult[@"textSubmitted"] boolValue];
    NSMutableArray *identities=[NSMutableArray array];
    for (NSDictionary *facts in candidates) [identities addObject:@{@"accountID":self.accountID,@"userID":facts[@"userID"],@"commentID":facts[@"commentID"],@"noteID":facts[@"noteID"],@"timestamp":facts[@"timestamp"]}];
    self.lastSummary=@{@"observations":@(self.batchRows),@"eligible":@(self.eligibleRows),@"queuedDistinctUsers":@(identities.count),@"candidates":identities,
        @"queueScope":@"current_analysis_run",@"sameUserPolicy":@"newest_eligible_comment_across_owned_notes",@"requestedFollowPolicy":@"already_followed_or_follow_failure_skips_all_private_messages",@"followPolicyExecuted":executionResult[@"attemptConsumed"] ?: @NO,@"excluded":@(self.excludedRows),@"unknown":@(self.unknownRows),@"generation":@(self.loadedGeneration),@"performedFollowOrSend":@(performed),@"executionVerification":executionResult};
    [self event:@"workflow_analysis_batch_completed" detail:self.lastSummary];
    if (readComplete || self.retry++>=1) self.processedGeneration=XCAWorkflowCommitGeneration(self.processedGeneration,self.loadedGeneration,self.generation);
    UINavigationController *navigation=self.listNavigation ?: self.route.navigationController;
    if (navigation.transitionCoordinator) return;
    self.state=XCAReadReturning; self.stateAt=now; [self change:@"读取完成，正在返回消息页"];
    if (![self ownsList] || navigation.topViewController != self.listAnchor) { [self stopWithReason:@"当前列表不是本轮打开的评论页"]; return; }
    [self event:@"workflow_return_requested" detail:XCANavigationPushedListDiagnostics(self.route,self.list)];
    UIViewController *popped=[navigation popViewControllerAnimated:YES];
    if (popped != self.listAnchor) [self stopWithReason:@"原生返回未弹出本轮评论页，请导出日志"];
}
- (void)observeAckMessage:(id)message success:(BOOL)success error:(id)error serverID:(NSString *)serverID { (void)message; (void)success; (void)error; (void)serverID; }
@end
