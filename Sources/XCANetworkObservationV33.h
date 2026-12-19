#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
typedef void (^XCANetworkPayloadObserverV33)(NSDictionary *redactedPayload, NSDictionary *captureMetadata);
typedef void (^XCANetworkRequestMetadataObserverV33)(NSDictionary *requestMetadata);
@interface XCANetworkObservationV33 : NSObject
+ (instancetype)shared;
- (void)install;
- (void)startRun:(NSDictionary *)context;
- (void)stopRun;
- (NSDictionary *)projectMentionsPayload:(nullable id)rawPayload;
- (NSDictionary *)projectCommentListPayload:(nullable id)rawPayload;
- (NSDictionary *)projectMessageHistoryPayload:(nullable id)rawPayload;
- (nullable NSDictionary *)captureExistingHostRequest:(NSURLRequest *)request source:(NSString *)source;
- (void)observeExistingHostResponseData:(nullable NSData *)data
                        decodedPayload:(nullable id)decoded
                              response:(nullable NSURLResponse *)response
                                 error:(nullable NSError *)error
                       capturedContext:(NSDictionary *)capture;
@property(nonatomic, copy, nullable) XCANetworkPayloadObserverV33 payloadObserved;
@property(nonatomic, copy, nullable) XCANetworkRequestMetadataObserverV33 requestMetadataObserved;
@property(nonatomic, readonly, copy) NSDictionary *diagnostics;
@end
NS_ASSUME_NONNULL_END
