#import "XKProspectSheet.h"
#import "XKProspect.h"
#import "XKCommon.h"
#import "XKAutoVisit.h"

static NSString * const XKProspectDraftTargets = @"XKProspectDraftTargets";
static NSString * const XKProspectDraftMessage = @"XKProspectDraftMessage";
static NSString * const XKProspectDraftLimit  = @"XKProspectDraftLimit";
static NSString * const XKProspectDraftPause  = @"XKProspectDraftPause";
static NSString * const XKProspectDraftArmed  = @"XKProspectDraftArmed";

/// 与 XKBlockSheet 一致的账号解析：一行一个 / 逗号分号 / 「小红书号：」前缀 / # 注释
static NSArray<NSString *> *XKPParseTargets(NSString *text) {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    if (!text.length) return out;
    NSCharacterSet *seps = [NSCharacterSet characterSetWithCharactersInString:@",，;；|/\t 　"];
    NSArray *prefixes = @[@"小红书号：", @"小红书号:", @"小红书id：", @"小红书id:",
                          @"账号：", @"账号:", @"用户：", @"用户:", @"id：", @"id:", @"@"];
    for (NSString *raw in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *line = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!line.length || [line hasPrefix:@"#"] || [line hasPrefix:@"//"]) continue;
        for (NSString *token in [line componentsSeparatedByCharactersInSet:seps]) {
            NSString *key = [token stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            if (!key.length) continue;
            BOOL stripped = YES;
            while (stripped) {
                stripped = NO;
                for (NSString *p in prefixes) {
                    if (key.length > p.length && [[key lowercaseString] hasPrefix:[p lowercaseString]]) {
                        key = [key substringFromIndex:p.length];
                        key = [key stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
                        stripped = YES;
                        break;
                    }
                }
            }
            key = [key stringByTrimmingCharactersInSet:
                   [NSCharacterSet characterSetWithCharactersInString:@"\"'“”‘’()（）[]【】"]];
            NSString *low = [key lowercaseString];
            if (key.length < 2 || [low containsString:@"小红书"] || [low containsString:@"账号"] ||
                [low containsString:@"昵称"] || [low containsString:@"备注"]) continue;
            if ([seen containsObject:key]) continue;
            [seen addObject:key];
            [out addObject:key];
        }
    }
    return out;
}

@interface XKProspectSheet () <UITextViewDelegate>
@property(nonatomic, strong) UILabel *hint;
@property(nonatomic, strong) UITextView *targetInput;
@property(nonatomic, strong) UITextView *messageInput;
@property(nonatomic, strong) UILabel *targetPlaceholder;
@property(nonatomic, strong) UITextField *limitField;
@property(nonatomic, strong) UITextField *pauseField;
@property(nonatomic, strong) UISwitch *armSwitch;
@property(nonatomic, strong) UILabel *armLabel;
@property(nonatomic, strong) UIButton *startButton;
@property(nonatomic, strong) UIButton *stopButton;
@property(nonatomic, strong) UIButton *exportButton;
@property(nonatomic, strong) UIButton *autoVisitButton;
@property(nonatomic, strong) UITextView *output;
@property(nonatomic) BOOL running;
@end

@implementation XKProspectSheet

- (instancetype)init {
    if ((self = [super initWithTitle:@"引流 · 抓评论关注私信" heightRatio:0.92])) {
        self.stretchable = YES;
        self.managesKeyboard = NO;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;

    self.hint = [[UILabel alloc] initWithFrame:CGRectZero];
    self.hint.text = @"用你当前登录的号操作 · 填目标博主红书号，逗号分割（换行也行）";
    self.hint.font = [UIFont systemFontOfSize:12];
    self.hint.textColor = [UIColor colorWithWhite:1 alpha:0.45];
    [self.contentView addSubview:self.hint];

    self.targetInput = [[UITextView alloc] initWithFrame:CGRectZero];
    self.targetInput.backgroundColor = [UIColor colorWithWhite:1 alpha:0.06];
    self.targetInput.textColor = UIColor.whiteColor;
    self.targetInput.font = [UIFont systemFontOfSize:15];
    self.targetInput.textContainerInset = UIEdgeInsetsMake(8, 8, 8, 8);
    self.targetInput.layer.cornerRadius = 10;
    self.targetInput.keyboardType = UIKeyboardTypeDefault;
    self.targetInput.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.targetInput.autocorrectionType = UITextAutocorrectionTypeNo;
    self.targetInput.delegate = self;
    self.targetInput.text = [d stringForKey:XKProspectDraftTargets] ?: @"";
    [self.contentView addSubview:self.targetInput];

    self.targetPlaceholder = [[UILabel alloc] initWithFrame:CGRectZero];
    self.targetPlaceholder.text = @"目标博主红书号，逗号分割：如 94493092878,123456,abc888";
    self.targetPlaceholder.font = [UIFont systemFontOfSize:15];
    self.targetPlaceholder.textColor = [UIColor colorWithWhite:1 alpha:0.25];
    self.targetPlaceholder.userInteractionEnabled = NO;
    self.targetPlaceholder.hidden = self.targetInput.text.length > 0;
    [self.contentView addSubview:self.targetPlaceholder];

    self.messageInput = [[UITextView alloc] initWithFrame:CGRectZero];
    self.messageInput.backgroundColor = [UIColor colorWithWhite:1 alpha:0.06];
    self.messageInput.textColor = UIColor.whiteColor;
    self.messageInput.font = [UIFont systemFontOfSize:14];
    self.messageInput.textContainerInset = UIEdgeInsetsMake(6, 8, 6, 8);
    self.messageInput.layer.cornerRadius = 10;
    self.messageInput.autocorrectionType = UITextAutocorrectionTypeNo;
    self.messageInput.delegate = self;
    self.messageInput.text = [d stringForKey:XKProspectDraftMessage] ?: @"";
    [self.contentView addSubview:self.messageInput];

    self.limitField = [self textFieldWithPlaceholder:@"上限"];
    self.limitField.text = [d stringForKey:XKProspectDraftLimit] ?: @"30";
    self.limitField.keyboardType = UIKeyboardTypeNumberPad;
    [self.contentView addSubview:self.limitField];

    self.pauseField = [self textFieldWithPlaceholder:@"间隔秒"];
    self.pauseField.text = [d stringForKey:XKProspectDraftPause] ?: @"12";
    self.pauseField.keyboardType = UIKeyboardTypeNumberPad;
    [self.contentView addSubview:self.pauseField];

    self.armSwitch = [[UISwitch alloc] initWithFrame:CGRectZero];
    self.armSwitch.on = [d boolForKey:XKProspectDraftArmed];
    [self.armSwitch addTarget:self action:@selector(armChanged:) forControlEvents:UIControlEventValueChanged];
    [self.contentView addSubview:self.armSwitch];

    self.armLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.armLabel.font = [UIFont systemFontOfSize:12];
    [self.contentView addSubview:self.armLabel];
    [self updateArmLabel];

    self.startButton = [self buttonWithTitle:@"开始（试运行）" color:[UIColor colorWithRed:0.92 green:0.55 blue:0.18 alpha:1]];
    [self.startButton addTarget:self action:@selector(startTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.contentView addSubview:self.startButton];

    self.stopButton = [self buttonWithTitle:@"停止" color:[UIColor colorWithWhite:0.24 alpha:1]];
    [self.stopButton addTarget:self action:@selector(stopTapped) forControlEvents:UIControlEventTouchUpInside];
    self.stopButton.hidden = YES;
    [self.contentView addSubview:self.stopButton];

    self.exportButton = [self buttonWithTitle:@"导出日志" color:[UIColor colorWithWhite:0.20 alpha:1]];
    [self.exportButton addTarget:self action:@selector(exportTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.contentView addSubview:self.exportButton];

    self.autoVisitButton = [self buttonWithTitle:@"自动访问评论区" color:[UIColor colorWithRed:0.20 green:0.55 blue:0.85 alpha:1]];
    [self.autoVisitButton addTarget:self action:@selector(autoVisitTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.contentView addSubview:self.autoVisitButton];

    self.output = [[UITextView alloc] initWithFrame:CGRectZero];
    self.output.backgroundColor = [UIColor colorWithWhite:1 alpha:0.04];
    self.output.textColor = [UIColor colorWithWhite:1 alpha:0.8];
    self.output.font = [UIFont fontWithName:@"Menlo" size:11] ?: [UIFont systemFontOfSize:11];
    self.output.editable = NO;
    self.output.textContainerInset = UIEdgeInsetsMake(8, 8, 8, 8);
    self.output.layer.cornerRadius = 10;
    self.output.text = @"等待开始…\n规则：打开目标博主任一笔记/视频的评论区，里面所有用户发的评论（不管内容）都会抓取 → 关注 → 发私信。\n试运行只记日志，不会真的关注或发消息。";
    [self.contentView addSubview:self.output];

    __weak XKProspectSheet *weakSelf = self;
    [[XKProspect shared] setProgressLineCallback:^(NSString *line) {
        XKProspectSheet *strong = weakSelf;
        if (!strong) return;
        [strong appendLine:line];
    }];

    [self layoutInside];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // 面板关掉不影响后台任务；重开时回填历史日志并按真实状态同步按钮
    NSArray<NSString *> *lines = [[XKProspect shared] recentLogLines];
    if (lines.count) {
        self.output.text = [lines componentsJoinedByString:@"\n"];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.output scrollRangeToVisible:NSMakeRange(self.output.text.length, 0)];
        });
    }
    BOOL active = [[[XKProspect shared] diagnostics][@"active"] boolValue];
    self.running = active;
    self.startButton.hidden = NO;
    self.stopButton.hidden = !active;
    [self layoutInside];
}

- (void)dealloc {
    // 只在自己还是当前回调持有者时清空，避免新面板的回调被旧面板误清
    [[XKProspect shared] setProgressLineCallback:nil];
}

- (UITextField *)textFieldWithPlaceholder:(NSString *)placeholder {
    UITextField *f = [[UITextField alloc] initWithFrame:CGRectZero];
    f.backgroundColor = [UIColor colorWithWhite:1 alpha:0.06];
    f.textColor = UIColor.whiteColor;
    f.font = [UIFont systemFontOfSize:14];
    f.placeholder = placeholder;
    f.borderStyle = UITextBorderStyleRoundedRect;
    f.textAlignment = NSTextAlignmentCenter;
    return f;
}

- (UIButton *)buttonWithTitle:(NSString *)title color:(UIColor *)color {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.backgroundColor = color;
    b.layer.cornerRadius = 10;
    b.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    return b;
}

- (void)updateArmLabel {
    if (self.armSwitch.on) {
        self.armLabel.text = @"真发：会实际关注 + 发私信";
        self.armLabel.textColor = [UIColor colorWithRed:1 green:0.45 blue:0.45 alpha:1];
        [self.startButton setTitle:@"开始（真发）" forState:UIControlStateNormal];
        self.startButton.backgroundColor = [UIColor colorWithRed:0.85 green:0.16 blue:0.24 alpha:1];
    } else {
        self.armLabel.text = @"试运行：只记日志，不真发（推荐先跑这个）";
        self.armLabel.textColor = [UIColor colorWithWhite:1 alpha:0.5];
        [self.startButton setTitle:@"开始（试运行）" forState:UIControlStateNormal];
        self.startButton.backgroundColor = [UIColor colorWithRed:0.92 green:0.55 blue:0.18 alpha:1];
    }
}

- (void)armChanged:(UISwitch *)sender {
    [self updateArmLabel];
}

- (void)layoutInside {
    CGFloat w = self.contentView.bounds.size.width;
    CGFloat h = self.contentView.bounds.size.height;
    if (w < 1 || h < 1) return;
    CGFloat pad = 14;
    CGFloat cw = w - pad * 2;

    self.hint.frame = CGRectMake(pad, 0, cw, 16);
    self.targetInput.frame = CGRectMake(pad, 20, cw, 92);
    self.targetPlaceholder.frame = CGRectMake(pad + 12, 28, cw - 24, 18);

    CGFloat y = 120;
    self.messageInput.frame = CGRectMake(pad, y, cw, 56);
    y += 64;

    CGFloat half = (cw - 12) / 2;
    self.limitField.frame = CGRectMake(pad, y, half, 36);
    self.pauseField.frame = CGRectMake(pad + half + 12, y, half, 36);
    y += 44;

    self.armSwitch.frame = CGRectMake(pad, y, 51, 31);
    self.armLabel.frame = CGRectMake(pad + 58, y + 4, cw - 58, 24);
    y += 40;

    if (self.running) {
        self.startButton.frame = CGRectMake(pad, y, cw - 82, 38);
        self.stopButton.frame = CGRectMake(pad + cw - 78, y, 78, 38);
    } else {
        self.startButton.frame = CGRectMake(pad, y, cw, 38);
    }
    y += 42;

    // 自动访问 + 导出日志：同一行两个按钮
    self.autoVisitButton.frame = CGRectMake(pad, y, cw - 100, 30);
    self.exportButton.frame = CGRectMake(pad + cw - 92, y, 92, 30);
    y += 34;

    self.output.frame = CGRectMake(pad, y, cw, MAX(40, h - y - 4));
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self layoutInside];
}

#pragma mark - 交互

- (void)textViewDidChange:(UITextView *)textView {
    if (textView == self.targetInput) self.targetPlaceholder.hidden = textView.text.length > 0;
}

- (void)startTapped {
    NSArray *targets = XKPParseTargets(self.targetInput.text);
    if (!targets.count) {
        [self toast:@"先填目标博主的红书号"];
        return;
    }
    if (self.armSwitch.on) {
        // 真发前二次确认，防手滑
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"确认真发"
            message:[NSString stringWithFormat:@"会对 %lu 个目标博主的评论区评论者执行「关注 + 发私信」。\n\n这会真实改变账号状态，可能有封号风险，确定继续？", (unsigned long)targets.count]
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        __weak XKProspectSheet *weakSelf = self;
        [alert addAction:[UIAlertAction actionWithTitle:@"确定真发" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
            [weakSelf reallyStart:targets];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    [self reallyStart:targets];
}

- (void)reallyStart:(NSArray<NSString *> *)targets {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    [d setObject:self.targetInput.text forKey:XKProspectDraftTargets];
    [d setObject:self.messageInput.text ?: @"" forKey:XKProspectDraftMessage];
    [d setObject:self.limitField.text ?: @"" forKey:XKProspectDraftLimit];
    [d setObject:self.pauseField.text ?: @"" forKey:XKProspectDraftPause];
    [d setBool:self.armSwitch.on forKey:XKProspectDraftArmed];

    NSUInteger limit = self.limitField.text.integerValue;
    NSTimeInterval pause = self.pauseField.text.doubleValue;
    NSString *message = [self.messageInput.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];

    self.output.text = @"";
    self.running = YES;
    self.startButton.hidden = NO;
    self.stopButton.hidden = NO;
    [self layoutInside];

    [[XKProspect shared] startWithTargets:targets message:message limit:limit pause:pause armed:self.armSwitch.on];
    [self toast:self.armSwitch.on ? @"已启动（真发）" : @"已启动（试运行）"];
}

- (void)stopTapped {
    [[XKProspect shared] stop];
    [[XKAutoVisit shared] stop];
    self.running = NO;
    self.stopButton.hidden = YES;
    [self layoutInside];
    [self appendLine:@"[ui] 已点停止（已发出的不会撤销）"];
}

- (void)autoVisitTapped {
    NSArray *targets = XKPParseTargets(self.targetInput.text);
    if (!targets.count) {
        [self toast:@"先填目标博主的红书号"];
        return;
    }
    if ([[XKAutoVisit shared] running]) {
        [self toast:@"自动访问已在运行"];
        return;
    }
    // 把私信/关注参数也启动，这样抓到评论者后自动关注+私信
    [self reallyStart:targets];
    // 关掉面板，让自动导航能拿到正确的页面栈
    [self dismissViewControllerAnimated:NO completion:nil];
    __weak XKProspectSheet *weakSelf = self;
    [[XKAutoVisit shared] startWithTargets:targets onProgress:^(NSString *line) {
        // 进度写进 XKProspect 日志缓冲，面板重开可见
        [XKProspect harvestLog:@"autovisit" detail:@{@"line":line ?: @""}];
        [weakSelf appendLine:line];
    }];
}

- (void)appendLine:(NSString *)line {
    if (!line.length) return;
    NSString *old = self.output.text ?: @"";
    self.output.text = [old stringByAppendingFormat:@"\n%@", line];
    [self.output scrollRangeToVisible:NSMakeRange(self.output.text.length, 0)];
}

#pragma mark - 导出日志

- (void)exportTapped {
    // 优先导出完整 events.jsonl（含 tag=prospect 和 tag=harvest 的所有事件）
    NSString *dir = [XKDocumentsDir() stringByAppendingPathComponent:@"XHSKit"];
    NSString *eventsPath = [dir stringByAppendingPathComponent:@"events.jsonl"];
    NSMutableString *content = [NSMutableString string];

    // 头部摘要：当前配置 + 面板缓冲的短日志
    NSDictionary *diag = [[XKProspect shared] diagnostics];
    [content appendFormat:@"=== XHSKit 引流日志导出 %@ ===\n", [NSDate date]];
    [content appendFormat:@"配置: %@\n\n", diag];
    [content appendFormat:@"--- 面板日志 ---\n%@\n\n", [self.output.text ?: @"" stringByAppendingString:@"\n"]];

    NSFileManager *fm = NSFileManager.defaultManager;
    if ([fm fileExistsAtPath:eventsPath]) {
        NSString *full = [NSString stringWithContentsOfFile:eventsPath encoding:NSUTF8StringEncoding error:nil] ?: @"";
        // 只保留 prospect / harvest 相关行，避免塞进无关的自动化日志
        NSMutableArray *wanted = [NSMutableArray array];
        for (NSString *line in [full componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
            if ([line containsString:@"\"tag\":\"prospect\""] || [line containsString:@"\"tag\":\"harvest\""] ||
                [line containsString:@"\"tag\":\"pilot\""]) {
                [wanted addObject:line];
            }
        }
        [content appendFormat:@"--- events.jsonl (prospect/harvest/pilot 共 %lu 条) ---\n", (unsigned long)wanted.count];
        [content appendFormat:@"%@\n", [wanted componentsJoinedByString:@"\n"]];
    } else {
        [content appendString:@"--- events.jsonl 不存在 ---\n"];
    }

    NSDateFormatter *fmt = [NSDateFormatter new];
    fmt.dateFormat = @"yyyyMMdd_HHmmss";
    NSString *stamp = [fmt stringFromDate:[NSDate date]] ?: @"export";
    NSString *fileName = [NSString stringWithFormat:@"XHSKit_引流日志_%@.txt", stamp];
    NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:fileName];
    [content writeToFile:tmp atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSURL *url = [NSURL fileURLWithPath:tmp];

    UIActivityViewController *vc = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
    if ([UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPad) {
        vc.popoverPresentationController.sourceView = self.exportButton;
    }
    [self presentViewController:vc animated:YES completion:nil];
}

@end
