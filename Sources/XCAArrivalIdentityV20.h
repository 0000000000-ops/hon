#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Passive, bounded identity analysis for backend arrival envelopes. This
// object retains redacted scalar observations only; it never retains host
// model objects or invokes application actions.
@interface XCAArrivalIdentityV20 : NSObject
+ (instancetype)sharedAnalysis;
- (void)resetForRun:(nullable NSDictionary *)context;
- (void)observeNativeObject:(id)object
                     source:(NSString *)source
                       path:(NSString *)path
                 capturedAt:(NSTimeInterval)at
           pageContaminated:(BOOL)contaminated;
- (void)observeDictionary:(NSDictionary *)dict
                   source:(NSString *)source
                     path:(NSString *)path
               capturedAt:(NSTimeInterval)at
         pageContaminated:(BOOL)contaminated;
- (void)observeEvent:(NSString *)kind detail:(NSDictionary *)detail;
@property(nonatomic, readonly, copy) NSDictionary *diagnostics;
@end

NS_ASSUME_NONNULL_END
