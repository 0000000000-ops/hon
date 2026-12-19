#import "XKBlockSheet.h"
#import "XKBlock.h"
#import "XKCommon.h"

static NSString * const XKBlockDraftKey = @"XKBlockDraft";

/// 把导入的文本切成账号列表：支持一行一个、逗号/分号分隔、带「小红书号：」前缀、# 注释。
static NSArray<NSString *> *XKParseAccountText(NSString *text) {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    if (!text.length) return out;

    NSCharacterSet *seps = [NSCharacterSet characterSetWithCharactersInString:@",，;；|/\t 　"];
    NSArray<NSString *> *prefixes = @[@"小红书号：", @"小红书号:", @"小红书id：", @"小红书id:",
                                      @"账号：", @"账号:", @"用户：", @"用户:", @"id：", @"id:",
                                      @"@"];

    for (NSString *raw in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *line = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!line.length) continue;
        if ([line hasPrefix:@"#"] || [line hasPrefix:@"//"]) continue;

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
            if (key.length < 2) continue;
            // 过滤表头/说明行
            NSString *low = [key lowercaseString];
            if ([low containsString:@"小红书"] || [low containsString:@"账号"] ||
                [low containsString:@"昵称"] || [low containsString:@"备注"]) continue;
            if ([seen containsObject:key]) continue;
            [seen addObject:key];
            [out addObject:key];
        }
    }
    return out;
}

@interface XKBlockSheet () <UITextViewDelegate, UIDocumentPickerDelegate>
@property(nonatomic, strong) UILabel *hint;
@property(nonatomic, strong) UITextView *input;
@property(nonatomic, strong) UILabel *placeholder;
@property(nonatomic, strong) UIButton *startButton;
@property(nonatomic, strong) UIButton *importButton;
@property(nonatomic, strong) UIButton *diagButton;
@property(nonatomic, strong) UIButton *stopButton;
@property(nonatomic, strong) UITextView *output;
@property(nonatomic) BOOL running;
@end

@implementation XKBlockSheet

- (instancetype)init {
    if ((self = [super initWithTitle:@"快捷拉黑" heightRatio:0.75])) {
        self.stretchable = YES;
        self.managesKeyboard = NO;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.hint = [[UILabel alloc] initWithFrame:CGRectZero];
    self.hint.text = @"一行一个，按原生搜索结果精准定位；点「导入」选 txt";
    self.hint.font = [UIFont systemFontOfSize:12];
    self.hint.textColor = [UIColor colorWithWhite:1 alpha:0.45];
    [self.contentView addSubview:self.hint];

    self.input = [[UITextView alloc] initWithFrame:CGRectZero];
    self.input.backgroundColor = [UIColor colorWithWhite:1 alpha:0.06];
    self.input.textColor = UIColor.whiteColor;
    self.input.font = [UIFont systemFontOfSize:15];
    self.input.textContainerInset = UIEdgeInsetsMake(8, 8, 8, 8);
    self.input.layer.cornerRadius = 10;
    self.input.keyboardType = UIKeyboardTypeDefault;
    self.input.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.input.autocorrectionType = UITextAutocorrectionTypeNo;
    self.input.delegate = self;
    self.input.text = [[NSUserDefaults standardUserDefaults] stringForKey:XKBlockDraftKey] ?: @"";
    [self.contentView addSubview:self.input];

    self.placeholder = [[UILabel alloc] initWithFrame:CGRectZero];
    self.placeholder.text = @"小红书号，一行一个（可整段粘贴）";
    self.placeholder.font = [UIFont systemFontOfSize:15];
    self.placeholder.textColor = [UIColor colorWithWhite:1 alpha:0.25];
    self.placeholder.userInteractionEnabled = NO;
    [self.contentView addSubview:self.placeholder];
    self.placeholder.hidden = self.input.text.length > 0;

    self.startButton = [self buttonWithTitle:@"开始拉黑" color:[UIColor colorWithRed:0.92 green:0.22 blue:0.30 alpha:1]];
    [self.startButton addTarget:self action:@selector(startTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.contentView addSubview:self.startButton];

    self.importButton = [self buttonWithTitle:@"导入" color:[UIColor colorWithWhite:0.24 alpha:1]];
    [self.importButton addTarget:self action:@selector(importTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.contentView addSubview:self.importButton];

    self.diagButton = [self buttonWithTitle:@"诊断" color:[UIColor colorWithWhite:0.24 alpha:1]];
    [self.diagButton addTarget:self action:@selector(diagTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.contentView addSubview:self.diagButton];

    self.stopButton = [self buttonWithTitle:@"停止" color:[UIColor colorWithWhite:0.24 alpha:1]];
    [self.stopButton addTarget:self action:@selector(stopTapped) forControlEvents:UIControlEventTouchUpInside];
    self.stopButton.hidden = YES;
    [self.contentView addSubview:self.stopButton];

    self.output = [[UITextView alloc] initWithFrame:CGRectZero];
    self.output.backgroundColor = [UIColor colorWithWhite:1 alpha:0.04];
    self.output.textColor = [UIColor colorWithWhite:1 alpha:0.8];
    self.output.font = [UIFont fontWithName:@"Menlo" size:11] ?: [UIFont systemFontOfSize:11];
    self.output.editable = NO;
    self.output.textContainerInset = UIEdgeInsetsMake(8, 8, 8, 8);
    self.output.layer.cornerRadius = 10;
    [self.contentView addSubview:self.output];

    [self layoutInside];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self autoImportFromFolder];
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

- (void)layoutInside {
    CGFloat w = self.contentView.bounds.size.width;
    CGFloat h = self.contentView.bounds.size.height;
    if (w < 1 || h < 1) return;
    CGFloat pad = 14;
    CGFloat cw = w - pad * 2;

    self.hint.frame = CGRectMake(pad, 0, cw, 16);
    self.input.frame = CGRectMake(pad, 18, cw, 196);
    self.placeholder.frame = CGRectMake(pad + 12, 18 + 10, cw - 24, 18);

    CGFloat rowY = 222;
    if (self.running) {
        self.startButton.frame = CGRectMake(pad, rowY, cw - 104, 38);
        self.stopButton.frame = CGRectMake(pad + cw - 100, rowY, 100, 38);
    } else {
        self.startButton.frame = CGRectMake(pad, rowY, cw - 152, 38);
        self.importButton.frame = CGRectMake(pad + cw - 146, rowY, 70, 38);
        self.diagButton.frame = CGRectMake(pad + cw - 72, rowY, 72, 38);
    }

    CGFloat outY = rowY + 46;
    self.output.frame = CGRectMake(pad, outY, cw, MAX(40, h - outY - 4));
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self layoutInside];
}

#pragma mark - 导入

- (void)importTapped {
    if (self.running) return;
    [self.input resignFirstResponder];

    UIDocumentPickerViewController *picker =
        [[UIDocumentPickerViewController alloc]
            initWithDocumentTypes:@[@"public.plain-text", @"public.text", @"public.comma-separated-values-text"]
                          inMode:UIDocumentPickerModeImport];
    picker.delegate = self;
    picker.allowsMultipleSelection = YES;
    [self presentViewController:picker animated:YES completion:nil];
}

- (NSString *)textFromURL:(NSURL *)url {
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSData *data = [NSData dataWithContentsOfURL:url];
    if (scoped) [url stopAccessingSecurityScopedResource];
    if (!data.length) return nil;

    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!text) {
        NSStringEncoding gb = CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000);
        text = [[NSString alloc] initWithData:data encoding:gb];
    }
    if (!text) text = [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
    return text;
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSMutableArray<NSString *> *all = [NSMutableArray array];
    NSString *name = nil;
    for (NSURL *url in urls) {
        NSString *text = [self textFromURL:url];
        if (!text.length) continue;
        if (!name) name = url.lastPathComponent;
        [all addObjectsFromArray:XKParseAccountText(text)];
    }
    [self mergeAccounts:all source:name ?: @"文件"];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    [self toast:@"已取消导入"];
}

/// 备用通道：把 txt 丢进 <XHSKit>/import/，打开面板就自动并进输入框
- (void)autoImportFromFolder {
    NSString *dir = [XKLogDirectory() stringByAppendingPathComponent:@"import"];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSString *> *names = [fm contentsOfDirectoryAtPath:dir error:nil];
    if (!names.count) return;

    NSMutableArray<NSString *> *all = [NSMutableArray array];
    NSMutableArray<NSString *> *used = [NSMutableArray array];
    for (NSString *name in names) {
        if ([name hasPrefix:@"."]) continue;
        NSString *path = [dir stringByAppendingPathComponent:name];
        BOOL isDir = NO;
        if ([fm fileExistsAtPath:path isDirectory:&isDir] && isDir) continue;

        NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
        if (!text) {
            NSData *data = [NSData dataWithContentsOfFile:path];
            if (data.length) {
                NSStringEncoding gb = CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000);
                text = [[NSString alloc] initWithData:data encoding:gb];
            }
        }
        if (!text.length) continue;
        [all addObjectsFromArray:XKParseAccountText(text)];
        [used addObject:path];
    }

    NSString *done = [dir stringByAppendingPathComponent:@"done"];
    [fm createDirectoryAtPath:done withIntermediateDirectories:YES attributes:nil error:nil];
    for (NSString *path in used) {
        [fm moveItemAtPath:path toPath:[done stringByAppendingPathComponent:path.lastPathComponent] error:nil];
    }

    if (all.count) [self mergeAccounts:all source:@"import 文件夹"];
}

- (void)mergeAccounts:(NSArray<NSString *> *)list source:(NSString *)source {
    if (!list.count) {
        [self toast:@"没有识别到账号"];
        [self appendLine:[NSString stringWithFormat:@"%@ 里没有识别到账号", source]];
        return;
    }

    NSMutableArray<NSString *> *existing = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (NSString *line in [self.input.text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *key = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (!key.length || [seen containsObject:key]) continue;
        [seen addObject:key];
        [existing addObject:key];
    }

    NSInteger added = 0;
    for (NSString *account in list) {
        if ([seen containsObject:account]) continue;
        [seen addObject:account];
        [existing addObject:account];
        added++;
    }

    self.input.text = [existing componentsJoinedByString:@"\n"];
    self.placeholder.hidden = existing.count > 0;
    [[NSUserDefaults standardUserDefaults] setObject:self.input.text ?: @"" forKey:XKBlockDraftKey];

    NSString *line = [NSString stringWithFormat:@"已导入 %@：新增 %ld 个，共 %lu 个",
                      source, (long)added, (unsigned long)existing.count];
    XKLogEvent(@{@"tag": @"block", @"step": @"import", @"source": source,
                 @"added": @(added), @"total": @(existing.count),
                 @"first": existing.firstObject ?: @""});
    [self appendLine:line];
    [self toast:line];
    [self layoutInside];
}

#pragma mark - UITextViewDelegate

- (void)textViewDidChange:(UITextView *)textView {
    self.placeholder.hidden = textView.text.length > 0;
    [[NSUserDefaults standardUserDefaults] setObject:textView.text ?: @"" forKey:XKBlockDraftKey];
}

#pragma mark - 动作

- (void)startTapped {
    if (self.running) return;
    NSMutableArray<NSString *> *accounts = [NSMutableArray array];
    for (NSString *raw in [self.input.text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *line = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (line.length) [accounts addObject:line];
    }
    if (!accounts.count) {
        [self toast:@"先输入或导入至少一个小红书号"];
        return;
    }
    [self.input resignFirstResponder];

    self.running = YES;
    self.stopButton.hidden = NO;
    self.importButton.hidden = YES;
    self.diagButton.hidden = YES;
    self.startButton.enabled = NO;
    self.startButton.alpha = 0.5;
    self.output.text = [NSString stringWithFormat:@"开始处理 %lu 个账号…\n", (unsigned long)accounts.count];
    [self layoutInside];

    __weak typeof(self) weakSelf = self;
    [[XKBlock shared] blockAccounts:accounts progress:^(NSString *line) {
        [weakSelf appendLine:line];
    } finished:^(NSString *summary) {
        __strong typeof(weakSelf) self2 = weakSelf;
        if (!self2) return;
        self2.running = NO;
        self2.stopButton.hidden = YES;
        self2.importButton.hidden = NO;
        self2.diagButton.hidden = NO;
        self2.startButton.enabled = YES;
        self2.startButton.alpha = 1;
        [self2 appendLine:summary];
        [self2 layoutInside];
        [self2 toast:summary];
    }];
}

- (void)diagTapped {
    NSString *first = nil;
    for (NSString *raw in [self.input.text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *line = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (line.length) { first = line; break; }
    }
    [[XKBlock shared] diagnoseWithKeyword:first];
    [self appendLine:first
        ? [NSString stringWithFormat:@"已诊断，并用 %@ 试搜一次（结果见日志）", first]
        : @"已写入诊断日志（未输入账号，只记录接口可用性）"];
}

- (void)stopTapped {
    [[XKBlock shared] cancel];
    [self appendLine:@"已请求停止…"];
}

- (void)appendLine:(NSString *)line {
    if (!line.length) return;
    NSString *text = self.output.text ?: @"";
    self.output.text = [text stringByAppendingFormat:@"%@\n", line];
    if (self.output.text.length > 20000) {
        self.output.text = [self.output.text substringFromIndex:self.output.text.length - 16000];
    }
    [self.output scrollRangeToVisible:NSMakeRange(self.output.text.length, 0)];
}

@end

