#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 自动访问模块：给一批红书号，自动打开每个博主的笔记评论区，
/// 让 App 自己去请求评论列表，由 XKNetHarvest 在后台抓评论者。
///
/// 流程（全部主线程，带诊断 tag=autovisit）：
///   1) 红书号 -> userId（复用 XKBlock onebox）
///   2) push 目标博主主页 XYPFProfileViewController
///   3) 找到主页的 UICollectionView，模拟点击第一个笔记 cell
///      （走系统 delegate collectionView:didSelectItemAtIndexPath:，不猜私有字段）
///   4) 笔记详情出现后，找到评论入口并点击（触发 App 请求评论列表）
///   5) XKNetHarvest 抓评论者 -> 关注 -> 私信（现有链路）
///   6) 每个博主处理完 pop 回原页面，继续下一个
///
/// 页面会自己跳（这是自动访问的必然代价），处理完自动回到你原来的页面。
@interface XKAutoVisit : NSObject
+ (instancetype)shared;

/// 开始自动访问。targets 是红书号数组（逗号分割那套由面板处理）。
/// onProgress 每处理一个博主回调一次（主线程）。
- (void)startWithTargets:(NSArray<NSString *> *)targets
                onProgress:(nullable void (^)(NSString *line))onProgress;

- (void)stop;
@property(nonatomic, readonly) BOOL running;
@end

NS_ASSUME_NONNULL_END
