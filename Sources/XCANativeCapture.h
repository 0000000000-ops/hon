#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Passive observers only: these APIs never follow, navigate, send, or subscribe.
@interface XCANativeCapture : NSObject
+ (instancetype)shared;
- (void)install;
- (void)resetForRun:(nullable NSDictionary *)context;
- (void)updateContext:(NSDictionary *)context;
/* Candidate facts are observational input from the classifier.  They are
 * retained for this run so native calls can be scoped even before a target
 * row has been bound by an avatar route. */
- (void)updateCandidateFacts:(NSArray<NSDictionary *> *)facts;
@property(nonatomic, readonly, copy) NSDictionary *diagnostics;
- (nullable NSDictionary *)captureContextForHostCall;
- (nullable NSDictionary *)captureProfileFollowCallForInteractor:(nullable id)interactor
    user:(nullable id)user selector:(SEL)selector arguments:(NSDictionary *)arguments;
- (void)observeProfileFollowResult:(nullable id)result callSnapshot:(nullable NSDictionary *)snapshot;
- (nullable NSDictionary *)captureSendCallForService:(nullable id)service selector:(SEL)selector
    chatUserModel:(nullable id)model card:(nullable id)card reference:(nullable id)reference text:(nullable id)text;
- (void)observeSendResult:(nullable id)result callSnapshot:(nullable NSDictionary *)snapshot;
- (void)observeMappedComment:(nullable id)comment interaction:(nullable id)interaction source:(NSString *)source;
- (void)observeChatLookupForUserID:(nullable NSString *)userID result:(nullable id)result source:(NSString *)source;
- (void)observeChatLookupForUserID:(nullable NSString *)userID result:(nullable id)result source:(NSString *)source
    capturedContext:(nullable NSDictionary *)context;
- (void)observeObject:(nullable id)object role:(NSString *)role;
@end

NS_ASSUME_NONNULL_END
