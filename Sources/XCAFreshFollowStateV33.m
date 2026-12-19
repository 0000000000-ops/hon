#import "XCAFreshFollowStateV33.h"
#import "XCAFreshFollowPolicyV33.h"
#import "XCAFreshFollowContractV34.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <CoreFoundation/CoreFoundation.h>
#import <math.h>

typedef id (*FFInitIMP)(id __attribute__((ns_consumed)), SEL) __attribute__((ns_returns_retained));

static NSString *FFActualABI(id object, NSString *name) {
    Method method = object ? class_getInstanceMethod(object_getClass(object), NSSelectorFromString(name)) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    return actual ? [NSString stringWithUTF8String:actual] ?: @"" : @"";
}

static BOOL FFABI(id object, NSString *name, const char *expected) {
    Method method = object ? class_getInstanceMethod(object_getClass(object), NSSelectorFromString(name)) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    return actual && !strcmp(actual, expected);
}

static NSString *FFClassName(id object) {
    return object ? NSStringFromClass(object_getClass(object)) ?: @"unknown" : @"nil";
}

static BOOL FFClass(id object, NSString *name) {
    Class cls = NSClassFromString(name);
    return object && cls && [object isKindOfClass:cls];
}

static id FFObject(id object, NSString *name) {
    if (!FFABI(object, name, "@16@0:8")) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(name)); }
    @catch (__unused NSException *exception) { return nil; }
}

static NSString *FFText(id value, NSUInteger maximum) {
    return [value isKindOfClass:NSString.class] && [value length] <= maximum ? value : @"";
}

// Diagnostic primitives only: no response serialization or object descriptions.
static NSDictionary *FFRelationPrimitiveV46(id value, BOOL present) {
    NSMutableDictionary *shape = [@{@"present":@(present), @"class":FFClassName(value),
        @"rawValueRecorded":@NO, @"interpretationApplied":@NO} mutableCopy];
    if (!present) shape[@"kind"] = @"missing";
    else if (!value || value == NSNull.null) shape[@"kind"] = @"null";
    else if ([value isKindOfClass:NSString.class]) {
        shape[@"kind"] = @"string"; shape[@"length"] = @([value length]);
        shape[@"rawValue"] = [value substringToIndex:MIN((NSUInteger)[value length], (NSUInteger)48)];
        shape[@"rawValueRecorded"] = @YES; shape[@"rawValueTruncated"] = @([value length] > 48);
    } else if ([value isKindOfClass:NSNumber.class] && isfinite([value doubleValue])) {
        BOOL boolean = CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID();
        shape[@"kind"] = boolean ? @"boolean" : @"number";
        shape[@"rawValue"] = value; shape[@"rawValueRecorded"] = @YES;
    } else shape[@"kind"] = @"non_primitive";
    return shape.copy;
}

static NSArray<NSString *> *FFRelationBooleanNamesV46(void) {
    // "fans" and "follows" can be counts, so they are never boolean evidence.
    return @[@"isFollowed", @"followed", @"notFollowing", @"isNotFollowing", @"isFollowing", @"following",
        @"isFans", @"beFollowed", @"mutualFollowed", @"is_followed", @"is_following", @"followed_by"];
}

static NSDictionary *FFRelationBooleansV46(id node) {
    NSMutableDictionary *fields = [NSMutableDictionary dictionary];
    for (NSString *name in FFRelationBooleanNamesV46()) {
        if ([node isKindOfClass:NSDictionary.class]) {
            id value = node[name];
            BOOL boolean = [value isKindOfClass:NSNumber.class] &&
                CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID();
            NSMutableDictionary *field = [@{@"present":@(value != nil), @"class":FFClassName(value),
                @"booleanKnown":@(boolean), @"numericValueCoerced":@NO} mutableCopy];
            if (boolean) field[@"value"] = @([value boolValue]);
            fields[name] = field.copy;
        } else {
            BOOL known = FFABI(node,name,"B16@0:8");
            NSMutableDictionary *field = [@{@"actualABI":FFActualABI(node,name), @"booleanKnown":@(known)} mutableCopy];
            if (known) @try { field[@"value"] = @(((BOOL (*)(id,SEL))objc_msgSend)(node,NSSelectorFromString(name))); }
                @catch (__unused NSException *exception) { field[@"booleanKnown"] = @NO; field[@"getterException"] = @YES; }
            fields[name] = field.copy;
        }
    }
    return fields.copy;
}

static NSString *FFID(id value) {
    NSString *text = FFText(value, 192);
    NSCharacterSet *invalid = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-"].invertedSet;
    return text.length && [text rangeOfCharacterFromSet:invalid].location == NSNotFound ? text : @"";
}

static NSString *FFAccount(void) {
    id manager = FFObject((id)NSClassFromString(@"XYSessionManager"), @"sharedManager");
    id user = FFObject(manager, @"user");
    NSString *account = FFID(FFObject(user, @"userId"));
    return account.length ? account : FFID(FFObject(user, @"userid"));
}

static BOOL FFContext(NSString *account) {
    return NSThread.isMainThread && UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
        account.length == 24 && [FFAccount() isEqual:account];
}

static BOOL FFVerifiedUserInfoRoute(id urlBuilder, NSString *userID, NSString *account,
        NSMutableDictionary *evidence) {
    BOOL builderVerified = FFClass(urlBuilder, @"_TtC12XYWorldSnake6WSRURL");
    BOOL requestABI = FFABI(urlBuilder, @"asMutableURLRequest", "@16@0:8");
    evidence[@"urlRequestSelectorActualABI"] = FFActualABI(urlBuilder, @"asMutableURLRequest");
    id request = requestABI ? FFObject(urlBuilder, @"asMutableURLRequest") : nil;
    BOOL requestVerified = [request isKindOfClass:NSURLRequest.class];
    evidence[@"urlRequestClass"] = FFClassName(request);
    NSURLComponents *parts = requestVerified ? [NSURLComponents componentsWithURL:[request URL] resolvingAgainstBaseURL:NO] : nil;
    NSUInteger userCount = 0, experimentCount = 0, unexpected = 0;
    BOOL userMatches = NO, queryShape = parts.queryItems.count <= 8;
    for (NSURLQueryItem *item in parts.queryItems) {
        if ([item.name isEqual:@"user_id"]) {
            userCount++;
            userMatches = [item.value isEqual:userID];
        } else if ([item.name isEqual:@"profile_page_head_exp"]) {
            experimentCount++;
            if (item.value.length > 256) queryShape = NO;
        } else unexpected++;
    }
    BOOL scheme = [parts.scheme.lowercaseString isEqual:@"https"];
    BOOL host = [parts.host.lowercaseString isEqual:@"edith.xiaohongshu.com"];
    BOOL path = [parts.path isEqual:@"/api/sns/v3/user/info"];
    BOOL cleanRoute = parts && !parts.user.length && !parts.password.length && !parts.port &&
        !parts.fragment.length && [parts.percentEncodedPath isEqual:parts.path];
    BOOL method = requestVerified && [[request HTTPMethod] isEqual:@"GET"];
    BOOL noBody = requestVerified && ![request HTTPBody].length && ![request HTTPBodyStream];
    BOOL routeVerified = XCAFreshFollowURLMayReadV34(builderVerified, requestABI, requestVerified,
        scheme, host, path, method, cleanRoute, userCount == 1 && userMatches,
        queryShape && experimentCount <= 1 && !unexpected, noBody, FFContext(account));
    evidence[@"nativeReadRoute"] = @"GET /api/sns/v3/user/info";
    evidence[@"nativeReadRouteVerified"] = @(routeVerified);
    evidence[@"nativeReadRouteUserIdentityBound"] = @(userCount == 1 && userMatches);
    evidence[@"routeUnexpectedQueryFieldCount"] = @(unexpected);
    evidence[@"routeQueryDuplicateOrShapeConflict"] = @(!queryShape || userCount != 1 || experimentCount > 1);
    evidence[@"requestValuesRecorded"] = @NO;
    return routeVerified;
}

static NSDictionary *FFCachedChatState(NSString *account, NSString *userID) {
    id database = (id)NSClassFromString(@"XYPMMessageDataBaseManager");
    NSMutableDictionary *evidence = [@{@"cachedFollowStatusIsFreshProof":@NO,
        @"cachedFollowStatusUsed":@NO, @"cachedChatIdentityBound":@NO,
        @"cacheLookupActualABI":FFActualABI(database, @"chatWithChatUserId:")} mutableCopy];
    if (!FFABI(database, @"chatWithChatUserId:", "@24@0:8@16")) {
        evidence[@"cachedStateReason"] = @"cache_lookup_abi_missing"; return evidence.copy;
    }
    @try {
        id chat = ((id (*)(id, SEL, id))objc_msgSend)(database, NSSelectorFromString(@"chatWithChatUserId:"), userID);
        evidence[@"cachedChatClass"] = FFClassName(chat);
        BOOL boolABI = FFABI(chat, @"isGroup", "B16@0:8") && FFABI(chat, @"ownerUserCorrect", "B16@0:8");
        BOOL identityBound = FFClass(chat, @"XYPMMessageChatModel") && boolABI &&
            [FFID(FFObject(chat, @"userId")) isEqual:userID] &&
            [FFID(FFObject(chat, @"ownerUserId")) isEqual:account] &&
            !((BOOL (*)(id, SEL))objc_msgSend)(chat, NSSelectorFromString(@"isGroup")) &&
            ((BOOL (*)(id, SEL))objc_msgSend)(chat, NSSelectorFromString(@"ownerUserCorrect"));
        evidence[@"cachedChatIdentityBound"] = @(identityBound);
        id rawState = identityBound ? FFObject(chat, @"follow_status") : nil;
        NSString *state = FFText(rawState, 48);
        BOOL known = XCAFollowRelationKnownV46(state.UTF8String);
        evidence[@"cachedFollowStateKnown"] = @(known);
        evidence[@"cachedFollowState"] = known ? state : @"";
        evidence[@"cachedFollowStateCanonicalV46"] = @(XCAFollowRelationCanonicalV46(state.UTF8String));
        evidence[@"cachedFollowStateRawV46"] = FFRelationPrimitiveV46(rawState, identityBound && FFABI(chat,@"follow_status","@16@0:8"));
        evidence[@"cachedRelationBooleansV46"] = identityBound ? FFRelationBooleansV46(chat) : @{};
        evidence[@"cachedStateReason"] = !identityBound ? @"cache_identity_or_owner_unverified" :
            (known ? @"identity_bound_cache_diagnostic_only" : @"cache_state_unknown");
    } @catch (__unused NSException *exception) {
        evidence[@"cachedStateReason"] = @"cache_lookup_exception";
    }
    return evidence.copy;
}

static BOOL FFNativeUser(id object) {
    for (NSString *name in @[@"XYPFUser", @"XYPHUser"]) {
        Class cls = NSClassFromString(name);
        if (cls && object && [object isKindOfClass:cls]) return YES;
    }
    return NO;
}

static BOOL FFExplicitFailure(NSDictionary *node) {
    id code = node[@"code"], success = node[@"success"];
    if (code && (![code isKindOfClass:NSNumber.class] || !isfinite([code doubleValue]) ||
        CFGetTypeID((__bridge CFTypeRef)code) == CFBooleanGetTypeID() || [code doubleValue] != 0)) return YES;
    return success && (![success isKindOfClass:NSNumber.class] || !isfinite([success doubleValue]) || ![success boolValue]);
}

static XCAFreshFollowValueV33 FFInspect(id node, NSString *expected, NSString *path,
        NSUInteger depth, NSUInteger *budget, NSMutableArray *paths, NSMutableArray *examined,
        NSMutableArray *relations, NSMutableSet *classes, BOOL *rejected) {
    if (!node || node == NSNull.null || depth > 3 || !*budget) return XCAFreshFollowUnknownV33;
    (*budget)--;
    NSString *className = NSStringFromClass([node class]) ?: @"unknown";
    if (classes.count < 16) [classes addObject:className];
    if ([node isKindOfClass:NSDictionary.class]) {
        NSDictionary *dict = node;
        BOOL schemaRejected = dict.count > 128 || FFExplicitFailure(dict);
        NSMutableArray *fieldNames = [NSMutableArray array];
        for (id key in dict) {
            if (fieldNames.count == 32) break;
            if ([key isKindOfClass:NSString.class] && FFID(key).length) [fieldNames addObject:key];
        }
        if (examined.count < 16) [examined addObject:@{@"path":path, @"fieldNames":fieldNames.copy,
            @"dictionaryFieldCount":@(dict.count), @"fieldNameLimit":@32,
            @"fieldNamesTruncated":@(dict.count > fieldNames.count)}];
        NSString *identity = @"", *state = @"";
        BOOL identityConflict = NO, stateConflict = NO;
        NSMutableArray *identityFields = [NSMutableArray array], *stateFields = [NSMutableArray array];
        for (NSString *field in @[@"userId", @"userid", @"user_id"]) {
            if (!dict[field]) continue;
            [identityFields addObject:field]; NSString *value = FFID(dict[field]);
            if (!value.length || (identity.length && ![identity isEqual:value])) identityConflict = YES;
            if (value.length) identity = value;
        }
        for (NSString *field in @[@"fstatus", @"follow_status"]) {
            if (!dict[field]) continue;
            [stateFields addObject:field]; NSString *value = FFText(dict[field], 48);
            if (!value.length || (state.length && ![state isEqual:value])) stateConflict = YES;
            if (value.length) state = value;
        }
        XCAFreshFollowValueV33 found = XCAFreshFollowCandidateV33(expected.UTF8String,
            identity.UTF8String, state.UTF8String, identityConflict, stateConflict);
        NSMutableDictionary *identityEvidence = [NSMutableDictionary dictionary], *stateEvidence = [NSMutableDictionary dictionary];
        for (NSString *field in @[@"userId", @"userid", @"user_id"]) {
            id raw = dict[field]; NSString *value = FFID(raw);
            identityEvidence[field] = @{@"present":@(raw != nil), @"class":FFClassName(raw),
                @"validIdentity":@(value.length > 0), @"matchesTarget":@(value.length && [value isEqual:expected])};
        }
        for (NSString *field in @[@"fstatus", @"follow_status"])
            stateEvidence[field] = FFRelationPrimitiveV46(dict[field], dict[field] != nil);
        if (relations.count < 16) [relations addObject:@{@"path":path, @"class":className,
            @"identityFields":identityEvidence.copy, @"identityPresent":@(identityFields.count > 0),
            @"identityMatched":@(identity.length && [identity isEqual:expected] && !identityConflict),
            @"identityConflict":@(identityConflict), @"stateConflict":@(stateConflict),
            @"stateFields":stateEvidence.copy, @"relationshipBooleans":FFRelationBooleansV46(dict),
            @"policyRecognized":@(found == XCAFreshFollowNoneV33 || found == XCAFreshFollowFollowsV33),
            @"canonicalState":found == XCAFreshFollowFollowsV33 ? @"follows" : (found == XCAFreshFollowNoneV33 ? @"none" : @""),
            @"schemaRejected":@(schemaRejected), @"relationshipPolicyFeature":@"XCA_FOLLOW_RELATIONSHIP_V46"}];
        if (schemaRejected) { *rejected = YES; return XCAFreshFollowUnknownV33; }
        if (identityConflict || stateConflict || (identity.length && ![identity isEqual:expected])) *rejected = YES;
        if (found != XCAFreshFollowUnknownV33 && paths.count < 16)
            [paths addObject:@{ @"path":path, @"identityFieldNames":identityFields.copy, @"stateFieldNames":stateFields.copy }];
        for (NSString *key in @[@"data", @"user", @"user_info"]) {
            id child = dict[key];
            if (!child || child == NSNull.null) continue;
            XCAFreshFollowValueV33 nested = FFInspect(child, expected, [path stringByAppendingFormat:@".%@", key],
                depth + 1, budget, paths, examined, relations, classes, rejected);
            found = XCAFreshFollowMergeV33(found, nested);
        }
        return found;
    }
    if (!FFNativeUser(node)) return XCAFreshFollowUnknownV33;
    NSString *firstID = FFID(FFObject(node, @"userId")), *secondID = FFID(FFObject(node, @"userid"));
    BOOL identityConflict = firstID.length && secondID.length && ![firstID isEqual:secondID];
    NSString *identifier = firstID.length ? firstID : secondID;
    id rawState = FFObject(node, @"fstatus");
    NSString *state = FFText(rawState, 48);
    XCAFreshFollowValueV33 found = XCAFreshFollowCandidateV33(expected.UTF8String,
        identifier.UTF8String, state.UTF8String, identityConflict, 0);
    if (relations.count < 16) [relations addObject:@{@"path":path, @"class":className,
        @"identityFields":@{@"userId":@{@"actualABI":FFActualABI(node,@"userId"), @"validIdentity":@(firstID.length > 0),
            @"matchesTarget":@(firstID.length && [firstID isEqual:expected])},
            @"userid":@{@"actualABI":FFActualABI(node,@"userid"), @"validIdentity":@(secondID.length > 0),
                @"matchesTarget":@(secondID.length && [secondID isEqual:expected])}},
        @"identityPresent":@(identifier.length > 0), @"identityConflict":@(identityConflict),
        @"identityMatched":@(identifier.length && [identifier isEqual:expected] && !identityConflict),
        @"stateFields":@{@"fstatus":FFRelationPrimitiveV46(rawState,FFABI(node,@"fstatus","@16@0:8")),
            @"follow_status":FFRelationPrimitiveV46(FFObject(node,@"follow_status"),FFABI(node,@"follow_status","@16@0:8"))},
        @"relationshipBooleans":FFRelationBooleansV46(node),
        @"policyRecognized":@(found == XCAFreshFollowNoneV33 || found == XCAFreshFollowFollowsV33),
        @"canonicalState":found == XCAFreshFollowFollowsV33 ? @"follows" : (found == XCAFreshFollowNoneV33 ? @"none" : @""),
        @"relationshipPolicyFeature":@"XCA_FOLLOW_RELATIONSHIP_V46"}];
    if (identityConflict || (identifier.length && ![identifier isEqual:expected])) *rejected = YES;
    if (found != XCAFreshFollowUnknownV33 && paths.count < 16)
        [paths addObject:@{ @"path":path, @"identityFieldNames":@[firstID.length ? @"userId" : @"userid"], @"stateFieldNames":@[@"fstatus"] }];
    return found;
}

@interface XCAFreshFollowOperationV33 : NSObject
@property(nonatomic, copy) NSString *identifier;
@property(nonatomic, copy) NSString *account;
@property(nonatomic, copy) NSString *userID;
@property(nonatomic, copy) XCAFreshFollowCompletionV33 completion;
@property(nonatomic, strong) id interactor;
@property(nonatomic, strong) id service;
@property(nonatomic, strong) id nativeURL;
@property(nonatomic, strong) id nativeRequest;
@property(nonatomic, strong) id signal;
@property(nonatomic, strong) id disposable;
@property(nonatomic, strong) NSMutableDictionary *evidence;
@property(nonatomic) XCAFreshFollowValueV33 observed;
@property(nonatomic) BOOL finished;
@end
@implementation XCAFreshFollowOperationV33
@end

@interface XCAFreshFollowStateV33 ()
@property(nonatomic, strong) NSMutableDictionary<NSString *, XCAFreshFollowOperationV33 *> *operations;
@property(nonatomic, copy) NSDictionary *latest;
@property(nonatomic) NSUInteger requestCount;
@property(nonatomic) NSUInteger successCount;
@property(nonatomic) NSUInteger failureCount;
- (void)finish:(XCAFreshFollowOperationV33 *)operation reason:(NSString *)reason success:(BOOL)success;
@end

@implementation XCAFreshFollowStateV33
+ (instancetype)shared {
    static id instance; static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [self new]; }); return instance;
}
- (instancetype)init {
    if ((self = [super init])) { _operations = [NSMutableDictionary dictionary]; _latest = @{}; }
    return self;
}
- (NSDictionary *)diagnostics {
    if (!NSThread.isMainThread) return @{@"mode":@"fresh_native_follow_state_read_v33",
        @"feature":@"XCA_FOLLOW_READ_CONTRACT_V34", @"requiresMainThread":@YES,
        @"relationshipPolicyFeature":@"XCA_FOLLOW_RELATIONSHIP_V46",
        @"dispatchFeature":@"XCA_ARRIVAL_DISPATCH_V35", @"concurrentReadLimitConfigured":@NO};
    return @{@"mode":@"fresh_native_follow_state_read_v33", @"latest":self.latest ?: @{},
        @"feature":@"XCA_FOLLOW_READ_CONTRACT_V34",
        @"relationshipPolicyFeature":@"XCA_FOLLOW_RELATIONSHIP_V46",
        @"dispatchFeature":@"XCA_ARRIVAL_DISPATCH_V35", @"concurrentReadLimitConfigured":@NO,
        @"requestCount":@(self.requestCount), @"successCount":@(self.successCount), @"failureCount":@(self.failureCount),
        @"inFlightCount":@(self.operations.count), @"followInvoked":@NO, @"navigationInvoked":@NO,
        @"rawResponseRecorded":@NO, @"cachedFollowStatusIsFreshProof":@NO};
}
- (void)finish:(XCAFreshFollowOperationV33 *)operation reason:(NSString *)reason success:(BOOL)success {
    if (operation.finished) return;
    operation.finished = YES;
    BOOL accepted = success && FFContext(operation.account) &&
        XCAFreshFollowMayResolveV33(1, [operation.evidence[@"signalCompleted"] boolValue], 0, operation.observed);
    NSString *state = accepted ? (operation.observed == XCAFreshFollowFollowsV33 ? @"follows" : @"none") : @"";
    operation.evidence[@"success"] = @(accepted); operation.evidence[@"state"] = state;
    operation.evidence[@"canonicalFollowStateV46"] = state;
    operation.evidence[@"reason"] = accepted ? reason : (success ? @"account_or_foreground_changed" : reason);
    operation.evidence[@"finishedAt"] = @(NSDate.date.timeIntervalSince1970);
    self.latest = operation.evidence.copy;
    if (accepted) self.successCount++; else self.failureCount++;
    id disposable = operation.disposable; operation.disposable = nil;
    @try { if (FFABI(disposable, @"dispose", "v16@0:8"))
        ((void (*)(id, SEL))objc_msgSend)(disposable, NSSelectorFromString(@"dispose")); }
    @catch (__unused NSException *exception) {}
    [self.operations removeObjectForKey:operation.identifier];
    XCAFreshFollowCompletionV33 completion = operation.completion;
    operation.completion = nil; operation.signal = nil; operation.nativeRequest = nil; operation.nativeURL = nil;
    operation.service = nil; operation.interactor = nil;
    NSError *error = accepted ? nil : [NSError errorWithDomain:@"XCAFreshFollowStateV33" code:1
        userInfo:@{NSLocalizedDescriptionKey:operation.evidence[@"reason"] ?: @"fresh_follow_read_failed"}];
    if (completion) completion(state, self.latest, error);
}
- (void)readUserID:(NSString *)userID completion:(XCAFreshFollowCompletionV33)completion {
    if (!completion) return;
    if (!NSThread.isMainThread) {
        NSString *copied = [userID copy]; XCAFreshFollowCompletionV33 callback = [completion copy];
        dispatch_async(dispatch_get_main_queue(), ^{ [self readUserID:copied completion:callback]; }); return;
    }
    XCAFreshFollowOperationV33 *operation = [XCAFreshFollowOperationV33 new];
    operation.identifier = NSUUID.UUID.UUIDString; operation.userID = FFID(userID);
    operation.account = FFAccount(); operation.completion = completion;
    operation.evidence = [@{@"mode":@"fresh_native_follow_state_read_v33", @"operationID":operation.identifier,
        @"feature":@"XCA_FOLLOW_READ_CONTRACT_V34",
        @"relationshipPolicyFeature":@"XCA_FOLLOW_RELATIONSHIP_V46",
        @"relationshipPolicySource":@"identity_bound_V45_manual_followback_trace",
        @"dispatchFeature":@"XCA_ARRIVAL_DISPATCH_V35", @"concurrentReadLimitConfigured":@NO,
        @"accountID":operation.account ?: @"", @"userID":operation.userID ?: @"", @"startedAt":@(NSDate.date.timeIntervalSince1970),
        @"entry":@"XYUserFollowInteractor.userService.userInfoWithId:", @"followInvoked":@NO, @"navigationInvoked":@NO,
        @"rawResponseRecorded":@NO, @"cachedFollowStatusUsed":@NO, @"signalCompleted":@NO,
        @"identityBoundStateObserved":@NO, @"signalSubscribed":@NO, @"nativeRequestFactoryInvoked":@NO,
        @"nativeJSONSignalAdapterInvoked":@NO, @"signalSubscriptionAttempted":@NO } mutableCopy];
    self.requestCount++;
    if (!FFContext(operation.account) || operation.userID.length != 24 || [operation.userID isEqual:operation.account]) {
        [self finish:operation reason:@"test_pair_or_foreground_guard_failed" success:NO]; return;
    }
    self.operations[operation.identifier] = operation;
    [operation.evidence addEntriesFromDictionary:FFCachedChatState(operation.account, operation.userID)];
    @try {
        Class cls = NSClassFromString(@"XYUserFollowInteractor");
        id allocated = cls && [cls isSubclassOfClass:NSObject.class] ? [cls alloc] : nil;
        if (!FFABI(allocated, @"init", "@16@0:8")) { [self finish:operation reason:@"interactor_init_abi_missing" success:NO]; return; }
        operation.interactor = ((FFInitIMP)objc_msgSend)(allocated, @selector(init));
        operation.service = FFObject(operation.interactor, @"userService");
        operation.evidence[@"serviceClass"] = FFClassName(operation.service);
        operation.evidence[@"serviceSelectorActualABI"] = FFActualABI(operation.service, @"userInfoWithId:");
        Class serviceClass = NSClassFromString(@"XYUserAPIService");
        if (!serviceClass || ![operation.service isKindOfClass:serviceClass] ||
            !FFABI(operation.service, @"userInfoWithId:", "@24@0:8@16")) {
            [self finish:operation reason:@"user_info_service_or_abi_missing" success:NO]; return;
        }
        id returned = ((id (*)(id, SEL, id))objc_msgSend)(operation.service, NSSelectorFromString(@"userInfoWithId:"), operation.userID);
        operation.evidence[@"returnedClass"] = FFClassName(returned);
        operation.evidence[@"returnWasNil"] = @(returned == nil);
        operation.evidence[@"subscriptionSelectorActualABI"] = FFActualABI(returned, @"subscribeNext:error:completed:");
        operation.evidence[@"responseAdapterSelectorActualABI"] = FFActualABI(returned, @"rac_signalForJSONResponse");
        operation.evidence[@"urlDataSelectorActualABI"] = FFActualABI(returned, @"data");
        BOOL verifiedSignal = FFClass(returned, @"RACSignal");
        BOOL verifiedRequest = FFClass(returned, @"_TtC12XYWorldSnake21WorldSnakeDataRequest");
        BOOL verifiedURL = FFClass(returned, @"_TtC12XYWorldSnake6WSRURL");
        operation.evidence[@"returnedVerifiedRACSignal"] = @(verifiedSignal);
        operation.evidence[@"returnedVerifiedWorldSnakeRequest"] = @(verifiedRequest);
        operation.evidence[@"returnedVerifiedWorldSnakeURL"] = @(verifiedURL);
        XCAFreshFollowReturnContractV34 contract = XCAFreshFollowReturnContractSelectV34(returned != nil,
            verifiedSignal, FFABI(returned, @"subscribeNext:error:completed:", "@40@0:8@?16@?24@?32"),
            verifiedRequest, FFABI(returned, @"rac_signalForJSONResponse", "@16@0:8"),
            verifiedURL, FFABI(returned, @"data", "@16@0:8") && FFABI(returned, @"asMutableURLRequest", "@16@0:8"));
        if (contract == XCAFreshFollowReturnURLV34) {
            if (!FFVerifiedUserInfoRoute(returned, operation.userID, operation.account, operation.evidence)) {
                [self finish:operation reason:@"user_info_native_url_route_unverified" success:NO]; return;
            }
            operation.nativeURL = returned;
            operation.evidence[@"nativeRequestFactoryInvoked"] = @YES;
            operation.nativeRequest = ((id (*)(id, SEL))objc_msgSend)(returned, NSSelectorFromString(@"data"));
            operation.evidence[@"nativeRequestClass"] = FFClassName(operation.nativeRequest);
            operation.evidence[@"nativeRequestResponseAdapterActualABI"] = FFActualABI(operation.nativeRequest, @"rac_signalForJSONResponse");
            operation.evidence[@"returnContract"] = @"verified_worldsnake_url_data_to_json_signal";
            if (FFClass(operation.nativeRequest, @"RACSignal")) {
                operation.signal = operation.nativeRequest;
            } else if (FFClass(operation.nativeRequest, @"_TtC12XYWorldSnake21WorldSnakeDataRequest") &&
                FFABI(operation.nativeRequest, @"rac_signalForJSONResponse", "@16@0:8")) {
                operation.evidence[@"nativeJSONSignalAdapterInvoked"] = @YES;
                operation.signal = ((id (*)(id, SEL))objc_msgSend)(operation.nativeRequest, NSSelectorFromString(@"rac_signalForJSONResponse"));
            } else {
                [self finish:operation reason:@"user_info_native_url_data_contract_unverified" success:NO]; return;
            }
        } else if (contract == XCAFreshFollowReturnRequestV34) {
            // Use the same verified request-to-signal adapter as the mentions reader.
            operation.nativeRequest = returned;
            operation.evidence[@"nativeJSONSignalAdapterInvoked"] = @YES;
            operation.signal = ((id (*)(id, SEL))objc_msgSend)(returned, NSSelectorFromString(@"rac_signalForJSONResponse"));
            operation.evidence[@"returnContract"] = @"verified_worldsnake_request_to_json_signal";
        } else if (contract == XCAFreshFollowReturnSignalV34) {
            operation.signal = returned;
            operation.evidence[@"returnContract"] = @"verified_rac_signal";
        } else {
            operation.evidence[@"returnContract"] = @"unverified_return_contract";
            [self finish:operation reason:returned ? @"user_info_read_return_contract_unverified" : @"user_info_read_returned_nil" success:NO]; return;
        }
        operation.evidence[@"signalClass"] = FFClassName(operation.signal);
        operation.evidence[@"signalSubscriptionSelectorActualABI"] = FFActualABI(operation.signal, @"subscribeNext:error:completed:");
        if (!FFClass(operation.signal, @"RACSignal") ||
            !FFABI(operation.signal, @"subscribeNext:error:completed:", "@40@0:8@?16@?24@?32")) {
            [self finish:operation reason:@"user_info_read_adapted_signal_class_or_abi_missing" success:NO]; return;
        }
        __weak XCAFreshFollowStateV33 *weakSelf = self;
        void (^next)(id) = ^(id result) {
            dispatch_async(dispatch_get_main_queue(), ^{
                XCAFreshFollowStateV33 *strongSelf = weakSelf;
                if (!strongSelf || operation.finished) return;
                if (!FFContext(operation.account)) { [strongSelf finish:operation reason:@"account_or_foreground_changed" success:NO]; return; }
                NSUInteger budget = 16; BOOL rejected = NO;
                NSMutableArray *paths = [NSMutableArray array], *examined = [NSMutableArray array], *relations = [NSMutableArray array];
                NSMutableSet *classes = [NSMutableSet set];
                XCAFreshFollowValueV33 value = FFInspect(result, operation.userID, @"root", 0, &budget,
                    paths, examined, relations, classes, &rejected);
                operation.evidence[@"approvedEnvelopePaths"] = paths.copy;
                operation.evidence[@"examinedEnvelopeFields"] = examined.copy;
                operation.evidence[@"relationObservationsV46"] = relations.copy;
                operation.evidence[@"relationObservationLimitV46"] = @16;
                operation.evidence[@"relationTraversalBudgetExhaustedV46"] = @(budget == 0);
                operation.evidence[@"unknownRelationshipExecutionAllowed"] = @NO;
                operation.evidence[@"returnedClasses"] = classes.allObjects;
                operation.evidence[@"identityBoundStateObserved"] = @(value == XCAFreshFollowNoneV33 || value == XCAFreshFollowFollowsV33);
                operation.observed = XCAFreshFollowMergeV33(operation.observed, value);
                if (rejected || value == XCAFreshFollowUnknownV33 || operation.observed == XCAFreshFollowConflictV33)
                    [strongSelf finish:operation reason:rejected ? @"response_identity_schema_or_explicit_failure" :
                        (value == XCAFreshFollowUnknownV33 ? @"response_has_no_identity_bound_explicit_state" : @"response_follow_state_conflict") success:NO];
            });
        };
        void (^failure)(id) = ^(id error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                XCAFreshFollowStateV33 *strongSelf = weakSelf;
                if (!strongSelf || operation.finished) return;
                if ([error isKindOfClass:NSError.class]) {
                    operation.evidence[@"nativeErrorDomain"] = [error domain] ?: @"";
                    operation.evidence[@"nativeErrorCode"] = @([error code]);
                }
                [strongSelf finish:operation reason:@"user_info_read_signal_error" success:NO];
            });
        };
        void (^completed)(void) = ^{
            dispatch_async(dispatch_get_main_queue(), ^{
                XCAFreshFollowStateV33 *strongSelf = weakSelf;
                if (!strongSelf || operation.finished) return;
                operation.evidence[@"signalCompleted"] = @YES;
                BOOL accepted = XCAFreshFollowMayResolveV33(FFContext(operation.account), 1, 0, operation.observed);
                [strongSelf finish:operation reason:accepted ? @"fresh_identity_bound_state_then_completed" :
                    @"signal_completed_without_identity_bound_state" success:accepted];
            });
        };
        operation.evidence[@"signalSubscriptionAttempted"] = @YES;
        operation.disposable = ((id (*)(id, SEL, id, id, id))objc_msgSend)(operation.signal,
            NSSelectorFromString(@"subscribeNext:error:completed:"), next, failure, completed);
        operation.evidence[@"signalSubscribed"] = @YES;
    } @catch (__unused NSException *exception) {
        [self finish:operation reason:@"user_info_read_exception" success:NO]; return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (!operation.finished) [self finish:operation reason:@"user_info_read_timeout" success:NO];
    });
}
@end
