#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString * const XCADurableInboxV33DidChangeNotification;

// This journal stores candidates and read coverage. It never performs actions.
@interface XCADurableInboxV33 : NSObject
+ (instancetype)shared;
@property(nonatomic, readonly) BOOL monitoringEnabled;
@property(nonatomic, readonly) NSInteger batchSize;
- (NSDictionary *)monitoringContext;
- (BOOL)setMonitoringEnabled:(BOOL)enabled error:(NSError **)error;
- (BOOL)setBatchSize:(NSInteger)size error:(NSError **)error;
- (BOOL)beginAccount:(NSString *)account now:(NSTimeInterval)now;
- (BOOL)observeMentionsRows:(NSArray<NSDictionary *> *)rows
                   capture:(NSDictionary *)capture
                  baseline:(BOOL)baseline
                     error:(NSError **)error;
- (BOOL)observeArrivalForAccount:(NSString *)account
                            key:(NSString *)key
                             at:(NSTimeInterval)at
                          error:(NSError **)error;
- (NSDictionary *)pagingStateForAccount:(NSString *)account;
- (BOOL)persistPagingState:(NSDictionary *)state forAccount:(NSString *)account error:(NSError **)error;
- (BOOL)hasCommittedOperation:(NSString *)operation forAccount:(NSString *)account;
- (BOOL)deferCommittedOperation:(NSString *)operation account:(NSString *)account;
- (NSArray<NSDictionary *> *)committedRecordsForMessageIDs:(NSArray<NSString *> *)messageIDs
                                                account:(NSString *)account operation:(NSString *)operation;
- (NSArray<NSDictionary *> *)compactableRecordsForAccount:(NSString *)account;
// The caller supplies only ledger keys backed by complete durable execution receipts.
- (BOOL)compactLedgerKeys:(NSArray<NSString *> *)acknowledgedKeys account:(NSString *)account error:(NSError **)error;
- (NSDictionary *)snapshot;
@end

NS_ASSUME_NONNULL_END
