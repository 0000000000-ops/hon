#import "XKQuickSheet.h"
#import "XKCommon.h"
#import "XKStore.h"
#import "XKSender.h"
#import <AVFoundation/AVFoundation.h>

static NSString * const XKRowCategory = @"category";
static NSString * const XKRowVoice = @"voice";
static NSString * const XKRowText = @"text";
static NSString * const XKLastCategoryKey = @"XKQuickCategory";

@interface XKQuickActionButton : UIButton
@property(nonatomic, copy) NSString *itemID;
@end

@implementation XKQuickActionButton
@end

@interface XKQuickCategoryCell : UITableViewCell
@property(nonatomic, strong) UIImageView *iconView;
@property(nonatomic, strong) UILabel *nameLabel;
@property(nonatomic, strong) UILabel *countLabel;
@property(nonatomic, strong) UILabel *chevronLabel;
@end

@implementation XKQuickCategoryCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = [UIColor colorWithWhite:1 alpha:0.06];
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _iconView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"folder.fill"]];
        _iconView.tintColor = [UIColor colorWithRed:0.36 green:0.68 blue:1.0 alpha:1.0];
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        [self.contentView addSubview:_iconView];

        _nameLabel = [UILabel new];
        _nameLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        _nameLabel.textColor = UIColor.whiteColor;
        [self.contentView addSubview:_nameLabel];

        _countLabel = [UILabel new];
        _countLabel.font = [UIFont systemFontOfSize:11];
        _countLabel.textColor = [UIColor colorWithWhite:1 alpha:0.45];
        [self.contentView addSubview:_countLabel];

        _chevronLabel = [UILabel new];
        _chevronLabel.text = @"›";
        _chevronLabel.font = [UIFont systemFontOfSize:18 weight:UIFontWeightMedium];
        _chevronLabel.textColor = [UIColor colorWithWhite:1 alpha:0.35];
        _chevronLabel.textAlignment = NSTextAlignmentCenter;
        [self.contentView addSubview:_chevronLabel];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = self.contentView.bounds.size.height;
    CGFloat w = self.contentView.bounds.size.width;
    self.iconView.frame = CGRectMake(18, (h - 20) / 2, 22, 20);
    self.chevronLabel.frame = CGRectMake(w - 32, (h - 26) / 2, 20, 26);
    self.nameLabel.frame = CGRectMake(52, 7, w - 96, 20);
    self.countLabel.frame = CGRectMake(52, 26, w - 96, 15);
}
@end

@interface XKQuickVoiceCell : UITableViewCell
@property(nonatomic, strong) UILabel *nameLabel;
@property(nonatomic, strong) UILabel *detailLabel;
@property(nonatomic, strong) XKQuickActionButton *playButton;
@property(nonatomic, strong) XKQuickActionButton *sendButton;
@end

@implementation XKQuickVoiceCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = [UIColor colorWithWhite:1 alpha:0.04];
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _playButton = [XKQuickActionButton buttonWithType:UIButtonTypeSystem];
        _playButton.tintColor = UIColor.whiteColor;
        _playButton.backgroundColor = [UIColor colorWithWhite:1 alpha:0.10];
        _playButton.layer.cornerRadius = 15;
        _playButton.titleLabel.font = [UIFont systemFontOfSize:13];
        [_playButton setTitle:@"▶" forState:UIControlStateNormal];
        [self.contentView addSubview:_playButton];

        _nameLabel = [UILabel new];
        _nameLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        _nameLabel.textColor = UIColor.whiteColor;
        [self.contentView addSubview:_nameLabel];

        _detailLabel = [UILabel new];
        _detailLabel.font = [UIFont systemFontOfSize:11];
        _detailLabel.textColor = [UIColor colorWithWhite:1 alpha:0.45];
        [self.contentView addSubview:_detailLabel];

        _sendButton = [XKQuickActionButton buttonWithType:UIButtonTypeSystem];
        _sendButton.backgroundColor = [UIColor colorWithRed:0.90 green:0.16 blue:0.31 alpha:1.0];
        _sendButton.layer.cornerRadius = 14;
        _sendButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        [_sendButton setTitle:@"发送" forState:UIControlStateNormal];
        [_sendButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
        [self.contentView addSubview:_sendButton];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = self.contentView.bounds.size.height;
    CGFloat w = self.contentView.bounds.size.width;
    self.playButton.frame = CGRectMake(16, (h - 30) / 2, 30, 30);
    self.sendButton.frame = CGRectMake(w - 68, (h - 28) / 2, 54, 28);
    self.nameLabel.frame = CGRectMake(56, 6, w - 140, 20);
    self.detailLabel.frame = CGRectMake(56, 25, w - 140, 15);
}
@end

@interface XKQuickTextCell : UITableViewCell
@property(nonatomic, strong) UILabel *contentLabel;
@property(nonatomic, strong) UILabel *detailLabel;
@property(nonatomic, strong) XKQuickActionButton *sendButton;
@end

@implementation XKQuickTextCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = [UIColor colorWithWhite:1 alpha:0.04];
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _contentLabel = [UILabel new];
        _contentLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        _contentLabel.textColor = UIColor.whiteColor;
        _contentLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_contentLabel];

        _detailLabel = [UILabel new];
        _detailLabel.font = [UIFont systemFontOfSize:11];
        _detailLabel.textColor = [UIColor colorWithWhite:1 alpha:0.45];
        [self.contentView addSubview:_detailLabel];

        _sendButton = [XKQuickActionButton buttonWithType:UIButtonTypeSystem];
        _sendButton.backgroundColor = [UIColor colorWithRed:0.90 green:0.16 blue:0.31 alpha:1.0];
        _sendButton.layer.cornerRadius = 14;
        _sendButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        [_sendButton setTitle:@"发送" forState:UIControlStateNormal];
        [_sendButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
        [self.contentView addSubview:_sendButton];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = self.contentView.bounds.size.height;
    CGFloat w = self.contentView.bounds.size.width;
    self.sendButton.frame = CGRectMake(w - 68, (h - 28) / 2, 54, 28);
    self.contentLabel.frame = CGRectMake(18, 8, w - 100, 20);
    self.detailLabel.frame = CGRectMake(18, 28, w - 100, 15);
}
@end

@interface XKQuickSheet () <UITableViewDataSource, UITableViewDelegate,
                             UITableViewDragDelegate, UITableViewDropDelegate,
                             UIDocumentPickerDelegate, AVAudioPlayerDelegate>
@property(nonatomic, strong) UITableView *tableView;
@property(nonatomic, strong) UIButton *categoryButton;
@property(nonatomic, strong) UILabel *emptyLabel;
@property(nonatomic, copy) NSArray<NSDictionary *> *rows;
@property(nonatomic, copy) NSString *currentCategoryID;
@property(nonatomic, strong) AVAudioPlayer *player;
@property(nonatomic, copy) NSString *playingID;
@property(nonatomic) BOOL sending;
@end

@implementation XKQuickSheet

- (instancetype)init {
    if ((self = [super initWithTitle:@"快捷" heightRatio:0.62])) {
        _currentCategoryID = @"";
        self.stretchable = YES;
        self.managesKeyboard = YES;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    CGFloat w = self.contentView.bounds.size.width;

    UIButton *voiceButton = [self headerButton:@"＋ 语音" x:16 width:88 action:@selector(importTapped)];
    [self.contentView addSubview:voiceButton];

    UIButton *textButton = [self headerButton:@"＋ 文字" x:110 width:88 action:@selector(addTextTapped)];
    [self.contentView addSubview:textButton];

    self.categoryButton = [self headerButton:@"＋ 分类" x:204 width:88 action:@selector(addCategoryTapped)];
    [self.contentView addSubview:self.categoryButton];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectMake(0, 42, w, self.contentView.bounds.size.height - 42) style:UITableViewStylePlain];
    self.tableView.backgroundColor = UIColor.clearColor;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.rowHeight = 56;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.dragInteractionEnabled = YES;
    self.tableView.dragDelegate = self;
    self.tableView.dropDelegate = self;
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.contentView addSubview:self.tableView];

    self.emptyLabel = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, w, 60)];
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.font = [UIFont systemFontOfSize:13];
    self.emptyLabel.textColor = [UIColor colorWithWhite:1 alpha:0.40];
    self.emptyLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [self.tableView addSubview:self.emptyLabel];

    __weak typeof(self) weakSelf = self;
    self.onBack = ^{ [weakSelf goRoot]; };

    NSString *saved = [NSUserDefaults.standardUserDefaults stringForKey:XKLastCategoryKey];
    if (saved.length && [XKStore.shared categoryForID:saved]) self.currentCategoryID = saved;
    else {
        self.currentCategoryID = @"";
        [NSUserDefaults.standardUserDefaults removeObjectForKey:XKLastCategoryKey];
    }

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reloadRows) name:UIApplicationDidBecomeActiveNotification object:nil];
    [self reloadRows];
}

- (void)dealloc {
    [self stopPreview];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (UIButton *)headerButton:(NSString *)title x:(CGFloat)x width:(CGFloat)width action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.frame = CGRectMake(x, 0, width, 32);
    button.backgroundColor = [UIColor colorWithWhite:1 alpha:0.10];
    button.layer.cornerRadius = 16;
    button.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.emptyLabel.center = CGPointMake(self.tableView.bounds.size.width / 2,
                                         self.tableView.bounds.size.height / 2 - 10);
}

- (void)reloadRows {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self reloadRows]; }); return; }
    XKStore *store = XKStore.shared;
    if (self.currentCategoryID.length && ![store categoryForID:self.currentCategoryID]) {
        self.currentCategoryID = @"";
        [NSUserDefaults.standardUserDefaults removeObjectForKey:XKLastCategoryKey];
    }
    BOOL root = !self.currentCategoryID.length;

    NSMutableArray *rows = [NSMutableArray array];
    if (root) {
        for (NSDictionary *category in store.categories) {
            [rows addObject:@{ @"kind": XKRowCategory, @"value": category }];
        }
    }
    for (NSDictionary *item in [store itemsInCategory:self.currentCategoryID]) {
        NSString *kind = [item[@"kind"] isEqualToString:@"text"] ? XKRowText : XKRowVoice;
        [rows addObject:@{ @"kind": kind, @"value": item }];
    }
    self.rows = rows;

    NSDictionary *category = [store categoryForID:self.currentCategoryID];
    [self setTitleText:(root ? @"快捷" : (category[@"name"] ?: @"快捷"))];
    [self setShowsBackButton:!root];
    self.categoryButton.hidden = !root;

    self.emptyLabel.text = root ? @"还没有内容，点上面添加语音 / 文字" : @"这个分类还是空的，点左上添加";
    self.emptyLabel.hidden = rows.count > 0;
    [self.tableView reloadData];
}

- (void)goRoot {
    if (!self.currentCategoryID.length) return;
    [self stopPreview];
    self.currentCategoryID = @"";
    [NSUserDefaults.standardUserDefaults removeObjectForKey:XKLastCategoryKey];
    [self reloadRows];
}

- (void)enterCategory:(NSDictionary *)category {
    NSString *categoryID = category[@"id"];
    if (!categoryID.length || ![XKStore.shared categoryForID:categoryID]) return;
    [self stopPreview];
    self.currentCategoryID = categoryID;
    [NSUserDefaults.standardUserDefaults setObject:categoryID forKey:XKLastCategoryKey];
    [self reloadRows];
}

#pragma mark - table

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.rows.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row >= (NSInteger)self.rows.count) return [UITableViewCell new];
    NSDictionary *row = self.rows[(NSUInteger)indexPath.row];
    NSDictionary *value = row[@"value"];

    if ([row[@"kind"] isEqualToString:XKRowCategory]) {
        XKQuickCategoryCell *cell = [tableView dequeueReusableCellWithIdentifier:@"category"];
        if (!cell) cell = [[XKQuickCategoryCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"category"];
        cell.nameLabel.text = value[@"name"] ?: @"未命名分类";
        cell.countLabel.text = [NSString stringWithFormat:@"%lu 条",
                                (unsigned long)[XKStore.shared itemCountInCategory:value[@"id"]]];
        return cell;
    }

    if ([row[@"kind"] isEqualToString:XKRowText]) {
        XKQuickTextCell *cell = [tableView dequeueReusableCellWithIdentifier:@"text"];
        if (!cell) cell = [[XKQuickTextCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"text"];
        NSString *text = value[@"text"] ?: @"";
        cell.contentLabel.text = text;
        cell.detailLabel.text = [NSString stringWithFormat:@"%lu 字 · 点一下直接发送", (unsigned long)text.length];
        cell.sendButton.itemID = value[@"id"];
        [cell.sendButton removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];
        [cell.sendButton addTarget:self action:@selector(sendTapped:) forControlEvents:UIControlEventTouchUpInside];
        return cell;
    }

    XKQuickVoiceCell *cell = [tableView dequeueReusableCellWithIdentifier:@"voice"];
    if (!cell) cell = [[XKQuickVoiceCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"voice"];
    NSString *voiceID = value[@"id"];
    cell.nameLabel.text = value[@"name"] ?: @"语音";
    cell.detailLabel.text = [NSString stringWithFormat:@"%.1f 秒 · %@",
                             [value[@"dur"] doubleValue], [value[@"path"] lastPathComponent]];
    BOOL playing = [voiceID isEqualToString:self.playingID] && self.player.isPlaying;
    [cell.playButton setTitle:playing ? @"■" : @"▶" forState:UIControlStateNormal];
    // 按钮记 itemID 而不是行号：拖动排序后行号会变
    cell.playButton.itemID = voiceID;
    [cell.playButton removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];
    [cell.playButton addTarget:self action:@selector(playTapped:) forControlEvents:UIControlEventTouchUpInside];
    cell.sendButton.itemID = voiceID;
    [cell.sendButton removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];
    [cell.sendButton addTarget:self action:@selector(sendTapped:) forControlEvents:UIControlEventTouchUpInside];
    return cell;
}

- (NSDictionary *)itemForID:(NSString *)itemID {
    if (!itemID.length) return nil;
    for (NSDictionary *item in XKStore.shared.items) {
        if ([item[@"id"] isEqualToString:itemID]) return item;
    }
    return nil;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row >= (NSInteger)self.rows.count) return;
    NSDictionary *row = self.rows[(NSUInteger)indexPath.row];
    if ([row[@"kind"] isEqualToString:XKRowCategory]) [self enterCategory:row[@"value"]];
    else [self sendItem:row[@"value"]];
}

#pragma mark - swipe

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row >= (NSInteger)self.rows.count) return nil;
    NSDictionary *row = self.rows[(NSUInteger)indexPath.row];
    NSDictionary *value = row[@"value"];
    BOOL isCategory = [row[@"kind"] isEqualToString:XKRowCategory];
    __weak typeof(self) weakSelf = self;

    UIContextualAction *rename = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:@"改名"
                                                                      handler:^(__unused UIContextualAction *action, __unused UIView *view, void (^completion)(BOOL)) {
        if (isCategory) [weakSelf promptRenameCategory:value];
        else [weakSelf promptRenameItem:value];
        completion(YES);
    }];
    rename.backgroundColor = [UIColor colorWithRed:0.20 green:0.48 blue:0.95 alpha:1.0];

    UIContextualAction *remove = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"删除"
                                                                      handler:^(__unused UIContextualAction *action, __unused UIView *view, void (^completion)(BOOL)) {
        if (isCategory) [weakSelf removeCategory:value];
        else [weakSelf removeItem:value];
        completion(YES);
    }];

    UISwipeActionsConfiguration *config = [UISwipeActionsConfiguration configurationWithActions:@[remove, rename]];
    config.performsFirstActionWithFullSwipe = NO;
    return config;
}

- (void)promptRenameItem:(NSDictionary *)item {
    BOOL isText = [item[@"kind"] isEqualToString:@"text"];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:(isText ? @"修改文字" : @"修改名称")
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = isText ? item[@"text"] : item[@"name"];
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        if ([XKStore.shared renameItemID:item[@"id"] name:alert.textFields.firstObject.text]) [weakSelf reloadRows];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)removeItem:(NSDictionary *)item {
    if (![XKStore.shared removeItemID:item[@"id"]]) return;
    [self reloadRows];
}

- (void)promptRenameCategory:(NSDictionary *)category {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"修改分类名称" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = category[@"name"];
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        if ([XKStore.shared renameCategoryID:category[@"id"] name:alert.textFields.firstObject.text]) [weakSelf reloadRows];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)removeCategory:(NSDictionary *)category {
    NSUInteger count = [XKStore.shared itemCountInCategory:category[@"id"]];
    NSString *message = count ? [NSString stringWithFormat:@"分类里的 %lu 条内容会回到上一层，不会删除语音文件。", (unsigned long)count]
                              : @"这个分类里没有内容。";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"删除分类" message:message preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        [XKStore.shared removeCategoryID:category[@"id"]];
        [weakSelf reloadRows];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)addCategoryTapped {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"新建分类" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) { field.placeholder = @"分类名称"; }];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"创建" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        if ([XKStore.shared createCategory:alert.textFields.firstObject.text]) [weakSelf reloadRows];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)addTextTapped {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"新增文字" message:@"保存后点一下即可直接发送" preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) { field.placeholder = @"输入要发送的文字"; }];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [XKStore.shared addText:alert.textFields.firstObject.text categoryID:weakSelf.currentCategoryID];
        [weakSelf reloadRows];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - drag reorder（语音和文字可以互相换位）

- (NSArray<UIDragItem *> *)tableView:(UITableView *)tableView itemsForBeginningDragSession:(id<UIDragSession>)session atIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row >= (NSInteger)self.rows.count) return @[];
    NSDictionary *row = self.rows[(NSUInteger)indexPath.row];
    if ([row[@"kind"] isEqualToString:XKRowCategory]) return @[];      // 分类行不能拖
    NSString *itemID = row[@"value"][@"id"];
    if (!itemID.length) return @[];
    UIDragItem *item = [[UIDragItem alloc] initWithItemProvider:[[NSItemProvider alloc] initWithObject:itemID]];
    item.localObject = itemID;
    return @[item];
}

- (BOOL)tableView:(UITableView *)tableView canHandleDropSession:(id<UIDropSession>)session {
    return session.localDragSession && session.items.count > 0;
}

- (UITableViewDropProposal *)tableView:(UITableView *)tableView dropSessionDidUpdate:(id<UIDropSession>)session withDestinationIndexPath:(NSIndexPath *)destinationIndexPath {
    if (!session.localDragSession) return [[UITableViewDropProposal alloc] initWithDropOperation:UIDropOperationForbidden];
    if (destinationIndexPath && destinationIndexPath.row < (NSInteger)self.rows.count) {
        NSDictionary *row = self.rows[(NSUInteger)destinationIndexPath.row];
        if ([row[@"kind"] isEqualToString:XKRowCategory]) return [[UITableViewDropProposal alloc] initWithDropOperation:UIDropOperationForbidden];
        if ([session.items.firstObject.localObject isEqual:row[@"value"][@"id"]]) return [[UITableViewDropProposal alloc] initWithDropOperation:UIDropOperationForbidden];
    }
    return [[UITableViewDropProposal alloc] initWithDropOperation:UIDropOperationMove intent:UITableViewDropIntentInsertAtDestinationIndexPath];
}

- (void)tableView:(UITableView *)tableView performDropWithCoordinator:(id<UITableViewDropCoordinator>)coordinator {
    UIDragItem *dragItem = coordinator.items.firstObject.dragItem;
    NSString *itemID = dragItem.localObject;
    if (!itemID.length) return;

    NSInteger contentCount = 0;
    for (NSDictionary *row in self.rows) if (![row[@"kind"] isEqualToString:XKRowCategory]) contentCount++;
    if (contentCount < 2) return;

    NSIndexPath *destination = coordinator.destinationIndexPath;
    NSInteger destinationIndex = contentCount - 1;
    NSIndexPath *dropPath = [NSIndexPath indexPathForRow:(NSInteger)self.rows.count - 1 inSection:0];
    if (destination && destination.row < (NSInteger)self.rows.count) {
        NSDictionary *row = self.rows[(NSUInteger)destination.row];
        if ([row[@"kind"] isEqualToString:XKRowCategory]) return;
        NSInteger seen = -1;
        for (NSInteger i = 0; i <= destination.row; i++) {
            if (![self.rows[(NSUInteger)i][@"kind"] isEqualToString:XKRowCategory]) seen++;
        }
        destinationIndex = MAX(0, seen);
        dropPath = destination;
    }

    [XKStore.shared moveItemID:itemID toIndex:destinationIndex inCategory:self.currentCategoryID];
    [self reloadRows];
    if (dropPath.row >= 0 && dropPath.row < (NSInteger)self.rows.count) {
        [coordinator dropItem:dragItem toRowAtIndexPath:dropPath];
    }
}

#pragma mark - preview / send

- (void)stopPreview {
    [self.player stop];
    self.player = nil;
    self.playingID = nil;
    [[AVAudioSession sharedInstance] setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:nil];
}

- (void)playTapped:(XKQuickActionButton *)sender {
    NSDictionary *item = [self itemForID:sender.itemID];
    if (item) [self previewItem:item];
}

- (void)sendTapped:(XKQuickActionButton *)sender {
    NSDictionary *item = [self itemForID:sender.itemID];
    if (item) [self sendItem:item];
}

- (void)previewItem:(NSDictionary *)item {
    NSString *path = item[@"path"];
    if (!path.length || ![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        [self toast:@"音频文件不存在"];
        return;
    }
    BOOL wasPlaying = [item[@"id"] isEqualToString:self.playingID] && self.player.isPlaying;
    [self stopPreview];
    if (wasPlaying) {
        [self reloadRows];
        return;
    }

    AVAudioSession *session = [AVAudioSession sharedInstance];
    [session setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeDefault options:AVAudioSessionCategoryOptionMixWithOthers error:nil];
    [session setActive:YES error:nil];

    NSError *error = nil;
    AVAudioPlayer *player = [[AVAudioPlayer alloc] initWithContentsOfURL:[NSURL fileURLWithPath:path] error:&error];
    if (error || !player) {
        [self toast:@"这个音频解不了码，换 m4a 试试"];
        return;
    }
    player.delegate = self;
    [player prepareToPlay];
    if (![player play]) {
        [self toast:@"试听启动失败"];
        return;
    }
    self.player = player;
    self.playingID = item[@"id"];
    [self reloadRows];
}

- (void)audioPlayerDidFinishPlaying:(__unused AVAudioPlayer *)player successfully:(__unused BOOL)flag {
    [self stopPreview];
    [self reloadRows];
}

- (void)sendItem:(NSDictionary *)item {
    if (!item || self.sending) return;
    [self stopPreview];
    BOOL isText = [item[@"kind"] isEqualToString:@"text"];
    NSString *error = nil;
    BOOL ok;
    if (isText) {
        ok = [XKSender sendText:item[@"text"] error:&error];
    } else {
        double duration = [item[@"dur"] doubleValue];
        ok = [XKSender sendVoiceAtPath:item[@"path"] duration:(duration > 0 ? duration : 1.0) error:&error];
    }
    if (!ok) {
        [self toast:error ?: @"发送失败"];
        return;
    }
    self.sending = YES;
    [self toast:isText ? @"已发送" : [NSString stringWithFormat:@"已发送：%@", item[@"name"] ?: @""]];
    // 发送成功就收起面板，键盘会自己回来
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        weakSelf.sending = NO;
        [weakSelf closeSheet];
    });
}

#pragma mark - import

- (void)importTapped {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.audio", @"public.movie", @"public.data"] inMode:UIDocumentPickerModeImport];
    picker.delegate = self;
    picker.allowsMultipleSelection = YES;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    for (NSURL *url in urls) [self ingestURL:url];
}

- (void)ingestURL:(NSURL *)url {
    NSString *dir = [XKStore.shared mediaDirectory];
    NSString *base = url.lastPathComponent.stringByDeletingPathExtension;
    if (!base.length) base = @"voice";
    NSString *stamp = [NSString stringWithFormat:@"%.0f", NSDate.date.timeIntervalSince1970];
    NSString *dest = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%@.m4a", base, stamp]];
    NSURL *destURL = [NSURL fileURLWithPath:dest];
    NSString *ext = url.pathExtension.lowercaseString;
    BOOL fast = [@[@"m4a", @"mp4", @"aac"] containsObject:ext];

    if (fast) {
        NSError *err = nil;
        [[NSFileManager defaultManager] copyItemAtURL:url toURL:destURL error:&err];
        if (err) { [self toast:@"导入失败"]; return; }
        [self finishIngest:destURL name:base];
        return;
    }
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    AVAssetExportSession *export = [[AVAssetExportSession alloc] initWithAsset:asset presetName:AVAssetExportPresetAppleM4A];
    if (!export) { [self toast:@"这个格式转不了，换成 m4a"]; return; }
    export.outputURL = destURL;
    export.outputFileType = AVFileTypeAppleM4A;
    [self toast:@"正在转换…"];
    __weak typeof(self) weakSelf = self;
    [export exportAsynchronouslyWithCompletionHandler:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            if (export.status == AVAssetExportSessionStatusCompleted) {
                [weakSelf finishIngest:destURL name:base];
            } else {
                [weakSelf toast:[NSString stringWithFormat:@"转换失败：%@", export.error.localizedDescription ?: @""]];
            }
        });
    }];
}

- (void)finishIngest:(NSURL *)destURL name:(NSString *)name {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:destURL options:nil];
    double duration = CMTimeGetSeconds(asset.duration);
    if (!isfinite(duration) || duration <= 0) duration = 1.0;
    [XKStore.shared addVoicePath:destURL.path name:name duration:duration categoryID:self.currentCategoryID];
    [self reloadRows];
    [self toast:@"已导入"];
}

@end
