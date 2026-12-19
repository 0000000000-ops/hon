#import "XKHub.h"
#import "XKCommon.h"
#import "XKQuickSheet.h"
#import "XKBlockSheet.h"
#import "XKProspectSheet.h"
#import "XKProbe.h"
#import "XCAUI.h"

/// 全屏透明浮层最容易犯的错：盖住整个 App，把所有触摸都吃掉。
/// 这里只把「空白背景」的命中返回 nil，触摸就会落到下面的小红书窗口。
@interface XKPassWindow : UIWindow
@end

@implementation XKPassWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (!hit) return nil;
    if (hit == self.rootViewController.view) return nil;   // 空白区穿透
    return hit;
}
@end

@interface XKHub ()
@property(nonatomic, strong) XKPassWindow *window;
@property(nonatomic, strong) UIButton *ball;
@property(nonatomic, strong) UIView *menu;
@property(nonatomic) BOOL open;
@property(nonatomic) BOOL installed;
@property(nonatomic) BOOL sceneHooked;
@property(nonatomic, strong) UILabel *toastLabel;
@end

@implementation XKHub

+ (instancetype)shared {
    static XKHub *hub = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ hub = [XKHub new]; });
    return hub;
}

+ (UIViewController *)hostController {
    return [XKHub shared].window.rootViewController;
}

- (void)install {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self install]; }); return; }
    if (self.installed) { self.window.hidden = NO; [self attachScene]; return; }
    self.installed = YES;

    CGFloat size = 56;
    self.window = [[XKPassWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.windowLevel = UIWindowLevelAlert - 1;
    self.window.backgroundColor = UIColor.clearColor;
    self.window.tag = 0x584B;   // XKCommon 会跳过这层窗口
    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = UIColor.clearColor;
    self.window.rootViewController = root;

    [self hookSceneNotifications];
    [self attachScene];
    self.window.hidden = NO;

    CGSize screen = UIScreen.mainScreen.bounds.size;
    self.ball = [UIButton buttonWithType:UIButtonTypeCustom];
    self.ball.frame = CGRectMake(screen.width - size - 14, screen.height * 0.62, size, size);
    self.ball.layer.cornerRadius = size / 2;
    self.ball.layer.masksToBounds = NO;
    self.ball.layer.shadowColor = UIColor.blackColor.CGColor;
    self.ball.layer.shadowOpacity = 0.35;
    self.ball.layer.shadowRadius = 8;
    self.ball.layer.shadowOffset = CGSizeMake(0, 3);
    CAGradientLayer *gradient = [CAGradientLayer layer];
    gradient.frame = CGRectMake(0, 0, size, size);
    gradient.cornerRadius = size / 2;
    gradient.colors = @[(id)[UIColor colorWithRed:1.00 green:0.24 blue:0.36 alpha:1].CGColor,
                        (id)[UIColor colorWithRed:0.85 green:0.10 blue:0.28 alpha:1].CGColor];
    gradient.startPoint = CGPointMake(0, 0);
    gradient.endPoint = CGPointMake(1, 1);
    [self.ball.layer insertSublayer:gradient atIndex:0];
    [self.ball setTitle:@"＋" forState:UIControlStateNormal];
    [self.ball setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.ball.titleLabel.font = [UIFont systemFontOfSize:26 weight:UIFontWeightMedium];
    [self.ball addTarget:self action:@selector(toggleMenu) forControlEvents:UIControlEventTouchUpInside];
    [self.ball addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragBall:)]];
    UILongPressGestureRecognizer *hide = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(hideBall:)];
    hide.minimumPressDuration = 1.2;
    [self.ball addGestureRecognizer:hide];
    [root.view addSubview:self.ball];

    NSArray *titles = @[@"快捷", @"自动", @"拉黑", @"引流", @"刷新", @"删除"];
    self.menu = [[UIView alloc] initWithFrame:CGRectZero];
    for (NSUInteger i = 0; i < titles.count; i++) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        button.tag = (NSInteger)i;
        button.backgroundColor = [UIColor colorWithWhite:0.10 alpha:0.96];
        button.layer.cornerRadius = 20;
        button.layer.borderWidth = 0.5;
        button.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.12].CGColor;
        button.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        [button setTitle:titles[i] forState:UIControlStateNormal];
        [button setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
        if (i == titles.count - 1) [button setTitleColor:[UIColor colorWithRed:1.0 green:0.42 blue:0.42 alpha:1.0] forState:UIControlStateNormal];
        [button addTarget:self action:@selector(menuTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.menu addSubview:button];
    }
    self.menu.alpha = 0;
    self.menu.hidden = YES;
    [root.view addSubview:self.menu];

    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    double savedX = [defaults doubleForKey:@"XKHubBallX"];
    double savedY = [defaults doubleForKey:@"XKHubBallY"];
    if (savedX > 0 && savedY > 0) self.ball.center = CGPointMake(savedX, savedY);
    [self layoutAnchored];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self attachScene]; });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self attachScene]; });
}

- (void)hookSceneNotifications {
    if (self.sceneHooked) return;
    self.sceneHooked = YES;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(sceneChanged:) name:UIApplicationDidBecomeActiveNotification object:nil];
    [center addObserver:self selector:@selector(sceneChanged:) name:@"UISceneDidActivateNotification" object:nil];
    [center addObserver:self selector:@selector(sceneChanged:) name:UIApplicationDidChangeStatusBarOrientationNotification object:nil];
}

/// iOS 13+ 没有 windowScene 的 UIWindow 不会显示；启动早期 connectedScenes 可能还是空的，所以必须可重入。
- (void)sceneChanged:(__unused NSNotification *)note { [self attachScene]; [self layoutAnchored]; }

- (void)attachScene {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self attachScene]; }); return; }
    if (self.window.windowScene) return;
    if (![UIApplication.sharedApplication respondsToSelector:NSSelectorFromString(@"connectedScenes")]) return;
    id scenes = [UIApplication.sharedApplication valueForKey:@"connectedScenes"];
    id best = nil;
    for (id scene in scenes) {
        if (![scene isKindOfClass:NSClassFromString(@"UIWindowScene")]) continue;
        NSInteger state = [[scene valueForKey:@"activationState"] integerValue];
        if (state == 0) { best = scene; break; }        // foregroundActive
        if (!best && state == 1) best = scene;          // foregroundInactive
    }
    if (best) {
        [self.window setValue:best forKey:@"windowScene"];
        self.window.hidden = NO;
    }
}

- (void)layoutAnchored {
    CGSize screen = UIScreen.mainScreen.bounds.size;
    CGPoint center = self.ball.center;
    center.x = MIN(MAX(38, center.x), screen.width - 38);
    center.y = MIN(MAX(110, center.y), screen.height - 130);
    self.ball.center = center;

    CGFloat width = 104, height = 40, gap = 8;
    CGFloat total = self.menu.subviews.count * height + (self.menu.subviews.count - 1) * gap;
    CGFloat x = MIN(MAX(8, CGRectGetMaxX(self.ball.frame) - width), screen.width - width - 8);
    CGFloat y = CGRectGetMinY(self.ball.frame) - total - 10;
    if (y < 70) y = CGRectGetMaxY(self.ball.frame) + 10;      // 上面放不下就放到下面
    if (y + total > screen.height - 12) y = screen.height - total - 12;
    self.menu.frame = CGRectMake(x, y, width, total);
    for (NSUInteger i = 0; i < self.menu.subviews.count; i++) {
        self.menu.subviews[i].frame = CGRectMake(0, i * (height + gap), width, height);
    }
}

- (void)toggleMenu {
    self.open = !self.open;
    [self layoutAnchored];
    if (self.open) {
        self.menu.hidden = NO;
        for (NSUInteger i = 0; i < self.menu.subviews.count; i++) {
            UIView *view = self.menu.subviews[i];
            view.transform = CGAffineTransformMakeTranslation(28, 0);
            view.alpha = 0;
            [UIView animateWithDuration:0.32 delay:0.03 * i usingSpringWithDamping:0.72 initialSpringVelocity:0.6 options:0 animations:^{
                view.transform = CGAffineTransformIdentity;
                view.alpha = 1;
            } completion:nil];
        }
        self.menu.alpha = 1;
        [UIView animateWithDuration:0.2 animations:^{
            self.ball.transform = CGAffineTransformMakeRotation(M_PI_4);
        }];
    } else {
        [UIView animateWithDuration:0.18 animations:^{
            self.menu.alpha = 0;
            self.ball.transform = CGAffineTransformIdentity;
        } completion:^(__unused BOOL done) {
            self.menu.hidden = YES;
        }];
    }
}

- (void)menuTapped:(UIButton *)sender {
    if (self.open) [self toggleMenu];
    switch (sender.tag) {
        case 0:   // 快捷
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [[[XKQuickSheet alloc] init] show];
            });
            break;
        case 1:   // 自动
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [[XCAUI shared] showPanel];
            });
            break;
        case 2:   // 拉黑
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [[[XKBlockSheet alloc] init] show];
            });
            break;
        case 3:   // 引流：抓目标博主评论区 -> 关注 -> 私信
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                XKProspectSheet *sheet = [[XKProspectSheet alloc] init];
                [sheet show];
            });
            break;
        case 4:   // 刷新
            [self refreshMessageList];
            break;
        case 5:   // 删除：点了立刻弹确认框
            [self confirmDeleteAll];
            break;
        default:
            break;
    }
}

#pragma mark - 刷新 / 删除

- (void)refreshMessageList {
    NSString *result = [[XKProbe shared] refreshMessageList];
    [self toast:result ?: @"已刷新"];
}

- (void)confirmDeleteAll {
    NSString *summary = [[XKProbe shared] listSummary];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"删除聊天记录"
                                                                   message:[NSString stringWithFormat:@"%@\n\n会逐个调用小红书原生删除，不可恢复，确定要删除吗？", summary]
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"删除全部" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf runDeleteAll]; });
    }]];
    [self presentAlert:alert];
}

- (void)presentAlert:(UIAlertController *)alert {
    UIViewController *host = self.window.rootViewController;
    if (!host) return;
    while (host.presentedViewController) host = host.presentedViewController;
    [host presentViewController:alert animated:YES completion:nil];
}

- (void)runDeleteAll {
    NSArray<NSString *> *report = [[XKProbe shared] deleteAllWithReport];
    [self toast:report.lastObject ?: @"已执行"];
}

#pragma mark - toast

- (void)toast:(NSString *)message {
    if (!message.length) return;
    [self.toastLabel removeFromSuperview];
    UILabel *label = [UILabel new];
    label.text = message;
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentCenter;
    label.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    label.textColor = UIColor.whiteColor;
    label.backgroundColor = [UIColor colorWithWhite:0.15 alpha:0.96];
    label.layer.cornerRadius = 10;
    label.layer.masksToBounds = YES;
    CGSize bounds = self.window.bounds.size;
    CGSize size = [label sizeThatFits:CGSizeMake(bounds.width - 80, 200)];
    label.frame = CGRectMake((bounds.width - size.width - 28) / 2, bounds.height * 0.2, size.width + 28, size.height + 22);
    self.toastLabel = label;
    [self.window.rootViewController.view addSubview:label];
    label.alpha = 0;
    [UIView animateWithDuration:0.2 animations:^{ label.alpha = 1; } completion:^(__unused BOOL done) {
        [UIView animateWithDuration:0.3 delay:1.8 options:0 animations:^{ label.alpha = 0; } completion:^(__unused BOOL finished) {
            [label removeFromSuperview];
        }];
    }];
}

- (void)dragBall:(UIPanGestureRecognizer *)gesture {
    CGPoint translation = [gesture translationInView:self.window];
    CGPoint center = self.ball.center;
    center.x += translation.x; center.y += translation.y;
    self.ball.center = center;
    [gesture setTranslation:CGPointZero inView:self.window];
    if (gesture.state == UIGestureRecognizerStateEnded) {
        [self layoutAnchored];
        [[NSUserDefaults standardUserDefaults] setDouble:self.ball.center.x forKey:@"XKHubBallX"];
        [[NSUserDefaults standardUserDefaults] setDouble:self.ball.center.y forKey:@"XKHubBallY"];
    }
}

- (void)hideBall:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    self.ball.hidden = YES;
    self.menu.hidden = YES;
    self.open = NO;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self.ball.hidden = NO;
    });
}

@end

