#import "XCAUI.h"
#import "XCARuntime.h"
#import "XCAStore.h"
#import "XCAVersion.h"
#import "XCANativeTestQueueV33.h"
#import "XCATimingSettingsV48.h"
#import <QuartzCore/QuartzCore.h>
#import <dispatch/dispatch.h>
#import <math.h>

static UIColor *XCABackground(void) {
    if ([UIDevice.currentDevice.systemVersion compare:@"13.0" options:NSNumericSearch] != NSOrderedAscending && [UIColor respondsToSelector:@selector(systemGroupedBackgroundColor)]) return UIColor.systemGroupedBackgroundColor;
    return UIColor.groupTableViewBackgroundColor;
}
static UIColor *XCALabel(void) {
    if ([UIDevice.currentDevice.systemVersion compare:@"13.0" options:NSNumericSearch] != NSOrderedAscending && [UIColor respondsToSelector:@selector(labelColor)]) return UIColor.labelColor;
    return UIColor.blackColor;
}

@interface XCADetailController : UIViewController
@property(nonatomic,copy) NSString *content;
@end
@implementation XCADetailController
- (void)viewDidLoad {
    [super viewDidLoad];
    UITextView *text = [UITextView new];
    text.editable = NO;
    text.alwaysBounceVertical = YES;
    text.text = self.content ?: @"";
    text.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightRegular];
    text.textColor = XCALabel();
    text.backgroundColor = XCABackground();
    text.textContainerInset = UIEdgeInsetsMake(16,12,24,12);
    text.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:text];
    [NSLayoutConstraint activateConstraints:@[
        [text.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [text.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [text.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [text.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor]
    ]];
}
@end

static NSString *XCAPrettyJSON(id value) {
    if (!value || ![NSJSONSerialization isValidJSONObject:value]) return @"没有可显示的记录";
    NSData *data = [NSJSONSerialization dataWithJSONObject:value options:NSJSONWritingPrettyPrinted error:nil];
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : @"记录无法显示";
}

@interface XCARecordsController : UITableViewController
@property(nonatomic,copy) NSArray<NSDictionary *> *rows;
@property(nonatomic) BOOL exporting;
@end
@implementation XCARecordsController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"日志";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"导出执行日志"
        style:UIBarButtonItemStylePlain target:self action:@selector(exportLogs)];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"清空日志"
        style:UIBarButtonItemStylePlain target:self action:@selector(confirmClearLogs)];
    self.tableView.rowHeight = 78;
    self.tableView.backgroundColor = XCABackground();
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reloadRecords) name:XCAStoreDidChangeNotification object:nil];
    [self reloadRecords];
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)reloadRecords {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self reloadRecords]; }); return; }
    NSArray *source = XCAStore.shared.events;
    self.rows = [[source reverseObjectEnumerator] allObjects];
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return MAX((NSInteger)self.rows.count, 1);
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"record"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"record"];
    cell.textLabel.numberOfLines = 1;
    cell.detailTextLabel.numberOfLines = 3;
    cell.textLabel.textColor = XCALabel();
    if (!self.rows.count) {
        cell.textLabel.text = @"暂无执行日志";
        cell.detailTextLabel.text = nil;
        cell.accessoryType = UITableViewCellAccessoryNone;
        return cell;
    }
    NSDictionary *row = self.rows[indexPath.row];
    NSString *kind = [row[@"kind"] isKindOfClass:NSString.class] ? row[@"kind"] : @"event";
    NSDictionary *names = @{@"automation_comment_read_v47":@"读到评论", @"automation_comment_page_save_v47":@"评论页保存",
        @"automation_comment_admission_v47":@"评论执行准入", @"automation_comment_checkpoint_v47":@"执行阶段保存",
        @"automation_message_receipt_v41":@"消息原生回执", @"native_test_candidate_queued_v33":@"评论入队",
        @"native_test_job_started_v33":@"开始处理评论", @"native_test_job_finished_v33":@"评论处理结果",
        @"verification_phase":@"执行阶段", @"verification_result":@"执行结果",
        @"automation_read_security_pause_v47":@"评论读取安全等待", @"automation_read_resume_requested_v47":@"恢复评论补读"};
    cell.textLabel.text = names[kind] ?: kind;
    NSDictionary *detail = [row[@"detail"] isKindOfClass:NSDictionary.class] ? row[@"detail"] : @{};
    NSString *eventText = detail[@"journalPhase"] ?: detail[@"state"] ?: detail[@"reason"] ?: detail[@"status"] ?: detail[@"stage"] ?: @"";
    NSDateFormatter *format = [NSDateFormatter new];
    format.dateFormat = @"MM-dd HH:mm:ss";
    NSString *time = [row[@"at"] isKindOfClass:NSNumber.class] ? [format stringFromDate:[NSDate dateWithTimeIntervalSince1970:[row[@"at"] doubleValue]]] : @"";
    NSString *comment = [detail[@"commentID"] isKindOfClass:NSString.class] ? detail[@"commentID"] : @"";
    NSString *name = [detail[@"displayNameV47"] isKindOfClass:NSString.class] ? detail[@"displayNameV47"] : @"";
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ %@\n%@\n%@ %@", time, name, comment, detail[@"operation"] ?: @"", eventText];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (!self.rows.count) return;
    XCADetailController *detail = [XCADetailController new];
    detail.title = @"执行详情";
    detail.content = XCAPrettyJSON(self.rows[indexPath.row]);
    [self.navigationController pushViewController:detail animated:YES];
}
- (void)exportLogs {
    if (self.exporting) return;
    self.exporting = YES;
    self.navigationItem.rightBarButtonItem.enabled = NO;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        NSURL *file = [XCAStore.shared exportArchiveWithError:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.exporting = NO;
            self.navigationItem.rightBarButtonItem.enabled = YES;
            if (!file) { [XCAUI.shared showNotice:error.localizedDescription ?: @"日志导出失败"]; return; }
            if (!self.view.window || self.presentedViewController || self.isBeingDismissed) return;
            UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[file] applicationActivities:nil];
            UIPopoverPresentationController *popover = share.popoverPresentationController;
            if (popover) { popover.barButtonItem = self.navigationItem.rightBarButtonItem; }
            [self presentViewController:share animated:YES completion:nil];
        });
    });
}
- (void)confirmClearLogs {
    if (!XCAStore.shared.events.count) { [XCAUI.shared showNotice:@"当前没有日志"]; return; }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清空日志"
        message:@"只清空插件日志，不会删除话术、评论收件箱或执行账本。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"清空" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        [XCAStore.shared clearEvents];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end

@interface XCATemplateEditorV33 : UIViewController
@property(nonatomic) NSInteger index;
@property(nonatomic,strong) UITextView *editor;
@end
@implementation XCATemplateEditorV33
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = @"话术"; self.view.backgroundColor = XCABackground();
    self.editor = [UITextView new]; self.editor.font = [UIFont systemFontOfSize:17];
    self.editor.textColor = XCALabel(); self.editor.backgroundColor = XCABackground();
    self.editor.translatesAutoresizingMaskIntoConstraints = NO;
    NSArray *templates = XCAStore.shared.templates;
    if (self.index >= 0 && self.index < (NSInteger)templates.count) self.editor.text = templates[self.index];
    [self.view addSubview:self.editor];
    [NSLayoutConstraint activateConstraints:@[
        [self.editor.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.editor.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],
        [self.editor.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12],
        [self.editor.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12]]];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemSave
        target:self action:@selector(save)];
}
- (void)save {
    NSMutableArray *templates = [XCAStore.shared.templates mutableCopy];
    NSString *text = [self.editor.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!text.length) return;
    if (self.index >= 0 && self.index < (NSInteger)templates.count) templates[self.index] = text;
    else [templates addObject:text];
    NSError *error = nil;
    if (![XCAStore.shared saveTemplates:templates error:&error]) {
        [XCAUI.shared showNotice:error.localizedDescription ?: @"话术保存失败"]; return;
    }
    [self.navigationController popViewControllerAnimated:YES];
}
@end

@interface XCATemplatesControllerV33 : UITableViewController
@end
@implementation XCATemplatesControllerV33
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = @"文字话术";
    self.tableView.rowHeight = 64;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd
        target:self action:@selector(add)];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self.tableView reloadData]; }
- (void)add { XCATemplateEditorV33 *editor = [XCATemplateEditorV33 new]; editor.index = -1; [self.navigationController pushViewController:editor animated:YES]; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return XCAStore.shared.templates.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"template"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"template"];
    NSArray *templates = XCAStore.shared.templates;
    cell.textLabel.text = path.row < (NSInteger)templates.count ? templates[path.row] : @"";
    cell.textLabel.numberOfLines = 2; cell.textLabel.textColor = XCALabel();
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator; return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    XCATemplateEditorV33 *editor = [XCATemplateEditorV33 new]; editor.index = path.row;
    [self.navigationController pushViewController:editor animated:YES];
}
- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)path {
    if (style != UITableViewCellEditingStyleDelete) return;
    NSMutableArray *templates = [XCAStore.shared.templates mutableCopy];
    if (path.row >= (NSInteger)templates.count) return;
    [templates removeObjectAtIndex:path.row]; NSError *error = nil;
    if (![XCAStore.shared saveTemplates:templates error:&error]) [XCAUI.shared showNotice:error.localizedDescription ?: @"话术保存失败"];
    [self.tableView reloadData];
}
@end

@interface XCAPanelController : UITableViewController
@property(nonatomic,strong) NSTimer *readStatusTimerV47;
@end
@implementation XCAPanelController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"大陆自动化 V48";
    self.tableView.backgroundColor = XCABackground();
    self.tableView.rowHeight = 60;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(close)];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:XCARuntimeDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:XCAStoreDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:XCATimingSettingsDidChangeV48Notification object:nil];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    __weak XCAPanelController *weakSelf = self;
    self.readStatusTimerV47 = [NSTimer timerWithTimeInterval:1.0 repeats:YES block:^(__unused NSTimer *timer) { [weakSelf refresh]; }];
    [NSRunLoop.mainRunLoop addTimer:self.readStatusTimerV47 forMode:NSRunLoopCommonModes];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated]; [self.readStatusTimerV47 invalidate]; self.readStatusTimerV47 = nil;
}
- (void)dealloc { [self.readStatusTimerV47 invalidate]; [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)refresh {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self refresh]; }); return; }
    [self.tableView reloadData];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return 6; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    NSDictionary *status = XCANativeTestQueueV33.shared.workflowStatusV44;
    NSString *state = !XCARuntime.shared.nativeExecutionTestEnabled ? @"已关闭" :
        ((!XCARuntime.shared.automationEnabled || !XCARuntime.shared.analyzing) ?
            @"已开启，等待恢复原生连接；详情见日志" : @"已开启，前台各页面持续接收");
    NSDictionary *read = XCARuntime.shared.readingStatusV47;
    NSString *readState = [NSString stringWithFormat:@"评论读取间隔 %.0f 秒；新到信号合并后补读", XCATimingSettingsV48.shared.readIntervalSeconds];
    if ([read[@"persistenceBlocked"] boolValue] || [read[@"requiresReview"] boolValue])
        readState = @"读取状态异常，已保留水位；请先导出日志核验";
    else if ([read[@"securityPaused"] boolValue])
        readState = [NSString stringWithFormat:@"评论读取暂缓：错误 %@，约 %.0f 秒后再试；如有验证提示，请在小红书完成",
            read[@"lastErrorCode"] ?: @0, ceil([read[@"remainingSeconds"] doubleValue])];
    state = [state stringByAppendingFormat:@"\n%@",readState];
    return [NSString stringWithFormat:@"%@\n每条依次关注、发评论卡片、发设置的话术；本条结束后等 %.0f 秒再处理下一条。对方先关注你时正常回关；已关注或互关仍继续发消息。\n待处理 %@ · 执行中 %@ · 本次确认完成 %@ · 待核验 %@\n失败或结果不确定的评论保留在日志中，不计为完成。",
        state, XCATimingSettingsV48.shared.workflowIntervalSeconds, status[@"queuedJobs"] ?: @0, status[@"activeJobs"] ?: @0,
        status[@"completed"] ?: @0, status[@"needsReview"] ?: @0];
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"action"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"action"];
    cell.detailTextLabel.numberOfLines = 1;
    cell.textLabel.textColor = XCALabel();
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.accessoryView = nil;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    cell.detailTextLabel.text = nil;
    if (indexPath.row == 0) {
        cell.textLabel.text = @"自动执行总开关";
        UISwitch *toggle = [UISwitch new]; toggle.on = XCARuntime.shared.nativeExecutionTestEnabled;
        [toggle addTarget:self action:@selector(masterChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle; cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (indexPath.row == 1) {
        cell.textLabel.text = @"文字话术";
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%lu 条", (unsigned long)XCAStore.shared.templates.count];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (indexPath.row == 2) {
        cell.textLabel.text = @"日志";
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%lu 条记录 · 导出完整逐条明细", (unsigned long)XCAStore.shared.events.count];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (indexPath.row == 3) {
        cell.textLabel.text = @"恢复评论读取";
        NSDictionary *read = XCARuntime.shared.readingStatusV47;
        cell.detailTextLabel.text = ([read[@"persistenceBlocked"] boolValue] || [read[@"requiresReview"] boolValue]) ? @"读取状态待核验，请导出日志" :
            ([read[@"readAllowed"] boolValue] ? @"沿用原评论水位补读" :
            [NSString stringWithFormat:@"等待 %.0f 秒；不需关闭再开启",ceil([read[@"remainingSeconds"] doubleValue])]);
    } else {
        BOOL forRead = indexPath.row == 4;
        NSTimeInterval seconds = forRead ? XCATimingSettingsV48.shared.readIntervalSeconds : XCATimingSettingsV48.shared.workflowIntervalSeconds;
        cell.textLabel.text = forRead ? @"读取评论间隔" : @"每条执行间隔";
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%.0f 秒", seconds];
        UIStepper *stepper = [UIStepper new];
        stepper.minimumValue = 1; stepper.maximumValue = 300; stepper.stepValue = 1;
        stepper.value = seconds; stepper.tag = indexPath.row;
        stepper.accessibilityLabel = cell.textLabel.text;
        [stepper addTarget:self action:@selector(timingStepperChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = stepper;
    }
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row == 1) [self.navigationController pushViewController:[[XCATemplatesControllerV33 alloc] initWithStyle:UITableViewStylePlain] animated:YES];
    if (indexPath.row == 2) [self.navigationController pushViewController:[[XCARecordsController alloc] initWithStyle:UITableViewStylePlain] animated:YES];
    if (indexPath.row == 3) {
        NSError *error = nil;
        BOOL resumed = [XCARuntime.shared resumeCommentReadingV47:&error];
        [XCAUI.shared showNotice:resumed ? @"已唤醒补读，原评论水位和队列保留" : (error.localizedDescription ?: @"暂时无法恢复读取")];
        [self refresh];
    }
    if (indexPath.row == 4 || indexPath.row == 5) [self editTimingForRead:indexPath.row == 4];
}
- (BOOL)saveTimingSeconds:(NSTimeInterval)seconds forRead:(BOOL)forRead {
    NSError *error = nil;
    BOOL saved = forRead ? [XCATimingSettingsV48.shared setReadIntervalSeconds:seconds error:&error] :
        [XCATimingSettingsV48.shared setWorkflowIntervalSeconds:seconds error:&error];
    if (!saved) [XCAUI.shared showNotice:error.localizedDescription ?: @"间隔保存失败"];
    [self refresh];
    return saved;
}
- (void)timingStepperChanged:(UIStepper *)stepper {
    BOOL forRead = stepper.tag == 4;
    if (![self saveTimingSeconds:stepper.value forRead:forRead])
        stepper.value = forRead ? XCATimingSettingsV48.shared.readIntervalSeconds : XCATimingSettingsV48.shared.workflowIntervalSeconds;
}
- (void)editTimingForRead:(BOOL)forRead {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:forRead ? @"读取评论间隔" : @"每条执行间隔"
        message:@"秒数（1 至 300）" preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.keyboardType = UIKeyboardTypeNumberPad;
        field.text = [NSString stringWithFormat:@"%.0f", forRead ? XCATimingSettingsV48.shared.readIntervalSeconds : XCATimingSettingsV48.shared.workflowIntervalSeconds];
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak XCAPanelController *weakSelf = self;
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSString *text = [weakAlert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSCharacterSet *nonDigits = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet];
        if (!text.length || text.length > 3 || [text rangeOfCharacterFromSet:nonDigits].location != NSNotFound) {
            [XCAUI.shared showNotice:@"间隔必须是 1 至 300 的整数秒"]; return;
        }
        [weakSelf saveTimingSeconds:text.doubleValue forRead:forRead];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)masterChanged:(UISwitch *)toggle {
    NSError *error = nil;
    if (![XCARuntime.shared setAutomationEnabled:toggle.on error:&error]) {
        toggle.on = XCARuntime.shared.nativeExecutionTestEnabled;
        [XCAUI.shared showNotice:error.localizedDescription ?: @"开关保存失败"]; return;
    }
    [self refresh];
}
@end

@interface XCAUI ()
@property(nonatomic,strong) UIButton *button;
@property(nonatomic) BOOL installed;
@property(nonatomic) BOOL hiddenByGesture;
@property(nonatomic,strong) NSHashTable<UIWindow *> *gestureWindows;
@property(nonatomic,strong) NSTimer *windowRefreshTimer;
@end

@implementation XCAUI
+ (instancetype)shared {
    static XCAUI *shared; static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [XCAUI new]; });
    return shared;
}
- (void)install {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self install]; }); return; }
    if (self.installed) { [self refresh]; return; }
    self.installed = YES;
    self.gestureWindows = [NSHashTable weakObjectsHashTable];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:XCARuntimeDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(storeChanged:) name:XCAStoreDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:UIApplicationDidBecomeActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:UIWindowDidBecomeKeyNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:UIWindowDidBecomeVisibleNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:UIWindowDidBecomeHiddenNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:@"UISceneDidActivateNotification" object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:@"UISceneWillEnterForegroundNotification" object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:UIDeviceOrientationDidChangeNotification object:nil];
    __weak XCAUI *weakSelf = self;
    self.windowRefreshTimer = [NSTimer timerWithTimeInterval:0.75 repeats:YES block:^(__unused NSTimer *timer) {
        [weakSelf refresh];
    }];
    [NSRunLoop.mainRunLoop addTimer:self.windowRefreshTimer forMode:NSRunLoopCommonModes];
    [self refresh];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [self refresh]; });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [self refresh]; });
}
- (void)dealloc { [self.windowRefreshTimer invalidate]; [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)storeChanged:(NSNotification *)note {
    [self refresh];
    NSError *error = [note.userInfo[@"error"] isKindOfClass:NSError.class] ? note.userInfo[@"error"] : nil;
    if (error) [self showNotice:error.localizedDescription];
}
- (void)refresh {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self refresh]; }); return; }
    UIWindow *window = nil;
    for (UIWindow *candidate in XCAWindows()) {
        if (candidate.hidden || candidate.alpha < 0.01 || candidate.windowLevel != UIWindowLevelNormal) continue;
        if (!window || candidate.isKeyWindow) window = candidate;
        if (![self.gestureWindows containsObject:candidate]) {
            UITapGestureRecognizer *gesture = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(toggleVisibility)];
            gesture.numberOfTouchesRequired = 2;
            gesture.numberOfTapsRequired = 2;
            gesture.cancelsTouchesInView = NO;
            [candidate addGestureRecognizer:gesture];
            [self.gestureWindows addObject:candidate];
        }
    }
    if (!window) return;
    if (!self.button) {
        self.button = [UIButton buttonWithType:UIButtonTypeCustom];
        self.button.frame = CGRectMake(MAX(12, window.bounds.size.width - 100), MAX(120, window.safeAreaInsets.top + 100), 88, 44);
        self.button.backgroundColor = [UIColor colorWithRed:0.90 green:0.16 blue:0.31 alpha:0.96];
        self.button.layer.cornerRadius = 22;
        self.button.layer.shadowOpacity = 0.2;
        self.button.layer.shadowRadius = 5;
        self.button.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        [self.button setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
        [self.button addTarget:self action:@selector(showPanel) forControlEvents:UIControlEventTouchUpInside];
        [self.button addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)]];
        [self.button addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(longPressed:)]];
    }
    if (self.button.superview != window) {
        [self.button removeFromSuperview];
        [window addSubview:self.button];
    }
    CGPoint center = self.button.center;
    center.x = MIN(MAX(window.safeAreaInsets.left + 50, center.x), window.bounds.size.width - window.safeAreaInsets.right - 50);
    center.y = MIN(MAX(window.safeAreaInsets.top + 30, center.y), window.bounds.size.height - window.safeAreaInsets.bottom - 65);
    self.button.center = center;
    self.button.hidden = self.hiddenByGesture;
    [self.button setTitle:@"自动化 V48" forState:UIControlStateNormal];
    self.button.accessibilityLabel = @"大陆自动化 V48";
    self.button.accessibilityHint = @"打开大陆自动化面板";
    [window bringSubviewToFront:self.button];
}
- (void)toggleVisibility { self.hiddenByGesture = !self.hiddenByGesture; [self refresh]; }
- (void)drag:(UIPanGestureRecognizer *)gesture {
    UIWindow *window = self.button.window;
    if (!window) return;
    CGPoint translation = [gesture translationInView:window];
    CGPoint center = self.button.center;
    center.x += translation.x; center.y += translation.y;
    center.x = MIN(MAX(50, center.x), window.bounds.size.width - 50);
    center.y = MIN(MAX(window.safeAreaInsets.top + 30, center.y), window.bounds.size.height - window.safeAreaInsets.bottom - 65);
    self.button.center = center;
    [gesture setTranslation:CGPointZero inView:window];
}
- (void)longPressed:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan) [self showPanel];
}
- (void)showPanel {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self showPanel]; }); return; }
    UIViewController *presenter = XCATopController();
    if (!presenter || !presenter.view.window || presenter.isBeingPresented || presenter.isBeingDismissed) return;
    if ([NSStringFromClass(presenter.class) hasPrefix:@"XCA"]) return;
    XCAPanelController *panel = [[XCAPanelController alloc] initWithStyle:UITableViewStyleGrouped];
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:panel];
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;
    if ([UIDevice.currentDevice.systemVersion compare:@"15.0" options:NSNumericSearch] != NSOrderedAscending && navigation.sheetPresentationController) {
        navigation.sheetPresentationController.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
        navigation.sheetPresentationController.prefersGrabberVisible = YES;
        navigation.sheetPresentationController.selectedDetentIdentifier = UISheetPresentationControllerDetentIdentifierLarge;
    }
    [presenter presentViewController:navigation animated:YES completion:nil];
}
- (void)showNotice:(NSString *)message {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self showNotice:message]; }); return; }
    if (!message.length) return;
    UIWindow *window = self.button.window;
    if (!window) return;
    UILabel *notice = [UILabel new];
    notice.text = message;
    notice.numberOfLines = 0;
    notice.textAlignment = NSTextAlignmentCenter;
    notice.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    notice.textColor = UIColor.whiteColor;
    notice.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.92];
    notice.layer.cornerRadius = 12;
    notice.layer.masksToBounds = YES;
    CGFloat width = MAX(150, MIN(340, window.bounds.size.width - 32));
    CGSize size = [notice sizeThatFits:CGSizeMake(width - 24, 240)];
    CGFloat height = MAX(50, size.height + 24);
    notice.frame = CGRectMake((window.bounds.size.width - width) / 2, window.bounds.size.height - window.safeAreaInsets.bottom - height - 80, width, height);
    [window addSubview:notice];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [UIView animateWithDuration:0.25 animations:^{ notice.alpha = 0; } completion:^(__unused BOOL finished) { [notice removeFromSuperview]; }];
    });
}
@end
