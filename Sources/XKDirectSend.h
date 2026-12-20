#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 不跳页面的直接私信：用 userId 拿资料 -> 手工构造原生聊天对象 -> 调原生发送。
/// 与 README「快捷拉黑」同一思路：不猜网络签名，直接调 App 自己的原生对象/方法。
///
/// 注意：这是实验性路径。小红书对陌生人的私信会话通常要求先进主页，
/// 手工构造的对象能否被发送接口接受，需真机验证。全程诊断 tag=directsend。
@interface XKDirectSend : NSObject
+ (instancetype)shared;

/// 尝试给 userID 发私信，不跳页面。completion 主线程回调。
- (void)sendText:(NSString *)text
        toUserID:(NSString *)userID
      completion:(nullable void (^)(BOOL sent, NSString *reason, NSString *evidence))completion;
@end

NS_ASSUME_NONNULL_END
