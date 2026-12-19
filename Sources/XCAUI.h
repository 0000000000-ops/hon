#import <UIKit/UIKit.h>

@interface XCAUI : NSObject
+ (instancetype)shared;
- (void)install;
- (void)showPanel;
- (void)showNotice:(NSString *)message;
@end
