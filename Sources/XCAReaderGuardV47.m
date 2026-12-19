#import "XCAReaderGuardV47.h"
#import "XCAReadPacingPolicyV47.h"
#import "XCATimingSettingsV48.h"
#import <CoreFoundation/CoreFoundation.h>

static NSString * const R47DefaultsKey = @"XCAReaderGuardV47Accounts";

static BOOL R47Number(id value) {
    return [value isKindOfClass:NSNumber.class] &&
        CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID() && isfinite([value doubleValue]);
}

static BOOL R47Account(NSString *account) {
    return [account isKindOfClass:NSString.class] && account.length > 0 && account.length <= 192;
}

static double R47RetryAfter(NSError *error) {
    for (NSString *key in @[@"Retry-After", @"retry-after", @"retryAfter"]) {
        id value = error.userInfo[key];
        if (R47Number(value)) return [value doubleValue] >= 0 ? [value doubleValue] : 0;
        if ([value isKindOfClass:NSString.class] && [value length] <= 64) {
            NSScanner *scanner = [NSScanner scannerWithString:value];
            double seconds = 0;
            if ([scanner scanDouble:&seconds] && scanner.isAtEnd && isfinite(seconds) && seconds >= 0)
                return seconds;
        }
    }
    return 0;
}

static NSInteger R47HTTPStatus(NSError *error) {
    for (NSString *key in @[@"NSErrorFailingURLResponseKey", @"NSHTTPURLResponse", @"response", @"HTTPResponse"]) {
        id response = error.userInfo[key];
        if ([response isKindOfClass:NSHTTPURLResponse.class]) return [response statusCode];
    }
    return 0;
}

static XCAReadPacingStateV47 R47Policy(NSDictionary *row) {
    XCAReadPacingStateV47 state = {0};
    state.lastReadAt = [row[@"lastReadAt"] doubleValue];
    state.nextSecurityRetryAt = [row[@"nextSecurityRetryAt"] doubleValue];
    state.securityFailureCount = [row[@"securityFailureCount"] unsignedIntValue];
    state.persistenceBlocked = [row[@"persistenceBlocked"] boolValue];
    state.requiresReview = [row[@"requiresReview"] boolValue];
    return state;
}

@interface XCAReaderGuardV47 ()
@property(nonatomic, strong) NSUserDefaults *defaults;
@property(nonatomic, strong) NSMutableDictionary<NSString *, NSMutableDictionary *> *accounts;
@property(nonatomic) BOOL defaultsInvalid;
@end

@implementation XCAReaderGuardV47
+ (instancetype)shared {
    static XCAReaderGuardV47 *guard;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ guard = [self new]; });
    return guard;
}

- (instancetype)init {
    if ((self = [super init])) {
        _defaults = NSUserDefaults.standardUserDefaults;
        _accounts = [NSMutableDictionary dictionary];
        id saved = [_defaults objectForKey:R47DefaultsKey];
        if (saved && ![saved isKindOfClass:NSDictionary.class]) _defaultsInvalid = YES;
        if ([saved isKindOfClass:NSDictionary.class]) {
            for (id account in saved) {
                if (!R47Account(account)) { _defaultsInvalid = YES; continue; }
                id value = saved[account];
                BOOL valid = [value isKindOfClass:NSDictionary.class] &&
                    [value[@"schemaVersion"] isEqual:@1] &&
                    R47Number(value[@"lastReadAt"]) && R47Number(value[@"nextSecurityRetryAt"]) &&
                    R47Number(value[@"securityFailureCount"]) &&
                    [value[@"securityFailureCount"] doubleValue] >= 0 &&
                    [value[@"securityFailureCount"] doubleValue] <= UINT_MAX &&
                    [value[@"securityFailureCount"] doubleValue] == floor([value[@"securityFailureCount"] doubleValue]) &&
                    [value[@"persistenceBlocked"] isKindOfClass:NSNumber.class] &&
                    [value[@"requiresReview"] isKindOfClass:NSNumber.class] &&
                    [value[@"lastErrorDomain"] isKindOfClass:NSString.class] &&
                    [value[@"lastErrorScope"] isKindOfClass:NSString.class] && R47Number(value[@"lastErrorCode"]);
                if (valid) valid = XCAR47ValidState(R47Policy(value));
                if (valid) _accounts[account] = [value mutableCopy];
                else _accounts[account] = [@{ @"schemaVersion":@1, @"lastReadAt":@0,
                    @"nextSecurityRetryAt":@0, @"securityFailureCount":@0,
                    @"persistenceBlocked":@YES, @"requiresReview":@YES,
                    @"lastErrorDomain":@"XCAReaderGuardV47", @"lastErrorCode":@2,
                    @"lastErrorScope":@"stored_guard_invalid" } mutableCopy];
            }
        }
    }
    return self;
}

+ (BOOL)isSecurityError:(NSError *)error {
    return [error isKindOfClass:NSError.class] &&
        XCAR47RestrictedReadError(error.domain.UTF8String, (long)error.code, (long)R47HTTPStatus(error));
}

- (NSMutableDictionary *)rowForAccount:(NSString *)account {
    NSMutableDictionary *row = self.accounts[account];
    if (!row) {
        row = [@{ @"schemaVersion":@1, @"lastReadAt":@0, @"nextSecurityRetryAt":@0,
            @"securityFailureCount":@0, @"persistenceBlocked":@(self.defaultsInvalid),
            @"requiresReview":@(self.defaultsInvalid), @"lastErrorDomain":@"", @"lastErrorCode":@0,
            @"lastErrorScope":@"" } mutableCopy];
        self.accounts[account] = row;
    }
    return row;
}

- (BOOL)persistRow:(NSMutableDictionary *)row {
    BOOL saved = NO;
    @try {
        [self.defaults setObject:self.accounts.copy forKey:R47DefaultsKey];
        saved = [self.defaults synchronize];
    } @catch (__unused NSException *exception) { saved = NO; }
    if (!saved) {
        row[@"persistenceBlocked"] = @YES;
        // A best-effort blocked marker supplements the in-memory fail-closed state.
        @try { [self.defaults setObject:self.accounts.copy forKey:R47DefaultsKey]; [self.defaults synchronize]; }
        @catch (__unused NSException *exception) { }
    }
    return saved;
}

- (NSDictionary *)stateForAccount:(NSString *)account {
    if (!NSThread.isMainThread || !R47Account(account))
        return @{ @"readAllowed":@NO, @"remainingSeconds":@0, @"securityPaused":@NO,
            @"persistenceBlocked":@YES, @"requiresReview":@YES, @"invalidAccountOrThread":@YES };
    NSMutableDictionary *row = [self rowForAccount:account];
    double now = NSDate.date.timeIntervalSince1970;
    XCAReadPacingStateV47 policy = R47Policy(row);
    double interval = XCATimingSettingsV48.shared.readIntervalSeconds;
    double remaining = XCAR47RemainingWithIntervalV48(policy, now, interval);
    NSMutableDictionary *state = row.mutableCopy;
    state[@"readAllowed"] = @(XCAR47ReadAllowedWithIntervalV48(policy, now, interval));
    state[@"remainingSeconds"] = @(remaining > 0 ? ceil(remaining) : 0);
    state[@"securityPaused"] = @(policy.nextSecurityRetryAt > now);
    state[@"minimumReadIntervalSeconds"] = @(interval);
    state[@"guardStateValid"] = @(remaining >= 0);
    return state.copy;
}

- (BOOL)markReadScheduledForAccount:(NSString *)account {
    if (!NSThread.isMainThread || !R47Account(account)) return NO;
    NSMutableDictionary *row = [self rowForAccount:account];
    double now = NSDate.date.timeIntervalSince1970;
    if (!XCAR47ReadAllowedWithIntervalV48(R47Policy(row), now, XCATimingSettingsV48.shared.readIntervalSeconds)) return NO;
    row[@"lastReadAt"] = @(now);
    return [self persistRow:row];
}

- (BOOL)recordSecurityError:(NSError *)error account:(NSString *)account scope:(NSString *)scope {
    if (!NSThread.isMainThread || !R47Account(account) || ![self.class isSecurityError:error]) return NO;
    NSMutableDictionary *row = [self rowForAccount:account];
    XCAReadPacingStateV47 policy = R47Policy(row);
    BOOL valid = XCAR47SecurityFailure(&policy, NSDate.date.timeIntervalSince1970, R47RetryAfter(error));
    row[@"nextSecurityRetryAt"] = @(policy.nextSecurityRetryAt);
    row[@"securityFailureCount"] = @(policy.securityFailureCount);
    row[@"requiresReview"] = @(policy.requiresReview || !valid);
    row[@"lastErrorDomain"] = error.domain.length <= 192 ? error.domain : [error.domain substringToIndex:192];
    row[@"lastErrorCode"] = @(error.code);
    row[@"lastErrorScope"] = [scope isKindOfClass:NSString.class] && scope.length <= 96 ? scope : @"reader";
    return [self persistRow:row];
}

- (BOOL)recordCommittedPageForAccount:(NSString *)account {
    if (!NSThread.isMainThread || !R47Account(account)) return NO;
    NSMutableDictionary *row = [self rowForAccount:account];
    XCAReadPacingStateV47 policy = R47Policy(row);
    if (!XCAR47ValidState(policy) || policy.requiresReview ||
        policy.nextSecurityRetryAt > NSDate.date.timeIntervalSince1970) return NO;
    row[@"securityFailureCount"] = @0;
    row[@"nextSecurityRetryAt"] = @0;
    row[@"persistenceBlocked"] = @NO;
    return [self persistRow:row];
}

- (BOOL)resumeAfterCooldownForAccount:(NSString *)account {
    if (!NSThread.isMainThread || !R47Account(account)) return NO;
    NSMutableDictionary *row = [self rowForAccount:account];
    if (!XCAR47ResumeAllowedWithIntervalV48(R47Policy(row), NSDate.date.timeIntervalSince1970,
        XCATimingSettingsV48.shared.readIntervalSeconds)) return NO;
    row[@"persistenceBlocked"] = @NO;
    return [self persistRow:row];
}

- (NSDictionary *)diagnosticsForAccount:(NSString *)account {
    NSMutableDictionary *result = [[self stateForAccount:account] mutableCopy];
    result[@"feature"] = @"XCA_READ_GUARD_V47";
    result[@"securityInitialBackoffSeconds"] = @(XCAR47_SECURITY_RETRY_SECONDS);
    result[@"securityMaximumBackoffSeconds"] = @(XCAR47_MAX_SECURITY_BACKOFF_SECONDS);
    result[@"serverRetryAfterCanExtendBackoff"] = @YES;
    result[@"persistentAcrossReaderReset"] = @YES;
    result[@"automaticallyChangesAutomationCutoff"] = @NO;
    return result.copy;
}
@end
