#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^XCANativeChatCompletionV36)(id _Nullable chat, NSDictionary *evidence, NSError * _Nullable error);

@interface XCANativeChatPreparationV36 : NSObject
+ (instancetype)shared;
- (void)prepareUserID:(NSString *)userID accountID:(NSString *)accountID
    contextValidator:(BOOL (^)(void))contextValidator
          completion:(XCANativeChatCompletionV36)completion;
- (nullable id)verifiedChatForUserID:(NSString *)userID accountID:(NSString *)accountID;
- (void)releaseUserID:(NSString *)userID accountID:(NSString *)accountID;
@end

NS_ASSUME_NONNULL_END
