#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
typedef void (^XCANetworkPayloadObserver)(NSDictionary *redactedPayload, NSDictionary *captureMetadata);
@interface XCANetworkObservationV22 : NSObject
+ (instancetype)shared;
- (void)install;
- (void)startRun:(NSDictionary *)context;
- (void)stopRun;
@property(nonatomic, copy, nullable) XCANetworkPayloadObserver payloadObserved;
@property(nonatomic, readonly, copy) NSDictionary *diagnostics;
@end
NS_ASSUME_NONNULL_END
