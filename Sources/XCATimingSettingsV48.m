#import "XCATimingSettingsV48.h"
#import "XCATimingPolicyV48.h"
#import <CoreFoundation/CoreFoundation.h>
#import <dispatch/dispatch.h>
#import <math.h>

NSString * const XCATimingSettingsDidChangeV48Notification = @"XCATimingSettingsDidChangeV48Notification";
static NSString * const XCATimingDefaultsKeyV48 = @"XCATimingSettingsV48";
static NSString * const XCATimingErrorDomainV48 = @"XHSCommentAssistant.TimingSettings";

static BOOL XCATimingStoredValueValidV48(id value) {
    return [value isKindOfClass:NSNumber.class] &&
        CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID() &&
        XCATimingSecondsValidV48([value doubleValue]);
}

@interface XCATimingSettingsV48 ()
@property(nonatomic,strong) NSUserDefaults *defaults;
@property(nonatomic) NSTimeInterval savedReadSeconds;
@property(nonatomic) NSTimeInterval savedWorkflowSeconds;
@property(nonatomic,copy) NSArray<NSString *> *invalidStoredFields;
@property(nonatomic,copy) NSString *lastSaveError;
@end

@implementation XCATimingSettingsV48
+ (instancetype)shared {
    static XCATimingSettingsV48 *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [XCATimingSettingsV48 new]; });
    return shared;
}
- (instancetype)init {
    if ((self = [super init])) {
        _defaults = NSUserDefaults.standardUserDefaults;
        id stored = [_defaults objectForKey:XCATimingDefaultsKeyV48];
        NSDictionary *row = [stored isKindOfClass:NSDictionary.class] ? stored : @{};
        NSMutableArray *invalid = [NSMutableArray array];
        if (stored && ![stored isKindOfClass:NSDictionary.class]) [invalid addObject:@"settings"];
        id read = row[@"readIntervalSeconds"], workflow = row[@"workflowIntervalSeconds"];
        _savedReadSeconds = XCATimingStoredValueValidV48(read) ? [read doubleValue] : 10.0;
        _savedWorkflowSeconds = XCATimingStoredValueValidV48(workflow) ? [workflow doubleValue] : 1.0;
        if (read && !XCATimingStoredValueValidV48(read)) [invalid addObject:@"readIntervalSeconds"];
        if (workflow && !XCATimingStoredValueValidV48(workflow)) [invalid addObject:@"workflowIntervalSeconds"];
        _invalidStoredFields = [invalid copy];
        _lastSaveError = @"";
    }
    return self;
}
- (NSTimeInterval)readIntervalSeconds { @synchronized(self) { return self.savedReadSeconds; } }
- (NSTimeInterval)workflowIntervalSeconds { @synchronized(self) { return self.savedWorkflowSeconds; } }
- (BOOL)setReadIntervalSeconds:(NSTimeInterval)seconds error:(NSError **)error {
    return [self saveSeconds:seconds forRead:YES error:error];
}
- (BOOL)setWorkflowIntervalSeconds:(NSTimeInterval)seconds error:(NSError **)error {
    return [self saveSeconds:seconds forRead:NO error:error];
}
- (BOOL)saveSeconds:(NSTimeInterval)seconds forRead:(BOOL)forRead error:(NSError **)error {
    NSString *message = nil;
    NSInteger code = 0;
    if (!NSThread.isMainThread) { message = @"请在主线程保存间隔设置"; code = 1; }
    else if (!XCATimingSecondsValidV48(seconds)) { message = @"间隔必须是 1 至 300 的整数秒"; code = 2; }
    if (message) {
        if (error) *error = [NSError errorWithDomain:XCATimingErrorDomainV48 code:code userInfo:@{NSLocalizedDescriptionKey:message}];
        return NO;
    }
    NSDictionary *changed = nil;
    @synchronized(self) {
        id previous = [self.defaults objectForKey:XCATimingDefaultsKeyV48];
        NSTimeInterval read = forRead ? seconds : self.savedReadSeconds;
        NSTimeInterval workflow = forRead ? self.savedWorkflowSeconds : seconds;
        NSDictionary *row = @{@"readIntervalSeconds":@(read), @"workflowIntervalSeconds":@(workflow)};
        [self.defaults setObject:row forKey:XCATimingDefaultsKeyV48];
        if (![self.defaults synchronize]) {
            if (previous) [self.defaults setObject:previous forKey:XCATimingDefaultsKeyV48];
            else [self.defaults removeObjectForKey:XCATimingDefaultsKeyV48];
            BOOL restored = [self.defaults synchronize];
            self.lastSaveError = restored ? @"间隔保存失败，仍使用原设置" : @"间隔保存失败，仍使用原设置；请导出日志核验存储";
            if (error) *error = [NSError errorWithDomain:XCATimingErrorDomainV48 code:3 userInfo:@{NSLocalizedDescriptionKey:self.lastSaveError}];
            return NO;
        }
        changed = @{@"previousReadIntervalSeconds":@(self.savedReadSeconds),
            @"previousWorkflowIntervalSeconds":@(self.savedWorkflowSeconds),
            @"readIntervalSeconds":@(read), @"workflowIntervalSeconds":@(workflow)};
        self.savedReadSeconds = read;
        self.savedWorkflowSeconds = workflow;
        self.invalidStoredFields = @[];
        self.lastSaveError = @"";
    }
    [NSNotificationCenter.defaultCenter postNotificationName:XCATimingSettingsDidChangeV48Notification object:self userInfo:changed];
    return YES;
}
- (NSDictionary *)diagnostics {
    @synchronized(self) {
        return @{@"feature":@"XCA_TIMING_SETTINGS_V48", @"readIntervalSeconds":@(self.savedReadSeconds),
            @"workflowIntervalSeconds":@(self.savedWorkflowSeconds), @"minimumSeconds":@1, @"maximumSeconds":@300,
            @"invalidStoredFields":self.invalidStoredFields ?: @[], @"lastSaveError":self.lastSaveError ?: @""};
    }
}
@end
