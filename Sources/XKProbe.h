#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface XKProbe : NSObject
+ (instancetype)shared;
- (void)install;

/// 消息页当前列表（已解包成 XYPMMessageChatModel / XYPMMessageChatSetModel）
- (NSArray *)chatModels;
/// “50 个会话 + 3 个消息分组”
- (NSString *)listSummary;
/// 一键删除：会话走 deleteChatWithChat，分组走 deleteChatSetWithId
- (NSArray<NSString *> *)deleteAllWithReport;
- (NSString *)refreshMessageList;

+ (BOOL)isChatModel:(id)object;
+ (BOOL)isChatSetModel:(id)object;
@end

NS_ASSUME_NONNULL_END
