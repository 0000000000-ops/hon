#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Reads already populated rows and local caches. Never executes business actions.
@interface XCADependencyProbe : NSObject
+ (instancetype)sharedProbe;
- (void)resetForRun:(nullable NSDictionary *)context;
- (NSDictionary *)inspectCandidate:(NSDictionary *)candidate runContext:(NSDictionary *)context;
@property(nonatomic, readonly, copy) NSDictionary *diagnostics;
@end

NS_ASSUME_NONNULL_END
