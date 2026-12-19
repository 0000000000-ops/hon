#import "XKSheet.h"
#import "XKCommon.h"
#import "XKHub.h"

static __weak XKSheet *gVisibleSheet = nil;
static NSString * const XKPanelExpandedKey = @"XKQuickPanelExpanded";
static NSString * const XKPanelHeightKey = @"XKQuickPanelHeight";

@interface XKSheet ()
@property(nonatomic) BOOL fullScreen;
@property(nonatomic, strong) UIView *dimView;
@property(nonatomic, strong) UIView *container;
@property(nonatomic, strong) UIView *dragHandle;
@property(nonatomic, strong) UIView *grabber;
@property(nonatomic, strong) UILabel *titleLabel;
@property(nonatomic, strong) UIButton *backButton;
@property(nonatomic, strong) UIButton *closeButton;
@property(nonatomic, strong) UIView *contentView;
@property(nonatomic) CGFloat heightRatio;
@property(nonatomic) CGFloat panelHeight;
@property(nonatomic) CGFloat dragStartHeight;
@property(nonatomic) BOOL appeared;
@property(nonatomic) BOOL showsBack;
@property(nonatomic) BOOL dragging;
@property(nonatomic) BOOL closing;
@property(nonatomic, weak) UIView *savedResponder;
@end

@implementation XKSheet

- (instancetype)initWithTitle:(NSString *)title heightRatio:(CGFloat)ratio {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _sheetTitle = [title copy];
        _heightRatio = ratio;
        _fullScreen = NO;
        self.modalPresentationStyle = UIModalPresentationOverCurrentContext;
        self.modalTransitionStyle = UIModalTransitionStyleCoverVertical;
        self.view.backgroundColor = UIColor.clearColor;
    }
    return self;
}

- (instancetype)initFullScreenWithTitle:(NSString *)title {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _sheetTitle = [title copy];
        _heightRatio = 1.0;
        _fullScreen = YES;
        self.modalPresentationStyle = UIModalPresentationFullScreen;
        self.modalTransitionStyle = UIModalTransitionStyleCoverVertical;
        self.view.backgroundColor = [UIColor colorWithRed:0.08 green:0.08 blue:0.09 alpha:1.0];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = self.fullScreen
        ? [UIColor colorWithRed:0.08 green:0.08 blue:0.09 alpha:1.0]
        : UIColor.clearColor;

    self.dimView = [[UIView alloc] initWithFrame:CGRectZero];
    self.dimView.backgroundColor = [UIColor colorWithWhite:0 alpha:0.42];
    self.dimView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.dimView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(closeSheet)]];
    [self.view addSubview:self.dimView];

    self.container = [[UIView alloc] initWithFrame:CGRectZero];
    self.container.backgroundColor = [UIColor colorWithRed:0.08 green:0.08 blue:0.09 alpha:1.0];
    self.container.layer.masksToBounds = YES;
    [self.view addSubview:self.container];

    // 顶部拖动区：放在标题/按钮下面一层，不影响 ✕ 和 ‹ 的点击
    self.dragHandle = [[UIView alloc] initWithFrame:CGRectZero];
    self.dragHandle.backgroundColor = UIColor.clearColor;
    [self.dragHandle addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)]];
    [self.container addSubview:self.dragHandle];

    self.grabber = [[UIView alloc] initWithFrame:CGRectZero];
    self.grabber.backgroundColor = [UIColor colorWithWhite:1 alpha:0.22];
    self.grabber.layer.cornerRadius = 2.5;
    self.grabber.userInteractionEnabled = NO;
    self.grabber.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    [self.container addSubview:self.grabber];

    self.titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.titleLabel.text = self.sheetTitle;
    self.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    self.titleLabel.textColor = UIColor.whiteColor;
    [self.container addSubview:self.titleLabel];

    self.backButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.backButton setTitle:@"‹" forState:UIControlStateNormal];
    self.backButton.titleLabel.font = [UIFont systemFontOfSize:26 weight:UIFontWeightMedium];
    [self.backButton setTitleColor:[UIColor colorWithWhite:1 alpha:0.85] forState:UIControlStateNormal];
    [self.backButton addTarget:self action:@selector(backTapped) forControlEvents:UIControlEventTouchUpInside];
    self.backButton.hidden = YES;
    [self.container addSubview:self.backButton];

    self.closeButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.closeButton setTitle:@"✕" forState:UIControlStateNormal];
    self.closeButton.titleLabel.font = [UIFont systemFontOfSize:18 weight:UIFontWeightMedium];
    [self.closeButton setTitleColor:[UIColor colorWithWhite:1 alpha:0.55] forState:UIControlStateNormal];
    [self.closeButton addTarget:self action:@selector(closeSheet) forControlEvents:UIControlEventTouchUpInside];
    [self.container addSubview:self.closeButton];

    self.contentView = [[UIView alloc] initWithFrame:CGRectZero];
    self.contentView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.container addSubview:self.contentView];

    [self layoutChrome];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self layoutChrome];
}

- (void)viewSafeAreaInsetsDidChange {
    [super viewSafeAreaInsetsDidChange];
    [self layoutChrome];
}

/// 容器 frame 永远直接落在最终可见位置，动画只用 transform —— 否则 identity 之后还在屏幕外，
/// 表现就是「只黑一下，什么都没有」。收起过程中锁住布局，避免视图尺寸变化把面板弹成全屏闪一下。
- (void)layoutChrome {
    CGSize size = self.view.bounds.size;
    if (size.width < 1 || size.height < 1) return;
    if (self.closing) return;

    if (self.fullScreen) {
        UIEdgeInsets insets = self.view.safeAreaInsets;
        self.dimView.hidden = YES;
        self.container.frame = self.view.bounds;
        self.container.layer.cornerRadius = 0;
        self.container.layer.maskedCorners = 0;
        self.grabber.hidden = YES;
        self.dragHandle.hidden = YES;
        self.closeButton.frame = CGRectMake(10, insets.top + 9, 34, 34);
        self.backButton.frame = CGRectMake(44, insets.top + 9, 34, 34);
        CGFloat left = self.showsBack ? 82 : 50;
        self.titleLabel.frame = CGRectMake(left, insets.top + 13, size.width - left - 20, 24);
        self.contentView.frame = CGRectMake(0, insets.top + 52, size.width,
                                            size.height - insets.top - 52 - insets.bottom);
        return;
    }

    CGFloat halfH = size.height * self.heightRatio;
    CGFloat maxH = size.height;
    CGFloat minH = MAX(size.height * 0.40, 260);
    if (self.panelHeight <= 0) {
        BOOL expanded = [[NSUserDefaults standardUserDefaults] boolForKey:XKPanelExpandedKey];
        self.panelHeight = (self.stretchable && expanded) ? maxH : halfH;
    }
    CGFloat h = self.stretchable ? MIN(MAX(self.panelHeight, minH), maxH) : halfH;
    self.panelHeight = h;

    CGFloat progress = 0;
    if (self.stretchable && maxH > halfH + 1) {
        progress = (h - halfH) / (maxH - halfH);
        progress = MIN(MAX(progress, 0), 1);
    }
    UIEdgeInsets insets = self.view.safeAreaInsets;
    CGFloat bottomInset = insets.bottom * progress;
    CGFloat closeY = 18 + progress * (insets.top + 9 - 18);
    CGFloat titleY = 22 + progress * (insets.top + 13 - 22);
    CGFloat contentTop = 56 + progress * (insets.top + 52 - 56);

    self.dimView.hidden = NO;
    self.dimView.frame = self.view.bounds;
    self.container.frame = CGRectMake(0, size.height - h, size.width, h);
    self.container.layer.cornerRadius = 22 * (1 - progress);
    self.container.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    self.grabber.hidden = NO;
    self.grabber.frame = CGRectMake((size.width - 36) / 2, 8 + 4 * progress, 36, 5);
    self.closeButton.frame = CGRectMake(size.width - 54, closeY, 40, 34);
    self.backButton.frame = CGRectMake(12, closeY, 34, 34);
    CGFloat left = self.showsBack ? 52 : 20;
    self.titleLabel.frame = CGRectMake(left, titleY, size.width - left - 64, 26);
    self.contentView.frame = CGRectMake(0, contentTop, size.width, h - contentTop - bottomInset);
    self.dragHandle.hidden = !self.stretchable;
    self.dragHandle.frame = CGRectMake(0, 0, size.width, contentTop);
}

- (void)setTitleText:(NSString *)title {
    self.sheetTitle = [title copy];
    self.titleLabel.text = title;
    [self layoutChrome];
}

- (void)setShowsBackButton:(BOOL)show {
    self.showsBack = show;
    self.backButton.hidden = !show;
    [self layoutChrome];
}

- (void)backTapped {
    if (self.onBack) self.onBack();
}

#pragma mark - 拉伸

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    if (!self.stretchable) return;
    CGSize size = self.view.bounds.size;
    if (size.height < 1) return;
    CGFloat maxH = size.height;
    CGFloat minH = MAX(size.height * 0.40, 260);

    if (pan.state == UIGestureRecognizerStateBegan) {
        self.dragging = YES;
        self.dragStartHeight = self.panelHeight > 0 ? self.panelHeight : size.height * self.heightRatio;
        return;
    }
    if (pan.state == UIGestureRecognizerStateChanged) {
        CGFloat dy = [pan translationInView:self.view].y;
        self.panelHeight = MIN(MAX(self.dragStartHeight - dy, minH), maxH);
        [self layoutChrome];
        return;
    }
    if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        CGFloat velocity = [pan velocityInView:self.view].y;
        BOOL expand;
        if (velocity < -400) expand = YES;
        else if (velocity > 400) expand = NO;
        else expand = self.panelHeight > (minH + maxH) / 2.0;
        [self snapToExpanded:expand];
    }
}

- (void)snapToExpanded:(BOOL)expand {
    CGSize size = self.view.bounds.size;
    CGFloat target = expand ? size.height : MAX(size.height * self.heightRatio, 260);
    self.dragging = NO;
    [UIView animateWithDuration:0.26 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self.panelHeight = target;
        [self layoutChrome];
    } completion:nil];
    [[NSUserDefaults standardUserDefaults] setBool:expand forKey:XKPanelExpandedKey];
}

#pragma mark - 键盘

- (void)prepareKeyboardIfNeeded {
    if (!self.managesKeyboard) return;
    UIView *responder = XKFirstResponderInApp();
    if (!responder) return;
    self.savedResponder = responder;
    [responder resignFirstResponder];
}

- (void)restoreKeyboardIfNeeded {
    if (!self.managesKeyboard) return;
    UIView *responder = self.savedResponder;
    self.savedResponder = nil;
    if (!responder || !responder.window) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (responder.window) [responder becomeFirstResponder];
    });
}

#pragma mark - 呈现 / 收起

- (void)show {
    if (gVisibleSheet && gVisibleSheet != self && gVisibleSheet.presentingViewController) {
        return;   // 已经有一个面板了，避免叠面板
    }
    UIViewController *host = [XKHub hostController] ?: XKTopViewController();
    if (!host) return;
    while (host.presentedViewController) host = host.presentedViewController;
    [self prepareKeyboardIfNeeded];
    gVisibleSheet = self;
    [host presentViewController:self animated:self.fullScreen completion:nil];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.appeared || self.fullScreen) return;
    self.appeared = YES;
    self.container.transform = CGAffineTransformMakeTranslation(0, self.container.bounds.size.height);
    [UIView animateWithDuration:0.28 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self.container.transform = CGAffineTransformIdentity;
    } completion:nil];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (gVisibleSheet == self) gVisibleSheet = nil;
    [self restoreKeyboardIfNeeded];
}

- (void)closeSheet {
    if (self.closing) return;
    self.closing = YES;
    if (self.fullScreen) {
        if (gVisibleSheet == self) gVisibleSheet = nil;
        [self dismissViewControllerAnimated:YES completion:nil];
        [self restoreKeyboardIfNeeded];
        return;
    }
    [UIView animateWithDuration:0.22 animations:^{
        self.container.transform = CGAffineTransformMakeTranslation(0, self.container.bounds.size.height);
        self.dimView.alpha = 0;
    } completion:^(__unused BOOL finished) {
        if (gVisibleSheet == self) gVisibleSheet = nil;
        [self dismissViewControllerAnimated:NO completion:nil];
    }];
}

- (void)toast:(NSString *)message {
    if (!message.length) return;
    UILabel *label = [UILabel new];
    label.text = message;
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentCenter;
    label.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    label.textColor = UIColor.whiteColor;
    label.backgroundColor = [UIColor colorWithWhite:0.15 alpha:0.96];
    label.layer.cornerRadius = 10;
    label.layer.masksToBounds = YES;
    CGSize size = [label sizeThatFits:CGSizeMake(self.view.bounds.size.width - 80, 200)];
    label.frame = CGRectMake((self.view.bounds.size.width - size.width - 28) / 2,
                             self.view.bounds.size.height * 0.24, size.width + 28, size.height + 22);
    [self.view addSubview:label];
    label.alpha = 0;
    [UIView animateWithDuration:0.2 animations:^{ label.alpha = 1; } completion:^(__unused BOOL done) {
        [UIView animateWithDuration:0.3 delay:1.6 options:0 animations:^{ label.alpha = 0; } completion:^(__unused BOOL finished) { [label removeFromSuperview]; }];
    }];
}

@end
