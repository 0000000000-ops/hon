#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface XCASingleVerification : NSObject
+ (instancetype)sharedVerification;
@property(nonatomic, readonly) BOOL busy;
@property(nonatomic, readonly, copy) NSDictionary *diagnostics;
- (void)resetForRun:(nullable NSDictionary *)context;
- (void)setResumeCheckpointV44:(NSDictionary *)checkpoint;
- (BOOL)receiptContextCurrentV44;
- (void)recordSkippedCandidate:(NSDictionary *)candidate reason:(NSString *)reason;
// Scoped queues can supply a target-bound fresh read; standalone V19 uses its verified chat.
- (NSString *)validatedFollowStateBeforeMutation;
- (void)refreshFollowStateForScheduledMutation:(void (^)(void))ready;
- (BOOL)deferUnmutatedAttemptForQueue;
- (nullable id)verifiedCachedChat;
- (BOOL)commentAlreadyJournaled:(NSString *)identity;
- (NSDictionary *)offerCandidate:(NSDictionary *)candidate
                            facts:(NSDictionary *)facts
                             card:(nullable id)card
                             text:(NSString *)text;
- (void)observeAckMessage:(id)message success:(BOOL)success
                     error:(nullable id)error serverID:(NSString *)serverID;
@end

NS_ASSUME_NONNULL_END
