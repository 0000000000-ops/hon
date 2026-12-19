#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^XCAV33DryRunEventObserver)(NSString *kind, NSDictionary *detail);

// Rehearses scheduling and dependencies only. No application actions are invoked.
@interface XCADryRunQueueV33 : NSObject
+ (instancetype)shared;
@property(nonatomic, copy, nullable) XCAV33DryRunEventObserver eventObserver;
- (BOOL)startWithAccountID:(NSString *)accountID runID:(NSString *)runID
              enableEpoch:(NSNumber *)enableEpoch batchSize:(NSInteger)batchSize;
- (void)stop;
- (BOOL)setBatchSize:(NSInteger)batchSize;
- (void)setTemplates:(NSArray<NSString *> *)templates;
// Input records must have been committed by the durable inbox before this call.
- (void)observeCommittedRecords:(NSArray<NSDictionary *> *)records
                      accountID:(NSString *)accountID enableEpoch:(NSNumber *)enableEpoch;
// Offline failure injection only; 0 disables it, and 1-4 selects the simulated stage.
- (BOOL)setSimulatedFailureStage:(NSInteger)stage;
- (NSDictionary *)snapshot;
@end

NS_ASSUME_NONNULL_END
