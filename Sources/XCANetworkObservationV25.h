#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
typedef void (^XCANetworkPayloadObserverV25)(NSDictionary *redactedPayload, NSDictionary *captureMetadata);
typedef void (^XCANetworkRequestMetadataObserverV25)(NSDictionary *requestMetadata);
@interface XCANetworkObservationV25 : NSObject
+ (instancetype)shared;
- (void)install;
- (void)startRun:(NSDictionary *)context;
- (void)stopRun;
- (NSDictionary *)projectMentionsPayload:(nullable id)rawPayload;
- (nullable NSDictionary *)captureExistingHostRequest:(NSURLRequest *)request source:(NSString *)source;
- (void)observeExistingHostResponseData:(nullable NSData *)data
                        decodedPayload:(nullable id)decoded
                              response:(nullable NSURLResponse *)response
                                 error:(nullable NSError *)error
                       capturedContext:(NSDictionary *)capture;
@property(nonatomic, copy, nullable) XCANetworkPayloadObserverV25 payloadObserved;
@property(nonatomic, copy, nullable) XCANetworkRequestMetadataObserverV25 requestMetadataObserved;
@property(nonatomic, readonly, copy) NSDictionary *diagnostics;
@end
NS_ASSUME_NONNULL_END
