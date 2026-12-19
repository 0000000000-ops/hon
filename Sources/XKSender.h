#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface XKSender : NSObject
+ (nullable UIViewController *)chatViewController;
+ (nullable id)chatModelForController:(UIViewController *)vc;
+ (BOOL)sendText:(NSString *)text error:(NSString *_Nullable *_Nullable)error;
+ (BOOL)sendVoiceAtPath:(NSString *)path duration:(double)duration error:(NSString *_Nullable *_Nullable)error;
@end

NS_ASSUME_NONNULL_END

