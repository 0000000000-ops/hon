#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 内置抓包：hook NSURLSession 的 completion 回调，旁路解析评论列表接口
/// (/api/sns/v5/note/comment/list) 的响应，把评论者喂给 XKProspect 队列。
/// 不依赖 UI 导航、不依赖 XCARuntime 的 runID 上下文。
@interface XKNetHarvest : NSObject
+ (instancetype)shared;
- (void)install;
- (NSDictionary *)diagnostics;
/// 最近一次抓到的评论请求模板（query 结构 + host/path），供纯后台抓评论复用
- (nullable NSDictionary *)commentTemplate;
@end

NS_ASSUME_NONNULL_END
