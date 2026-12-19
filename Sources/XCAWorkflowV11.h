#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@interface XCAWorkflowV11 : NSObject
// Retained class name for analysis-only list navigation.
+ (instancetype)shared;
@property(nonatomic,readonly) BOOL enabled;
@property(nonatomic,readonly,copy) NSString *status;
@property(nonatomic,readonly,copy) NSString *accountID;
@property(nonatomic,copy) NSString *(^currentAccount)(void);
@property(nonatomic,copy) void (^changed)(void);
@property(nonatomic,copy,nullable) BOOL (^executionStep)(void);
@property(nonatomic,readonly,copy) NSDictionary *diagnostics;
- (void)startWithAccount:(NSString *)account;
- (void)stopWithReason:(NSString *)reason;
- (void)requestBatch;
- (void)observeArrivalKey:(NSString *)key at:(NSTimeInterval)at;
- (void)observeInteraction:(id)raw cellModel:(nullable id)cell at:(NSTimeInterval)at;
- (void)observeAckMessage:(id)message success:(BOOL)success error:(nullable id)error serverID:(NSString *)serverID;
@end
NS_ASSUME_NONNULL_END
