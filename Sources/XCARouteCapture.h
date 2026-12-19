#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Observes host-originated profile/chat routes; never opens a page or sends.
@interface XCARouteCapture : NSObject
+ (instancetype)shared;
- (void)install;
- (void)resetForRun:(nullable NSDictionary *)context;
- (void)updateContext:(NSDictionary *)context;
@property(nonatomic, readonly, copy) NSDictionary *diagnostics;
@property(nonatomic, copy, nullable) void (^originIdentityObserved)(NSDictionary *identity);
@end

NS_ASSUME_NONNULL_END
