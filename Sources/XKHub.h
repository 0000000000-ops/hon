#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface XKHub : NSObject
+ (instancetype)shared;
- (void)install;
+ (UIViewController *)hostController;
@end

NS_ASSUME_NONNULL_END

