#import "XKBlock.h"
#import "XKCommon.h"
#import <objc/message.h>

#pragma mark - 取值工具

static NSString *XKStr(id v) {
    if (!v) return nil;
    if ([v isKindOfClass:NSString.class]) return v;
    if ([v isKindOfClass:NSNumber.class]) return [(NSNumber *)v stringValue];
    return [v description];
}

static BOOL XKBoolValue(id v) {
    if (!v) return NO;
    if ([v isKindOfClass:NSNumber.class]) return [(NSNumber *)v boolValue];
    NSString *s = [XKStr(v) lowercaseString];
    return [s isEqualToString:@"true"] || [s isEqualToString:@"1"] || [s isEqualToString:@"yes"];
}

static NSString *XKField(id obj, NSArray<NSString *> *keys) {
    if (!obj) return nil;
    for (NSString *key in keys) {
        @try {
            id v = [obj valueForKey:key];
            NSString *s = XKStr(v);
            if (s.length) return s;
        } @catch (__unused NSException *e) { }
    }
    return nil;
}

static NSString *XKUserIdOf(id obj) {
    return XKField(obj, @[@"userId", @"user_id", @"userid", @"uid", @"rid", @"id"]);
}

static NSString *XKRedIdOf(id obj) {
    return XKField(obj, @[@"redId", @"red_id", @"redid", @"redID"]);
}

static NSString *XKNickOf(id obj) {
    return XKField(obj, @[@"nickname", @"nickName", @"name", @"userName"]);
}

static BOOL XKIsObjectPointer(id v) {
    return v && (uintptr_t)v > 0x1000 && (uintptr_t)v != (uintptr_t)-1;
}

/// 小红书内部 user_id 固定是 24 位 hex。
static BOOL XKLooksLikeUserId(NSString *text) {
    if (text.length != 24) return NO;
    NSCharacterSet *nonHex = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"] invertedSet];
    return [text rangeOfCharacterFromSet:nonHex].location == NSNotFound;
}

static NSString *XKRandomSearchId(void) {
    static NSString *const cs = @"0123456789abcdefghijklmnopqrstuvwxyz";
    NSMutableString *s = [NSMutableString stringWithCapacity:20];
    for (int i = 0; i < 20; i++) {
        [s appendFormat:@"%C", [cs characterAtIndex:arc4random_uniform((uint32_t)cs.length)]];
    }
    return s;
}

#pragma mark - 接口返回的轻量用户

/// 把底层 JSON 里的用户条目包装成 KVC 可读对象，后续统一用 XKUserIdOf / XKRedIdOf 取值。
@interface XKApiUser : NSObject
@property(nonatomic, copy) NSString *userId;
@property(nonatomic, copy) NSString *redId;
@property(nonatomic, copy) NSString *nickname;
@end

@implementation XKApiUser
@end

#pragma mark - 结果里捞用户模型

static BOOL XKLooksLikeUser(id obj) {
    if (!XKIsObjectPointer(obj)) return NO;
    if ([obj isKindOfClass:NSString.class] || [obj isKindOfClass:NSNumber.class]) return NO;
    return XKUserIdOf(obj).length > 0;
}

static void XKCollectUsers(id obj, NSMutableArray *out, NSInteger depth) {
    if (!XKIsObjectPointer(obj) || depth > 6 || out.count >= 200) return;
    if ([obj isKindOfClass:NSArray.class]) {
        for (id item in (NSArray *)obj) XKCollectUsers(item, out, depth + 1);
        return;
    }
    if (XKLooksLikeUser(obj)) { [out addObject:obj]; return; }
    if ([obj isKindOfClass:NSDictionary.class]) {
        for (id v in [(NSDictionary *)obj allValues]) XKCollectUsers(v, out, depth + 1);
        return;
    }
    for (NSString *key in @[@"users", @"userList", @"user_list", @"list", @"items", @"data",
                            @"result", @"results", @"models", @"userInfos", @"user_infos", @"userPage",
                            @"user", @"userModel", @"cellModel", @"userModels", @"searchUsers"]) {
        @try {
            id v = [obj valueForKey:key];
            if (v && v != obj) XKCollectUsers(v, out, depth + 1);
        } @catch (__unused NSException *e) { }
    }
}

/// 先按小红书号精确匹配；没有 redId 字段时，只有唯一候选（或多条指向同一 userId）才接受。
static id XKPickUser(NSArray *users, NSString *key) {
    for (id u in users) {
        NSString *red = XKRedIdOf(u);
        if (red.length && [red caseInsensitiveCompare:key] == NSOrderedSame) return u;
    }
    for (id u in users) {
        NSString *uid = XKUserIdOf(u);
        if (uid.length && [uid caseInsensitiveCompare:key] == NSOrderedSame) return u;
    }
    if (users.count == 1) return users.firstObject;
    NSString *only = nil;
    for (id u in users) {
        NSString *uid = XKUserIdOf(u);
        if (!uid.length) return nil;
        if (!only) only = uid;
        else if (![only isEqualToString:uid]) return nil;
    }
    return only ? users.firstObject : nil;
}

#pragma mark -

@interface XKBlock ()
@property(nonatomic) BOOL cancelled;
@property(nonatomic, strong) dispatch_queue_t workQueue;
@end

@implementation XKBlock

+ (instancetype)shared {
    static XKBlock *block = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        block = [XKBlock new];
        block.workQueue = dispatch_queue_create("com.xk.block.work", DISPATCH_QUEUE_SERIAL);
    });
    return block;
}

- (void)cancel { self.cancelled = YES; }

#pragma mark - 底层请求执行（WSRURL -> 数据请求 -> JSON）

/// 小红书业务请求都是 WSRURL：-xypm_data 拿 WorldSnakeDataRequest，再订阅
/// -rac_signalForJSONResponse。注意 responseJson:completion: 是 Swift 闭包，OC 直调会崩。
- (id)jsonFromRequest:(id)req timeout:(NSTimeInterval)timeout {
    if (!XKIsObjectPointer(req)) return nil;

    id dataReq = req;
    SEL xypm = NSSelectorFromString(@"xypm_data");
    if ([req respondsToSelector:xypm]) {
        @try {
            id v = ((id (*)(id, SEL))objc_msgSend)(req, xypm);
            if (XKIsObjectPointer(v)) dataReq = v;
        } @catch (NSException *e) {
            XKLogEvent(@{@"tag": @"block", @"step": @"xypm-throw", @"error": e.reason ?: @""});
        }
    }

    SEL sigSel = NSSelectorFromString(@"rac_signalForJSONResponse");
    if (![dataReq respondsToSelector:sigSel]) {
        XKLogEvent(@{@"tag": @"block", @"step": @"no-signal",
                     @"reqCls": NSStringFromClass([req class]),
                     @"cls": NSStringFromClass([dataReq class])});
        return nil;
    }

    id signal = nil;
    @try { signal = ((id (*)(id, SEL))objc_msgSend)(dataReq, sigSel); }
    @catch (NSException *e) {
        XKLogEvent(@{@"tag": @"block", @"step": @"signal-throw", @"error": e.reason ?: @""});
        return nil;
    }
    if (!XKIsObjectPointer(signal)) return nil;

    __block id json = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);

    void (^onNext)(id) = ^(id value) { json = value; };
    void (^onError)(id) = ^(id err) {
        NSString *desc = nil;
        if ([err respondsToSelector:NSSelectorFromString(@"localizedDescription")]) {
            desc = [err valueForKey:@"localizedDescription"];
        }
        XKLogEvent(@{@"tag": @"block", @"step": @"api-error", @"error": desc ?: [err description] ?: @""});
        dispatch_semaphore_signal(sem);
    };
    void (^onDone)(void) = ^{ dispatch_semaphore_signal(sem); };

    @try {
        ((void (*)(id, SEL, id, id, id))objc_msgSend)(
            signal, NSSelectorFromString(@"subscribeNext:error:completed:"), onNext, onError, onDone);
    } @catch (NSException *e) {
        XKLogEvent(@{@"tag": @"block", @"step": @"subscribe-throw", @"error": e.reason ?: @""});
        return nil;
    }

    long wait = dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeout * NSEC_PER_SEC)));
    if (wait != 0) XKLogEvent(@{@"tag": @"block", @"step": @"api-timeout", @"timeout": @(timeout)});
    return json;
}

/// {"result":0,"success":true} / {"code":0} 这类返回是否成功
- (BOOL)jsonSucceeded:(id)json {
    if (!XKIsObjectPointer(json) || ![json isKindOfClass:NSDictionary.class]) return NO;
    NSDictionary *d = (NSDictionary *)json;
    if (d[@"success"]) return XKBoolValue(d[@"success"]);
    if (d[@"code"]) return [[XKStr(d[@"code"]) lowercaseString] isEqualToString:@"0"];
    if (d[@"result"]) return [[XKStr(d[@"result"]) lowercaseString] isEqualToString:@"0"];
    id data = d[@"data"];
    if ([data isKindOfClass:NSDictionary.class]) return [self jsonSucceeded:data];
    return NO;
}

#pragma mark - 底层搜索（不需要任何搜索页）

- (void)collectApiUsers:(id)obj into:(NSMutableArray *)out depth:(NSInteger)depth {
    if (!XKIsObjectPointer(obj) || depth > 6 || out.count >= 80) return;
    if ([obj isKindOfClass:NSArray.class]) {
        for (id item in (NSArray *)obj) [self collectApiUsers:item into:out depth:depth + 1];
        return;
    }
    if ([obj isKindOfClass:NSDictionary.class]) {
        NSDictionary *d = (NSDictionary *)obj;
        NSString *uid = XKStr(d[@"userid"] ?: d[@"userId"] ?: d[@"user_id"] ?: d[@"rid"] ?: d[@"id"]);
        NSString *nick = XKStr(d[@"nickname"] ?: d[@"nickName"] ?: d[@"name"]);
        NSString *red = XKStr(d[@"red_id"] ?: d[@"redId"] ?: d[@"redid"]);
        if (XKLooksLikeUserId(uid) && (nick.length || red.length)) {
            XKApiUser *u = [XKApiUser new];
            u.userId = uid;
            u.redId = red ?: @"";
            u.nickname = nick ?: @"";
            [out addObject:u];
            return;
        }
        for (id v in d.allValues) [self collectApiUsers:v into:out depth:depth + 1];
        return;
    }
}

/// page 必须从 1 开始，否则返回空数组。
- (NSArray *)apiSearchUsers:(NSString *)keyword page:(long)page {
    Class svcClass = NSClassFromString(@"XYUserAPIService");
    if (!svcClass) return @[];
    SEL sharedSel = NSSelectorFromString(@"shared");
    if (![svcClass respondsToSelector:sharedSel]) return @[];
    id svc = ((id (*)(id, SEL))objc_msgSend)(svcClass, sharedSel);
    SEL sel = NSSelectorFromString(@"searchUser:page:rows:");
    if (!svc || ![svc respondsToSelector:sel]) return @[];

    id req = nil;
    @try { req = ((id (*)(id, SEL, id, long, long))objc_msgSend)(svc, sel, keyword, page, 20L); }
    @catch (NSException *e) {
        XKLogEvent(@{@"tag": @"block", @"step": @"api-search-throw", @"keyword": keyword,
                     @"error": e.reason ?: @""});
        return @[];
    }
    if (!XKIsObjectPointer(req)) return @[];

    XKLogEvent(@{@"tag": @"block", @"step": @"api-req", @"keyword": keyword,
                 @"page": @(page), @"reqCls": NSStringFromClass([req class])});

    id json = [self jsonFromRequest:req timeout:12];
    if (!json) return @[];

    NSMutableArray *users = [NSMutableArray array];
    [self collectApiUsers:json into:users depth:0];
    XKLogEvent(@{@"tag": @"block", @"step": @"api-search", @"keyword": keyword, @"page": @(page),
                 @"count": @(users.count), @"json": XKDescribe(json, 600) ?: @""});
    return users;
}

- (NSArray *)searchUsers:(NSString *)keyword {
    NSArray *api = [self apiSearchUsers:keyword page:1];
    if (api.count) return api;

    // 老版本兜底：searchUser: 直接返回可遍历对象
    Class svcClass = NSClassFromString(@"XYUserAPIService");
    if (!svcClass) return @[];
    SEL shared = NSSelectorFromString(@"shared");
    if (![svcClass respondsToSelector:shared]) return @[];
    id svc = ((id (*)(id, SEL))objc_msgSend)(svcClass, shared);
    SEL sel = NSSelectorFromString(@"searchUser:page:rows:");
    if (![svc respondsToSelector:sel]) return @[];

    id ret = nil;
    @try { ret = ((id (*)(id, SEL, id, long, long))objc_msgSend)(svc, sel, keyword, 1L, 20L); }
    @catch (__unused NSException *e) { return @[]; }
    if (!XKIsObjectPointer(ret)) return @[];

    NSMutableArray *users = [NSMutableArray array];
    XKCollectUsers(ret, users, 0);
    return users;
}

#pragma mark - 拉黑 / 取消拉黑（只用底层接口，不弹任何页面）

- (NSDictionary *)blockUserId:(NSString *)userId isBlocked:(BOOL)blocked {
    if (!XKLooksLikeUserId(userId)) return @{@"ok": @NO, @"detail": @"userId 不合法"};

    Class netClass = NSClassFromString(@"XYPMMessageNetworkManager");
    if (netClass) {
        SEL sharedSel = NSSelectorFromString(@"sharedManager");
        if ([netClass respondsToSelector:sharedSel]) {
            id mgr = ((id (*)(id, SEL))objc_msgSend)(netClass, sharedSel);
            SEL sel = NSSelectorFromString(blocked ? @"blockUserWithUserId:" : @"unblockUserWithUserId:");
            if (mgr && [mgr respondsToSelector:sel]) {
                @try {
                    ((void (*)(id, SEL, id))objc_msgSend)(mgr, sel, userId);
                    XKLogEvent(@{@"tag": @"block", @"step": @"net-block", @"userId": userId,
                                 @"blocked": @(blocked)});
                    return @{@"ok": @YES, @"detail": blocked ? @"已拉黑" : @"已取消拉黑"};
                } @catch (__unused NSException *e) { }
            }
        }
    }
    return @{@"ok": @NO, @"detail": @"没有可用的拉黑接口"};
}

/// 拉一次黑名单，返回 userId 集合（用于确认真的进去了）
- (NSSet<NSString *> *)blacklistSnapshot {
    NSMutableSet *ids = [NSMutableSet set];
    Class svcClass = NSClassFromString(@"XYUserAPIService");
    if (!svcClass) return ids;
    SEL sharedSel = NSSelectorFromString(@"shared");
    if (![svcClass respondsToSelector:sharedSel]) return ids;
    id svc = ((id (*)(id, SEL))objc_msgSend)(svcClass, sharedSel);
    SEL sel = NSSelectorFromString(@"myUserBlackListStartWithLastUserId:pageSize:");
    if (!svc || ![svc respondsToSelector:sel]) return ids;

    id req = nil;
    @try { req = ((id (*)(id, SEL, id, unsigned long long))objc_msgSend)(svc, sel, @"", 100ULL); }
    @catch (__unused NSException *e) { return ids; }
    if (!XKIsObjectPointer(req)) return ids;

    id json = [self jsonFromRequest:req timeout:12];
    if (!json) {
        XKLogEvent(@{@"tag": @"block", @"step": @"blacklist-empty"});
        return ids;
    }

    NSMutableArray *users = [NSMutableArray array];
    [self collectApiUsers:json into:users depth:0];
    for (id u in users) {
        NSString *uid = XKUserIdOf(u);
        if (XKLooksLikeUserId(uid)) [ids addObject:uid];
    }
    XKLogEvent(@{@"tag": @"block", @"step": @"blacklist", @"size": @(ids.count)});
    return ids;
}

#pragma mark - 账号解析

- (id)cachedUserWithId:(NSString *)userId {
    Class cls = NSClassFromString(@"XYPMUserDataManager");
    SEL sel = NSSelectorFromString(@"userWithId:");
    if (!cls || ![cls respondsToSelector:sel]) return nil;
    @try {
        return ((id (*)(id, SEL, id))objc_msgSend)(cls, sel, userId);
    } @catch (__unused NSException *e) {
        return nil;
    }
}

- (NSDictionary *)resolveAndBlock:(NSString *)rawKey {
    NSString *key = [rawKey stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([key hasPrefix:@"@"]) key = [key substringFromIndex:1];
    if (!key.length) return @{@"ok": @NO, @"detail": @"空账号"};

    NSString *userId = nil;
    NSString *nick = @"";
    NSString *via = @"";

    if (XKLooksLikeUserId(key)) {
        userId = key;
        via = @"userId";
        id cached = [self cachedUserWithId:key];
        if (cached) nick = XKNickOf(cached) ?: @"";
    }

    if (!userId.length) {
        // 原生搜索页顶部那张「用户卡」就是 onebox，直接用它定位，和手搜结果一致
        NSString *boxNick = nil;
        NSString *boxId = [self oneboxUserIdForKeyword:key nick:&boxNick];
        if (XKLooksLikeUserId(boxId)) {
            userId = boxId;
            nick = boxNick ?: @"";
            via = @"onebox";
        }
    }

    if (!userId.length) {
        NSArray *users = [self searchUsers:key];
        if (!users.count) {
            XKLogEvent(@{@"tag": @"block", @"step": @"resolve-fail", @"account": key, @"count": @0});
            return @{@"ok": @NO, @"detail": @"未搜到该账号"};
        }

        // 搜索是模糊的，必须用主页信息里的 red_id 做精确比对；最多翻 2 页、验 24 个候选
        NSMutableArray<NSString *> *seen = [NSMutableArray array];
        NSMutableDictionary<NSString *, NSString *> *reds = [NSMutableDictionary dictionary];
        NSString *matchedNick = nil;

        for (long page = 1; page <= 2 && !userId.length; page++) {
            NSArray *pageUsers = (page == 1) ? users : [self apiSearchUsers:key page:page];
            if (!pageUsers.count) break;

            NSMutableArray<NSString *> *fresh = [NSMutableArray array];
            for (id u in pageUsers) {
                NSString *uid = XKUserIdOf(u);
                if (!XKLooksLikeUserId(uid)) continue;
                if ([seen containsObject:uid]) continue;
                [seen addObject:uid];
                [fresh addObject:uid];
                if (seen.count >= 24) break;
            }

            for (NSString *uid in fresh) {
                NSDictionary *info = [self userInfoForId:uid];
                NSString *red = XKStr(info[@"red_id"]);
                NSString *name = XKStr(info[@"nickname"]);
                if (red.length) reds[uid] = red;
                XKLogEvent(@{@"tag": @"block", @"step": @"verify-user", @"userId": uid,
                             @"redId": red ?: @"", @"nick": name ?: @""});
                if (red.length && [red caseInsensitiveCompare:key] == NSOrderedSame) {
                    userId = uid;
                    matchedNick = name;
                    break;
                }
            }
            if (seen.count >= 24) break;
        }

        if (!userId.length) {
            if (seen.count == 1) {
                NSString *red = reds[seen.firstObject];
                if (!red.length) {
                    userId = seen.firstObject;
                    matchedNick = XKNickOf(users.firstObject);
                } else {
                    XKLogEvent(@{@"tag": @"block", @"step": @"resolve-mismatch", @"account": key,
                                 @"redId": red});
                    return @{@"ok": @NO, @"detail": [NSString stringWithFormat:@"小红书号不匹配（搜到的是 %@）", red]};
                }
            } else {
                XKLogEvent(@{@"tag": @"block", @"step": @"resolve-fail", @"account": key,
                             @"count": @(seen.count)});
                return @{@"ok": @NO, @"detail": [NSString stringWithFormat:@"搜到 %lu 条，没有完全匹配的小红书号",
                                                 (unsigned long)seen.count]};
            }
        }
        nick = matchedNick ?: @"";
        via = @"api";
    }

    NSDictionary *r = [self blockUserId:userId isBlocked:YES];
    return @{@"ok": r[@"ok"] ?: @NO, @"nick": nick, @"userId": userId ?: @"",
             @"detail": r[@"detail"] ?: @"", @"via": via};
}

/// /api/sns/v3/user/info 的 data 部分，含 red_id（小红书号）
- (NSDictionary *)userInfoForId:(NSString *)userId {
    Class svcClass = NSClassFromString(@"XYUserAPIService");
    if (!svcClass) return nil;
    SEL sharedSel = NSSelectorFromString(@"shared");
    if (![svcClass respondsToSelector:sharedSel]) return nil;
    id svc = ((id (*)(id, SEL))objc_msgSend)(svcClass, sharedSel);
    SEL sel = NSSelectorFromString(@"userInfoWithId:");
    if (!svc || ![svc respondsToSelector:sel]) return nil;

    id req = nil;
    @try { req = ((id (*)(id, SEL, id))objc_msgSend)(svc, sel, userId); }
    @catch (__unused NSException *e) { return nil; }
    if (!XKIsObjectPointer(req)) return nil;

    id json = [self jsonFromRequest:req timeout:12];
    if (![json isKindOfClass:NSDictionary.class]) return nil;
    id data = ((NSDictionary *)json)[@"data"];
    if ([data isKindOfClass:NSDictionary.class]) return data;
    return ((NSDictionary *)json)[@"userid"] ? (NSDictionary *)json : nil;
}

#pragma mark - 搜索 onebox（原生搜索顶部那张用户卡）

/// /api/sns/v10/search/notes 的 data.onebox.model_type == "onebox_user" 时，
/// onebox_user.id 就是原生搜索页显示的那个账号，用它可以直接定位。
- (NSDictionary *)oneboxForKeyword:(NSString *)keyword {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];

    Class cls = NSClassFromString(@"_TtC12XYSearchBase16SearchApiService");
    SEL sel = NSSelectorFromString(@"notesWithQueryItems:");
    if (!cls || ![cls respondsToSelector:sel]) {
        out[@"error"] = @"no SearchApiService";
        return out;
    }

    // 实测：这个 Swift 类方法要求 NSDictionary（传数组会 unrecognized selector）
    NSDictionary *params = @{@"keyword": keyword, @"page": @"1", @"page_size": @"20",
                             @"search_id": XKRandomSearchId(), @"source": @"explore_feed",
                             @"scene": @"confirm", @"page_pos": @"0", @"sort": @"general",
                             @"allow_rewrite": @"1", @"ai_mode": @"0"};
    id req = nil;
    @try {
        req = ((id (*)(id, SEL, id))objc_msgSend)(cls, sel, params);
    } @catch (NSException *e) {
        out[@"throw"] = e.reason ?: @"throw";
        return out;
    }
    if (!XKIsObjectPointer(req)) {
        out[@"error"] = @"nil request";
        return out;
    }
    out[@"reqCls"] = NSStringFromClass([req class]);

    id json = [self jsonFromRequest:req timeout:12];
    out[@"jsonCls"] = json ? NSStringFromClass([json class]) : @"nil";
    [self probeOneboxShape:json into:out prefix:@"box"];
    [self extractOnebox:json into:out prefix:@"box"];
    return out;
}

- (void)probeOneboxShape:(id)json into:(NSMutableDictionary *)out prefix:(NSString *)prefix {
    if (![json respondsToSelector:NSSelectorFromString(@"objectForKey:")]) {
        out[[prefix stringByAppendingString:@"NotDict"]] = @"1";
        return;
    }
    id data = [json objectForKey:@"data"];
    if (![data respondsToSelector:NSSelectorFromString(@"objectForKey:")]) data = json;
    if (![data respondsToSelector:NSSelectorFromString(@"objectForKey:")]) {
        out[[prefix stringByAppendingString:@"NoData"]] =
            data ? NSStringFromClass([data class]) : @"nil";
        return;
    }
    out[[prefix stringByAppendingString:@"DataKeys"]] =
        [[data allKeys] componentsJoinedByString:@","];
    id onebox = [data objectForKey:@"onebox"];
    out[[prefix stringByAppendingString:@"OneboxRaw"]] = onebox ? XKDescribe(onebox, 260) : @"(none)";
}

- (void)extractOnebox:(id)json into:(NSMutableDictionary *)out prefix:(NSString *)prefix {
    if (![json respondsToSelector:NSSelectorFromString(@"objectForKey:")]) return;
    id data = [json objectForKey:@"data"];
    if (![data respondsToSelector:NSSelectorFromString(@"objectForKey:")]) data = json;
    if (![data respondsToSelector:NSSelectorFromString(@"objectForKey:")]) return;
    id onebox = [data objectForKey:@"onebox"];
    if (![onebox respondsToSelector:NSSelectorFromString(@"objectForKey:")]) return;

    NSString *p = [prefix stringByAppendingString:@"Onebox"];
    out[[p stringByAppendingString:@"Type"]] = XKStr([onebox objectForKey:@"model_type"]) ?: @"";
    id user = [onebox objectForKey:@"onebox_user"];
    if ([user respondsToSelector:NSSelectorFromString(@"objectForKey:")]) {
        out[[p stringByAppendingString:@"UserId"]] = XKStr([user objectForKey:@"id"]) ?: @"";
        out[[p stringByAppendingString:@"Title"]] = XKStr([user objectForKey:@"title"]) ?: @"";
        out[[p stringByAppendingString:@"Desc"]] = XKStr([user objectForKey:@"desc"]) ?: @"";
    }
}


- (NSString *)oneboxUserIdForKeyword:(NSString *)keyword nick:(NSString **)nickOut {
    NSDictionary *box = [self oneboxForKeyword:keyword];
    NSString *type = XKStr(box[@"boxOneboxType"]);
    NSString *uid = XKStr(box[@"boxOneboxUserId"]);
    NSString *title = XKStr(box[@"boxOneboxTitle"]);
    XKLogEvent(@{@"tag": @"block", @"step": @"onebox-hit", @"keyword": keyword,
                 @"type": type ?: @"", @"userId": uid ?: @"", @"title": title ?: @""});
    if (![type isEqualToString:@"onebox_user"] || !XKLooksLikeUserId(uid)) return nil;
    if (nickOut) *nickOut = title ?: @"";
    return uid;
}

#pragma mark - 环境自检

- (void)diagnose { [self diagnoseWithKeyword:nil]; }

- (void)diagnoseWithKeyword:(NSString *)keyword {
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    info[@"tag"] = @"block";
    info[@"step"] = @"diagnose";

    NSArray<NSString *> *classes = @[@"XYUserAPIService", @"XYPMAPIRouter", @"XYPMMessageNetworkManager",
                                     @"XYPMUserDataManager", @"XYPHUser"];
    NSMutableDictionary *present = [NSMutableDictionary dictionary];
    for (NSString *name in classes) present[name] = NSClassFromString(name) ? @YES : @NO;
    info[@"classes"] = present;

    Class svcClass = NSClassFromString(@"XYUserAPIService");
    SEL shared = NSSelectorFromString(@"shared");
    id svc = (svcClass && [svcClass respondsToSelector:shared])
           ? ((id (*)(id, SEL))objc_msgSend)(svcClass, shared) : nil;
    info[@"searchSelector"] = (svc && [svc respondsToSelector:NSSelectorFromString(@"searchUser:page:rows:")]) ? @YES : @NO;
    info[@"blacklistSelector"] = (svc && [svc respondsToSelector:NSSelectorFromString(@"myUserBlackListStartWithLastUserId:pageSize:")]) ? @YES : @NO;

    Class netClass = NSClassFromString(@"XYPMMessageNetworkManager");
    SEL sharedMgr = NSSelectorFromString(@"sharedManager");
    id mgr = (netClass && [netClass respondsToSelector:sharedMgr])
           ? ((id (*)(id, SEL))objc_msgSend)(netClass, sharedMgr) : nil;
    info[@"blockSelector"] = (mgr && [mgr respondsToSelector:NSSelectorFromString(@"blockUserWithUserId:")]) ? @YES : @NO;

    XKLogEvent(info);

    if (!keyword.length) return;
    dispatch_async(self.workQueue, ^{
        NSArray *users = [self searchUsers:keyword];
        NSMutableArray *names = [NSMutableArray array];
        for (id u in users) {
            [names addObject:[NSString stringWithFormat:@"%@/%@/%@",
                              XKUserIdOf(u) ?: @"-", XKRedIdOf(u) ?: @"-", XKNickOf(u) ?: @"-"]];
        }
        XKLogEvent(@{@"tag": @"block", @"step": @"diagnose-search", @"keyword": keyword,
                     @"count": @(users.count), @"users": names});
    });
}

#pragma mark - 启动自检（动态分析用）

/// diag.txt：每行一个账号；单独一行写 block 就真拉黑，写 unblock 就取消拉黑。
- (void)autoDiagnoseFromFile {
    NSString *path = [XKLogDirectory() stringByAppendingPathComponent:@"diag.txt"];
    NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    if (!text.length) return;

    NSMutableArray<NSString *> *accounts = [NSMutableArray array];
    BOOL doUnblock = NO, doBlock = NO;
    for (NSString *raw in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *line = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (!line.length) continue;
        NSString *low = [line lowercaseString];
        if ([low isEqualToString:@"block"]) { doBlock = YES; continue; }
        if ([low isEqualToString:@"unblock"]) { doUnblock = YES; continue; }
        [accounts addObject:line];
    }

    XKLogEvent(@{@"tag": @"block", @"step": @"auto-start", @"count": @(accounts.count),
                 @"block": @(doBlock), @"unblock": @(doUnblock), @"accounts": accounts});

    if (!accounts.count) {
        [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
        return;
    }

    NSString *first = accounts.firstObject.lowercaseString;
    if ([first hasPrefix:@"onebox"]) {
        NSString *kw = [accounts.firstObject substringFromIndex:6];
        kw = [kw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        dispatch_async(self.workQueue, ^{
            NSDictionary *r = [self oneboxForKeyword:kw];
            XKLogEvent(@{@"tag": @"block", @"step": @"onebox", @"keyword": kw,
                         @"result": XKDescribe(r, 2200) ?: @"(nil)"});
            [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
        });
        return;
    }

    if (!doUnblock) {
        // 走和面板完全相同的批量逻辑，日志里能看到每条的 item / verified
        [self blockAccounts:accounts progress:^(NSString *line) { } finished:^(NSString *summary) {
            XKLogEvent(@{@"tag": @"block", @"step": @"auto-batch-done", @"summary": summary ?: @""});
            [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
        }];
        return;
    }

    // 取消拉黑：单账号探测
    NSString *keyword = accounts.firstObject;
    dispatch_async(self.workQueue, ^{
        NSArray *users = [self searchUsers:keyword];
        id picked = XKPickUser(users, keyword);
        NSString *userId = picked ? XKUserIdOf(picked) : (XKLooksLikeUserId(keyword) ? keyword : nil);
        XKLogEvent(@{@"tag": @"block", @"step": @"auto-search", @"keyword": keyword,
                     @"count": @(users.count), @"picked": userId ?: @"(nil)"});
        if (userId.length) {
            NSDictionary *r = [self blockUserId:userId isBlocked:NO];
            XKLogEvent(@{@"tag": @"block", @"step": @"auto-apply", @"userId": userId,
                         @"blocked": @NO, @"result": XKDescribe(r, 300) ?: @""});
            [NSThread sleepForTimeInterval:1.5];
            NSSet *ids = [self blacklistSnapshot];
            XKLogEvent(@{@"tag": @"block", @"step": @"auto-verify", @"userId": userId,
                         @"inBlacklist": @([ids containsObject:userId]), @"size": @(ids.count)});
        }
        XKLogEvent(@{@"tag": @"block", @"step": @"auto-done"});
        [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
    });
}

#pragma mark - 批量

- (void)blockAccounts:(NSArray<NSString *> *)accounts
             progress:(void (^)(NSString *))progress
             finished:(void (^)(NSString *))finished {
    self.cancelled = NO;
    NSMutableArray *list = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSString *raw in accounts) {
        NSString *line = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!line.length) continue;
        if ([seen containsObject:line]) continue;
        [seen addObject:line];
        [list addObject:line];
    }
    if (!list.count) {
        if (finished) finished(@"没有可处理的账号");
        return;
    }

    dispatch_async(self.workQueue, ^{
        NSInteger ok = 0, fail = 0;
        NSMutableArray<NSDictionary *> *results = [NSMutableArray array];

        for (NSUInteger i = 0; i < list.count; i++) {
            if (self.cancelled) break;
            NSString *account = list[i];
            NSDictionary *r = [self resolveAndBlock:account];
            BOOL success = [r[@"ok"] boolValue];
            if (success) ok++; else fail++;

            NSMutableDictionary *item = [NSMutableDictionary dictionary];
            item[@"account"] = account;
            item[@"nick"] = r[@"nick"] ?: @"";
            item[@"userId"] = r[@"userId"] ?: @"";
            item[@"ok"] = @(success);
            item[@"detail"] = r[@"detail"] ?: @"";
            [results addObject:item];

            NSString *mark = success ? @"…" : @"✗";
            NSString *nick = [r[@"nick"] length] ? [NSString stringWithFormat:@"（%@）", r[@"nick"]] : @"";
            NSString *line = [NSString stringWithFormat:@"%@ %@%@ %@", mark, account, nick, r[@"detail"] ?: @""];
            XKLogEvent(@{@"tag": @"block", @"step": @"item", @"account": account,
                         @"ok": @(success), @"detail": r[@"detail"] ?: @"", @"userId": r[@"userId"] ?: @""});
            dispatch_async(dispatch_get_main_queue(), ^{ if (progress) progress(line); });

            if (i + 1 < list.count) {
                for (NSInteger t = 0; t < 6 && !self.cancelled; t++) {
                    [NSThread sleepForTimeInterval:0.1];
                }
            }
        }

        // 整批结束后只拉一次黑名单，判断哪些真的进去了
        NSSet *blacklist = [NSSet set];
        if (ok > 0) {
            [NSThread sleepForTimeInterval:1.5];
            blacklist = [self blacklistSnapshot];
        }

        NSInteger verifiedCount = 0;
        for (NSDictionary *item in results) {
            if (![item[@"ok"] boolValue]) continue;
            NSString *userId = item[@"userId"];
            BOOL verified = userId.length && [blacklist containsObject:userId];
            if (verified) verifiedCount++;
            NSString *mark = verified ? @"✓" : @"⚠";
            NSString *nick = [item[@"nick"] length] ? [NSString stringWithFormat:@"（%@）", item[@"nick"]] : @"";
            NSString *detail = verified ? @"已拉黑（黑名单已确认）" : (item[@"detail"] ?: @"已下发");
            NSString *line = [NSString stringWithFormat:@"%@ %@%@ %@", mark, item[@"account"], nick, detail];
            XKLogEvent(@{@"tag": @"block", @"step": @"verified", @"account": item[@"account"],
                         @"userId": userId ?: @"", @"verified": @(verified)});
            dispatch_async(dispatch_get_main_queue(), ^{ if (progress) progress(line); });
        }

        NSString *summary = [NSString stringWithFormat:@"完成：成功 %ld（黑名单确认 %ld），失败 %ld",
                             (long)ok, (long)verifiedCount, (long)fail];
        XKLogEvent(@{@"tag": @"block", @"step": @"batch-done", @"ok": @(ok),
                     @"verified": @(verifiedCount), @"fail": @(fail)});
        dispatch_async(dispatch_get_main_queue(), ^{ if (finished) finished(summary); });
    });
}

@end

