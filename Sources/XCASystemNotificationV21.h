#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^XCASystemNotificationEnvelopeObserver)(NSDictionary *redactedEnvelope,
                                                       NSDictionary *captureMetadata);

@interface XCASystemNotificationV21 : NSObject
+ (instancetype)shared;
- (void)install;
- (void)startRun:(NSDictionary *)context;
- (void)stopRun;
- (void)recordResume;
- (void)recordEnvelope:(id)payload
                source:(NSString *)source
           pathFamily:(NSString *)family
          captureState:(NSInteger)state;
@property(nonatomic, copy, nullable) XCASystemNotificationEnvelopeObserver envelopeObserved;
@property(nonatomic, readonly, copy) NSDictionary *diagnostics;
@end

NS_ASSUME_NONNULL_END
