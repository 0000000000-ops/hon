#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 动态取证探针：只旁路记录，不改动任何原生行为。
/// 记录小红书原生「搜索用户」「分享面板拉黑」链路上的用户模型与接口参数，
/// 供确定 redId -> userId -> 拉黑接口 的真实数据流。
@interface XKHook : NSObject
+ (instancetype)shared;
- (void)install;
@end

NS_ASSUME_NONNULL_END

