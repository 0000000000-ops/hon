#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface XCAExecutionLedgerV36 : NSObject
+ (instancetype)shared;
@property(nonatomic, readonly) BOOL ready;
- (nullable NSDictionary *)entryForKey:(NSString *)key;
- (BOOL)saveEntry:(NSDictionary *)entry forKey:(NSString *)key;
- (BOOL)migrateLegacyQueue:(NSDictionary *)queue verification:(NSDictionary *)verification;
- (NSArray<NSDictionary *> *)queuedEntries;
- (NSArray<NSDictionary *> *)recoverableEntriesV44;
- (NSArray<NSDictionary *> *)receiptsForAccount:(NSString *)account epoch:(NSNumber *)epoch cutoff:(NSNumber *)cutoff;
- (NSUInteger)count;
@end

NS_ASSUME_NONNULL_END
