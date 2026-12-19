#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
@interface XCAReaderGuardV47 : NSObject
+ (instancetype)shared;
+ (BOOL)isSecurityError:(NSError * _Nullable)error;
// Reader callbacks and scheduling call this guard on the main thread.
- (NSDictionary *)stateForAccount:(NSString *)account;
- (BOOL)markReadScheduledForAccount:(NSString *)account;
- (BOOL)recordSecurityError:(NSError *)error account:(NSString *)account scope:(NSString *)scope;
- (BOOL)recordCommittedPageForAccount:(NSString *)account;
- (BOOL)resumeAfterCooldownForAccount:(NSString *)account;
- (NSDictionary *)diagnosticsForAccount:(NSString *)account;
@end
NS_ASSUME_NONNULL_END
