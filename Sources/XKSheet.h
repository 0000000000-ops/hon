#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface XKSheet : UIViewController
@property(nonatomic, copy) NSString *sheetTitle;
@property(nonatomic, strong, readonly) UIView *contentView;
@property(nonatomic, copy, nullable) void (^onBack)(void);
@property(nonatomic, readonly) BOOL fullScreen;

/// 顶部可以上下拖动，在半屏和整屏之间吸附（快捷面板用）
@property(nonatomic) BOOL stretchable;
/// 打开时收起键盘，关闭后把焦点还给原来的输入框（快捷面板用）
@property(nonatomic) BOOL managesKeyboard;

- (instancetype)initWithTitle:(NSString *)title heightRatio:(CGFloat)ratio;
- (instancetype)initFullScreenWithTitle:(NSString *)title;

- (void)show;
- (void)closeSheet;
- (void)toast:(NSString *)message;
- (void)setTitleText:(NSString *)title;
- (void)setShowsBackButton:(BOOL)show;
@end

NS_ASSUME_NONNULL_END
