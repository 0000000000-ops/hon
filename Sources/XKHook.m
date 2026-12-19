#import "XKHook.h"
#import "XKCommon.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <UIKit/UIKit.h>

static void XKLogUserModel(NSString *step, id user, NSString *_Nullable extra) {
    if (!user) return;
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    info[@"tag"] = @"hook";
    info[@"step"] = step;
    info[@"cls"] = NSStringFromClass([user class]);
    for (NSString *key in @[@"userId", @"redId", @"nickname", @"name", @"blocked"]) {
        @try {
            id v = [user valueForKey:key];
            if (v) info[key] = [v description];
        } @catch (__unused NSException *e) { }
    }
    if (extra) info[@"extra"] = extra;
    XKLogEvent(info);
}

#pragma mark - 原生拉黑：模型层

static IMP XKOrigBlockThisModel = NULL;
static void XKHookBlockThisModel(id self, SEL _cmd, BOOL blocked, id handler) {
    XKLogUserModel(@"native-block-model", self, blocked ? @"isBlocked=YES" : @"isBlocked=NO");
    if (XKOrigBlockThisModel) ((void (*)(id, SEL, BOOL, id))XKOrigBlockThisModel)(self, _cmd, blocked, handler);
}

#pragma mark - 原生拉黑：本地数据层

static IMP XKOrigBlockUserId = NULL;
static void XKHookBlockUserId(id self, SEL _cmd, id userId, BOOL blocked) {
    XKLogEvent(@{@"tag": @"hook", @"step": @"native-block-data",
                 @"userId": userId ? [userId description] : @"", @"isBlocked": @(blocked)});
    if (XKOrigBlockUserId) ((void (*)(id, SEL, id, BOOL))XKOrigBlockUserId)(self, _cmd, userId, blocked);
}

#pragma mark - 原生拉黑：消息网络层

static IMP XKOrigChangeBlockStatus = NULL;
static void XKHookChangeBlockStatus(id self, SEL _cmd, id userId, BOOL blocked) {
    XKLogEvent(@{@"tag": @"hook", @"step": @"native-block-net",
                 @"userId": userId ? [userId description] : @"", @"isBlocked": @(blocked)});
    if (XKOrigChangeBlockStatus) ((void (*)(id, SEL, id, BOOL))XKOrigChangeBlockStatus)(self, _cmd, userId, blocked);
}

#pragma mark - 搜索页：关键词 / 结果模型

static IMP XKOrigSearchKeyword = NULL;
static void XKHookSearchKeyword(id self, SEL _cmd, id keyword) {
    XKLogEvent(@{@"tag": @"hook", @"step": @"search-keyword",
                 @"keyword": keyword ? [keyword description] : @""});
    if (XKOrigSearchKeyword) ((void (*)(id, SEL, id))XKOrigSearchKeyword)(self, _cmd, keyword);
}

static IMP XKOrigSetSearchUsers = NULL;
static void XKHookSetSearchUsers(id self, SEL _cmd, id users) {
    NSMutableArray *dump = [NSMutableArray array];
    if ([users isKindOfClass:NSArray.class]) {
        for (id item in (NSArray *)users) {
            if (dump.count >= 8) break;
            NSMutableDictionary *one = [NSMutableDictionary dictionary];
            one[@"cls"] = NSStringFromClass([item class]);
            for (NSString *key in @[@"userId", @"redId", @"nickname", @"name"]) {
                @try {
                    id v = [item valueForKey:key];
                    if (v) one[key] = [v description];
                } @catch (__unused NSException *e) { }
            }
            @try {
                id inner = [item valueForKey:@"user"];
                if (inner) {
                    one[@"userCls"] = NSStringFromClass([inner class]);
                    for (NSString *key in @[@"userId", @"redId", @"nickname", @"name"]) {
                        id v = [inner valueForKey:key];
                        if (v) one[[@"user." stringByAppendingString:key]] = [v description];
                    }
                }
            } @catch (__unused NSException *e) { }
            [dump addObject:one];
        }
    }
    XKLogEvent(@{@"tag": @"hook", @"step": @"search-users-set",
                 @"count": @([users isKindOfClass:NSArray.class] ? [(NSArray *)users count] : 0),
                 @"items": dump});
    if (XKOrigSetSearchUsers) ((void (*)(id, SEL, id))XKOrigSetSearchUsers)(self, _cmd, users);
}

static IMP XKOrigSRUser = NULL;
static id XKHookSRUser(id self, SEL _cmd) {
    id user = XKOrigSRUser ? ((id (*)(id, SEL))XKOrigSRUser)(self, _cmd) : nil;
    XKLogUserModel(@"search-cell-user", user, nil);
    return user;
}

#pragma mark - 安装

static BOOL XKHookReplace(Class cls, NSString *selName, IMP newImp, IMP *origOut) {
    if (!cls) return NO;
    SEL sel = NSSelectorFromString(selName);
    Method method = class_getInstanceMethod(cls, sel);
    if (!method) return NO;
    if (origOut && !*origOut) *origOut = method_getImplementation(method);
    method_setImplementation(method, newImp);
    return YES;
}

static BOOL XKHookReplaceClassMethod(Class cls, NSString *selName, IMP newImp, IMP *origOut) {
    if (!cls) return NO;
    SEL sel = NSSelectorFromString(selName);
    Method method = class_getClassMethod(cls, sel);
    if (!method) return NO;
    if (origOut && !*origOut) *origOut = method_getImplementation(method);
    method_setImplementation(method, newImp);
    return YES;
}

@implementation XKHook

+ (instancetype)shared {
    static XKHook *hook = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ hook = [XKHook new]; });
    return hook;
}

- (void)install {
    NSMutableDictionary *report = [NSMutableDictionary dictionary];

    Class baseUser = NSClassFromString(@"XYPHBaseUser");
    report[@"blockThisModel"] = @(XKHookReplace(baseUser, @"blockThisModel:completionHandler:",
                                                (IMP)XKHookBlockThisModel, &XKOrigBlockThisModel));

    Class dataMgr = NSClassFromString(@"XYPMUserDataManager");
    report[@"blockUserWithId"] = @(XKHookReplaceClassMethod(dataMgr, @"blockUserWithId:isBlocked:",
                                                            (IMP)XKHookBlockUserId, &XKOrigBlockUserId));

    Class netMgr = NSClassFromString(@"XYPMMessageNetworkManager");
    report[@"changeBlockStatus"] = @(XKHookReplace(netMgr, @"changeBlockStatusWithUserId:isBlocked:",
                                                   (IMP)XKHookChangeBlockStatus, &XKOrigChangeBlockStatus));

    Class searchVC = NSClassFromString(@"XYPMBaseSearchViewController");
    report[@"searchKeyword"] = @(XKHookReplace(searchVC, @"searchKeyword:",
                                               (IMP)XKHookSearchKeyword, &XKOrigSearchKeyword));
    // setSearchUsers: 来自属性合成 setter，定义在父类时也能取到
    report[@"setSearchUsers"] = @(XKHookReplace(searchVC, @"setSearchUsers:",
                                                (IMP)XKHookSetSearchUsers, &XKOrigSetSearchUsers));

    Class srCell = NSClassFromString(@"XYPHSRUsersCellModel");
    report[@"srCellUser"] = @(XKHookReplace(srCell, @"user", (IMP)XKHookSRUser, &XKOrigSRUser));

    report[@"tag"] = @"hook";
    report[@"step"] = @"install";
    XKLogEvent(report);
}

@end

