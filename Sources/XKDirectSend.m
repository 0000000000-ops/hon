#import "XKDirectSend.h"
#import "XKCommon.h"
#import "XKBlock.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <string.h>

#pragma mark - 桥接声明（不改旧头文件）
@interface XKBlock (XKDirectSendBridge)
- (NSDictionary *)userInfoForId:(NSString *)userId;
@end

#pragma mark - 工具

static id XKDSCall0(id object, NSString *name) {
    if (!object || ![object respondsToSelector:NSSelectorFromString(name)]) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(name)); }
    @catch (__unused NSException *exception) { return nil; }
}

static id XKDSCall1(id object, NSString *name, id arg) {
    if (!object || ![object respondsToSelector:NSSelectorFromString(name)]) return nil;
    @try { return ((id (*)(id, SEL, id))objc_msgSend)(object, NSSelectorFromString(name), arg); }
    @catch (__unused NSException *exception) { return nil; }
}

static NSString *XKDSString(id object, NSString *key, NSUInteger limit) {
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

static NSString *XKDSUserID(id object) {
    return XKDSString(object, @"userId", 128) ?: XKDSString(object, @"userid", 128) ?: XKDSString(object, @"user_id", 128);
}

static BOOL XKDSHasSetter(Class cls, NSString *name) {
    if (!cls) return NO;
    Method m = class_getInstanceMethod(cls, NSSelectorFromString(name));
    if (!m) return NO;
    const char *enc = method_getTypeEncoding(m);
    return enc && strcmp(enc, "v24@0:8@16") == 0;
}

static void XKDSLog(NSString *step, NSDictionary *detail) {
    NSMutableDictionary *event = [detail mutableCopy] ?: [NSMutableDictionary dictionary];
    event[@"tag"] = @"directsend";
    event[@"step"] = step;
    XKLogEvent(event);
}

#pragma mark - XKDirectSend

@implementation XKDirectSend

+ (instancetype)shared {
    static XKDirectSend *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [[self alloc] init]; });
    return instance;
}

/// 当前账号 id
- (NSString *)accountID {
    id session = XKDSCall0((id)NSClassFromString(@"XYSessionManager"), @"sharedManager");
    return XKDSUserID(XKDSCall0(session, @"user"));
}

/// 尝试从原生缓存拿现成的 chatUserModel
- (id)cachedChatUserForID:(NSString *)userID account:(NSString *)account {
    id chat = XKDSCall1((id)NSClassFromString(@"XYPMMessageDataBaseManager"), @"chatWithChatUserId:", userID);
    if (chat && [chat isKindOfClass:NSClassFromString(@"XYPMMessageChatModel")]) {
        id wrapper = XKDSCall0(chat, @"asUserModel");
        if ([wrapper isKindOfClass:NSClassFromString(@"XYPMMessageChatUserModel")]) {
            XKDSLog(@"cache-hit", @{@"userId":userID, @"source":@"chatWithChatUserId"});
            return wrapper;
        }
    }
    return nil;
}

/// 用 userInfoForId 的资料 + setter 手工构造一个 XYPMMessageUserModel
- (id)fabricateUserModelForID:(NSString *)userID info:(NSDictionary *)info evidence:(NSMutableDictionary *)evidence {
    Class userCls = NSClassFromString(@"XYPMMessageUserModel");
    if (!userCls) { evidence[@"reason"] = @"no-XYPMMessageUserModel-class"; return nil; }
    id model = [[userCls alloc] init];
    if (!model) { evidence[@"reason"] = @"user-model-init-nil"; return nil; }

    // 逐个 setter 填字段（存在才填，ABI 不符跳过）
    NSString *nick = info[@"nickname"] ?: info[@"nickName"] ?: info[@"name"];
    NSArray *fills = @[
        @{@"sel":@"setUserId:", @"val":userID},
        @{@"sel":@"setUser_id:", @"val":userID},
        @{@"sel":@"setNickname:", @"val":nick ?: @""},
        @{@"sel":@"setLocal_user_id:", @"val":[self accountID] ?: @""},
    ];
    NSMutableArray *filled = [NSMutableArray array];
    for (NSDictionary *f in fills) {
        NSString *sel = f[@"sel"];
        if (XKDSHasSetter(userCls, sel)) {
            @try {
                ((void (*)(id, SEL, id))objc_msgSend)(model, NSSelectorFromString(sel), f[@"val"]);
                [filled addObject:sel];
            } @catch (__unused NSException *exception) {}
        }
    }
    evidence[@"filledSetters"] = filled;
    evidence[@"readbackUserId"] = XKDSUserID(model) ?: @"";
    return model;
}

/// 用原生 user model 构造 XYPMMessageChatUserModel
- (id)buildChatUserFromUserModel:(id)user evidence:(NSMutableDictionary *)evidence {
    Class wrapperCls = NSClassFromString(@"XYPMMessageChatUserModel");
    if (!wrapperCls) { evidence[@"reason"] = @"no-chatUserModel-class"; return nil; }
    SEL initSel = NSSelectorFromString(@"initWithUserModel:");
    Method m = class_getInstanceMethod(wrapperCls, initSel);
    const char *enc = m ? method_getTypeEncoding(m) : NULL;
    if (!enc || strcmp(enc, "@24@0:8@16") != 0) {
        evidence[@"reason"] = @"initWithUserModel-abi-mismatch";
        evidence[@"enc"] = enc ? [NSString stringWithUTF8String:enc] : @"nil";
        return nil;
    }
    id wrapper = nil;
    @try { wrapper = ((id (*)(id, SEL, id))objc_msgSend)([[wrapperCls alloc] init], initSel, user); }
    @catch (NSException *exception) { evidence[@"reason"] = exception.reason ?: @"init-throw"; return nil; }
    evidence[@"wrapperClass"] = wrapper ? NSStringFromClass([wrapper class]) : @"nil";
    evidence[@"wrapperUserId"] = XKDSUserID(wrapper) ?: @"";
    return wrapper;
}

- (void)sendText:(NSString *)text toUserID:(NSString *)userID completion:(void (^)(BOOL, NSString *, NSString *))completion {
    NSMutableDictionary *evidence = [NSMutableDictionary dictionary];
    NSString *account = [self accountID];
    evidence[@"account"] = account ?: @"";
    if (!account.length || !userID.length || !text.length) {
        if (completion) completion(NO, @"invalid-args", evidence.description);
        return;
    }

    // 1) 原生缓存优先（主线程查，快）
    __block id chatUser = nil;
    if ([NSThread isMainThread]) {
        chatUser = [self cachedChatUserForID:userID account:account];
    } else {
        dispatch_sync(dispatch_get_main_queue(), ^{
            chatUser = [self cachedChatUserForID:userID account:account];
        });
    }
    evidence[@"fromCache"] = @(chatUser != nil);

    // 2) 缓存没有 -> 后台拿资料（同步网络，别阻塞主线程）
    __block NSDictionary *info = @{};
    if (!chatUser) {
        if ([NSThread isMainThread]) {
            dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                NSDictionary *fetched = [[XKBlock shared] userInfoForId:userID] ?: @{};
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self continueSend:text userID:userID info:fetched evidence:evidence completion:completion];
                });
            });
        } else {
            info = [[XKBlock shared] userInfoForId:userID] ?: @{};
            [self continueSend:text userID:userID info:info evidence:evidence completion:completion];
        }
        return;
    }
    [self continueSend:text userID:userID info:@{} evidence:evidence completion:completion];
}

/// 主线程：构造 + 发送 + 回调
- (void)continueSend:(NSString *)text userID:(NSString *)userID info:(NSDictionary *)info
            evidence:(NSMutableDictionary *)evidence completion:(void (^)(BOOL, NSString *, NSString *))completion {
    id chatUser = [self cachedChatUserForID:userID account:[self accountID]];
    if (!chatUser) {
        evidence[@"infoKeys"] = [[info allKeys] componentsJoinedByString:@","];
        evidence[@"infoNick"] = info[@"nickname"] ?: @"";
        id userModel = [self fabricateUserModelForID:userID info:info evidence:evidence];
        if (!userModel) {
            XKDSLog(@"fabricate-failed", evidence);
            if (completion) completion(NO, evidence[@"reason"] ?: @"fabricate-failed", evidence.description);
            return;
        }
        chatUser = [self buildChatUserFromUserModel:userModel evidence:evidence];
        if (!chatUser) {
            XKDSLog(@"build-failed", evidence);
            if (completion) completion(NO, evidence[@"reason"] ?: @"build-failed", evidence.description);
            return;
        }
    }

    Class senderCls = NSClassFromString(@"XYPMMessageSendManager");
    SEL sendSel = NSSelectorFromString(@"sendTextMessageWithText:chatUserModel:");
    Method sm = senderCls ? class_getInstanceMethod(senderCls, sendSel) : NULL;
    const char *senc = sm ? method_getTypeEncoding(sm) : NULL;
    if (!senc || strcmp(senc, "@32@0:8@16@24") != 0) {
        evidence[@"reason"] = @"sender-abi-mismatch";
        XKDSLog(@"send-abi-mismatch", evidence);
        if (completion) completion(NO, @"sender-abi-mismatch", evidence.description);
        return;
    }
    id sender = XKDSCall0((id)senderCls, @"sharedManager");
    id message = nil;
    @try {
        message = ((id (*)(id, SEL, id, id))objc_msgSend)(sender, sendSel, text, chatUser);
    } @catch (NSException *exception) {
        evidence[@"reason"] = exception.reason ?: @"send-throw";
    }
    BOOL sent = message != nil;
    evidence[@"sent"] = @(sent);
    evidence[@"messageClass"] = message ? NSStringFromClass([message class]) : @"nil";
    XKDSLog(sent ? @"send-ok" : @"send-failed", evidence);
    if (completion) completion(sent, sent ? @"sent" : (evidence[@"reason"] ?: @"send-returned-nil"), evidence.description);
}

@end
