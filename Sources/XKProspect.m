#import "XKProspect.h"
#import "XKCommon.h"
#import "XKBlock.h"
#import "XCANativeActions.h"
#import "XCANativeChatPreparationV36.h"
#import "XKNetHarvest.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <ctype.h>

#pragma mark - 只追加的桥接声明（不修改 XKBlock.h / XCANativeActions.h）

@interface XKBlock (XKProspectBridge)
/// XKBlock.m:565 已有实现：红书号 -> 搜索页 onebox 用户卡 -> 24 位 userId
- (NSString *)oneboxUserIdForKeyword:(NSString *)keyword nick:(NSString **)nickOut;
@end

#pragma mark - 小工具：与 XCA / XK 的字段读取保持同样的宽松风格

/// 与 XCARuntime 的 XCAObj0 一致：字段就是 model 的 getter selector；
/// 只有对象不响应该 getter 时才退回字典取值，兼容纯 NSDictionary 响应。
static id XKPGet(id object, NSString *key) {
    if (!object) return nil;
    @try {
        SEL getter = NSSelectorFromString(key);
        if ([object respondsToSelector:getter]) {
            return ((id (*)(id, SEL))objc_msgSend)(object, getter);
        }
        if ([object respondsToSelector:NSSelectorFromString(@"objectForKey:")]) {
            return [object objectForKey:key];
        }
    } @catch (__unused NSException *exception) { return nil; }
    return nil;
}

static id XKPCall0(id object, NSString *selectorName) {
    if (!object || ![object respondsToSelector:NSSelectorFromString(selectorName)]) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(selectorName)); }
    @catch (__unused NSException *exception) { return nil; }
}

static NSString *XKPStr(id object, NSString *key, NSUInteger limit) {
    id value = XKPGet(object, key);
    if ([value isKindOfClass:NSString.class]) {
        NSString *text = (NSString *)value;
        return text.length > limit ? [text substringToIndex:limit] : text;
    }
    if ([value isKindOfClass:NSNumber.class]) return [(NSNumber *)value stringValue];
    return nil;
}

static NSString *XKPAccountID(void) {
    Class cls = NSClassFromString(@"XYSessionManager");
    id manager = nil;
    if (cls && [cls respondsToSelector:NSSelectorFromString(@"sharedManager")]) {
        @try { manager = ((id (*)(id, SEL))objc_msgSend)(cls, NSSelectorFromString(@"sharedManager")); }
        @catch (__unused NSException *exception) { return nil; }
    }
    return XKPStr(XKPCall0(manager, @"user"), @"userId", 128);
}

static BOOL XKPIsUserId(NSString *value) {
    if (value.length != 24) return NO;
    const char *chars = value.UTF8String;
    for (NSUInteger i = 0; i < 24; i++) if (!isxdigit((unsigned char)chars[i])) return NO;
    return YES;
}

static NSString *XKPProspectPath(NSString *name) {
    return [[XKDocumentsDir() stringByAppendingPathComponent:@"XHSKit"] stringByAppendingPathComponent:name];
}

static BOOL XKPFileExists(NSString *name) {
    return [NSFileManager.defaultManager fileExistsAtPath:XKPProspectPath(name)];
}

static NSString *XKPRead(NSString *name) {
    return [NSString stringWithContentsOfFile:XKPProspectPath(name) encoding:NSUTF8StringEncoding error:nil] ?: @"";
}

/// UI 面板进度回调（纯追加，不改原有日志落盘逻辑）
static void (^gXKPProgressLine)(NSString *line) = nil;
static NSMutableArray<NSString *> *gXKPLogBuffer = nil;
static NSUInteger const gXKPLogBufferMax = 200;

static NSArray<NSString *> *XKPLogBufferSnapshot(void) {
    @synchronized (gXKPLogBuffer) { return gXKPLogBuffer ? [gXKPLogBuffer copy] : @[]; }
}

static void XKPLog(NSString *step, NSDictionary *detail) {
    NSMutableDictionary *event = [detail mutableCopy] ?: [NSMutableDictionary dictionary];
    event[@"tag"] = @"prospect";
    event[@"step"] = step;
    XKLogEvent(event);

    // 给面板展示的一行短文本：只挑关键字段，避免把整包日志塞进 UI
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (NSString *key in @[@"userId", @"key", @"nick", @"noteId", @"ownerId", @"followed", @"sent", @"reason", @"error",
                            @"count", @"queued", @"processed", @"hits", @"cardClass", @"modelClass", @"classes", @"note", @"targets",
                            @"coverage", @"delegateHooked", @"candidates", @"path", @"rawCount", @"validCount",
                            @"added", @"bytes", @"totalInBatch", @"installed", @"abiBad", @"inherited", @"missing", @"r", @"n",
                            @"batch", @"rejUid", @"rejSelf", @"rejDup", @"account", @"sampleUid",
                            @"sampleCid", @"sampleNick"]) {
        id value = event[key];
        if (value && ![value isKindOfClass:NSNull.class]) [parts addObject:[NSString stringWithFormat:@"%@=%@", key, value]];
    }
    NSString *line = [NSString stringWithFormat:@"[%@] %@", step, [parts componentsJoinedByString:@" "]];

    // 常驻缓冲：即使面板关了也继续记，重开时能回填历史
    if (!gXKPLogBuffer) gXKPLogBuffer = [NSMutableArray array];
    @synchronized (gXKPLogBuffer) {
        [gXKPLogBuffer addObject:line];
        while (gXKPLogBuffer.count > gXKPLogBufferMax) [gXKPLogBuffer removeObjectAtIndex:0];
    }

    void (^callback)(NSString *) = gXKPProgressLine;
    if (callback) dispatch_async(dispatch_get_main_queue(), ^{ callback(line); });
}

@interface XKProspect ()
@property(nonatomic) BOOL daq_active;
@property(nonatomic) BOOL daq_arm;
@property(nonatomic) BOOL daq_allowUnknownOwner;
@property(nonatomic) BOOL daq_draining;
@property(nonatomic) NSUInteger daq_processed;
@property(nonatomic) NSUInteger daq_limit;
@property(nonatomic) NSTimeInterval daq_pause;
@property(nonatomic, copy) NSString *daq_message;
@property(nonatomic, strong) NSMutableSet<NSString *> *daq_targets;
@property(nonatomic, strong) NSMutableArray<NSString *> *daq_targetKeys;
@property(nonatomic, strong) NSMutableSet<NSString *> *daq_seenComments;
@property(nonatomic, strong) NSMutableArray<NSDictionary *> *daq_queue;
@property(nonatomic, strong) dispatch_queue_t daq_workQueue;
- (void)daq_collectFromCard:(id)card model:(id)model;
- (void)daq_resolveTargets;
- (void)daq_installHook;
- (void)daq_startDraining;
- (BOOL)daq_follow:(NSString *)userID;
- (BOOL)daq_sendText:(NSString *)text toUserID:(NSString *)userID;
@end

#pragma mark - Comment card hook

/// 与 XCARuntime 的 ModernCommentCardStateModel.setDataModel: hook 共用同一 selector。
/// 保存 method 原有 IMP 并优先调用，因此两个 hook 可以串成链，互不覆盖。
static void (*gXKPOriginalSetDataModel)(id, SEL, id) = NULL;
static NSUInteger gXKPHookHitCount = 0;
static NSTimeInterval gXKPLastProbeTime = 0;

static void XKPSetDataModel(id self, SEL selector, id model) {
    if (gXKPOriginalSetDataModel) gXKPOriginalSetDataModel(self, selector, model);
    XKProspect *prospect = [XKProspect shared];
    if (!prospect.daq_active) return;

    // 诊断：确认 hook 是否真的被触发。前 5 次必打，之后每 2 秒一条，避免刷屏。
    gXKPHookHitCount += 1;
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    if (gXKPHookHitCount <= 5 || now - gXKPLastProbeTime > 2.0) {
        gXKPLastProbeTime = now;
        XKPLog(@"hook-hit", @{@"hits":@(gXKPHookHitCount),
                              @"cardClass":NSStringFromClass([self class]) ?: @"?",
                              @"modelClass":model ? NSStringFromClass([model class]) : @"nil"});
    }
    @try { [prospect daq_collectFromCard:self model:model]; }
    @catch (NSException *exception) { XKPLog(@"collect-throw", @{@"error":exception.reason ?: @"unknown"}); }
}

#pragma mark - XKProspect

@implementation XKProspect

+ (instancetype)shared {
    static XKProspect *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [[self alloc] init]; });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    _daq_targets = [NSMutableSet set];
    _daq_targetKeys = [NSMutableArray array];
    _daq_seenComments = [NSMutableSet set];
    _daq_queue = [NSMutableArray array];
    _daq_workQueue = dispatch_queue_create("com.xhskit.prospect", DISPATCH_QUEUE_SERIAL);
    _daq_limit = 30;
    _daq_pause = 12.0;
    return self;
}

#pragma mark 配置与启动

- (void)installIfConfigured {
    if (self.daq_active) return;
    if (!XKPFileExists(@"prospect.txt")) return;   // 没有目标列表就完全静默

    self.daq_arm = XKPFileExists(@"prospect.arm");
    self.daq_allowUnknownOwner = XKPFileExists(@"prospect_allow_unknown_owner");
    NSString *message = [XKPRead(@"prospect_msg.txt") stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    self.daq_message = message.length ? message : nil;

    NSString *limitText = [XKPRead(@"prospect_limit.txt") stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSUInteger parsedLimit = limitText.length ? (NSUInteger)[limitText integerValue] : 0;
    if (parsedLimit > 0) self.daq_limit = MIN(parsedLimit, 200);

    NSString *pauseText = [XKPRead(@"prospect_pause.txt") stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    double parsedPause = pauseText.length ? [pauseText doubleValue] : 0;
    if (parsedPause >= 2.0) self.daq_pause = MIN(parsedPause, 300.0);

    self.daq_active = YES;
    XKPLog(@"start", @{@"armed":@(self.daq_arm), @"limit":@(self.daq_limit),
                       @"pause":@(self.daq_pause), @"messageSet":@(self.daq_message.length > 0),
                       @"allowUnknownOwner":@(self.daq_allowUnknownOwner)});

    __weak XKProspect *weakSelf = self;
    dispatch_async(self.daq_workQueue, ^{ [weakSelf daq_resolveTargets]; });
    dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf daq_installHook]; });
}

#pragma mark UI 面板启动

- (void)startWithTargets:(NSArray<NSString *> *)targets
                 message:(NSString *)message
                   limit:(NSUInteger)limit
                   pause:(NSTimeInterval)pause
                   armed:(BOOL)armed {
    // 先停掉上一轮，避免两条 drain 链并存
    [self stop];

    // 用内存参数覆盖配置文件的那套读取；不写任何文件，不改现有启动逻辑
    self.daq_arm = armed;
    self.daq_message = message.length ? message : nil;
    if (limit > 0) self.daq_limit = MIN(limit, 200);
    if (pause >= 2.0) self.daq_pause = MIN(pause, 300.0);

    @synchronized (self) {
        [self.daq_targetKeys removeAllObjects];
        [self.daq_targets removeAllObjects];
        [self.daq_seenComments removeAllObjects];
        [self.daq_queue removeAllObjects];
        self.daq_processed = 0;
        [self.daq_targetKeys addObjectsFromArray:targets ?: @[]];
    }

    self.daq_active = YES;
    XKPLog(@"start", @{@"armed":@(armed), @"limit":@(self.daq_limit), @"pause":@(self.daq_pause),
                       @"messageSet":@(message.length > 0), @"targets":@(targets.count),
                       @"source":@"ui-sheet"});

    // 启动任务时确保内置抓包已安装（纯后台抓评论，不依赖页面渲染）
    [[XKNetHarvest shared] install];

    __weak XKProspect *weakSelf = self;
    dispatch_async(self.daq_workQueue, ^{
        [weakSelf daq_resolveTargets];
        [weakSelf daq_startDraining];
    });
    dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf daq_installHook]; });
}

- (void)stop {
    self.daq_active = NO;
    XKPLog(@"stopped", @{@"processed":@(self.daq_processed), @"queued":@(self.daq_queue.count)});
}

- (void)setProgressLineCallback:(void (^)(NSString *))callback {
    gXKPProgressLine = [callback copy];
}

- (NSArray<NSString *> *)recentLogLines {
    return XKPLogBufferSnapshot();
}

+ (void)harvestLog:(NSString *)step detail:(NSDictionary *)detail {
    XKPLog(step, detail ?: @{});
}

#pragma mark 网络层抓包旁路入队

- (void)ingestNetworkComments:(NSArray<NSDictionary *> *)comments noteID:(NSString *)noteID {
    NSUInteger batch = comments.count;
    if (!self.daq_active) {
        XKPLog(@"ingest-skip", @{@"reason":@"not-active", @"batch":@(batch)});
        return;
    }
    if (!batch) return;
    NSString *accountID = XKPAccountID();
    __block NSUInteger rejectUserId = 0, rejectSelf = 0, rejectDup = 0;
    NSUInteger added = 0;
    @synchronized (self) {
        for (NSDictionary *row in comments) {
            NSString *userID = row[@"userID"] ?: @"";
            NSString *commentID = row[@"commentID"] ?: @"";
            NSString *rowNote = row[@"noteID"] ?: noteID ?: @"";
            // 放宽：不再强求 24 位 hex，只要非空且看起来像 id（>=8 位字母数字）就收
            BOOL looksLikeID = userID.length >= 8;
            if (!looksLikeID || !commentID.length) { rejectUserId += 1; continue; }
            if ([userID isEqualToString:accountID]) { rejectSelf += 1; continue; }
            if ([self.daq_seenComments containsObject:commentID]) { rejectDup += 1; continue; }
            [self.daq_seenComments addObject:commentID];
            [self.daq_queue addObject:@{@"userID":userID, @"commentID":commentID, @"noteID":rowNote,
                                        @"ownerID":row[@"ownerID"] ?: @"", @"nickname":row[@"nickname"] ?: @"",
                                        @"source":@"network"}];
            added += 1;
        }
    }
    // 每条入队尝试都打一条诊断（带样本），不管成功失败
    NSDictionary *sample = comments.firstObject ?: @{};
    XKPLog(@"ingest-result", @{@"batch":@(batch), @"added":@(added),
        @"rejUid":@(rejectUserId), @"rejSelf":@(rejectSelf), @"rejDup":@(rejectDup),
        @"account":accountID ?: @"", @"sampleUid":[sample[@"userID"] ?: @"" stringByAppendingFormat:@"/%@", sample[@"commentID"] ?: @""]});
    if (added) {
        XKPLog(@"network-ingested", @{@"added":@(added), @"queued":@(self.daq_queue.count)});
        [self daq_startDraining];
    }
}

- (void)addTargets:(NSArray<NSString *> *)targets {
    @synchronized (self) {
        for (NSString *raw in targets) {
            NSString *key = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (key.length && ![self.daq_targetKeys containsObject:key]) [self.daq_targetKeys addObject:key];
        }
    }
}

- (NSDictionary *)diagnostics {
    @synchronized (self) {
        return @{ @"active":@(self.daq_active), @"armed":@(self.daq_arm),
                  @"targetKeys":self.daq_targetKeys.copy, @"resolvedUserIDs":self.daq_targets.copy,
                  @"queued":@(self.daq_queue.count), @"processed":@(self.daq_processed),
                  @"limit":@(self.daq_limit), @"pause":@(self.daq_pause),
                  @"messageSet":@(self.daq_message.length > 0),
                  @"harvest":[XKNetHarvest.shared diagnostics] };
    }
}

#pragma mark 红书号 -> userId

- (void)daq_resolveTargets {
    NSArray *keys = nil;
    @synchronized (self) { keys = self.daq_targetKeys.copy; }
    if (!keys.count) {
        NSString *raw = XKPRead(@"prospect.txt");
        NSMutableArray *parsed = [NSMutableArray array];
        for (NSString *line in [raw componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
            NSString *key = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            if (key.length && ![key hasPrefix:@"#"] && ![parsed containsObject:key]) [parsed addObject:key];
        }
        @synchronized (self) { [self.daq_targetKeys addObjectsFromArray:parsed]; }
        keys = parsed;
    }

    for (NSString *key in keys) {
        if (!self.daq_active) return;
        NSString *userID = nil;
        NSString *nick = nil;
        if (XKPIsUserId(key)) {
            userID = key;
        } else {
            // XKBlock 的 onebox 就是 README 里精准定位 yyy866 / 1102711160 的那条链路
            @try { userID = [[XKBlock shared] oneboxUserIdForKeyword:key nick:&nick]; }
            @catch (NSException *exception) { XKPLog(@"resolve-throw", @{@"key":key, @"error":exception.reason ?: @""}); }
            [NSThread sleepForTimeInterval:1.0];
        }
        if (XKPIsUserId(userID)) {
            @synchronized (self) { [self.daq_targets addObject:userID]; }
            XKPLog(@"target-resolved", @{@"key":key, @"userId":userID, @"nick":nick ?: @""});
        } else {
            XKPLog(@"target-failed", @{@"key":key, @"reason":userID.length ? @"not-a-userid" : @"no-onebox"});
        }
    }
    XKPLog(@"targets-ready", @{@"count":@(self.daq_targets.count)});
}

#pragma mark Hook 安装

- (void)daq_installHook {
    // 诊断：把候选类是否存在的调查结果打到日志，方便定位版本不匹配
    NSArray *candidates = @[
        @"_TtC12XYNoteModule27ModernCommentCardStateModel",
        @"ModernCommentCardStateModel",
        @"XYPFCommentViewController",
        @"XYPHNoteComment",
        @"XYCommentListResponse",
        @"_TtC12XYNoteModels21XYCommentListResponse"
    ];
    NSMutableArray<NSString *> *present = [NSMutableArray array];
    for (NSString *name in candidates) {
        Class c = NSClassFromString(name);
        [present addObject:[NSString stringWithFormat:@"%@=%@", name, c ? @"YES" : @"no"]];
    }
    XKPLog(@"hook-probe", @{@"classes":[present componentsJoinedByString:@" | "]});

    Class cls = NSClassFromString(@"_TtC12XYNoteModule27ModernCommentCardStateModel");
    SEL selector = NSSelectorFromString(@"setDataModel:");
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    if (!method) {
        XKPLog(@"hook-missing", @{@"class":@"_TtC12XYNoteModule27ModernCommentCardStateModel",
                                  @"selector":@"setDataModel:", @"note":@"版本不匹配，需要重新抓包适配"});
        return;
    }
    if (gXKPOriginalSetDataModel) {
        XKPLog(@"hook-already", @{@"note":@"hook 已安装，跳过"});
        return;
    }
    gXKPOriginalSetDataModel = (void (*)(id, SEL, id))method_getImplementation(method);
    method_setImplementation(method, (IMP)XKPSetDataModel);
    XKPLog(@"hook-installed", @{@"class":NSStringFromClass(cls), @"selector":@"setDataModel:"});
}

#pragma mark 评论区采集

- (void)daq_collectFromCard:(id)card model:(id)model {
    if (![NSThread isMainThread]) { XKPLog(@"collect-skip", @{@"reason":@"not-main-thread"}); return; }
    if (!self.daq_active) { XKPLog(@"collect-skip", @{@"reason":@"not-active"}); return; }
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
        XKPLog(@"collect-skip", @{@"reason":@"background"}); return;
    }

    id dataModel = XKPCall0(model, @"dataModel") ?: model;
    id subject = XKPCall0(dataModel, @"subjectInfo");
    NSString *noteID = XKPStr(card, @"noteId", 192) ?: XKPStr(subject, @"noteId", 192);
    NSString *ownerID = XKPStr(card, @"noteAuthorId", 128) ?: XKPStr(subject, @"authorId", 128) ?: XKPStr(subject, @"noteUserId", 128);

    id comment = XKPCall0(model, @"comment") ?: model;
    id user = XKPCall0(comment, @"user");
    NSString *userID = XKPStr(user, @"userid", 128) ?: XKPStr(user, @"userId", 128);
    NSString *commentID = XKPStr(comment, @"commentId", 192);
    NSString *nickname = XKPStr(user, @"nickname", 256) ?: @"";
    NSString *accountID = XKPAccountID();

    // 诊断：每个卡片把抓到的字段打出来（前 5 张必打，之后每 2 秒一条）
    static NSUInteger probeCount = 0;
    static NSTimeInterval lastProbe = 0;
    probeCount += 1;
    NSTimeInterval probeNow = NSDate.date.timeIntervalSince1970;
    if (probeCount <= 5 || probeNow - lastProbe > 2.0) {
        lastProbe = probeNow;
        XKPLog(@"collect-probe", @{@"noteId":noteID ?: @"", @"ownerId":ownerID ?: @"",
                                   @"userId":userID ?: @"", @"commentId":commentID ?: @"",
                                   @"nick":nickname, @"account":accountID ?: @""});
    }

    // 放宽匹配：只要能抓到评论者 userId 就入队。ownerID 只作记录，不再强制等于目标博主。
    // 用户的使用方式是「打开目标博主的评论区 -> 抓里面所有评论者」。
    if (!userID.length || !commentID.length) {
        XKPLog(@"collect-drop", @{@"reason":@"no-user-or-comment-id", @"noteId":noteID ?: @""});
        return;
    }
    if (!XKPIsUserId(userID)) {
        XKPLog(@"collect-drop", @{@"reason":@"userid-not-24hex", @"userId":userID});
        return;
    }
    if ([userID isEqualToString:accountID]) {
        XKPLog(@"collect-drop", @{@"reason":@"is-self", @"userId":userID});
        return;
    }

    @synchronized (self) {
        if ([self.daq_seenComments containsObject:commentID]) return;
        [self.daq_seenComments addObject:commentID];
        [self.daq_queue addObject:@{@"userID":userID, @"commentID":commentID, @"noteID":noteID ?: @"",
                                    @"ownerID":ownerID ?: @"", @"nickname":nickname}];
    }
    XKPLog(@"candidate-queued", @{@"userId":userID, @"noteId":noteID ?: @"", @"ownerId":ownerID ?: @"",
                                  @"nick":nickname, @"queued":@(self.daq_queue.count)});
    [self daq_startDraining];
}

#pragma mark 串行执行：关注 -> 私信

- (void)daq_startDraining {
    if (self.daq_draining) return;
    self.daq_draining = YES;
    __weak XKProspect *weakSelf = self;
    dispatch_async(self.daq_workQueue, ^{
        XKProspect *self = weakSelf;
        if (!self) return;
        while (self.daq_active && !XKPFileExists(@"prospect.stop") &&
               self.daq_queue.count && self.daq_processed < self.daq_limit) {
            NSDictionary *item = nil;
            @synchronized (self) {
                if (self.daq_queue.count) {
                    item = self.daq_queue.firstObject;
                    [self.daq_queue removeObjectAtIndex:0];
                }
            }
            if (!item) break;

            NSString *userID = item[@"userID"];
            if (!self.daq_arm) {
                XKPLog(@"dry-run", @{@"userId":userID, @"noteId":item[@"noteID"] ?: @"",
                                     @"hint":@"确认无误后打开面板的真发开关再启动"});
            } else {
                // 关注与私信是两个独立动作：关注失败（已是粉丝/接口报错）也照常尝试发私信
                BOOL followed = [self daq_follow:userID];
                BOOL sent = NO;
                if (self.daq_message.length) sent = [self daq_sendText:self.daq_message toUserID:userID];
                XKPLog(@"item-done", @{@"userId":userID, @"followed":@(followed), @"sent":@(sent),
                                       @"messageSet":@(self.daq_message.length > 0)});
            }
            self.daq_processed += 1;
            if (self.daq_pause > 0) [NSThread sleepForTimeInterval:self.daq_pause];
        }
        self.daq_draining = NO;
        XKPLog(@"drain-finished", @{@"processed":@(self.daq_processed), @"queued":@(self.daq_queue.count),
                                    @"stopFile":@(XKPFileExists(@"prospect.stop"))});
    });
}

/// 与 XCANativeActions.m:328 相同的原生关注链路：XYUserFollowInteractor.followWithId:
/// 只做显式关注，不调用任何 toggle / 取消关注。
- (BOOL)daq_follow:(NSString *)userID {
    Class cls = NSClassFromString(@"XYUserFollowInteractor");
    if (!cls) return NO;
    id interactor = nil;
    @try { interactor = [[cls alloc] init]; }
    @catch (__unused NSException *exception) { return NO; }
    id service = XKPCall0(interactor, @"userService");
    if (!service) return NO;

    Method method = class_getInstanceMethod(cls, NSSelectorFromString(@"followWithId:"));
    const char *encoding = method ? method_getTypeEncoding(method) : NULL;
    if (!encoding || strcmp(encoding, "@24@0:8@16") != 0) {
        XKPLog(@"follow-abi-mismatch", @{@"userId":userID,
              @"encoding":encoding ? [NSString stringWithUTF8String:encoding] : @"(nil)"});
        return NO;
    }

    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    __block BOOL confirmed = NO;
    id signal = nil;
    @try {
        signal = ((id (*)(id, SEL, id))objc_msgSend)(interactor, NSSelectorFromString(@"followWithId:"), userID);
    } @catch (NSException *exception) {
        XKPLog(@"follow-throw", @{@"userId":userID, @"error":exception.reason ?: @""});
        return NO;
    }
    if (!signal) return NO;

    void (^next)(id) = ^(id value) {
        NSString *status = [value isKindOfClass:NSString.class] ? (NSString *)value :
            (XKPStr(value, @"fstatus", 32) ?: XKPStr(value, @"follow_status", 32));
        if ([status isEqualToString:@"follows"]) confirmed = YES;
    };
    void (^failure)(id) = ^(id error) {
        NSString *description = ([error respondsToSelector:NSSelectorFromString(@"localizedDescription")] ?
                                 [error valueForKey:@"localizedDescription"] : nil) ?: @"unknown";
        XKPLog(@"follow-error", @{@"userId":userID, @"error":description});
        dispatch_semaphore_signal(semaphore);
    };
    void (^completed)(void) = ^{ dispatch_semaphore_signal(semaphore); };
    @try {
        ((void (*)(id, SEL, id, id, id))objc_msgSend)(signal, NSSelectorFromString(@"subscribeNext:error:completed:"), next, failure, completed);
    } @catch (NSException *exception) {
        XKPLog(@"follow-subscribe-throw", @{@"userId":userID, @"error":exception.reason ?: @""});
        return NO;
    }
    long waited = dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(20 * NSEC_PER_SEC)));
    if (waited != 0) XKPLog(@"follow-timeout", @{@"userId":userID});
    return confirmed;
}

/// 用项目验证过的 XCANativeChatPreparationV36 准备会话（fetchUserInfoWithUserIds:completionBlock:），
/// 比 XCANativeActions 的盲目轮询可靠，能主动把用户拉进原生缓存。
- (BOOL)daq_sendText:(NSString *)text toUserID:(NSString *)userID {
    NSString *accountID = XKPAccountID();
    if (!accountID.length) return NO;

    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    __block BOOL sent = NO;
    __block NSString *failureReason = @"";
    __weak XKProspect *weakSelf = self;

    // contextValidator：账号没变、任务还活着
    // 必须显式写 ^BOOL —— 否则 && 表达式被推断成 int，跟 BOOL(^)(void) 不匹配
    BOOL (^validator)(void) = ^BOOL(void) {
        XKProspect *strong = weakSelf;
        return (BOOL)(strong != nil && strong.daq_active && [XKPAccountID() isEqualToString:accountID]);
    };

    dispatch_async(dispatch_get_main_queue(), ^{
        [[XCANativeChatPreparationV36 shared] prepareUserID:userID accountID:accountID
            contextValidator:validator
            completion:^(id chat, NSDictionary *evidence, NSError *error) {
                if (!chat) {
                    failureReason = error.localizedDescription ?: (evidence[@"reason"] ?: @"chat-prepare-failed");
                    XKPLog(@"chat-prepare-failed", @{@"userId":userID, @"error":failureReason});
                    dispatch_semaphore_signal(semaphore);
                    return;
                }
                NSError *sendError = nil;
                id message = [[XCANativeActions shared] sendText:text chat:chat error:&sendError];
                sent = message != nil && !sendError;
                if (!sent) XKPLog(@"send-failed", @{@"userId":userID, @"error":sendError.localizedDescription ?: @"nil-message"});
                else XKPLog(@"send-ok", @{@"userId":userID});
                dispatch_semaphore_signal(semaphore);
            }];
    });
    long waited = dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(18 * NSEC_PER_SEC)));
    if (waited != 0) XKPLog(@"send-timeout", @{@"userId":userID});
    return sent;
}

@end

#pragma mark - 自启动（不修改 Entry.m）

__attribute__((constructor)) static void XKProspectEntry(void) {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.xingin.discover"]) return;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [[XKProspect shared] installIfConfigured];
            // 内置网络抓包常驻安装：评论列表接口响应会旁路给 XKProspect
            [[XKNetHarvest shared] install];
        });
    }
}
