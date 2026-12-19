#import "XCAActionSchedulerV41.h"
#import "XCAVersion.h"
#import "XCAActionSchedulerPolicyV41.h"
#import <UIKit/UIKit.h>

@interface XCAActionSchedulerV41 ()
@property(nonatomic,strong) NSMutableArray<NSDictionary *> *pending;
@property(nonatomic,strong) NSMutableDictionary<NSString *,NSNumber *> *lastStarted;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic) NSUInteger started;
@property(nonatomic) NSUInteger cancelled;
@property(nonatomic) BOOL pumping;
@property(nonatomic,strong) NSDictionary *preparingEntry;
@property(nonatomic,strong) NSDictionary *preparedEntry;
- (void)pump;
@end

@implementation XCAActionSchedulerV41
+ (instancetype)shared {
    static id scheduler; static dispatch_once_t once;
    dispatch_once(&once, ^{ scheduler = [self new]; }); return scheduler;
}
- (instancetype)init {
    if ((self = [super init])) { _pending = [NSMutableArray array]; _lastStarted = [NSMutableDictionary dictionary]; }
    return self;
}
- (void)scheduleAccount:(NSString *)account valid:(BOOL (^)(void))valid
                 action:(void (^)(void))action cancelled:(void (^)(void))cancelled {
    [self scheduleAccount:account valid:valid prepare:nil action:action cancelled:cancelled];
}
- (void)scheduleAccount:(NSString *)account valid:(BOOL (^)(void))valid
                prepare:(void (^)(void (^)(void)))prepare
                 action:(void (^)(void))action cancelled:(void (^)(void))cancelled {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self scheduleAccount:account valid:valid prepare:prepare action:action cancelled:cancelled]; });
        return;
    }
    if (!account.length || !valid || !action || !cancelled) return;
    NSMutableDictionary *entry = [@{ @"accountID":account.copy, @"valid":[valid copy],
        @"action":[action copy], @"cancelled":[cancelled copy] } mutableCopy];
    if (prepare) entry[@"prepare"] = [prepare copy];
    [self.pending addObject:entry.copy];
    [self pump];
}
- (void)pump {
    if (self.pumping) return;
    self.pumping = YES;
    [self.timer invalidate]; self.timer = nil;
    NSUInteger discarded = 0;
    while (self.pending.count) {
        // A transient inactive state pauses mutation; it must not turn a
        // confirmed card plus unsent text into a cancelled workflow.
        if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
            // A follow-state read completed before/during suspension cannot
            // authorize a mutation minutes later; prepare again on resume.
            self.preparedEntry = nil;
            self.timer = [NSTimer timerWithTimeInterval:0.25 repeats:NO block:^(__unused NSTimer *timer) { [self pump]; }];
            [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];
            break;
        }
        NSDictionary *entry = self.pending.firstObject;
        BOOL (^valid)(void) = entry[@"valid"];
        if (!valid()) {
            if (self.preparingEntry == entry) self.preparingEntry = nil;
            if (self.preparedEntry == entry) self.preparedEntry = nil;
            [self.pending removeObjectAtIndex:0]; self.cancelled++;
            void (^cancelled)(void) = entry[@"cancelled"]; cancelled();
            if (++discarded >= 64) break;
            continue;
        }
        NSString *account = entry[@"accountID"];
        NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
        NSNumber *previous = self.lastStarted[account];
        NSTimeInterval remaining = XCAActionRemainingV41(now, previous.doubleValue, previous != nil, XCAAutomationSendIntervalV41);
        if (remaining > 0) {
            self.timer = [NSTimer timerWithTimeInterval:remaining repeats:NO block:^(__unused NSTimer *timer) { [self pump]; }];
            [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];
            break;
        }
        if (self.preparingEntry == entry) break;
        void (^prepare)(void (^)(void)) = entry[@"prepare"];
        if (prepare && self.preparedEntry != entry) {
            self.preparingEntry = entry;
            prepare(^{
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (self.preparingEntry != entry) return;
                    self.preparingEntry = nil; self.preparedEntry = entry;
                    [self pump];
                });
            });
            break;
        }
        self.preparedEntry = nil;
        [self.pending removeObjectAtIndex:0]; self.lastStarted[account] = @(now); self.started++;
        void (^action)(void) = entry[@"action"]; action();
    }
    self.pumping = NO;
    if (self.pending.count && !self.timer.valid && !self.preparingEntry)
        dispatch_async(dispatch_get_main_queue(), ^{ [self pump]; });
}
- (NSDictionary *)diagnostics {
    return @{ @"feature":@"XCA_ACTION_SPACING_V41", @"minimumActionIntervalSeconds":@(XCAAutomationSendIntervalV41),
        @"pendingActions":@(self.pending.count), @"startedActions":@(self.started),
        @"cancelledActions":@(self.cancelled), @"timerActive":@(self.timer.valid),
        @"preparingAction":@(self.preparingEntry != nil),
        @"intakePausedByScheduler":@NO, @"recipientDeliveryProven":@NO };
}
@end
