#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Builds and serializes a temporary local card. It never invokes a sender.
@interface XCACardCalibration : NSObject
+ (instancetype)sharedCalibration;
- (void)resetForRun:(nullable NSDictionary *)context;
- (NSDictionary *)inspectCandidate:(NSDictionary *)candidate
                 nativeInteraction:(nullable id)interaction
                        runContext:(NSDictionary *)context;
- (nullable id)prepareNativeCardForCandidate:(NSDictionary *)candidate
                          nativeInteraction:(nullable id)interaction
                                 runContext:(NSDictionary *)context
                                      error:(NSError * _Nullable * _Nullable)error;
- (void)observeHostCardEvidence:(NSDictionary *)evidence;
@property(nonatomic, readonly, copy) NSDictionary *diagnostics;
@end

NS_ASSUME_NONNULL_END
