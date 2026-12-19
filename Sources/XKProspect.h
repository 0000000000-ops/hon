#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 追加模块：从配置里指定的红书号（目标博主）出发，采集其笔记评论区的评论者，
/// 去重后依次「关注 + 私信」。不改动 XK / XCA 任何既有业务逻辑。
///
/// 配置文件（<App 沙盒>/Documents/XHSKit/）：
///   prospect.txt       一行一个目标：红书号 或 24 位 userId
///   prospect_msg.txt   私信文案（单行；留空则不发送私信）
///   prospect_limit.txt 本轮最多处理多少个不同评论者，默认 30
///   prospect_pause.txt 每个动作之间的间隔秒数，默认 12
///   prospect.stop      存在即立即停止（下一轮检查时生效）
///
/// 防呆：必须存在 prospect.arm 文件才会真正执行关注/私信；否则只写 events.jsonl（dry-run）。
/// 这是故意设计的——先跑 dry-run 看抓到了谁、文案对不对，再 arm。
@interface XKProspect : NSObject

+ (instancetype)shared;

/// 由 self 的 constructor 在主线程延迟调用；配置齐全才激活。
- (void)installIfConfigured;

/// 停止采集与后续动作；不会撤销已经发生的关注和私信。
- (void)stop;

/// 当前运行状态，写进 events.jsonl 方便真机核对。
- (NSDictionary *)diagnostics;

/// 手动把一批红书号加入目标（外部可调用，非必需）。
- (void)addTargets:(NSArray<NSString *> *)targets;

@end

NS_ASSUME_NONNULL_END
