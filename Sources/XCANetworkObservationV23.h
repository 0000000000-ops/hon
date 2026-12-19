#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
typedef void (^XCANetworkPayloadObserverV23)(NSDictionary *redactedPayload, NSDictionary *captureMetadata);
@interface XCANetworkObservationV23 : NSObject
+ (instancetype)shared;
- (void)install;
- (void)startRun:(NSDictionary *)context;
- (void)stopRun;
- (nullable NSDictionary *)captureExistingHostRequest:(NSURLRequest *)request source:(NSString *)source;
- (void)observeExistingHostResponseData:(nullable NSData *)data
                        decodedPayload:(nullable id)decoded
                              response:(nullable NSURLResponse *)response
                                 error:(nullable NSError *)error
                       capturedContext:(NSDictionary *)capture;
@property(nonatomic, copy, nullable) XCANetworkPayloadObserverV23 payloadObserved;
@property(nonatomic, readonly, copy) NSDictionary *diagnostics;
@end
NS_ASSUME_NONNULL_END
