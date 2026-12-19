#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef BOOL (^XCAV33ExecutionContextValidator)(NSDictionary *context);
typedef void (^XCAV33ExecutionEventObserver)(NSString *kind, NSDictionary *detail);

// Durable FIFO comment workflows: follow -> comment card -> text, one active
// comment, then a one-second gap. Ambiguous submissions remain visible for review.
@interface XCANativeTestQueueV33 : NSObject
- (NSDictionary *)testDiagnosticsV40;
+ (instancetype)shared;
@property(nonatomic, copy, nullable) XCAV33ExecutionContextValidator contextValidator;
@property(nonatomic, copy, nullable) XCAV33ExecutionContextValidator receiptContextValidatorV44;
@property(nonatomic, copy, nullable) XCAV33ExecutionEventObserver eventObserver;
- (BOOL)startWithContext:(NSDictionary *)context;
- (void)stop;
- (void)pause;
- (void)setTemplates:(NSArray<NSString *> *)templates;
- (void)offerCommittedRows:(NSArray<NSDictionary *> *)records
              rawMessages:(NSArray<NSDictionary *> *)rawMessages
                  context:(NSDictionary *)context;
// candidate is a committed, fresh own-root row. rawMessage must be the same
// decoded response row, never a reconstruction from durable IDs.
- (void)offerCommittedCandidate:(NSDictionary *)candidate
                     rawMessage:(NSDictionary *)rawMessage
                           facts:(NSDictionary *)facts
                            card:(nullable id)card
                            text:(NSString *)text;
- (void)observeAckMessage:(id)message success:(BOOL)success
                    error:(nullable id)error serverID:(NSString *)serverID;
- (void)observeAckMessage:(id)message success:(BOOL)success error:(nullable id)error
                serverID:(NSString *)serverID callbackSource:(NSString *)callbackSource;
- (void)observeNativeReceipt:(NSDictionary *)receipt;
- (NSDictionary *)snapshot;
- (NSDictionary *)workflowStatusV44;
- (BOOL)hasDurableReceiptForRecord:(NSDictionary *)record;
- (BOOL)hasCompleteExecutionReceiptForRecord:(NSDictionary *)record;
- (BOOL)executionContextCurrent:(NSDictionary *)context;
- (BOOL)receiptContextCurrentV44:(NSDictionary *)context;
- (void)timingSettingsChangedV48;
@end

NS_ASSUME_NONNULL_END
