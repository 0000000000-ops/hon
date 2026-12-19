#import "XKProspect.h"
#import "XKCommon.h"
#import "XKBlock.h"
#import "XCANativeActions.h"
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

/// 带一个参数的轻量调用（XKPCall0 是无参版）
static id XKPCall1(id object, NSString *name, id arg) {
    if (!object || ![object respondsToSelector:NSSelectorFromString(name)]) return nil;
    @try { return ((id (*)(id, SEL, id))objc_msgSend)(object, NSSelectorFromString(name), arg); }
    @catch (__unused NSException *exception) { return nil; }
}

/// 宽松 userID 读取：兼容 userId / userid / user_id 三种字段。
/// 关键：新版小红书评论者 userID 是 29 位（如 aa5760adf7a420cac2558786f565a），
/// 项目里 V36 的 NCPID 硬卡 24 位，所以这里绝不能再做长度校验。
static NSString *XKPUserID(id object) {
    return XKPStr(object, @"userId", 128) ?: XKPStr(object, @"userid", 128) ?: XKPStr(object, @"user_id", 128);
}

/// 安全的 method 编码比对：method 存在且编码非空且完全相等才返回 YES。
static BOOL XKPMethodABI(Method method, const char *expected) {
    if (!method) return NO;
    const char *enc = method_getTypeEncoding(method);
    return enc && strcmp(enc, expected) == 0;
}

/// 直接调原生发送，绕过 XCANativeActions 的 validateChat/chatAccounts 绑定表
/// （那套假设 24 位 ID，且需要先把 chat 注册进它自己的表）。
static id XKPSendText(NSString *text, id chat, NSError **error) {
    id sender = XKPCall0((id)NSClassFromString(@"XYPMMessageSendManager"), @"sharedManager");
    SEL sel = NSSelectorFromString(@"sendTextMessageWithText:chatUserModel:");
    Method m = sender ? class_getInstanceMethod(object_getClass(sender), sel) : NULL;
    const char *enc = m ? method_getTypeEncoding(m) : NULL;
    if (!enc || strcmp(enc, "@32@0:8@16@24") != 0) {
        if (error) *error = [NSError errorWithDomain:@"XKProspect" code:2
            userInfo:@{NSLocalizedDescriptionKey:@"native-sender-abi-mismatch"}];
        return nil;
    }
    return ((id (*)(id, SEL, id, id))objc_msgSend)(sender, sel, text, chat);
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
                            @"sampleCid", @"sampleNick", @"stage", @"evReason", @"main", @"active", @"nowAccount",
                            @"users", @"secondary", @"chatReady", @"matched"]) {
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
- (id)daq_prepareChatLoose:(NSString *)userID account:(NSString *)account error:(NSString **)reasonOut;
- (id)daq_buildChatFromUser:(id)user userID:(NSString *)userID account:(NSString *)account;
- (BOOL)daq_chatValid:(id)chat userID:(NSString *)userID;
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

/// 宽松校验 chat：只认类 + userId 字符串相等 + 非群聊，不卡 24 位。
- (BOOL)daq_chatValid:(id)chat userID:(NSString *)userID {
    if (![chat isKindOfClass:NSClassFromString(@"XYPMMessageChatUserModel")]) return NO;
    if (![[XKPUserID(chat) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] isEqualToString:userID]) return NO;
    BOOL known = NO;
    BOOL group = NO;
    Method m = chat ? class_getInstanceMethod(object_getClass(chat), NSSelectorFromString(@"isGroup")) : NULL;
    if (XKPMethodABI(m, "B16@0:8")) {
        group = ((BOOL (*)(id, SEL))objc_msgSend)(chat, NSSelectorFromString(@"isGroup"));
        known = YES;
    }
    return known && !group;
}

/// 在原生缓存里找现成会话，并用宽松 ID 校验（支持 29 位），返回发送要的 chatUserModel。
/// 与 XCANativeActions.nativeChatForUserID 相同的两条来源，但不做 24 位硬校验。
- (id)daq_prepareChatLoose:(NSString *)userID account:(NSString *)account error:(NSString **)reasonOut {
    // 来源1：XYPMMessageChatModel -> asUserModel
    id chat = XKPCall1((id)NSClassFromString(@"XYPMMessageDataBaseManager"), @"chatWithChatUserId:", userID);
    NSString *owner = XKPStr(chat, @"ownerUserId", 128);
    if ([chat isKindOfClass:NSClassFromString(@"XYPMMessageChatModel")] &&
        [[XKPUserID(chat) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] isEqualToString:userID] &&
        (!owner.length || [owner isEqualToString:account])) {
        id wrapper = XKPCall0(chat, @"asUserModel");
        if ([self daq_chatValid:wrapper userID:userID]) return wrapper;
    }
    // 来源2：XYPMUserDataManager.userWithId: -> 构造 XYPMMessageChatUserModel
    id nativeUser = XKPCall1((id)NSClassFromString(@"XYPMUserDataManager"), @"userWithId:", userID);
    if ([nativeUser isKindOfClass:NSClassFromString(@"XYPMMessageUserModel")] &&
        [[XKPUserID(nativeUser) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] isEqualToString:userID]) {
        Class cls = NSClassFromString(@"XYPMMessageChatUserModel");
        id allocated = cls ? [cls alloc] : nil;
        id wrapper = XKPCall1(allocated, @"initWithUserModel:", nativeUser);
        if ([self daq_chatValid:wrapper userID:userID]) return wrapper;
    }
    if (reasonOut) *reasonOut = @"no-cached-chat";
    return nil;
}

/// 从拉取到的 XYPMMessageUserModel 直接构造会话（V36 已真机验证的 ABI 与顺序），
/// 但用宽松 ID：不卡 24 位。返回发送要的 chatUserModel（asUserModel）。
- (id)daq_buildChatFromUser:(id)user userID:(NSString *)userID account:(NSString *)account {
    if (![user isKindOfClass:NSClassFromString(@"XYPMMessageUserModel")]) return nil;
    NSString *nativeID = XKPStr(user, @"user_id", 128) ?: XKPStr(user, @"userId", 128);
    if (![[nativeID stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] isEqualToString:userID]) return nil;

    Class cls = NSClassFromString(@"XYPMMessageChatModel");
    id allocated = cls ? [cls alloc] : nil;
    Method initM = allocated ? class_getInstanceMethod(object_getClass(allocated), @selector(init)) : NULL;
    // 逐个校验 setter 的 ABI（V36 抓包确认为 v24@0:8@16）
    Method setID = allocated ? class_getInstanceMethod(object_getClass(allocated), NSSelectorFromString(@"setChat_id:")) : NULL;
    Method setUpd = allocated ? class_getInstanceMethod(object_getClass(allocated), NSSelectorFromString(@"updateWithUserModel:")) : NULL;
    Method setOwner = allocated ? class_getInstanceMethod(object_getClass(allocated), NSSelectorFromString(@"setOwnerUserId:")) : NULL;
    BOOL abiOK = initM && XKPMethodABI(setID, "v24@0:8@16") &&
        XKPMethodABI(setUpd, "v24@0:8@16") && XKPMethodABI(setOwner, "v24@0:8@16");
    if (!abiOK) {
        XKPLog(@"build-chat-abi-mismatch", @{@"userId":userID});
        return nil;
    }
    @try {
        id chat = ((id (*)(id, SEL))objc_msgSend)(allocated, @selector(init));
        ((void (*)(id, SEL, id))objc_msgSend)(chat, NSSelectorFromString(@"setChat_id:"), nativeID);
        ((void (*)(id, SEL, id))objc_msgSend)(chat, NSSelectorFromString(@"updateWithUserModel:"), user);
        ((void (*)(id, SEL, id))objc_msgSend)(chat, NSSelectorFromString(@"setOwnerUserId:"), account);
        id wrapper = XKPCall0(chat, @"asUserModel");
        if ([self daq_chatValid:wrapper userID:userID]) {
            XKPLog(@"build-chat-ok", @{@"userId":userID});
            return wrapper;
        }
    } @catch (NSException *exception) {
        XKPLog(@"build-chat-throw", @{@"userId":userID, @"error":exception.reason ?: @""});
    }
    return nil;
}

/// 私信全流程（主线程发起 + 后台等结果）：
/// 1) 优先用原生缓存里的 chat（宽松校验，支持 29 位 ID）
/// 2) 缓存没有则用 fetchUserInfoWithUserIds:completionBlock: 主动拉用户，回调后重试
/// 3) 直接调原生 sendTextMessageWithText:chatUserModel:，绕过 V36 的 24 位硬校验
- (BOOL)daq_sendText:(NSString *)text toUserID:(NSString *)userID {
    NSString *accountID = XKPAccountID();
    if (!accountID.length || !userID.length) return NO;

    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    __block BOOL sent = NO;

    // 所有路径（缓存命中 / 拉取回调 / 异常 / 超时）都只通过 finish 收口一次。
    // finish 必须在主线程调用：原生发送要求前台主线程。
    __block BOOL finished = NO;
    void (^finish)(id chat, NSString *reason) = ^(id chat, NSString *reason) {
        if (finished) return;
        finished = YES;
        if (!chat) {
            XKPLog(@"chat-prepare-failed", @{@"userId":userID, @"error":reason ?: @"no-chat",
                @"main":@(NSThread.isMainThread), @"active":@(self.daq_active),
                @"nowAccount":XKPAccountID() ?: @""});
        } else {
            NSError *sendError = nil;
            id message = XKPSendText(text, chat, &sendError);
            sent = message != nil && !sendError;
            if (!sent) XKPLog(@"send-failed", @{@"userId":userID, @"error":sendError.localizedDescription ?: @"nil-message"});
            else XKPLog(@"send-ok", @{@"userId":userID});
        }
        dispatch_semaphore_signal(semaphore);
    };

    dispatch_async(dispatch_get_main_queue(), ^{
        id chat = [self daq_prepareChatLoose:userID account:accountID error:NULL];
        if (chat) { finish(chat, nil); return; }

        // 缓存没有 -> 用带回调的接口主动拉用户，回调里再查一次缓存
        id network = XKPCall0((id)NSClassFromString(@"XYPMMessageNetworkManager"), @"sharedManager");
        SEL sel = NSSelectorFromString(@"fetchUserInfoWithUserIds:completionBlock:");
        Method m = network ? class_getInstanceMethod(object_getClass(network), sel) : NULL;
        const char *enc = m ? method_getTypeEncoding(m) : NULL;
        if (!enc || strcmp(enc, "v32@0:8@16@?24") != 0) {
            XKPLog(@"fetch-user-abi-mismatch", @{@"userId":userID,
                @"encoding":enc ? [NSString stringWithUTF8String:enc] : @"(nil)"});
            finish(nil, @"fetch-user-abi-mismatch");
            return;
        }
        void (^cb)(NSArray *, NSArray *, NSError *) = ^(NSArray *users, NSArray *secondary, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                // 先从缓存找；找不到就从拉到的 user model 直接构造
                id fresh = [self daq_prepareChatLoose:userID account:accountID error:NULL];
                NSUInteger matched = 0;
                if (!fresh) {
                    for (NSArray *list in @[users ?: @[], secondary ?: @[]]) {
                        for (id u in list) {
                            if (![u isKindOfClass:NSClassFromString(@"XYPMMessageUserModel")]) continue;
                            NSString *uid = XKPStr(u, @"userId", 128) ?: XKPStr(u, @"user_id", 128);
                            if (![[uid stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] isEqualToString:userID]) continue;
                            matched += 1;
                            fresh = [self daq_buildChatFromUser:u userID:userID account:accountID];
                            if (fresh) break;
                        }
                        if (fresh) break;
                    }
                }
                XKPLog(@"fetch-user-callback", @{@"userId":userID,
                    @"users":@(users.count), @"secondary":@(secondary.count), @"matched":@(matched),
                    @"error":error.localizedDescription ?: @"", @"chatReady":@(fresh != nil)});
                if (fresh) finish(fresh, nil);
                else finish(nil, error.localizedDescription ?: @"fetch-no-chat");
            });
        };
        @try {
            ((void (*)(id, SEL, id, id))objc_msgSend)(network, sel, @[userID], cb);
        } @catch (NSException *exception) {
            XKPLog(@"fetch-user-throw", @{@"userId":userID, @"error":exception.reason ?: @""});
            finish(nil, @"fetch-user-throw");
        }
    });

    long waited = dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15 * NSEC_PER_SEC)));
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
