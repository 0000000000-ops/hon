#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString * const XCAWorkflowStoreErrorDomain;

@interface XCAWorkflowStore : NSObject
+ (instancetype)shared;
@property(nonatomic, readonly, copy) NSArray<NSString *> *templates;
- (BOOL)saveTemplates:(NSArray<NSString *> *)templates error:(NSError **)error;
- (nullable NSDictionary *)recordForAccount:(NSString *)accountID userID:(NSString *)userID;
// Returns YES only after a new reservation has reached durable storage.
- (BOOL)beginUser:(NSString *)userID account:(NSString *)accountID comment:(NSDictionary *)comment error:(NSError **)error;
// textIndex is the number of acknowledged texts; text_sent increments it once.
- (BOOL)updateUser:(NSString *)userID account:(NSString *)accountID stage:(NSString *)stage details:(NSDictionary *)details error:(NSError **)error;
- (NSUInteger)completedCountForAccount:(NSString *)accountID;
- (BOOL)clearAccount:(NSString *)accountID error:(NSError **)error;
- (void)reconcileAfterRestart;
- (NSArray<NSDictionary *> *)exportRecordsForAccount:(NSString *)accountID;
@end

NS_ASSUME_NONNULL_END
