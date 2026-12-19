#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Narrow adapter around the native follow and private-message objects observed
/// in the host app. It never performs navigation or fabricates a model.
@interface XCANativeActions : NSObject
+ (instancetype)shared;
- (void)install;

/// Lets the runtime hand the adapter objects that were produced by the host UI.
/// `role` is diagnostic only (for example `followInteractor`, `commentUser`,
/// or `chatUserModel`).
- (void)observeObject:(id)object role:(NSString *)role;
- (void)observeFollowInteractor:(id)interactor
                           user:(id)user
                         source:(nullable id)source
                 interactionType:(NSInteger)interactionType;

/// Performs an explicit follow operation. An already-followed user is skipped;
/// the adapter never calls an unfollow/toggle operation.
- (void)followUser:(id)user completion:(void (^)(NSError * _Nullable error))completion;

/// Builds a private-chat user model from the host's native user/chat stores.
/// The account id is checked against the current session before returning it.
- (void)prepareChatForUserID:(NSString *)userID
                    accountID:(NSString *)accountID
                   completion:(void (^)(id _Nullable chatUserModel,
                                        NSError * _Nullable error))completion;

/// Checks action dependencies before the runtime claims a user or starts any
/// mutation. prepareChatForUserID must have returned a bound native chat first.
- (BOOL)preflightForUserID:(NSString *)userID
                 accountID:(NSString *)accountID
                      card:(id)card
                     error:(NSError * _Nullable * _Nullable)error;

- (nullable id)makeCardForInteraction:(id)interaction
                            commentID:(NSString *)commentID
                               noteID:(NSString *)noteID
                            accountID:(NSString *)accountID
                                error:(NSError * _Nullable * _Nullable)error;

/// Returns the host's message submission object. These methods do not claim
/// delivery; the runtime's existing ACK/failure hooks remain authoritative.
- (nullable id)sendCard:(id)card
                    chat:(id)chatUserModel
                   error:(NSError * _Nullable * _Nullable)error;
- (nullable id)sendText:(NSString *)text
                    chat:(id)chatUserModel
                   error:(NSError * _Nullable * _Nullable)error;

- (void)cancel;
@end

FOUNDATION_EXPORT NSString * const XCANativeActionsErrorDomain;

NS_ASSUME_NONNULL_END
