#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 纯后台抓评论：用真机采集到的评论请求模板，换 noteId 后让 App 自己发评论列表请求，
/// 由 XKNetHarvest 在后台 hook 抓评论者 -> 关注 -> 私信。全程不跳页面、不手动打开评论区。
///
/// 原理：请求 URL 的 host 是 edith.xiaohongshu.com，走 App 自带的 WorldSnake/WSRURL
/// 通道时 App 会自动加签名（与 README 拉黑"调 App 自己的接口"同一思路），
/// 所以不需要自己算 x-s 签名，也不需要 header 的值。
@interface XKHeadlessComment : NSObject
+ (instancetype)shared;

/// 用最近一次抓到的评论请求模板，抓指定 noteId 的评论。completion 主线程回调。
/// 返回抓到的评论者数量 + 诊断信息。
- (void)harvestCommentsForNoteID:(NSString *)noteID
                      completion:(nullable void (^)(NSUInteger commentCount, NSString *reason))completion;

/// 是否有可用的请求模板（需先正常打开过一次评论区采集）
- (BOOL)hasTemplate;
@end

NS_ASSUME_NONNULL_END
