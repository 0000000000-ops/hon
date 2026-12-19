#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 自动导航模块：为一个「本地没有会话」的陌生用户建立私信会话。
///
/// 背景：小红书只有真正打开过用户主页、点过「发消息」之后，App 才会建立
/// XYPMMessageChatModel 会话并写入消息库；纯后台构造拿不到原生 user model
/// （fetchUserInfoWithUserIds 对陌生 29 位 ID 返回空）。
///
/// 流程（全部在主线程，带诊断）：
///   1) 记录当前导航栈锚点
///   2) 主动 push 目标用户主页 XYPFProfileViewController
///   3) 主页出现后调用 personalChatBtnClicked，让 App 原生进入聊天页并建会话
///   4) 聊天页 XYPMChatViewController 出现后，从 chatModel 拿会话对象发私信
///   5) 发送后 pop 回原页面，恢复导航栈
///
/// 页面会短暂跳一下（用户已确认可接受），全程无需手动操作。
@interface XKProfilePilot : NSObject
+ (instancetype)shared;

/// 给目标用户发私信。completion 在主线程回调，sent=YES 表示原生发送接口返回成功。
/// 任一环节失败都会记录 tag=pilot 的日志并自动回退页面。
- (void)sendText:(NSString *)text
         toUserID:(NSString *)userID
       completion:(nullable void (^)(BOOL sent, NSString *reason))completion;

/// 是否正在执行导航流程（防止重入）。
@property(nonatomic, readonly) BOOL running;
@end

NS_ASSUME_NONNULL_END
