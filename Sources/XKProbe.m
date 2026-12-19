#import "XKProbe.h"
#import "XKCommon.h"

static NSArray *XKFindChatLists(UIViewController *vc, NSInteger depth) {
    if (!vc || depth > 14) return nil;
    @try {
        id value = [vc valueForKey:@"chatLists"];
        if ([value isKindOfClass:NSArray.class] && [value count]) return value;
    } @catch (__unused NSException *e) { }
    if (vc.presentedViewController) {
        NSArray *found = XKFindChatLists(vc.presentedViewController, depth + 1);
        if (found) return found;
    }
    for (UIViewController *child in vc.childViewControllers) {
        NSArray *found = XKFindChatLists(child, depth + 1);
        if (found) return found;
    }
    if ([vc isKindOfClass:UINavigationController.class]) return XKFindChatLists(((UINavigationController *)vc).topViewController, depth + 1);
    if ([vc isKindOfClass:UITabBarController.class]) return XKFindChatLists(((UITabBarController *)vc).selectedViewController, depth + 1);
    return nil;
}

static id XKUnwrapChat(id item) {
    if (!item) return nil;
    @try {
        id chatId = [item valueForKey:@"chatId"];
        if (chatId) return item;
    } @catch (__unused NSException *e) { }
    for (NSString *key in @[@"chat", @"chatModel", @"model", @"messageChatModel"]) {
        @try {
            id inner = [item valueForKey:key];
            if (inner && [inner valueForKey:@"chatId"]) return inner;
        } @catch (__unused NSException *e) { }
    }
    return item;
}

static id XKBufferManager(void) {
    Class cls = NSClassFromString(@"XYPMMessageDataBufferManager");
    if (!cls) return nil;
    SEL sel = NSSelectorFromString(@"sharedInstance");
    if (![cls respondsToSelector:sel]) return nil;
    @try {
        return ((id (*)(id, SEL))objc_msgSend)(cls, sel);
    } @catch (__unused NSException *e) {
        return nil;
    }
}

@implementation XKProbe

+ (instancetype)shared {
    static XKProbe *probe = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ probe = [XKProbe new]; });
    return probe;
}

+ (BOOL)isChatModel:(id)object {
    Class cls = NSClassFromString(@"XYPMMessageChatModel");
    return cls && object && [object isKindOfClass:cls];
}

+ (BOOL)isChatSetModel:(id)object {
    if (!object) return NO;
    NSString *name = NSStringFromClass([object class]);
    return [name containsString:@"ChatSet"] || [name containsString:@"Chatset"];
}

- (void)install {
    XKLogEvent(@{ @"tag": @"probe", @"message": @"ready",
                  @"chatModel": NSClassFromString(@"XYPMMessageChatModel") ? @YES : @NO,
                  @"chatSetModel": NSClassFromString(@"XYPMMessageChatSetModel") ? @YES : @NO,
                  @"buffer": XKBufferManager() ? @YES : @NO });
}

- (NSArray *)chatListRaw {
    NSArray *lists = nil;
    for (UIWindow *window in UIApplication.sharedApplication.windows) {
        if (window.tag == 0x584B) continue;
        lists = XKFindChatLists(window.rootViewController, 0);
        if (lists.count) break;
    }
    if (!lists.count) {
        id manager = XKBufferManager();
        @try {
            id all = [manager valueForKey:@"sortedAllChats"];
            if ([all isKindOfClass:NSArray.class]) lists = all;
        } @catch (__unused NSException *e) { }
    }
    return [lists isKindOfClass:NSArray.class] ? [lists copy] : @[];
}

- (NSArray *)chatModels {
    NSArray *raw = [self chatListRaw];
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:raw.count];
    for (id item in raw) {
        id chat = XKUnwrapChat(item);
        if (chat) [out addObject:chat];
    }
    return out;
}

- (NSString *)listSummary {
    NSArray *items = [self chatModels];
    NSUInteger chats = 0, sets = 0;
    for (id item in items) {
        if ([XKProbe isChatModel:item]) chats++;
        else if ([XKProbe isChatSetModel:item]) sets++;
    }
    if (!items.count) return @"没检测到会话列表：请先切到“消息”页面（底部消息 tab）";
    return [NSString stringWithFormat:@"%lu 个会话 + %lu 个消息分组（共 %lu 项）",
            (unsigned long)chats, (unsigned long)sets, (unsigned long)items.count];
}

- (NSArray<NSString *> *)deleteAllWithReport {
    id manager = XKBufferManager();
    if (!manager) return @[@"当前版本没有 XYPMMessageDataBufferManager"];

    NSArray *items = [self chatModels];   // 已经是快照，删除过程中不会被改
    if (!items.count) return @[@"没拿到会话列表：请先停在“消息”页面，并确认已经登录"];

    SEL deleteChat = NSSelectorFromString(@"deleteChatWithChat:needNotification:");
    SEL deleteSet = NSSelectorFromString(@"deleteChatSetWithId:type:needNotification:");

    NSMutableArray<NSString *> *report = [NSMutableArray array];
    [report addObject:[NSString stringWithFormat:@"开始：%@", [self listSummary]]];

    NSInteger okChat = 0, okSet = 0, skipped = 0, failed = 0;
    for (id item in items) {
        @autoreleasepool {
            @try {
                if ([XKProbe isChatModel:item]) {
                    // 原生左滑删除实测就是这一条：deleteChatWithChat:needNotification:NO
                    // 群里也用这一条（quit:YES 是退群，不能用）
                    if ([manager respondsToSelector:deleteChat]) {
                        ((void (*)(id, SEL, id, BOOL))objc_msgSend)(manager, deleteChat, item, NO);
                        okChat++;
                    } else {
                        skipped++;
                    }
                } else if ([XKProbe isChatSetModel:item]) {
                    id setId = nil, type = nil;
                    @try {
                        setId = [item valueForKey:@"chatId"];
                        type = [item valueForKey:@"type"];
                    } @catch (__unused NSException *e) { }
                    if ([manager respondsToSelector:deleteSet] && setId) {
                        ((void (*)(id, SEL, id, id, BOOL))objc_msgSend)(manager, deleteSet, setId, type ?: @"", NO);
                        okSet++;
                    } else {
                        skipped++;
                    }
                } else {
                    skipped++;
                }
            } @catch (NSException *exception) {
                failed++;
                [report addObject:[NSString stringWithFormat:@"失败：%@ %@", NSStringFromClass([item class]),
                                   exception.reason ?: @"exception"]];
            }
        }
    }
    [report addObject:[NSString stringWithFormat:@"完成：会话 %ld，分组 %ld，跳过 %ld，失败 %ld",
                       (long)okChat, (long)okSet, (long)skipped, (long)failed]];
    XKLogEvent(@{ @"tag": @"delete-all", @"report": report,
                  @"chat": @(okChat), @"set": @(okSet), @"skip": @(skipped), @"fail": @(failed) });
    return report;
}

/// 消息页刷新：9.53 的 XYPMMessageCenterViewController 实测有
/// pullToRefresh / refreshData / refresh / reloadChatList / refreshCurrentPage
- (NSString *)refreshMessageList {
    Class centerClass = NSClassFromString(@"XYPMMessageCenterViewController");
    if (!centerClass) return @"当前版本没有消息页控制器";

    __block UIViewController *center = nil;
    for (UIWindow *window in UIApplication.sharedApplication.windows) {
        if (window.tag == 0x584B) continue;
        XKWalkViewControllers(window.rootViewController, 0, ^(UIViewController *vc) {
            if (center) return;
            if ([vc isKindOfClass:centerClass]) center = vc;
        });
        if (center) break;
    }
    if (!center) return @"请先切到“消息”页面再刷新";

    NSArray<NSString *> *candidates = @[@"pullToRefresh", @"refreshData", @"refresh", @"reloadChatList"];
    for (NSString *name in candidates) {
        SEL sel = NSSelectorFromString(name);
        if (![center respondsToSelector:sel]) continue;
        @try {
            ((void (*)(id, SEL))objc_msgSend)(center, sel);
            XKLogEvent(@{ @"tag": @"refresh", @"selector": name });
            return [NSString stringWithFormat:@"已刷新消息列表（%@）", name];
        } @catch (NSException *exception) {
            XKLogEvent(@{ @"tag": @"refresh", @"selector": name, @"error": exception.reason ?: @"" });
        }
    }
    return @"消息页没有可用的刷新方法";
}

@end
