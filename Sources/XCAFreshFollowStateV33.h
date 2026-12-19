#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^XCAFreshFollowCompletionV33)(NSString *state, NSDictionary *evidence,
                                           NSError * _Nullable error);

@interface XCAFreshFollowStateV33 : NSObject
+ (instancetype)shared;
- (void)readUserID:(NSString *)userID completion:(XCAFreshFollowCompletionV33)completion;
@property(nonatomic, readonly, copy) NSDictionary *diagnostics;
@end

NS_ASSUME_NONNULL_END
