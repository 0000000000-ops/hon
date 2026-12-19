#import "XCASingleVerification.h"

@implementation XCASingleVerification
+ (instancetype)sharedVerification {
    static id shared; static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [self new]; }); return shared;
}
- (BOOL)busy { return NO; }
- (NSDictionary *)diagnostics {
    return @{@"mode":@"XCA_EXECUTION_DISABLED_V33", @"businessActionsEnabled":@NO,
        @"attemptConsumed":@NO, @"followOrSendInvoked":@NO};
}
- (void)resetForRun:(NSDictionary *)context { (void)context; }
- (void)recordSkippedCandidate:(NSDictionary *)candidate reason:(NSString *)reason {
    (void)candidate; (void)reason;
}
- (NSDictionary *)offerCandidate:(NSDictionary *)candidate facts:(NSDictionary *)facts card:(id)card text:(NSString *)text {
    (void)candidate; (void)facts; (void)card; (void)text;
    return @{@"accepted":@NO, @"reason":@"analysis_build_execution_disabled"};
}
- (void)observeAckMessage:(id)message success:(BOOL)success error:(id)error serverID:(NSString *)serverID {
    (void)message; (void)success; (void)error; (void)serverID;
}
@end
