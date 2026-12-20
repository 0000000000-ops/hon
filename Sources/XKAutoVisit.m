#import "XKAutoVisit.h"
#import "XKCommon.h"
#import "XKBlock.h"
#import "XKHeadlessComment.h"
#import "XKNetHarvest.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

#pragma mark - 只追加的桥接声明（不修改 XKBlock.h）
@interface XKBlock (XKAutoVisitBridge)
- (NSString *)oneboxUserIdForKeyword:(NSString *)keyword nick:(NSString **)nickOut;
@end

#pragma mark - 基础工具

static void XKALog(NSString *step, NSDictionary *detail) {
    NSMutableDictionary *event = [detail mutableCopy] ?: [NSMutableDictionary dictionary];
    event[@"tag"] = @"autovisit";
    event[@"step"] = step;
    XKLogEvent(event);
}

/// 递归找某个类的所有子 view
static void XKACollectViews(UIView *root, Class cls, NSMutableArray *out) {
    if (!root) return;
    if ([root isKindOfClass:cls]) [out addObject:root];
    for (UIView *sub in root.subviews) XKACollectViews(sub, cls, out);
}

/// 递归找可点击控件（UIButton）里标题/辅助标题含关键词的
static UIButton *XKAFindButton(UIView *root, NSArray<NSString *> *keywords) {
    for (UIView *sub in root.subviews) {
        if ([sub isKindOfClass:UIButton.class]) {
            UIButton *btn = (UIButton *)sub;
            NSString *title = btn.currentTitle ?: @"";
            NSString *access = btn.accessibilityLabel ?: @"";
            for (NSString *kw in keywords) {
                if ([title containsString:kw] || [access containsString:kw]) return btn;
            }
        }
        UIButton *found = XKAFindButton(sub, keywords);
        if (found) return found;
    }
    return nil;
}

#pragma mark - XKAutoVisit

@interface XKAutoVisit ()
@property(nonatomic) BOOL running;
@property(nonatomic, strong) NSArray<NSString *> *targets;
@property(nonatomic) NSUInteger index;
@property(nonatomic, copy) void (^progress)(NSString *line);
@property(nonatomic, weak) UIViewController *anchor;
@property(nonatomic, weak) UINavigationController *nav;
@property(nonatomic, strong) NSMutableArray<NSString *> *resolvedUserIDs;
@property(nonatomic) BOOL stopped;
@end

@implementation XKAutoVisit

+ (instancetype)shared {
    static XKAutoVisit *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [[self alloc] init]; });
    return instance;
}

- (void)stop {
    self.stopped = YES;
    XKALog(@"stopped", @{@"index":@(self.index)});
}

- (void)report:(NSString *)line {
    XKALog(@"progress", @{@"line":line ?: @""});
    if (self.progress) self.progress(line ?: @"");
}

- (void)startWithTargets:(NSArray<NSString *> *)targets onProgress:(void (^)(NSString *))onProgress {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self startWithTargets:targets onProgress:onProgress];
        });
        return;
    }
    if (self.running) { [self report:@"已在运行中"]; return; }
    self.running = YES;
    self.stopped = NO;
    self.targets = targets ?: @[];
    self.index = 0;
    self.progress = [onProgress copy];
    self.resolvedUserIDs = [NSMutableArray array];

    UIViewController *top = XKTopViewController();
    self.anchor = top;
    self.nav = top.navigationController;
    if (!self.nav) {
        [self report:@"找不到导航栈，无法自动导航"];
        self.running = NO;
        return;
    }
    [self report:[NSString stringWithFormat:@"开始自动访问，共 %lu 个号", (unsigned long)self.targets.count]];
    [self visitNext];
}

/// 处理下一个目标
- (void)visitNext {
    if (self.stopped || self.index >= self.targets.count) {
        [self finishAll];
        return;
    }
    NSString *key = self.targets[self.index];
    [self report:[NSString stringWithFormat:@"[%lu/%lu] 解析 %@",
        (unsigned long)(self.index + 1), (unsigned long)self.targets.count, key]];

    // 红书号 -> userId
    NSString *userID = nil;
    if (key.length == 24) userID = key; // 已经是 24 位 userId
    if (!userID) {
        @try { userID = [[XKBlock shared] oneboxUserIdForKeyword:key nick:NULL]; }
        @catch (NSException *exception) { XKALog(@"resolve-throw", @{@"key":key, @"error":exception.reason ?: @""}); }
    }
    if (!userID.length) {
        [self report:[NSString stringWithFormat:@"%@ 解析失败，跳过", key]];
        self.index += 1;
        [self performSelector:@selector(visitNext) withObject:nil afterDelay:0.3];
        return;
    }
    [self.resolvedUserIDs addObject:userID];
    [self report:[NSString stringWithFormat:@"%@ -> userId %@", key, userID]];
    [self openProfileForUserID:userID];
}

/// push 目标博主主页
- (void)openProfileForUserID:(NSString *)userID {
    Class profileCls = NSClassFromString(@"XYPFProfileViewController");
    SEL initSel = NSSelectorFromString(@"initWithUserId:name:placeholderAvatarUrl:mode:targetTab:channelType:fromNoteID:");
    Method m = profileCls ? class_getInstanceMethod(profileCls, initSel) : NULL;
    const char *enc = m ? method_getTypeEncoding(m) : NULL;
    if (!enc || strcmp(enc, "@72@0:8@16@24@32Q40@48@56@64") != 0) {
        [self report:@"主页 init ABI 不匹配，跳过该号"];
        XKALog(@"profile-abi-mismatch", @{@"userId":userID, @"enc":enc ? [NSString stringWithUTF8String:enc] : @"nil"});
        self.index += 1;
        [self performSelector:@selector(visitNext) withObject:nil afterDelay:0.3];
        return;
    }
    id profile = nil;
    @try {
        profile = ((id (*)(id, SEL, id, id, id, NSUInteger, id, id, id))objc_msgSend)(
            [profileCls alloc], initSel, userID, nil, nil, (NSUInteger)0, nil, nil, nil);
    } @catch (NSException *exception) {
        XKALog(@"profile-init-throw", @{@"error":exception.reason ?: @""});
    }
    if (!profile || !self.nav) {
        [self report:@"主页构造失败，跳过该号"];
        self.index += 1;
        [self performSelector:@selector(visitNext) withObject:nil afterDelay:0.3];
        return;
    }
    @try { [self.nav pushViewController:profile animated:NO]; }
    @catch (NSException *exception) {
        XKALog(@"profile-push-throw", @{@"error":exception.reason ?: @""});
    }
    [self report:[NSString stringWithFormat:@"已打开 %@ 的主页，等待加载", userID]];
    [self performSelector:@selector(tapFirstNote) withObject:nil afterDelay:1.2];
}

/// 主页加载后，找到第一个笔记 cell 并模拟点击
- (void)tapFirstNote {
    if (self.stopped) { [self finishAll]; return; }
    UIViewController *top = XKTopViewController();
    UIView *view = top.view;
    NSMutableArray *collections = [NSMutableArray array];
    XKACollectViews(view, UICollectionView.class, collections);
    XKALog(@"find-collection", @{@"count":@(collections.count), @"top":NSStringFromClass([top class]) ?: @"?"});

    BOOL tapped = NO;
    for (UICollectionView *cv in collections) {
        NSInteger sections = ((NSInteger (*)(id, SEL))objc_msgSend)(cv, NSSelectorFromString(@"numberOfSections"));
        if (sections <= 0) continue;
        NSInteger rows = ((NSInteger (*)(id, SEL, NSInteger))objc_msgSend)(cv, NSSelectorFromString(@"numberOfItemsInSection:"), 0);
        if (rows <= 0) continue;
        NSIndexPath *ip = [NSIndexPath indexPathForItem:0 inSection:0];
        id delegate = cv.delegate;
        SEL tapSel = NSSelectorFromString(@"collectionView:didSelectItemAtIndexPath:");
        if (delegate && [delegate respondsToSelector:tapSel]) {
            @try {
                ((void (*)(id, SEL, id, id))objc_msgSend)(delegate, tapSel, cv, ip);
                tapped = YES;
                XKALog(@"tap-note", @{@"cv":NSStringFromClass([cv class]) ?: @"?"});
            } @catch (NSException *exception) {
                XKALog(@"tap-note-throw", @{@"error":exception.reason ?: @""});
            }
            break;
        }
    }
    if (!tapped) {
        [self report:@"没找到可点击的笔记 cell，跳过该号"];
        XKALog(@"no-note-cell", @{});
        self.index += 1;
        [self popAndContinue];
        return;
    }
    [self report:@"已点开第一条笔记，等待评论区"];
    [self performSelector:@selector(tapCommentEntry) withObject:nil afterDelay:1.5];
}

/// 笔记详情出现后，找评论入口点击（触发 App 请求评论列表）
- (void)tapCommentEntry {
    if (self.stopped) { [self finishAll]; return; }
    UIViewController *top = XKTopViewController();
    UIView *view = top.view;
    XKALog(@"detail-top", @{@"class":NSStringFromClass([top class]) ?: @"?"});

    // 先试 UIButton 标题/辅助标题含"评论"或"comment"
    UIButton *btn = XKAFindButton(view, @[@"评论", @"Comment", @"comment", @"共"]);
    if (btn) {
        @try { [btn sendActionsForControlEvents:UIControlEventTouchUpInside]; }
        @catch (NSException *exception) { XKALog(@"comment-btn-throw", @{@"error":exception.reason ?: @""}); }
        [self report:@"已点评论入口，等待抓评论"];
        XKALog(@"tap-comment-button", @{});
    } else {
        // 退路：找 didClickCommentAndAt 所在交互区并调用
        BOOL called = NO;
        NSMutableArray *collections = [NSMutableArray array];
        XKACollectViews(view, UICollectionView.class, collections);
        for (UICollectionView *cv in collections) {
            id delegate = cv.delegate;
            SEL sel = NSSelectorFromString(@"didClickCommentAndAt");
            if (delegate && [delegate respondsToSelector:sel]) {
                @try { ((void (*)(id, SEL))objc_msgSend)(delegate, sel); called = YES; }
                @catch (__unused NSException *exception) {}
                break;
            }
        }
        XKALog(@"comment-entry", @{@"button":@(btn != nil), @"delegateCalled":@(called)});
        if (!called) [self report:@"没找到评论入口，本条靠 hook 被动等待"];
    }
    // 给 XKNetHarvest 时间抓评论；抓完自动关注+私信由 XKProspect 链路处理
    [self performSelector:@selector(afterCommentWait) withObject:nil afterDelay:3.0];
}

- (void)afterCommentWait {
    if (self.stopped) { [self finishAll]; return; }
    [self report:@"本条评论区已停留，后台补抓后返回"];
    // 纯后台补抓：用刚才评论区请求模板里的 noteId，让 App 自带签名再请求一次评论列表，
    // XKNetHarvest 在后台抓（不跳页、不手动），验证纯后台链路可行性。
    NSDictionary *tpl = [[XKNetHarvest shared] commentTemplate];
    NSString *noteID = [tpl[@"query"] isKindOfClass:NSDictionary.class] ? tpl[@"query"][@"note_id"] : nil;
    if (noteID.length && [[XKHeadlessComment shared] hasTemplate]) {
        [[XKHeadlessComment shared] harvestCommentsForNoteID:noteID completion:^(NSUInteger cnt, NSString *reason) {
            [self report:[NSString stringWithFormat:@"后台补抓 %lu 条 (%@)", (unsigned long)cnt, reason ?: @""]];
        }];
    }
    self.index += 1;
    [self popAndContinue];
}

/// pop 回主页再继续下一个；直接 pop 到锚点则由 finishAll 处理
- (void)popAndContinue {
    if (self.nav) {
        @try { [self.nav popToViewController:self.anchor animated:NO]; }
        @catch (__unused NSException *exception) {}
    }
    [self performSelector:@selector(visitNext) withObject:nil afterDelay:0.5];
}

- (void)finishAll {
    self.running = NO;
    [self report:[NSString stringWithFormat:@"自动访问结束，处理 %lu 个号", (unsigned long)self.resolvedUserIDs.count]];
    if (self.nav && self.anchor) {
        @try { [self.nav popToViewController:self.anchor animated:NO]; }
        @catch (__unused NSException *exception) {}
    }
    self.progress = nil;
}

@end
