#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
extern NSString * const XCATimingSettingsDidChangeV48Notification;

@interface XCATimingSettingsV48 : NSObject
+ (instancetype)shared;
@property(nonatomic,readonly) NSTimeInterval readIntervalSeconds;
@property(nonatomic,readonly) NSTimeInterval workflowIntervalSeconds;
- (BOOL)setReadIntervalSeconds:(NSTimeInterval)seconds error:(NSError * _Nullable * _Nullable)error;
- (BOOL)setWorkflowIntervalSeconds:(NSTimeInterval)seconds error:(NSError * _Nullable * _Nullable)error;
- (NSDictionary *)diagnostics;
@end
NS_ASSUME_NONNULL_END
