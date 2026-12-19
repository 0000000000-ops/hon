#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface XKBlock : NSObject

+ (instancetype)shared;

/// 只做环境自检：把可用的类 / 选择器 / 搜索结果对象结构写进 events.jsonl，不改任何账号状态。
- (void)diagnose;
- (void)diagnoseWithKeyword:(nullable NSString *)keyword;

/// 启动时自跑：读 /var/mobile/Documents/XHSKit/diag.txt，第一行是关键词（可空=用自己），
/// 第二行写 block 才做一次自我拉黑测试（预期被服务端拒绝，只为验证链路）。
- (void)autoDiagnoseFromFile;

/// 逐条处理（后台串行）。progress/finished 都在主线程回调。
- (void)blockAccounts:(NSArray<NSString *> *)accounts
             progress:(void (^)(NSString *line))progress
             finished:(void (^)(NSString *summary))finished;

- (void)cancel;

@end

NS_ASSUME_NONNULL_END
