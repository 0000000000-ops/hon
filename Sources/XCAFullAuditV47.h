#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
@interface XCAFullAuditV47 : NSObject
+ (instancetype)shared;
- (instancetype)initWithDirectoryURL:(NSURL *)directoryURL;
// The caller supplies its already sanitized event; this module never captures native payloads.
- (nullable NSDictionary *)appendEvent:(NSDictionary *)event error:(NSError **)error;
- (nullable NSArray<NSDictionary *> *)loadAllEventsWithError:(NSError **)error;
- (BOOL)clearWithError:(NSError **)error;
- (NSDictionary *)diagnostics;
+ (NSArray<NSDictionary *> *)commentTimelinesForEvents:(NSArray<NSDictionary *> *)events
                                              receipts:(NSArray<NSDictionary *> *)receipts;
@end
NS_ASSUME_NONNULL_END
