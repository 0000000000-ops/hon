#import "XKProfilePilot.h"
#import "XKCommon.h"
#import "XKProspect.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

#pragma mark - 小工具（宽松 objc 调用 + ABI 校验）

static id XKPCall0(id object, NSString *name) {
    if (!object || ![object respondsToSelector:NSSelectorFromString(name)]) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(name)); }
    @catch (__unused NSException *exception) { return nil; }
}

static id XKPCall1(id object, NSString *name, id arg) {
    if (!object || ![object respondsToSelector:NSSelectorFromString(name)]) return nil;
    @try { return ((id (*)(id, SEL, id))objc_msgSend)(object, NSSelectorFromString(name), arg); }
    @catch (__unused NSException *exception) { return nil; }
}

static NSString *XKPString(id object, NSString *key, NSUInteger limit) {
    if (!object) return nil;
    id value = nil;
    SEL getter = NSSelectorFromString(key);
    @try {
        if ([object respondsToSelector:getter]) value = ((id (*)(id, SEL))objc_msgSend)(object, getter);
        else if ([object respondsToSelector:NSSelectorFromString(@"objectForKey:")]) value = [object objectForKey:key];
    } @catch (__unused NSException *exception) { return nil; }
    if ([value isKindOfClass:NSString.class]) {
        NSString *text = (NSString *)value;
        return text.length > limit ? [text substringToIndex:limit] : text;
    }
    return nil;
}

/// 宽松 userID：兼容 userId / userid / user_id，且支持 29 位新 ID（不卡长度）。
static NSString *XKPUserID(id object) {
    return XKPString(object, @"userId", 128) ?: XKPString(object, @"userid", 128) ?: XKPString(object, @"user_id", 128);
}

static BOOL XKPMethodABI(Class cls, NSString *name, const char *expected) {
    if (!cls) return NO;
    Method m = class_getInstanceMethod(cls, NSSelectorFromString(name));
    if (!m) return NO;
    const char *enc = method_getTypeEncoding(m);
    return enc && strcmp(enc, expected) == 0;
}

static void XKPLogPilot(NSString *step, NSDictionary *detail) {
    NSMutableDictionary *event = [detail mutableCopy] ?: [NSMutableDictionary dictionary];
    event[@"tag"] = @"pilot";
    event[@"step"] = step;
    XKLogEvent(event);
    // 镜像一条 tag=prospect，让面板实时显示 + 导出可见（导出只挑 prospect/harvest/pilot）
    NSMutableDictionary *mirror = [detail mutableCopy] ?: [NSMutableDictionary dictionary];
    [XKProspect harvestLog:[NSString stringWithFormat:@"pilot-%@", step] detail:mirror];
}

#pragma mark - XKProfilePilot

@interface XKProfilePilot ()
@property(nonatomic) BOOL running;
@property(nonatomic, copy) NSString *text;
@property(nonatomic, copy) NSString *targetUserID;
@property(nonatomic, copy) void (^done)(BOOL sent, NSString *reason);
@property(nonatomic, weak) UIViewController *anchor;      // push 之前的可见页
@property(nonatomic, weak) UINavigationController *nav;   // 用来 push/pop 的导航栈
@property(nonatomic, weak) UIViewController *profileVC;   // 打开的主页
@property(nonatomic) NSUInteger profileAttempts;
@property(nonatomic) NSUInteger chatAttempts;
@property(nonatomic) BOOL finishedFlag;
// 前置声明：block 内先于定义调用
- (void)waitProfileThenChat;
- (void)waitChatThenSend;
- (BOOL)tryQuickSendFromProfile:(UIViewController *)profile;
@end

@implementation XKProfilePilot

+ (instancetype)shared {
    static XKProfilePilot *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [[self alloc] init]; });
    return instance;
}

/// 一次性收口：恢复页面 + 回调，所有失败/成功路径都走这里。
- (void)finishWithSent:(BOOL)sent reason:(NSString *)reason {
    if (self.finishedFlag) return;
    self.finishedFlag = YES;

    // 回到原页面：pop 到锚点（如果锚点还在栈里），否则 pop 一层
    UINavigationController *nav = self.nav;
    UIViewController *anchor = self.anchor;
    if (nav) {
        @try {
            if (anchor && [nav.viewControllers containsObject:anchor]) {
                [nav popToViewController:anchor animated:NO];
            } else {
                [nav popViewControllerAnimated:NO];
            }
        } @catch (__unused NSException *exception) { }
    }
    XKPLogPilot(@"finished", @{@"userId":self.targetUserID ?: @"", @"sent":@(sent),
                               @"reason":reason ?: @"", @"restored":@(nav != nil)});

    void (^cb)(BOOL, NSString *) = self.done;
    self.done = nil;
    self.running = NO;
    if (cb) cb(sent, reason ?: @"");
}

- (void)sendText:(NSString *)text toUserID:(NSString *)userID completion:(void (^)(BOOL, NSString *))completion {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self sendText:text toUserID:userID completion:completion];
        });
        return;
    }
    if (self.running) {
        XKPLogPilot(@"busy", @{@"userId":userID ?: @""});
        if (completion) completion(NO, @"pilot-busy");
        return;
    }
    if (!text.length || !userID.length) {
        if (completion) completion(NO, @"invalid-args");
        return;
    }

    self.running = YES;
    self.finishedFlag = NO;
    self.text = text;
    self.targetUserID = userID;
    self.done = [completion copy];
    self.profileAttempts = 0;
    self.chatAttempts = 0;

    // 找顶层可见 VC 与它的导航栈
    UIViewController *top = XKTopViewController();
    UINavigationController *nav = top.navigationController;
    if (!nav) {
        XKPLogPilot(@"no-navigation", @{@"top":NSStringFromClass([top class]) ?: @"nil"});
        [self finishWithSent:NO reason:@"no-navigation"];
        return;
    }
    self.anchor = top;
    self.nav = nav;

    // 构造主页 VC：XYPFProfileViewController initWithUserId:name:placeholderAvatarUrl:
    //   mode:targetTab:channelType:fromNoteID:  编码 @72@0:8@16@24@32Q40@48@56@64
    Class profileCls = NSClassFromString(@"XYPFProfileViewController");
    SEL initSel = NSSelectorFromString(@"initWithUserId:name:placeholderAvatarUrl:mode:targetTab:channelType:fromNoteID:");
    if (!XKPMethodABI(profileCls, @"initWithUserId:name:placeholderAvatarUrl:mode:targetTab:channelType:fromNoteID:", "@72@0:8@16@24@32Q40@48@56@64")) {
        XKPLogPilot(@"profile-init-abi-mismatch", @{@"userId":userID});
        [self finishWithSent:NO reason:@"profile-init-abi-mismatch"];
        return;
    }
    id profile = nil;
    @try {
        profile = ((id (*)(id, SEL, id, id, id, NSUInteger, id, id, id))objc_msgSend)(
            [profileCls alloc], initSel, userID, nil, nil, (NSUInteger)0, nil, nil, nil);
    } @catch (NSException *exception) {
        XKPLogPilot(@"profile-init-throw", @{@"userId":userID, @"error":exception.reason ?: @""});
    }
    if (!profile) {
        [self finishWithSent:NO reason:@"profile-init-failed"];
        return;
    }
    self.profileVC = profile;

    @try { [nav pushViewController:profile animated:NO]; }
    @catch (NSException *exception) {
        XKPLogPilot(@"profile-push-throw", @{@"error":exception.reason ?: @""});
        [self finishWithSent:NO reason:@"profile-push-failed"];
        return;
    }
    XKPLogPilot(@"profile-pushed", @{@"userId":userID, @"anchor":NSStringFromClass([top class]) ?: @"?"});

    // 等主页出现并加载，再触发「发消息」按钮
    __weak XKProfilePilot *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf waitProfileThenChat];
    });
}

/// 从主页 user model / 原生缓存构造会话并发送。成功返回 YES（内部已 finish）。
/// 主页一打开，App 通常已把这个用户加载进 userWithId: 缓存，这里直接复用。
- (BOOL)tryQuickSendFromProfile:(UIViewController *)profile {
    if (self.finishedFlag) return NO;

    // 候选 user model：主页的 user/userInfo 属性 + 原生缓存 userWithId:
    NSMutableArray *candidates = [NSMutableArray array];
    for (NSString *key in @[@"user", @"userInfo", @"userModel"]) {
        id u = XKPCall0(profile, key);
        if (u) [candidates addObject:u];
    }
    id cached = XKPCall1((id)NSClassFromString(@"XYPMUserDataManager"), @"userWithId:", self.targetUserID);
    if (cached) [candidates addObject:cached];

    id nativeUser = nil;
    for (id u in candidates) {
        if ([u isKindOfClass:NSClassFromString(@"XYPMMessageUserModel")]) {
            NSString *uid = XKPUserID(u);
            if ([[uid stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] isEqualToString:self.targetUserID]) {
                nativeUser = u;
                break;
            }
        }
    }
    if (!nativeUser) {
        XKPLogPilot(@"quick-no-user", @{@"userId":self.targetUserID ?: @"", @"candidates":@(candidates.count)});
        return NO;
    }

    // 用 V36 已验证的 ABI 构造 XYPMMessageChatModel -> asUserModel
    Class chatCls = NSClassFromString(@"XYPMMessageChatModel");
    if (!XKPMethodABI(chatCls, @"setChat_id:", "v24@0:8@16") ||
        !XKPMethodABI(chatCls, @"updateWithUserModel:", "v24@0:8@16") ||
        !XKPMethodABI(chatCls, @"setOwnerUserId:", "v24@0:8@16")) {
        XKPLogPilot(@"quick-abi-mismatch", @{@"userId":self.targetUserID ?: @""});
        return NO;
    }
    NSString *accountID = XKPString(XKPCall0(XKPCall0((id)NSClassFromString(@"XYSessionManager"), @"sharedManager"), @"user"), @"userId", 128);
    id chat = nil;
    @try {
        chat = [[chatCls alloc] init];
        ((void (*)(id, SEL, id))objc_msgSend)(chat, NSSelectorFromString(@"setChat_id:"), self.targetUserID);
        ((void (*)(id, SEL, id))objc_msgSend)(chat, NSSelectorFromString(@"updateWithUserModel:"), nativeUser);
        ((void (*)(id, SEL, id))objc_msgSend)(chat, NSSelectorFromString(@"setOwnerUserId:"), accountID ?: @"");
    } @catch (NSException *exception) {
        XKPLogPilot(@"quick-build-throw", @{@"error":exception.reason ?: @""});
        return NO;
    }
    id chatUserModel = XKPCall0(chat, @"asUserModel");
    NSString *receiver = XKPUserID(chatUserModel);
    if (![[receiver stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] isEqualToString:self.targetUserID]) {
        XKPLogPilot(@"quick-chat-mismatch", @{@"userId":self.targetUserID ?: @"", @"receiver":receiver ?: @""});
        return NO;
    }

    // 直接发
    id sender = XKPCall0((id)NSClassFromString(@"XYPMMessageSendManager"), @"sharedManager");
    if (!XKPMethodABI(NSClassFromString(@"XYPMMessageSendManager"), @"sendTextMessageWithText:chatUserModel:", "@32@0:8@16@24")) return NO;
    id message = nil;
    @try {
        message = ((id (*)(id, SEL, id, id))objc_msgSend)(sender, NSSelectorFromString(@"sendTextMessageWithText:chatUserModel:"), self.text, chatUserModel);
    } @catch (NSException *exception) {
        XKPLogPilot(@"quick-send-throw", @{@"error":exception.reason ?: @""});
        return NO;
    }
    BOOL sent = message != nil;
    XKPLogPilot(@"quick-send-result", @{@"userId":self.targetUserID ?: @"", @"sent":@(sent)});
    [self finishWithSent:sent reason:sent ? @"sent-quick" : @"quick-send-nil"];
    return YES;
}

/// 等主页可见且 userId 匹配，然后调 personalChatBtnClicked 让 App 原生进入聊天页。
- (void)waitProfileThenChat {
    if (self.finishedFlag) return;
    UIViewController *top = XKTopViewController();
    Class profileCls = NSClassFromString(@"XYPFProfileViewController");
    NSString *topID = XKPUserID(top);
    // 放宽：只要 top 是主页类就认为已进入。不强制 userId 匹配——
    // 主页 VC 的 userId 属性在 29 位新 ID / 不同加载时机下可能读不出来，
    // 但我们自己 push 的就是目标用户主页，类匹配即可信。
    BOOL profileReady = [top isKindOfClass:profileCls];

    if (!profileReady) {
        self.profileAttempts += 1;
        XKPLogPilot(@"profile-wait", @{@"attempt":@(self.profileAttempts),
            @"top":NSStringFromClass([top class]) ?: @"?", @"topId":topID ?: @"",
            @"profileClass":NSStringFromClass(profileCls) ?: @"nil"});
        if (self.profileAttempts >= 8) {
            [self finishWithSent:NO reason:@"profile-not-ready"];
            return;
        }
        __weak XKProfilePilot *weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf waitProfileThenChat];
        });
        return;
    }

    // 主页已就绪：先尝试直接从主页 user model / 原生缓存构造会话发送（无需跳聊天页）
    if ([self tryQuickSendFromProfile:top]) return;

    // 上面没成功，调「发消息」按钮（App 原生建会话 + 进入聊天页）
    if (!XKPMethodABI(profileCls, @"personalChatBtnClicked", "v16@0:8")) {
        [self finishWithSent:NO reason:@"chat-button-abi-mismatch"];
        return;
    }
    @try {
        ((void (*)(id, SEL))objc_msgSend)(top, NSSelectorFromString(@"personalChatBtnClicked"));
    } @catch (NSException *exception) {
        XKPLogPilot(@"chat-button-throw", @{@"error":exception.reason ?: @""});
        [self finishWithSent:NO reason:@"chat-button-throw"];
        return;
    }
    XKPLogPilot(@"chat-button-clicked", @{@"userId":self.targetUserID ?: @""});

    // 等聊天页出现
    __weak XKProfilePilot *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf waitChatThenSend];
    });
}

/// 等聊天页出现，从 chatModel 拿会话对象，发私信。
- (void)waitChatThenSend {
    if (self.finishedFlag) return;
    UIViewController *top = XKTopViewController();
    Class chatCls = NSClassFromString(@"XYPMChatViewController");
    BOOL chatReady = [top isKindOfClass:chatCls];

    if (!chatReady) {
        self.chatAttempts += 1;
        XKPLogPilot(@"chat-wait", @{@"attempt":@(self.chatAttempts),
            @"top":NSStringFromClass([top class]) ?: @"?"});
        if (self.chatAttempts >= 8) {
            [self finishWithSent:NO reason:@"chat-not-ready"];
            return;
        }
        __weak XKProfilePilot *weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf waitChatThenSend];
        });
        return;
    }

    // 从聊天页拿 chatUserModel：优先 chatUserModel 属性，其次 chatModel.asUserModel
    id chatUserModel = XKPCall0(top, @"chatUserModel");
    if (!chatUserModel) {
        id chatModel = XKPCall0(top, @"chatModel");
        chatUserModel = XKPCall0(chatModel, @"asUserModel") ?: chatModel;
    }
    NSString *receiver = XKPUserID(chatUserModel);
    if (!XKPString(chatUserModel, @"userId", 128).length) {
        receiver = XKPString(XKPCall0(top, @"chatModel"), @"userId", 128);
    }
    XKPLogPilot(@"chat-model", @{@"userId":self.targetUserID ?: @"",
        @"receiver":receiver ?: @"", @"class":NSStringFromClass([chatUserModel class]) ?: @"nil"});

    // 校验接收人（宽松，支持 29 位）
    BOOL receiverOK = [[receiver stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
                       isEqualToString:self.targetUserID];
    if (!chatUserModel || !receiverOK) {
        [self finishWithSent:NO reason:@"chat-model-mismatch"];
        return;
    }

    // 直接调原生发送：sendTextMessageWithText:chatUserModel: (@32@0:8@16@24)
    id sender = XKPCall0((id)NSClassFromString(@"XYPMMessageSendManager"), @"sharedManager");
    SEL sendSel = NSSelectorFromString(@"sendTextMessageWithText:chatUserModel:");
    if (!XKPMethodABI(NSClassFromString(@"XYPMMessageSendManager"), @"sendTextMessageWithText:chatUserModel:", "@32@0:8@16@24")) {
        [self finishWithSent:NO reason:@"sender-abi-mismatch"];
        return;
    }
    id message = nil;
    @try {
        message = ((id (*)(id, SEL, id, id))objc_msgSend)(sender, sendSel, self.text, chatUserModel);
    } @catch (NSException *exception) {
        XKPLogPilot(@"send-throw", @{@"error":exception.reason ?: @""});
    }
    BOOL sent = message != nil;
    XKPLogPilot(@"send-result", @{@"userId":self.targetUserID ?: @"", @"sent":@(sent)});
    [self finishWithSent:sent reason:sent ? @"sent" : @"send-returned-nil"];
}

@end
