#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
@interface XCAActionSchedulerV41 : NSObject
+ (instancetype)shared;
- (void)scheduleAccount:(NSString *)account valid:(BOOL (^)(void))valid
                 action:(void (^)(void))action cancelled:(void (^)(void))cancelled;
- (void)scheduleAccount:(NSString *)account valid:(BOOL (^)(void))valid
                prepare:(void (^ _Nullable)(void (^ready)(void)))prepare
                 action:(void (^)(void))action cancelled:(void (^)(void))cancelled;
- (NSDictionary *)diagnostics;
@end
NS_ASSUME_NONNULL_END
