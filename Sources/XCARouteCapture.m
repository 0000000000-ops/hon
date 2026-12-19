#import "XCARouteCapture.h"
#import "XCARuntime.h"
#import "XCAStore.h"
#import "XCAVersion.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <string.h>

typedef id (*RCProfileInitIMP)(id __attribute__((ns_consumed)), SEL, id, id, id, NSUInteger, id, id, id)
    __attribute__((ns_returns_retained));
static RCProfileInitIMP gRCProfileInit;
static void (*gRCAssociateComment)(id, SEL, id);
static void (*gRCAssociateNote)(id, SEL, id);
static void (*gRCFromNote)(id, SEL, id);
static void (*gRCPersonalChat)(id, SEL);
static void (*gRCChatUser)(id, SEL, id);
static void (*gRCChatSource)(id, SEL, id);
static void (*gRCChatFollow)(id, SEL, id);
static void (*gRCRouterUser)(id, SEL, id);
static void (*gRCRouterTarget)(id, SEL, id);
static void (*gRCRouterSource)(id, SEL, id);
static void (*gRCRouterParameters)(id, SEL, id);
static void (*gRCRouterAttachment)(id, SEL, id);

static NSString *RCClass(id object) {
    return object ? NSStringFromClass(object_getClass(object)) ?: @"unknown" : @"nil";
}

static NSString *RCIdentity(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length] > 192) return @"";
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-:."];
    return [value rangeOfCharacterFromSet:allowed.invertedSet].location == NSNotFound ? [value copy] : @"";
}

static BOOL RCABI(id object, NSString *selector, const char *expected) {
    Method method = object ? class_getInstanceMethod(object_getClass(object), NSSelectorFromString(selector)) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    return actual && strcmp(actual, expected) == 0;
}

static id RCObject(id object, NSString *selector) {
    if (!RCABI(object, selector, "@16@0:8")) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(selector)); }
    @catch (__unused NSException *exception) { return nil; }
}

static NSString *RCAccount(void) {
    id manager = RCObject((id)NSClassFromString(@"XYSessionManager"), @"sharedManager");
    id user = RCObject(manager, @"user");
    NSString *identity = RCIdentity(RCObject(user, @"userId"));
    return identity.length ? identity : RCIdentity(RCObject(user, @"userid"));
}

static BOOL RCEnabled(void) {
    return XCARuntime.shared.manualCaptureEnabled &&
        UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
}

// Preserve only semantic IDs from a native JSON value, never arbitrary values.
static void RCCollect(id value, NSString *parent, NSUInteger depth, NSUInteger *budget,
    NSMutableDictionary<NSString *, NSMutableSet<NSString *> *> *identities) {
    if (depth > 5 || !*budget) return;
    if ([value isKindOfClass:NSDictionary.class]) {
        for (id key in value) {
            if (!*budget) break;
            --*budget;
            if (![key isKindOfClass:NSString.class]) continue;
            id child = value[key];
            NSString *semantic = nil;
            if ([@[@"commentId", @"commentID", @"comment_id"] containsObject:key]) semantic = @"commentID";
            else if ([@[@"noteId", @"noteID", @"note_id", @"fromNoteID"] containsObject:key]) semantic = @"noteID";
            else if ([@[@"userId", @"userID", @"user_id", @"userid", @"targetUserId"] containsObject:key]) semantic = @"userID";
            else if ([key isEqual:@"id"] && [@[@"comment", @"noteComment", @"note_comment"] containsObject:parent]) semantic = @"commentID";
            else if ([key isEqual:@"id"] && [@[@"note", @"associateNote", @"associate_note"] containsObject:parent]) semantic = @"noteID";
            else if ([key isEqual:@"id"] && [@[@"user", @"commenter", @"author"] containsObject:parent]) semantic = @"userID";
            NSString *identity = semantic ? RCIdentity(child) : @"";
            if (identity.length) [identities[semantic] addObject:identity];
            if ([child isKindOfClass:NSDictionary.class] || [child isKindOfClass:NSArray.class]) {
                RCCollect(child, key, depth + 1, budget, identities);
            }
        }
    } else if ([value isKindOfClass:NSArray.class]) {
        for (id child in value) {
            if (!*budget) break;
            --*budget;
            RCCollect(child, parent, depth + 1, budget, identities);
        }
    }
}

static NSDictionary *RCJSONIdentityShape(id value, NSString *plainRole) {
    NSMutableDictionary *shape = [@{@"class":RCClass(value), @"available":@(value != nil),
        @"rawValueRecorded":@NO} mutableCopy];
    id parsed = nil;
    if ([value isKindOfClass:NSString.class]) {
        shape[@"length"] = @([value length]);
        if ([value length] <= 32768) {
            NSData *data = [value dataUsingEncoding:NSUTF8StringEncoding];
            parsed = data ? [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingFragmentsAllowed error:nil] : nil;
        } else shape[@"boundedOut"] = @YES;
    } else if ([value isKindOfClass:NSDictionary.class] || [value isKindOfClass:NSArray.class]) parsed = value;
    NSMutableDictionary *identities = [@{@"commentID":[NSMutableSet set], @"noteID":[NSMutableSet set],
        @"userID":[NSMutableSet set]} mutableCopy];
    NSUInteger budget = 128;
    RCCollect(parsed, @"", 0, &budget, identities);
    NSString *plain = RCIdentity(value);
    if (!parsed && plain.length && plainRole.length && identities[plainRole]) [identities[plainRole] addObject:plain];
    shape[@"jsonParsed"] = @(parsed != nil);
    shape[@"scanBoundReached"] = @(budget == 0);
    for (NSString *field in @[@"commentID", @"noteID", @"userID"]) {
        NSSet *values = identities[field];
        shape[[field stringByAppendingString:@"Count"]] = @(values.count);
        if (values.count == 1) shape[field] = values.anyObject;
        else if (values.count > 1) shape[[field stringByAppendingString:@"Ambiguous"]] = @YES;
    }
    return shape.copy;
}

static NSDictionary *RCTagShape(id value) {
    NSMutableDictionary *shape = [@{@"class":RCClass(value), @"available":@(value != nil)} mutableCopy];
    if ([value isKindOfClass:NSString.class]) {
        shape[@"length"] = @([value length]);
        NSString *identity = RCIdentity(value);
        if (identity.length && identity.length <= 80) shape[@"tag"] = identity;
    }
    return shape.copy;
}

static NSDictionary *RCProfileShape(id profile) {
    return @{@"class":RCClass(profile), @"userID":RCIdentity(RCObject(profile, @"userId")),
        @"fromNoteID":RCIdentity(RCObject(profile, @"fromNoteID")),
        @"associateComment":RCJSONIdentityShape(RCObject(profile, @"associateNoteComment"), @"commentID"),
        @"associateNote":RCJSONIdentityShape(RCObject(profile, @"associateNote"), @"noteID"),
        @"parentSource":RCTagShape(RCObject(profile, @"parentSource")),
        @"associationGetterKnown":@(RCABI(profile, @"associateNoteComment", "@16@0:8"))};
}

static NSDictionary *RCChatShape(id route) {
    NSMutableDictionary *shape = [@{@"class":RCClass(route),
        @"userID":RCIdentity(RCObject(route, @"userId")),
        @"targetUserID":RCIdentity(RCObject(route, @"targetUserId")),
        @"source":RCTagShape(RCObject(route, @"source")),
        @"followStatus":RCTagShape(RCObject(route, @"followStatus")),
        @"parameters":RCJSONIdentityShape(RCObject(route, @"chatParamters"), @""),
        @"attachment":RCJSONIdentityShape(RCObject(route, @"attachment"), @"")} mutableCopy];
    if (RCABI(route, @"isFriend", "B16@0:8")) {
        shape[@"isFriend"] = @(((BOOL (*)(id, SEL))objc_msgSend)(route, NSSelectorFromString(@"isFriend")));
    }
    return shape.copy;
}

@interface XCARouteCapture ()
@property(nonatomic, copy) NSDictionary *context;
@property(nonatomic, copy) NSDictionary *lastContext;
@property(nonatomic, strong) NSMutableDictionary *hooks;
@property(nonatomic, strong) NSMutableDictionary *latest;
@property(nonatomic, strong) NSMutableDictionary *counts;
@property(nonatomic, strong) NSMutableSet *eventKeys;
@property(nonatomic) BOOL installed;
@property(nonatomic) BOOL observing;
@property(nonatomic) NSUInteger pendingProfiles;
- (nullable NSDictionary *)captureContext;
- (void)observeProfile:(id)profile source:(NSString *)source arguments:(NSDictionary *)arguments
    capturedContext:(nullable NSDictionary *)context chatAction:(BOOL)chatAction;
- (void)scheduleProfile:(id)profile source:(NSString *)source arguments:(NSDictionary *)arguments
    capturedContext:(nullable NSDictionary *)context;
- (void)observeChatRoute:(id)route source:(NSString *)source arguments:(NSDictionary *)arguments
    capturedContext:(nullable NSDictionary *)context;
@end

static NSDictionary *RCCaptureContext(void) {
    @try { return [XCARouteCapture.shared captureContext]; }
    @catch (__unused NSException *exception) { return nil; }
}

static id RCProfileInit(id self __attribute__((ns_consumed)), SEL selector,
    id userID, id name, id avatar, NSUInteger mode, id tab, id channel, id noteID) __attribute__((ns_returns_retained));
static id RCProfileInit(id self __attribute__((ns_consumed)), SEL selector,
    id userID, id name, id avatar, NSUInteger mode, id tab, id channel, id noteID) {
    NSDictionary *context = RCCaptureContext();
    NSDictionary *arguments = @{};
    @try {
        if (context) arguments = @{@"userID":RCIdentity(userID), @"fromNoteID":RCIdentity(noteID),
            @"mode":@(mode), @"targetTab":RCTagShape(tab), @"channelType":RCTagShape(channel),
            @"nicknameRecorded":@NO, @"avatarRecorded":@NO};
    } @catch (__unused NSException *exception) { }
    id result = gRCProfileInit(self, selector, userID, name, avatar, mode, tab, channel, noteID);
    @try { [XCARouteCapture.shared scheduleProfile:result source:NSStringFromSelector(selector)
        arguments:arguments capturedContext:context]; }
    @catch (__unused NSException *exception) { }
    return result;
}

static void RCAssociateComment(id self, SEL selector, id value) {
    NSDictionary *context = RCCaptureContext();
    NSDictionary *shape = @{};
    @try { if (context) shape = RCJSONIdentityShape(value, @"commentID"); }
    @catch (__unused NSException *exception) { }
    gRCAssociateComment(self, selector, value);
    @try { [XCARouteCapture.shared scheduleProfile:self source:NSStringFromSelector(selector)
        arguments:@{@"incomingAssociation":shape} capturedContext:context]; }
    @catch (__unused NSException *exception) { }
}

static void RCAssociateNote(id self, SEL selector, id value) {
    NSDictionary *context = RCCaptureContext();
    NSDictionary *shape = @{};
    @try { if (context) shape = RCJSONIdentityShape(value, @"noteID"); }
    @catch (__unused NSException *exception) { }
    gRCAssociateNote(self, selector, value);
    @try { [XCARouteCapture.shared scheduleProfile:self source:NSStringFromSelector(selector)
        arguments:@{@"incomingNote":shape} capturedContext:context]; }
    @catch (__unused NSException *exception) { }
}

static void RCFromNote(id self, SEL selector, id value) {
    NSDictionary *context = RCCaptureContext();
    NSString *noteID = @"";
    @try { if (context) noteID = RCIdentity(value); }
    @catch (__unused NSException *exception) { }
    gRCFromNote(self, selector, value);
    @try { [XCARouteCapture.shared scheduleProfile:self source:NSStringFromSelector(selector)
        arguments:@{@"incomingNoteID":noteID} capturedContext:context]; }
    @catch (__unused NSException *exception) { }
}

static void RCPersonalChat(id self, SEL selector) {
    NSDictionary *context = RCCaptureContext();
    @try { [XCARouteCapture.shared observeProfile:self source:NSStringFromSelector(selector)
        arguments:@{} capturedContext:context chatAction:YES]; }
    @catch (__unused NSException *exception) { }
    gRCPersonalChat(self, selector);
}

static void RCChatSetter(id object, SEL selector, id value, void (*original)(id, SEL, id), NSString *role) {
    NSDictionary *context = RCCaptureContext();
    NSDictionary *shape = @{};
    @try {
        if (context) shape = [role isEqual:@"identity"] ? @{@"identity":RCIdentity(value)} :
            ([role isEqual:@"json"] ? RCJSONIdentityShape(value, @"") : RCTagShape(value));
    } @catch (__unused NSException *exception) { }
    original(object, selector, value);
    @try { [XCARouteCapture.shared observeChatRoute:object source:NSStringFromSelector(selector)
        arguments:@{@"incomingValue":shape} capturedContext:context]; }
    @catch (__unused NSException *exception) { }
}

static void RCChatUser(id self, SEL s, id v) { RCChatSetter(self, s, v, gRCChatUser, @"identity"); }
static void RCChatSource(id self, SEL s, id v) { RCChatSetter(self, s, v, gRCChatSource, @"tag"); }
static void RCChatFollow(id self, SEL s, id v) { RCChatSetter(self, s, v, gRCChatFollow, @"tag"); }
static void RCRouterUser(id self, SEL s, id v) { RCChatSetter(self, s, v, gRCRouterUser, @"identity"); }
static void RCRouterTarget(id self, SEL s, id v) { RCChatSetter(self, s, v, gRCRouterTarget, @"identity"); }
static void RCRouterSource(id self, SEL s, id v) { RCChatSetter(self, s, v, gRCRouterSource, @"tag"); }
static void RCRouterParameters(id self, SEL s, id v) { RCChatSetter(self, s, v, gRCRouterParameters, @"json"); }
static void RCRouterAttachment(id self, SEL s, id v) { RCChatSetter(self, s, v, gRCRouterAttachment, @"json"); }

static void RCInstall(Class cls, NSString *name, const char *expected, IMP replacement, IMP *original,
    NSMutableDictionary *diagnostics) {
    SEL selector = NSSelectorFromString(name);
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    NSString *key = [NSString stringWithFormat:@"%@.%@", cls ? NSStringFromClass(cls) : @"missingClass", name];
    diagnostics[[key stringByAppendingString:@".ABI"]] = actual ? [NSString stringWithUTF8String:actual] : @"missing";
    if (!actual || strcmp(actual, expected)) { diagnostics[key] = @NO; return; }
    class_addMethod(cls, selector, method_getImplementation(method), actual);
    method = class_getInstanceMethod(cls, selector);
    IMP current = method_getImplementation(method);
    if (current == replacement) { diagnostics[key] = @YES; return; }
    typedef void (*HookFn)(Class, SEL, IMP, IMP *);
    HookFn cooperative = (HookFn)dlsym(RTLD_DEFAULT, "MSHookMessageEx");
    if (cooperative) cooperative(cls, selector, replacement, original);
    else { *original = current; method_setImplementation(method, replacement); }
    diagnostics[key] = @YES;
}

@implementation XCARouteCapture
+ (instancetype)shared {
    static XCARouteCapture *instance; static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [self new]; }); return instance;
}
- (instancetype)init {
    if ((self = [super init])) {
        _context = @{}; _lastContext = @{}; _hooks = [NSMutableDictionary dictionary];
        _latest = [NSMutableDictionary dictionary]; _counts = [NSMutableDictionary dictionary];
        _eventKeys = [NSMutableSet set];
    }
    return self;
}
- (void)install {
    if (self.installed) return;
    self.installed = YES;
    Class profile = NSClassFromString(@"XYPFProfileViewController");
    RCInstall(profile, @"initWithUserId:name:placeholderAvatarUrl:mode:targetTab:channelType:fromNoteID:",
        "@72@0:8@16@24@32Q40@48@56@64", (IMP)RCProfileInit, (IMP *)&gRCProfileInit, self.hooks);
    RCInstall(profile, @"setAssociateNoteComment:", "v24@0:8@16", (IMP)RCAssociateComment, (IMP *)&gRCAssociateComment, self.hooks);
    RCInstall(profile, @"setAssociateNote:", "v24@0:8@16", (IMP)RCAssociateNote, (IMP *)&gRCAssociateNote, self.hooks);
    RCInstall(profile, @"setFromNoteID:", "v24@0:8@16", (IMP)RCFromNote, (IMP *)&gRCFromNote, self.hooks);
    RCInstall(profile, @"personalChatBtnClicked", "v16@0:8", (IMP)RCPersonalChat, (IMP *)&gRCPersonalChat, self.hooks);
    Class chat = NSClassFromString(@"XYNewMessageChatRouteContext");
    RCInstall(chat, @"setUserId:", "v24@0:8@16", (IMP)RCChatUser, (IMP *)&gRCChatUser, self.hooks);
    RCInstall(chat, @"setSource:", "v24@0:8@16", (IMP)RCChatSource, (IMP *)&gRCChatSource, self.hooks);
    RCInstall(chat, @"setFollowStatus:", "v24@0:8@16", (IMP)RCChatFollow, (IMP *)&gRCChatFollow, self.hooks);
    Class router = NSClassFromString(@"XYNewMessageRouterContext");
    RCInstall(router, @"setUserId:", "v24@0:8@16", (IMP)RCRouterUser, (IMP *)&gRCRouterUser, self.hooks);
    RCInstall(router, @"setTargetUserId:", "v24@0:8@16", (IMP)RCRouterTarget, (IMP *)&gRCRouterTarget, self.hooks);
    RCInstall(router, @"setSource:", "v24@0:8@16", (IMP)RCRouterSource, (IMP *)&gRCRouterSource, self.hooks);
    RCInstall(router, @"setChatParamters:", "v24@0:8@16", (IMP)RCRouterParameters, (IMP *)&gRCRouterParameters, self.hooks);
    RCInstall(router, @"setAttachment:", "v24@0:8@16", (IMP)RCRouterAttachment, (IMP *)&gRCRouterAttachment, self.hooks);
}
- (void)resetForRun:(NSDictionary *)context {
    @synchronized (self) {
        self.lastContext = context ? context.copy : self.context;
        self.context = context.copy ?: @{};
    }
    if (context) { [self.counts removeAllObjects]; [self.latest removeAllObjects]; [self.eventKeys removeAllObjects]; }
}
- (void)updateContext:(NSDictionary *)context {
    @synchronized (self) {
        if (![context[@"runID"] isEqual:self.context[@"runID"]] || ![context[@"accountID"] isEqual:self.context[@"accountID"]]) return;
        self.context = context.copy; self.lastContext = self.context;
    }
}
- (NSDictionary *)diagnostics {
    NSDictionary *context, *lastContext;
    @synchronized (self) { context = self.context; lastContext = self.lastContext; }
    return @{@"context":context ?: @{}, @"lastContext":lastContext ?: @{}, @"hooks":self.hooks.copy,
        @"latest":self.latest.copy, @"counts":self.counts.copy, @"boundedEventCount":@(self.eventKeys.count),
        @"passiveObservation":@YES, @"actionInvocationByObserver":@NO, @"subscriptionByObserver":@NO};
}
- (NSDictionary *)captureContext {
    if (!NSThread.isMainThread || self.observing || !RCEnabled()) return nil;
    NSDictionary *context;
    @synchronized (self) { context = self.context; }
    if (!RCIdentity(context[@"runID"]).length || !RCIdentity(context[@"accountID"]).length ||
        ![context[@"accountID"] isEqual:RCAccount()] || [context[@"runStart"] doubleValue] <= 0) return nil;
    NSMutableDictionary *captured = context.mutableCopy;
    captured[@"capturedAt"] = @(NSDate.date.timeIntervalSince1970);
    return captured.copy;
}
- (BOOL)contextCurrent:(NSDictionary *)captured {
    if (!captured || !NSThread.isMainThread || !RCEnabled()) return NO;
    NSDictionary *context;
    @synchronized (self) { context = self.context; }
    NSDictionary *runtime = XCARuntime.shared.diagnostics;
    return [captured[@"runID"] isEqual:context[@"runID"]] &&
        [captured[@"accountID"] isEqual:context[@"accountID"]] &&
        [captured[@"runID"] isEqual:runtime[@"runID"]] &&
        [captured[@"accountID"] isEqual:RCAccount()] &&
        [captured[@"runStart"] doubleValue] == [runtime[@"runStart"] doubleValue] &&
        [captured[@"capturedAt"] doubleValue] >= [runtime[@"runStart"] doubleValue];
}
- (NSArray<NSDictionary *> *)candidatesForUser:(NSString *)userID {
    if (!userID.length) return @[];
    NSMutableArray *matches = [NSMutableArray array];
    for (NSDictionary *candidate in XCARuntime.shared.manualCaptureCandidates) {
        if ([candidate[@"userID"] isEqual:userID]) [matches addObject:candidate];
    }
    return matches.copy;
}
- (void)event:(NSString *)kind detail:(NSDictionary *)detail context:(NSDictionary *)context {
    if (![self contextCurrent:context] || self.eventKeys.count >= 256) return;
    NSData *data = [NSJSONSerialization dataWithJSONObject:detail options:NSJSONWritingSortedKeys error:nil];
    NSString *key = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : @"unavailable";
    key = [kind stringByAppendingString:key];
    if ([self.eventKeys containsObject:key]) return;
    [self.eventKeys addObject:key];
    NSMutableDictionary *safe = detail.mutableCopy;
    for (NSString *field in @[@"runID", @"accountID", @"capturedAt"]) safe[field] = context[field] ?: @"";
    safe[@"scenario"] = @"manual_native_chain_capture"; safe[@"pluginVersion"] = XCAPluginVersion;
    safe[@"passiveObservation"] = @YES; safe[@"pluginInitiatedRequest"] = @NO;
    safe[@"actionInvocationByObserver"] = @NO; safe[@"subscriptionByObserver"] = @NO;
    self.counts[kind] = @([self.counts[kind] unsignedIntegerValue] + 1); self.latest[kind] = safe.copy;
    [XCAStore.shared appendEvent:kind detail:safe];
}
- (void)scheduleProfile:(id)profile source:(NSString *)source arguments:(NSDictionary *)arguments
    capturedContext:(NSDictionary *)context {
    if (![self contextCurrent:context] || !profile || self.pendingProfiles >= 64) return;
    ++self.pendingProfiles;
    // Setters can run inside initialization; inspect only after the host returns.
    dispatch_async(dispatch_get_main_queue(), ^{
        @try { [self observeProfile:profile source:source arguments:arguments capturedContext:context chatAction:NO]; }
        @catch (__unused NSException *exception) { }
        @finally { --self.pendingProfiles; }
    });
}
- (void)observeProfile:(id)profile source:(NSString *)source arguments:(NSDictionary *)arguments
    capturedContext:(NSDictionary *)context chatAction:(BOOL)chatAction {
    if (![self contextCurrent:context] || self.observing || !profile) return;
    self.observing = YES;
    @try {
        NSDictionary *shape = RCProfileShape(profile);
        NSString *userID = shape[@"userID"];
        NSArray *candidates = [self candidatesForUser:userID];
        if (!candidates.count) return;
        NSDictionary *association = shape[@"associateComment"];
        NSString *commentID = RCIdentity(association[@"commentID"]);
        NSDictionary *associatedNote = shape[@"associateNote"];
        NSDictionary *incomingAssociation = arguments[@"incomingAssociation"] ?: @{};
        NSDictionary *incomingNote = arguments[@"incomingNote"] ?: @{};
        NSMutableSet *noteIDs = [NSMutableSet set];
        for (id value in @[association[@"noteID"] ?: @"", shape[@"fromNoteID"] ?: @"",
            associatedNote[@"noteID"] ?: @"", arguments[@"fromNoteID"] ?: @"",
            arguments[@"incomingNoteID"] ?: @"", incomingAssociation[@"noteID"] ?: @"",
            incomingNote[@"noteID"] ?: @""]) {
            NSString *identity = RCIdentity(value);
            if (identity.length) [noteIDs addObject:identity];
        }
        NSString *noteID = noteIDs.count == 1 ? noteIDs.anyObject : @"";
        NSString *associationUser = RCIdentity(association[@"userID"]);
        BOOL userConsistent = !associationUser.length || [associationUser isEqual:userID];
        NSString *argumentUser = RCIdentity(arguments[@"userID"]);
        NSString *incomingComment = RCIdentity(incomingAssociation[@"commentID"]);
        BOOL identityConflict = noteIDs.count > 1 ||
            (argumentUser.length && ![argumentUser isEqual:userID]) ||
            (incomingComment.length && ![incomingComment isEqual:commentID]);
        BOOL ambiguous = NO;
        for (NSDictionary *jsonShape in @[association, associatedNote, incomingAssociation, incomingNote]) {
            if ([jsonShape[@"scanBoundReached"] boolValue]) ambiguous = YES;
            for (NSString *field in @[@"commentID", @"noteID", @"userID"]) {
                if ([jsonShape[[field stringByAppendingString:@"Ambiguous"]] boolValue]) ambiguous = YES;
            }
        }
        NSMutableArray *exactMatches = [NSMutableArray array];
        for (NSDictionary *candidate in candidates) {
            if (commentID.length && noteID.length && userConsistent && !identityConflict && !ambiguous &&
                [candidate[@"commentID"] isEqual:commentID] && [candidate[@"noteID"] isEqual:noteID]) [exactMatches addObject:candidate];
        }
        NSDictionary *detail = @{@"source":source ?: @"", @"profile":shape, @"arguments":arguments ?: @{},
            @"userID":userID ?: @"", @"commentID":commentID ?: @"", @"noteID":noteID ?: @"",
            @"candidateUserMatched":@YES, @"candidateUserMatchCount":@(candidates.count),
            @"exactCandidateMatchCount":@(exactMatches.count), @"originIdentityComplete":@(commentID.length && noteID.length),
            @"associationUserConsistent":@(userConsistent), @"originIdentityConflict":@(identityConflict),
            @"associationIdentityAmbiguous":@(ambiguous), @"targetMatched":@([context[@"targetUserID"] isEqual:userID]),
            @"routeOriginObserved":@YES, @"profileConstructedByObserver":@NO};
        [self event:chatAction ? @"native_profile_chat_action_observed" : @"native_profile_origin_observed" detail:detail context:context];
        if (exactMatches.count == 1 && self.originIdentityObserved) {
            NSDictionary *identity = @{@"runID":context[@"runID"], @"accountID":context[@"accountID"],
                @"capturedAt":context[@"capturedAt"], @"userID":userID, @"commentID":commentID,
                @"noteID":noteID, @"source":source ?: @"", @"associationParsed":association[@"jsonParsed"] ?: @NO};
            dispatch_async(dispatch_get_main_queue(), ^{
                if ([self contextCurrent:context] && self.originIdentityObserved) self.originIdentityObserved(identity);
            });
        }
    } @finally { self.observing = NO; }
}
- (void)observeChatRoute:(id)route source:(NSString *)source arguments:(NSDictionary *)arguments
    capturedContext:(NSDictionary *)context {
    if (![self contextCurrent:context] || self.observing || !route) return;
    self.observing = YES;
    @try {
        NSDictionary *shape = RCChatShape(route);
        NSString *userID = shape[@"userID"];
        if (!userID.length) userID = shape[@"targetUserID"];
        NSArray *candidates = [self candidatesForUser:userID];
        if (!candidates.count) return;
        [self event:@"native_chat_route_context_observed" detail:@{@"source":source ?: @"",
            @"route":shape, @"arguments":arguments ?: @{}, @"userID":userID ?: @"",
            @"candidateUserMatched":@YES, @"candidateUserMatchCount":@(candidates.count),
            @"targetMatched":@([context[@"targetUserID"] isEqual:userID]), @"routeConstructedByObserver":@NO}
            context:context];
    } @finally { self.observing = NO; }
}
@end
