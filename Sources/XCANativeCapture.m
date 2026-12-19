#import "XCANativeCapture.h"
#import "XCARuntime.h"
#import "XCAStore.h"
#import "XCAVersion.h"
#import "XCANativeCandidatePolicyV16.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <math.h>
#import <string.h>

static id (*gNCCFollow)(id, SEL, id);
static id (*gNCCFollowScene)(id, SEL, id, id, id, id);
static id (*gNCCUserLookup)(id, SEL, id);
static id (*gNCCChatLookup)(id, SEL, id);
typedef id (*NCCChatUserInitIMP)(id __attribute__((ns_consumed)), SEL, id) __attribute__((ns_returns_retained));
static NCCChatUserInitIMP gNCCChatUserInitModel;
static NCCChatUserInitIMP gNCCChatUserInitChat;
static NCCChatUserInitIMP gNCCChatUserInitUser;
static NCCChatUserInitIMP gNCCChatUserInitBridge;
static id (*gNCCFollowAPI)(id, SEL, id, id);
static id (*gNCCFollowAPIScene)(id, SEL, id, id, id, id);
static id (*gNCCChangeStatus)(id, SEL, id, id, BOOL);
static id (*gNCCChangeStatusV2)(id, SEL, id, id, id, id, BOOL);

static NSString *NCCEncoding(id object, NSString *selector);

static NSString *NCCClass(id object) {
    return object ? NSStringFromClass(object_getClass(object)) ?: @"unknown" : @"nil";
}

static BOOL NCCABI(id object, NSString *selector, const char *expected) {
    Method method = object ? class_getInstanceMethod(object_getClass(object), NSSelectorFromString(selector)) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    return actual && strcmp(actual, expected) == 0;
}

static id NCCObject(id object, NSString *selector) {
    if (!NCCABI(object, selector, "@16@0:8")) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(selector)); }
    @catch (__unused NSException *exception) { return nil; }
}

static NSString *NCCIdentity(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length] > 192) return @"";
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-:."];
    return [value rangeOfCharacterFromSet:allowed.invertedSet].location == NSNotFound ? [value copy] : @"";
}

static NSString *NCCString(id object, NSString *selector) {
    return NCCIdentity(NCCObject(object, selector));
}

static NSString *NCCUserID(id object) {
    NSString *identity = NCCString(object, @"userId");
    return identity.length ? identity : NCCString(object, @"userid");
}

static NSString *NCCCardLinkNoteID(id card) {
    id link = NCCObject(card, @"link");
    if (![link isKindOfClass:NSString.class] || ![link length] || [link length] > 512) return @"";
    NSURLComponents *parts = [NSURLComponents componentsWithString:link];
    if (![parts.scheme.lowercaseString isEqual:@"xhsdiscover"] || ![parts.host.lowercaseString isEqual:@"item"] ||
        parts.user.length || parts.password.length || parts.port || parts.fragment.length ||
        ![parts.percentEncodedPath isEqual:parts.path] || ![parts.path hasPrefix:@"/discovery."]) return @"";
    NSString *note = [parts.path substringFromIndex:[@"/discovery." length]];
    NSCharacterSet *nonHex = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet;
    return note.length == 24 && [note rangeOfCharacterFromSet:nonHex].location == NSNotFound ? note.lowercaseString : @"";
}

static NSString *NCCAccount(void) {
    id session = NCCObject((id)NSClassFromString(@"XYSessionManager"), @"sharedManager");
    return NCCUserID(NCCObject(session, @"user"));
}

static BOOL NCCEnabled(void) {
    return XCARuntime.shared.analyzing &&
        [XCARuntime.shared.analysisScenario isEqualToString:@"manual_native_chain_capture"] &&
        UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
}

static void NCCBool(NSMutableDictionary *snapshot, id object, NSString *selector) {
    BOOL known = NCCABI(object, selector, "B16@0:8");
    snapshot[[selector stringByAppendingString:@"Known"]] = @(known);
    if (known) {
        @try { snapshot[selector] = @(((BOOL (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(selector))); }
        @catch (__unused NSException *exception) { snapshot[[selector stringByAppendingString:@"Known"]] = @NO; }
    }
}

// Only identity and relationship fields are read. No generic description,
// dictionary serialization, request data, authentication, or message content.
static NSDictionary *NCCShape(id object) {
    NSMutableDictionary *snapshot = [@{@"class":NCCClass(object), @"available":@(object != nil)} mutableCopy];
    if (!object) return snapshot;
    NSMutableDictionary *getterEncodings = [NSMutableDictionary dictionary];
    for (NSString *selector in @[@"userId", @"userid", @"ownerUserId", @"local_user_id", @"local_chat_user_id",
                                  @"commentId", @"noteId", @"chatId", @"baseChatId", @"chat_id", @"sender_id",
                                  @"receiver_id", @"uuid", @"local_message_id", @"message_id"]) {
        NSString *value = NCCString(object, selector);
        getterEncodings[selector] = NCCEncoding(object, selector);
        snapshot[[selector stringByAppendingString:@"GetterKnown"]] = @(NCCABI(object, selector, "@16@0:8"));
        if (value.length) snapshot[selector] = value;
    }
    for (NSString *selector in @[@"isGroup", @"isFollowed", @"followed", @"is_blocked", @"isNeedIntercept", @"ownerUserCorrect"]) {
        getterEncodings[selector] = NCCEncoding(object, selector);
        NCCBool(snapshot, object, selector);
    }
    for (NSString *selector in @[@"fstatus", @"follow_status"]) {
        getterEncodings[selector] = NCCEncoding(object, selector);
        id value = NCCObject(object, selector);
        snapshot[[selector stringByAppendingString:@"GetterKnown"]] = @(NCCABI(object, selector, "@16@0:8"));
        if ([value isKindOfClass:NSString.class] && [value length] <= 48) {
            NSSet *states = [NSSet setWithArray:@[@"none", @"follows", @"followed", @"friend", @"friends",
                                                  @"mutual", @"fans", @"not_follow", @"following", @"0", @"1", @"2", @"3"]];
            snapshot[selector] = [states containsObject:value] ? value : @"unrecognized";
        } else if (value) {
            NSMutableDictionary *status = [@{@"class":NCCClass(value)} mutableCopy];
            for (NSString *getter in @[@"notFollowing", @"following", @"isNotFollowing", @"isFollowing"]) NCCBool(status, value, getter);
            snapshot[[selector stringByAppendingString:@"State"]] = status.copy;
        }
    }
    snapshot[@"getterEncodings"] = getterEncodings.copy;
    return snapshot;
}

static NSDictionary *NCCArgumentShape(id object) {
    NSMutableDictionary *shape = [@{@"class":NCCClass(object), @"available":@(object != nil)} mutableCopy];
    if ([object isKindOfClass:NSString.class]) {
        shape[@"stringLength"] = @([object length]);
        NSString *tag = NCCIdentity(object);
        if (tag.length) shape[@"tag"] = tag;
        if ([object length] <= 192 && [object rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location == NSNotFound)
            shape[@"value"] = [object copy];
    } else if ([object isKindOfClass:NSNumber.class] && isfinite([object doubleValue])) {
        shape[@"number"] = object;
    }
    return shape;
}

static NSString *NCCEncoding(id object, NSString *selector) {
    Method method = object ? class_getInstanceMethod(object_getClass(object), NSSelectorFromString(selector)) : NULL;
    const char *encoding = method ? method_getTypeEncoding(method) : NULL;
    return encoding ? [NSString stringWithUTF8String:encoding] : @"missing";
}

static NSDictionary *NCCMethodCatalog(id object, NSArray<NSString *> *selectors) {
    NSMutableDictionary *catalog = [NSMutableDictionary dictionary];
    for (NSString *selector in selectors) catalog[selector] = NCCEncoding(object, selector);
    return catalog.copy;
}

static BOOL NCCBoundContext(NSDictionary *context) {
    return NCCIdentity(context[@"targetUserID"]).length && NCCIdentity(context[@"commentID"]).length &&
        NCCIdentity(context[@"noteID"]).length;
}

static NSDictionary *NCCArguments(NSDictionary *arguments) {
    NSMutableDictionary *safe = [NSMutableDictionary dictionary];
    for (NSString *role in @[@"parentSource", @"scene", @"subScene", @"interactionType", @"modules", @"source", @"withCurrent"]) {
        if (!arguments[role]) continue;
        id argument = arguments[role];
        NSMutableDictionary *shape = [NCCArgumentShape(argument) mutableCopy];
        if ([argument isKindOfClass:NSDictionary.class]) {
            NSMutableDictionary *fields = [NSMutableDictionary dictionary];
            for (NSString *field in @[@"parentSource", @"scene", @"subScene", @"source", @"interactionType",
                @"modules", @"page", @"pageSource", @"sourceType"]) {
                id value = argument[field];
                if ([value isKindOfClass:NSString.class] || [value isKindOfClass:NSNumber.class] || value == NSNull.null)
                    fields[field] = NCCArgumentShape(value);
            }
            shape[@"roleFields"] = fields.copy;
            shape[@"dictionaryCount"] = @([argument count]);
            shape[@"unlistedFieldsRecorded"] = @NO;
        }
        safe[role] = shape.copy;
    }
    return safe.copy;
}

static NSDictionary *NCCFollowServiceShape(id interactor) {
    id service = NCCObject(interactor, @"userService");
    id analytics = NCCObject(interactor, @"analyticsComponent");
    return @{@"interactorClass":NCCClass(interactor),
        @"userServiceGetterEncoding":NCCEncoding(interactor, @"userService"),
        @"userServiceClass":NCCClass(service), @"userServiceAvailable":@(service != nil),
        @"analyticsComponentGetterEncoding":NCCEncoding(interactor, @"analyticsComponent"),
        @"analyticsComponentClass":NCCClass(analytics),
        @"interactorMethods":NCCMethodCatalog(interactor, @[@"initWithAnalyticsComponent:", @"followWithId:",
            @"followWithId:scene:subScene:parentSource:", @"followAPIWithId:parentSource:",
            @"followAPIWithId:scene:subScene:parentSource:", @"changeStatusForUserWithId:parentSource:withCurrent:",
            @"changeStatusForUserWithIdV2:parentSource:scene:subScene:withCurrent:",
            @"changeFollowStatusForUser:parentSource:interactionType:",
            @"changeFollowStatusForUser:parentSource:scene:subScene:interactionType:",
            @"changeFollowStatusForUser:parentSource:interactionType:modules:source:",
            @"changeFollowStatusForUser:parentSource:scene:subScene:interactionType:modules:source:"]),
        @"userServiceClassMethods":NCCMethodCatalog((id)object_getClass(service), @[@"shared", @"sharedManager"])};
}

static NSDictionary *NCCReturnShape(id result) {
    if (![result isKindOfClass:NSDictionary.class]) return NCCShape(result);
    NSMutableDictionary *shape = [@{@"class":NCCClass(result), @"available":@YES,
        @"count":@([result count]), @"dictionaryKeysRecorded":@NO} mutableCopy];
    NSMutableArray *messages = [NSMutableArray array];
    NSUInteger scanned = 0;
    for (id key in result) {
        if (++scanned > 16) break;
        id object = result[key];
        if ([NCCClass(object) isEqual:@"XYPMMessageMessageModel"]) [messages addObject:NCCShape(object)];
        if (messages.count >= 4) break;
    }
    shape[@"nativeMessages"] = messages.copy;
    return shape;
}

static NSString *NCCSnapshotKey(NSDictionary *snapshot) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:snapshot options:NSJSONWritingSortedKeys error:nil];
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : @"unavailable";
}

@interface XCANativeCapture ()
@property(nonatomic, copy) NSDictionary *context;
@property(nonatomic, copy) NSDictionary *lastContext;
@property(nonatomic, copy) NSArray<NSDictionary *> *candidateFacts;
@property(nonatomic, strong) NSMutableDictionary *hooks;
@property(nonatomic, strong) NSMutableDictionary *latest;
@property(nonatomic, strong) NSMutableDictionary *counts;
@property(nonatomic, strong) NSMutableSet *eventKeys;
@property(nonatomic) BOOL installed;
@property(nonatomic) BOOL observing;
@property(nonatomic) NSUInteger pendingConstructors;
- (nullable NSDictionary *)captureContext;
- (nullable NSDictionary *)contextForObservedUserID:(nullable id)userID;
- (nullable NSDictionary *)contextForObservedUserID:(nullable id)userID capturedContext:(nullable NSDictionary *)context;
- (void)observeLookupUserID:(id)userID result:(nullable id)result source:(NSString *)source
    isUser:(BOOL)isUser context:(NSDictionary *)context;
- (void)observeObject:(id)object role:(NSString *)role context:(NSDictionary *)context;
- (void)observeMappedComment:(id)comment interaction:(id)interaction source:(NSString *)source context:(NSDictionary *)context;
- (nullable NSDictionary *)captureExplicitFollow:(id)interactor userID:(id)userID selector:(SEL)selector
    arguments:(NSDictionary *)arguments;
- (void)observeExplicitFollowResult:(id)result callSnapshot:(NSDictionary *)snapshot;
- (nullable NSDictionary *)captureChatUserConstructor:(SEL)selector input:(id)input;
- (void)observeChatUserConstructorResult:(id)result callSnapshot:(NSDictionary *)snapshot;
@end

static NSDictionary *NCCCaptureContextForUser(id userID) {
    @try { return [XCANativeCapture.shared contextForObservedUserID:userID]; }
    @catch (__unused NSException *exception) { return nil; }
}

static id NCCFollow(id self, SEL selector, id userID) {
    NSDictionary *snapshot = nil;
    @try { snapshot = [XCANativeCapture.shared captureExplicitFollow:self userID:userID selector:selector arguments:@{}]; }
    @catch (__unused NSException *exception) { }
    id result = gNCCFollow(self, selector, userID);
    @try {
        [XCANativeCapture.shared observeExplicitFollowResult:result callSnapshot:snapshot];
    } @catch (__unused NSException *exception) { }
    return result;
}

static id NCCFollowScene(id self, SEL selector, id userID, id scene, id subScene, id parentSource) {
    NSDictionary *snapshot = nil;
    @try { snapshot = [XCANativeCapture.shared captureExplicitFollow:self userID:userID selector:selector
        arguments:@{@"scene":scene ?: NSNull.null, @"subScene":subScene ?: NSNull.null,
                    @"parentSource":parentSource ?: NSNull.null}]; }
    @catch (__unused NSException *exception) { }
    id result = gNCCFollowScene(self, selector, userID, scene, subScene, parentSource);
    @try {
        [XCANativeCapture.shared observeExplicitFollowResult:result callSnapshot:snapshot];
    } @catch (__unused NSException *exception) { }
    return result;
}

static id NCCFollowAPI(id self, SEL selector, id userID, id parentSource) {
    NSDictionary *snapshot = nil;
    @try { snapshot = [XCANativeCapture.shared captureExplicitFollow:self userID:userID selector:selector
        arguments:@{@"parentSource":parentSource ?: NSNull.null}]; }
    @catch (__unused NSException *exception) { }
    id result = gNCCFollowAPI(self, selector, userID, parentSource);
    @try { [XCANativeCapture.shared observeExplicitFollowResult:result callSnapshot:snapshot]; }
    @catch (__unused NSException *exception) { }
    return result;
}

static id NCCFollowAPIScene(id self, SEL selector, id userID, id scene, id subScene, id parentSource) {
    NSDictionary *snapshot = nil;
    @try { snapshot = [XCANativeCapture.shared captureExplicitFollow:self userID:userID selector:selector
        arguments:@{@"scene":scene ?: NSNull.null, @"subScene":subScene ?: NSNull.null,
                    @"parentSource":parentSource ?: NSNull.null}]; }
    @catch (__unused NSException *exception) { }
    id result = gNCCFollowAPIScene(self, selector, userID, scene, subScene, parentSource);
    @try { [XCANativeCapture.shared observeExplicitFollowResult:result callSnapshot:snapshot]; }
    @catch (__unused NSException *exception) { }
    return result;
}

static id NCCChangeStatus(id self, SEL selector, id userID, id parentSource, BOOL current) {
    NSDictionary *snapshot = nil;
    @try { snapshot = [XCANativeCapture.shared captureExplicitFollow:self userID:userID selector:selector
        arguments:@{@"parentSource":parentSource ?: NSNull.null, @"withCurrent":@(current)}]; }
    @catch (__unused NSException *exception) { }
    id result = gNCCChangeStatus(self, selector, userID, parentSource, current);
    @try { [XCANativeCapture.shared observeExplicitFollowResult:result callSnapshot:snapshot]; }
    @catch (__unused NSException *exception) { }
    return result;
}

static id NCCChangeStatusV2(id self, SEL selector, id userID, id parentSource, id scene, id subScene, BOOL current) {
    NSDictionary *snapshot = nil;
    @try { snapshot = [XCANativeCapture.shared captureExplicitFollow:self userID:userID selector:selector
        arguments:@{@"parentSource":parentSource ?: NSNull.null, @"scene":scene ?: NSNull.null,
            @"subScene":subScene ?: NSNull.null, @"withCurrent":@(current)}]; }
    @catch (__unused NSException *exception) { }
    id result = gNCCChangeStatusV2(self, selector, userID, parentSource, scene, subScene, current);
    @try { [XCANativeCapture.shared observeExplicitFollowResult:result callSnapshot:snapshot]; }
    @catch (__unused NSException *exception) { }
    return result;
}

#define NCC_CHAT_USER_INIT(Name, Original) \
static id Name(id self __attribute__((ns_consumed)), SEL selector, id input) __attribute__((ns_returns_retained)); \
static id Name(id self __attribute__((ns_consumed)), SEL selector, id input) { \
    NSDictionary *snapshot = nil; \
    @try { snapshot = [XCANativeCapture.shared captureChatUserConstructor:selector input:input]; } \
    @catch (__unused NSException *exception) { } \
    id result = Original(self, selector, input); \
    @try { [XCANativeCapture.shared observeChatUserConstructorResult:result callSnapshot:snapshot]; } \
    @catch (__unused NSException *exception) { } \
    return result; \
}
NCC_CHAT_USER_INIT(NCCChatUserInitModel, gNCCChatUserInitModel)
NCC_CHAT_USER_INIT(NCCChatUserInitChat, gNCCChatUserInitChat)
NCC_CHAT_USER_INIT(NCCChatUserInitUser, gNCCChatUserInitUser)
NCC_CHAT_USER_INIT(NCCChatUserInitBridge, gNCCChatUserInitBridge)
#undef NCC_CHAT_USER_INIT

static id NCCUserLookup(id self, SEL selector, id userID) {
    NSDictionary *context = NCCCaptureContextForUser(userID);
    id result = gNCCUserLookup(self, selector, userID);
    @try {
        if (context) [XCANativeCapture.shared observeLookupUserID:userID result:result
            source:@"XYPMUserDataManager.userWithId:" isUser:YES context:context];
    } @catch (__unused NSException *exception) { }
    return result;
}

static id NCCChatLookup(id self, SEL selector, id userID) {
    NSDictionary *context = NCCCaptureContextForUser(userID);
    id result = gNCCChatLookup(self, selector, userID);
    @try {
        if (context) [XCANativeCapture.shared observeLookupUserID:userID result:result
            source:@"XYPMMessageDataBaseManager.chatWithChatUserId:" isUser:NO context:context];
    } @catch (__unused NSException *exception) { }
    return result;
}

static BOOL NCCInstall(Class cls, NSString *selectorName, const char *expected, IMP replacement, IMP *original,
                       NSString *name, NSMutableDictionary *hooks) {
    SEL selector = NSSelectorFromString(selectorName);
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    hooks[[name stringByAppendingString:@".ABI"]] = actual ? [NSString stringWithUTF8String:actual] : @"missing";
    if (!actual || strcmp(actual, expected) != 0) { hooks[name] = @NO; return NO; }
    class_addMethod(cls, selector, method_getImplementation(method), actual);
    method = class_getInstanceMethod(cls, selector);
    IMP current = method_getImplementation(method);
    if (current != replacement) {
        typedef void (*NCCCooperativeHook)(Class, SEL, IMP, IMP *);
        NCCCooperativeHook hook = (NCCCooperativeHook)dlsym(RTLD_DEFAULT, "MSHookMessageEx");
        if (hook) hook(cls, selector, replacement, original);
        else { *original = current; method_setImplementation(method, replacement); }
    }
    hooks[name] = @YES;
    return YES;
}

@implementation XCANativeCapture

+ (instancetype)shared {
    static XCANativeCapture *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [self new]; });
    return instance;
}

- (instancetype)init {
    if ((self = [super init])) {
        _context = @{}; _lastContext = @{}; _candidateFacts = @[];
        _hooks = [NSMutableDictionary dictionary]; _latest = [NSMutableDictionary dictionary];
        _counts = [NSMutableDictionary dictionary]; _eventKeys = [NSMutableSet set];
    }
    return self;
}

- (void)install {
    if (self.installed) return;
    self.installed = YES;
    NCCInstall(NSClassFromString(@"XYUserFollowInteractor"), @"followWithId:", "@24@0:8@16",
        (IMP)NCCFollow, (IMP *)&gNCCFollow, @"XYUserFollowInteractor.followWithId:", self.hooks);
    NCCInstall(NSClassFromString(@"XYUserFollowInteractor"), @"followWithId:scene:subScene:parentSource:",
        "@48@0:8@16@24@32@40", (IMP)NCCFollowScene, (IMP *)&gNCCFollowScene,
        @"XYUserFollowInteractor.followWithId:scene:subScene:parentSource:", self.hooks);
    NCCInstall(NSClassFromString(@"XYUserFollowInteractor"), @"followAPIWithId:parentSource:", "@32@0:8@16@24",
        (IMP)NCCFollowAPI, (IMP *)&gNCCFollowAPI, @"XYUserFollowInteractor.followAPIWithId:parentSource:", self.hooks);
    NCCInstall(NSClassFromString(@"XYUserFollowInteractor"), @"followAPIWithId:scene:subScene:parentSource:",
        "@48@0:8@16@24@32@40", (IMP)NCCFollowAPIScene, (IMP *)&gNCCFollowAPIScene,
        @"XYUserFollowInteractor.followAPIWithId:scene:subScene:parentSource:", self.hooks);
    NCCInstall(NSClassFromString(@"XYUserFollowInteractor"), @"changeStatusForUserWithId:parentSource:withCurrent:",
        "@36@0:8@16@24B32", (IMP)NCCChangeStatus, (IMP *)&gNCCChangeStatus,
        @"XYUserFollowInteractor.changeStatusForUserWithId:parentSource:withCurrent:", self.hooks);
    NCCInstall(NSClassFromString(@"XYUserFollowInteractor"), @"changeStatusForUserWithIdV2:parentSource:scene:subScene:withCurrent:",
        "@52@0:8@16@24@32@40B48", (IMP)NCCChangeStatusV2, (IMP *)&gNCCChangeStatusV2,
        @"XYUserFollowInteractor.changeStatusForUserWithIdV2:parentSource:scene:subScene:withCurrent:", self.hooks);
    NCCInstall(object_getClass(NSClassFromString(@"XYPMUserDataManager")), @"userWithId:", "@24@0:8@16",
        (IMP)NCCUserLookup, (IMP *)&gNCCUserLookup, @"XYPMUserDataManager.userWithId:", self.hooks);
    NCCInstall(object_getClass(NSClassFromString(@"XYPMMessageDataBaseManager")), @"chatWithChatUserId:",
        "@24@0:8@16", (IMP)NCCChatLookup, (IMP *)&gNCCChatLookup,
        @"XYPMMessageDataBaseManager.chatWithChatUserId:", self.hooks);
    Class wrapper = NSClassFromString(@"XYPMMessageChatUserModel");
    NCCInstall(wrapper, @"initWithModel:", "@24@0:8@16", (IMP)NCCChatUserInitModel,
        (IMP *)&gNCCChatUserInitModel, @"XYPMMessageChatUserModel.initWithModel:", self.hooks);
    NCCInstall(wrapper, @"initWithChatModel:", "@24@0:8@16", (IMP)NCCChatUserInitChat,
        (IMP *)&gNCCChatUserInitChat, @"XYPMMessageChatUserModel.initWithChatModel:", self.hooks);
    NCCInstall(wrapper, @"initWithUserModel:", "@24@0:8@16", (IMP)NCCChatUserInitUser,
        (IMP *)&gNCCChatUserInitUser, @"XYPMMessageChatUserModel.initWithUserModel:", self.hooks);
    NCCInstall(wrapper, @"initWithBridgeUserModel:", "@24@0:8@16", (IMP)NCCChatUserInitBridge,
        (IMP *)&gNCCChatUserInitBridge, @"XYPMMessageChatUserModel.initWithBridgeUserModel:", self.hooks);
}

- (void)resetForRun:(NSDictionary *)context {
    @synchronized (self) {
        self.lastContext = context ? [context copy] : self.context;
        self.context = [context copy] ?: @{};
        if (context) self.candidateFacts = @[];
    }
    if (!context) return;
    [self.latest removeAllObjects]; [self.counts removeAllObjects]; [self.eventKeys removeAllObjects];
}

- (void)updateCandidateFacts:(NSArray<NSDictionary *> *)facts {
    if (!NSThread.isMainThread || !NCCEnabled()) return;
    NSDictionary *context = [self captureContext];
    if (!context) return;
    NSMutableArray *safe = [NSMutableArray array];
    NSMutableSet *identities = [NSMutableSet set];
    double now = NSDate.date.timeIntervalSince1970;
    for (id value in facts) {
        if (![value isKindOfClass:NSDictionary.class]) continue;
        NSDictionary *fact = value;
        if ((fact[@"runID"] && ![fact[@"runID"] isEqual:context[@"runID"]]) ||
            (fact[@"accountID"] && ![fact[@"accountID"] isEqual:context[@"accountID"]])) continue;
        NSString *user = NCCIdentity(fact[@"userID"] ?: fact[@"targetUserID"]);
        NSString *comment = NCCIdentity(fact[@"commentID"]);
        NSString *note = NCCIdentity(fact[@"noteID"]);
        BOOL complete = user.length && comment.length && note.length;
        if (!XCANativeCandidateEligible([fact[@"classification"] isEqual:@"eligible"], complete,
            [user isEqual:context[@"accountID"]], [fact[@"timestamp"] doubleValue],
            [context[@"runStart"] doubleValue], now) ||
            (fact[@"freshForRun"] && ![fact[@"freshForRun"] boolValue])) continue;
        NSString *key = [NSString stringWithFormat:@"%@/%@/%@", user, comment, note];
        if ([identities containsObject:key]) continue;
        [identities addObject:key];
        [safe addObject:@{@"userID":user, @"commentID":comment, @"noteID":note,
            @"timestamp":fact[@"timestamp"] ?: @0, @"classification":@"eligible", @"freshForRun":@YES}];
        if (safe.count >= 128) break;
    }
    @synchronized (self) {
        if ([context[@"runID"] isEqual:self.context[@"runID"]] &&
            [context[@"accountID"] isEqual:self.context[@"accountID"]]) self.candidateFacts = safe.copy;
    }
}

- (void)updateContext:(NSDictionary *)context {
    @synchronized (self) {
        if (![context[@"runID"] isEqual:self.context[@"runID"]] ||
            ![context[@"accountID"] isEqual:self.context[@"accountID"]]) return;
        self.context = [context copy];
        self.lastContext = self.context;
    }
}

- (NSDictionary *)diagnostics {
    NSDictionary *context = nil;
    NSDictionary *lastContext = nil;
    NSArray *facts = nil;
    @synchronized (self) { context = self.context; lastContext = self.lastContext; facts = self.candidateFacts; }
    return @{@"hooks":self.hooks.copy, @"context":context ?: @{}, @"lastContext":lastContext ?: @{}, @"counts":self.counts.copy,
             @"latest":self.latest.copy, @"boundedEventCount":@(self.eventKeys.count),
             @"candidateFacts":facts ?: @[], @"candidateFactCount":@(facts.count),
             @"passiveObservation":@YES, @"actionInvocationByObserver":@NO, @"subscriptionByObserver":@NO};
}

- (NSDictionary *)captureContext {
    if (!NCCEnabled()) return nil;
    NSDictionary *context = nil;
    NSArray *facts = nil;
    @synchronized (self) { context = self.context; facts = self.candidateFacts; }
    if (!NCCIdentity(context[@"runID"]).length || !NCCIdentity(context[@"accountID"]).length ||
        [context[@"runStart"] doubleValue] <= 0) return nil;
    if (![context[@"accountID"] isEqual:NCCAccount()]) return nil;
    NSMutableDictionary *captured = [context mutableCopy];
    captured[@"capturedAt"] = @(NSDate.date.timeIntervalSince1970);
    captured[@"targetBoundAtCall"] = @(NCCBoundContext(context));
    captured[@"candidateFactsAtCall"] = facts ?: @[];
    return captured.copy;
}

- (NSDictionary *)contextForObservedUserID:(id)userID {
    return [self contextForObservedUserID:userID capturedContext:[self captureContext]];
}

- (NSDictionary *)contextForObservedUserID:(id)userID capturedContext:(NSDictionary *)context {
    if (!context) return nil;
    NSString *identity = NCCIdentity(userID);
    NSMutableArray *candidates = [NSMutableArray array];
    for (NSDictionary *fact in context[@"candidateFactsAtCall"] ?: @[]) {
        if ([fact[@"userID"] isEqual:identity]) [candidates addObject:fact];
    }
    if (!XCANativeCandidateScopeAllowed(YES, YES, YES, identity.length > 0,
        [identity isEqual:context[@"accountID"]], candidates.count)) return nil;
    BOOL boundAtCall = [context[@"targetBoundAtCall"] boolValue];
    BOOL exactBoundTriple = NO;
    for (NSDictionary *fact in candidates) {
        if ([fact[@"commentID"] isEqual:context[@"commentID"]] &&
            [fact[@"noteID"] isEqual:context[@"noteID"]]) exactBoundTriple = YES;
    }
    BOOL targetMatched = XCANativeCandidateTargetMatched(boundAtCall, exactBoundTriple,
        [identity isEqual:context[@"targetUserID"]]);
    NSMutableDictionary *scoped = context.mutableCopy;
    scoped[@"observedUserID"] = identity;
    scoped[@"candidateTriples"] = candidates.copy;
    scoped[@"candidateCount"] = @(candidates.count);
    scoped[@"targetMatched"] = @(targetMatched);
    scoped[@"associationLevel"] = targetMatched ? @"bound_target" :
        (candidates.count == 1 ? @"candidate_user_unique" : @"candidate_user_ambiguous");
    return scoped.copy;
}

- (NSDictionary *)captureContextForHostCall {
    @try { return [self captureContext]; }
    @catch (__unused NSException *exception) { return nil; }
}

- (BOOL)contextCurrent:(NSDictionary *)captured {
    if (!NSThread.isMainThread || !NCCEnabled()) return NO;
    NSDictionary *current = nil;
    @synchronized (self) { current = self.context; }
    NSDictionary *runtime = XCARuntime.shared.diagnostics;
    return [captured[@"runID"] isEqual:current[@"runID"]] &&
        [captured[@"accountID"] isEqual:current[@"accountID"]] &&
        [captured[@"runID"] isEqual:runtime[@"runID"]] &&
        [captured[@"accountID"] isEqual:NCCAccount()] &&
        [captured[@"capturedAt"] doubleValue] >= [runtime[@"runStart"] doubleValue] &&
        [captured[@"runStart"] doubleValue] == [runtime[@"runStart"] doubleValue];
}

- (void)event:(NSString *)name detail:(NSDictionary *)detail context:(NSDictionary *)context key:(NSString *)key {
    if (![self contextCurrent:context] || self.eventKeys.count >= 512 || [self.eventKeys containsObject:key]) return;
    [self.eventKeys addObject:key];
    self.counts[name] = @([self.counts[name] unsignedIntegerValue] + 1);
    NSMutableDictionary *safe = [detail mutableCopy];
    for (NSString *field in @[@"runID", @"accountID", @"targetUserID", @"commentID", @"noteID", @"capturedAt"]) {
        safe[field] = context[field] ?: @"";
    }
    for (NSString *field in @[@"observedUserID", @"targetBoundAtCall", @"targetMatched", @"associationLevel",
        @"candidateTriples", @"candidateCount"]) {
        if (context[field]) safe[field] = context[field];
    }
    safe[@"scenario"] = @"manual_native_chain_capture"; safe[@"pluginVersion"] = XCAPluginVersion;
    safe[@"passiveObservation"] = @YES; safe[@"pluginInitiatedRequest"] = @NO;
    safe[@"subscriptionByObserver"] = @NO; safe[@"actionInvocationByObserver"] = @NO;
    self.latest[name] = safe.copy;
    [XCAStore.shared appendEvent:name detail:safe];
}

- (NSDictionary *)captureExplicitFollow:(id)interactor userID:(id)userID selector:(SEL)selector
    arguments:(NSDictionary *)arguments {
    @try {
    if (!NSThread.isMainThread || self.observing) return nil;
    NSString *identity = NCCIdentity(userID);
    NSDictionary *context = [self contextForObservedUserID:identity];
    if (!context) return nil;
    NSMutableDictionary *snapshot = [@{ @"context":context, @"source":NSStringFromSelector(selector) ?: @"",
        @"calledUserID":identity, @"arguments":NCCArguments(arguments),
        @"selectorEncoding":NCCEncoding(interactor, NSStringFromSelector(selector)),
        @"argumentSelectors":NCCMethodCatalog(interactor, @[@"followWithId:", @"followWithId:scene:subScene:parentSource:",
            @"followAPIWithId:parentSource:", @"followAPIWithId:scene:subScene:parentSource:"]),
        @"service":NCCFollowServiceShape(interactor) } mutableCopy];
    snapshot[@"capturedAt"] = context[@"capturedAt"] ?: @0;
    return snapshot.copy;
    } @catch (__unused NSException *exception) { return nil; }
}

- (void)observeExplicitFollowResult:(id)result callSnapshot:(NSDictionary *)snapshot {
    @try {
    if (!snapshot) return;
    NSDictionary *context = snapshot[@"context"];
    if (![self contextCurrent:context]) return;
    NSDictionary *detail = @{ @"source":snapshot[@"source"] ?: @"", @"calledUserID":snapshot[@"calledUserID"] ?: @"",
        @"targetMatched":context[@"targetMatched"] ?: @NO, @"profileToggle":snapshot[@"profileCall"] ?: @NO,
        @"arguments":snapshot[@"arguments"] ?: @{}, @"service":snapshot[@"service"] ?: @{},
        @"selector":snapshot[@"source"] ?: @"", @"selectorEncoding":snapshot[@"selectorEncoding"] ?: @"missing",
        @"explicitFollowEntry":@([snapshot[@"source"] hasPrefix:@"followWithId:"] ||
            [snapshot[@"source"] hasPrefix:@"followAPIWithId:"]),
        @"toggleEntry":@([snapshot[@"source"] hasPrefix:@"changeStatusForUserWithId"] ||
            [snapshot[@"profileCall"] boolValue]),
        @"profileUserBefore":snapshot[@"profileUserBefore"] ?: @{}, @"originUserBefore":snapshot[@"originUserBefore"] ?: @{},
        @"returnedClass":NCCClass(result), @"returnedShape":NCCReturnShape(result),
        @"returnedObjectIsFollowSuccessEvidence":@NO, @"beforeHostCall":@YES };
    NSString *key = [NSString stringWithFormat:@"profile/%@/%@/%@", snapshot[@"source"], snapshot[@"calledUserID"],
        NCCSnapshotKey(detail)];
    NSString *kind = [snapshot[@"profileCall"] boolValue] ? @"native_profile_follow_context_observed" : @"native_explicit_follow_call_observed";
    [self event:kind detail:detail context:context key:key];
    } @catch (__unused NSException *exception) { }
}

- (NSDictionary *)captureProfileFollowCallForInteractor:(id)interactor user:(id)user selector:(SEL)selector
    arguments:(NSDictionary *)arguments {
    @try {
    if (!NSThread.isMainThread || self.observing) return nil;
    NSString *userID = NCCUserID(user);
    if (!userID.length) userID = NCCIdentity(user);
    NSDictionary *base = [self captureExplicitFollow:interactor userID:userID selector:selector arguments:arguments];
    if (!base) return nil;
    NSMutableDictionary *snapshot = base.mutableCopy;
    snapshot[@"profileUserBefore"] = NCCShape(user);
    snapshot[@"originUserBefore"] = NCCShape(NCCObject(user, @"originUser"));
    snapshot[@"profileCall"] = @YES;
    snapshot[@"selectorEncoding"] = NCCEncoding(interactor, NSStringFromSelector(selector));
    return snapshot.copy;
    } @catch (__unused NSException *exception) { return nil; }
}

- (void)observeProfileFollowResult:(id)result callSnapshot:(NSDictionary *)snapshot {
    @try { [self observeExplicitFollowResult:result callSnapshot:snapshot]; }
    @catch (__unused NSException *exception) { }
}

- (NSDictionary *)captureSendCallForService:(id)service selector:(SEL)selector chatUserModel:(id)model
    card:(id)card reference:(id)reference text:(id)text {
    @try {
    if (!NSThread.isMainThread || self.observing) return nil;
    NSString *receiver = NCCUserID(model);
    NSDictionary *context = [self contextForObservedUserID:receiver];
    if (!context) return nil;
    NSString *cardCommentID = NCCString(card, @"commentId");
    NSString *cardNoteID = NCCString(card, @"noteId");
    NSString *linkNoteID = NCCCardLinkNoteID(card);
    NSMutableArray *cardCandidates = [NSMutableArray array];
    for (NSDictionary *fact in context[@"candidateTriples"] ?: @[]) {
        if ([fact[@"commentID"] isEqual:cardCommentID] &&
            (!cardNoteID.length || [fact[@"noteID"] isEqual:cardNoteID]) &&
            (!linkNoteID.length || [fact[@"noteID"] isEqual:linkNoteID])) [cardCandidates addObject:fact];
    }
    if (card && !cardCandidates.count) return nil;
    BOOL cardMatchesBound = [context[@"targetMatched"] boolValue] &&
        [cardCommentID isEqual:context[@"commentID"]] &&
        (!cardNoteID.length || [cardNoteID isEqual:context[@"noteID"]]) &&
        (!linkNoteID.length || [linkNoteID isEqual:context[@"noteID"]]);
    if (card && !cardMatchesBound && [context[@"targetMatched"] boolValue]) {
        NSMutableDictionary *accurate = context.mutableCopy;
        accurate[@"targetMatched"] = @NO;
        accurate[@"associationLevel"] = cardCandidates.count == 1 ? @"candidate_card_comment" : @"candidate_card_ambiguous";
        context = accurate.copy;
    }
    NSMutableDictionary *snapshot = [@{ @"context":context, @"source":NSStringFromSelector(selector) ?: @"",
        @"receiverID":receiver, @"serviceClass":NCCClass(service), @"serviceShape":NCCShape(service),
        @"chatUserShape":NCCShape(model), @"cardShape":NCCShape(card), @"referenceShape":NCCShape(reference),
        @"cardProvided":@(card != nil), @"cardNoteIDKnown":@(cardNoteID.length > 0),
        @"linkNoteID":linkNoteID, @"cardLinkNoteIDKnown":@(linkNoteID.length > 0),
        @"cardCommentMatchesTarget":@(card && cardMatchesBound),
        @"cardMatchesCandidateComment":@(card && cardCandidates.count > 0),
        @"cardCandidateTriples":cardCandidates.copy,
        @"cardNativeNoteMatchesCandidate":@(card && cardNoteID.length && cardCandidates.count > 0),
        @"cardLinkNoteMatchesCandidate":@(card && linkNoteID.length && cardCandidates.count > 0),
        @"chatUserConstructors":NCCMethodCatalog(model, @[@"initWithModel:", @"initWithChatModel:", @"initWithUserModel:", @"initWithBridgeUserModel:"]),
        @"textLength":@([text isKindOfClass:NSString.class] ? [text length] : 0),
        @"selectorEncoding":NCCEncoding(service, NSStringFromSelector(selector)),
        @"sharedManagerEncoding":NCCEncoding((id)object_getClass(service), @"sharedManager"),
        @"serviceMethods":NCCMethodCatalog(service, @[@"sendTextMessageWithText:chatUserModel:",
            @"sendTextMessageWithText:chatUserModel:referenceMessage:", @"sendNoteCommentWithComment:text:baseChatModel:",
            @"sendAttachmenetNoteCommentWithComment:text:baseChatModel:", @"messageModelWithNoteComment:baseChatModel:"]),
        @"capturedAt":context[@"capturedAt"] ?: @0 } mutableCopy];
    return snapshot.copy;
    } @catch (__unused NSException *exception) { return nil; }
}

- (void)observeSendResult:(id)result callSnapshot:(NSDictionary *)snapshot {
    @try {
    if (!snapshot || ![self contextCurrent:snapshot[@"context"]]) return;
    NSDictionary *context = snapshot[@"context"];
    NSDictionary *detail = @{ @"source":snapshot[@"source"] ?: @"", @"receiverID":snapshot[@"receiverID"] ?: @"",
        @"targetMatched":context[@"targetMatched"] ?: @NO, @"cardProvided":snapshot[@"cardProvided"] ?: @NO,
        @"cardNoteIDKnown":snapshot[@"cardNoteIDKnown"] ?: @NO, @"cardCommentMatchesTarget":snapshot[@"cardCommentMatchesTarget"] ?: @NO,
        @"cardMatchesCandidateComment":snapshot[@"cardMatchesCandidateComment"] ?: @NO,
        @"cardNativeNoteMatchesCandidate":snapshot[@"cardNativeNoteMatchesCandidate"] ?: @NO,
        @"cardLinkNoteMatchesCandidate":snapshot[@"cardLinkNoteMatchesCandidate"] ?: @NO,
        @"linkNoteID":snapshot[@"linkNoteID"] ?: @"", @"cardLinkNoteIDKnown":snapshot[@"cardLinkNoteIDKnown"] ?: @NO,
        @"cardCandidateTriples":snapshot[@"cardCandidateTriples"] ?: @[],
        @"serviceClass":snapshot[@"serviceClass"] ?: @"", @"serviceShape":snapshot[@"serviceShape"] ?: @{},
        @"selector":snapshot[@"source"] ?: @"", @"selectorEncoding":snapshot[@"selectorEncoding"] ?: @"missing",
        @"sharedManagerEncoding":snapshot[@"sharedManagerEncoding"] ?: @"missing",
        @"serviceMethods":snapshot[@"serviceMethods"] ?: @{},
        @"chatUserShape":snapshot[@"chatUserShape"] ?: @{}, @"cardShape":snapshot[@"cardShape"] ?: @{},
        @"chatUserConstructors":snapshot[@"chatUserConstructors"] ?: @{},
        @"referenceShape":snapshot[@"referenceShape"] ?: @{}, @"textLength":snapshot[@"textLength"] ?: @0,
        @"returnedClass":NCCClass(result), @"returnedShape":NCCReturnShape(result),
        @"returnedObjectIsSendSuccessEvidence":@NO };
    [self event:@"native_send_service_context_observed" detail:detail context:context
        key:[NSString stringWithFormat:@"send/%@/%@/%@", snapshot[@"source"], snapshot[@"receiverID"], NCCSnapshotKey(detail)]];
    } @catch (__unused NSException *exception) { }
}

- (NSDictionary *)captureChatUserConstructor:(SEL)selector input:(id)input {
    @try {
    if (!NSThread.isMainThread || self.observing) return nil;
    NSString *identity = NCCUserID(input);
    NSDictionary *context = identity.length ? [self contextForObservedUserID:identity] : [self captureContext];
    if (!context || ![context[@"candidateFactsAtCall"] count]) return nil;
    NSDictionary *inputShape = identity.length ? NCCShape(input) :
        @{@"class":NCCClass(input), @"available":@(input != nil), @"identityKnown":@NO};
    return @{ @"context":context, @"source":NSStringFromSelector(selector) ?: @"", @"input":inputShape,
        @"inputUserID":identity, @"inputIdentityKnown":@(identity.length > 0),
        @"inputClass":NCCClass(input),
        @"capturedAt":context[@"capturedAt"] ?: @0 };
    } @catch (__unused NSException *exception) { return nil; }
}

- (void)observeChatUserConstructorResult:(id)result callSnapshot:(NSDictionary *)snapshot {
    @try {
    if (!snapshot || !result || ![self contextCurrent:snapshot[@"context"]]) return;
    if (self.pendingConstructors >= 64) return;
    self.pendingConstructors++;
    // Native initializers can call one another before the outer object is ready.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.pendingConstructors) self.pendingConstructors--;
        @try {
            NSDictionary *captured = snapshot[@"context"];
            if (![self contextCurrent:captured]) return;
            NSString *returnedUserID = NCCUserID(result);
            NSDictionary *context = [self contextForObservedUserID:returnedUserID capturedContext:captured];
            if (!context) return;
            NSDictionary *shape = NCCShape(result);
            [self event:@"native_chat_user_constructor_observed" detail:@{ @"source":snapshot[@"source"] ?: @"",
                @"inputClass":snapshot[@"inputClass"] ?: @"", @"input":snapshot[@"input"] ?: @{}, @"result":shape,
                @"inputIdentityKnown":snapshot[@"inputIdentityKnown"] ?: @NO,
                @"inputUserMatchesResult":@([snapshot[@"inputIdentityKnown"] boolValue] &&
                    [snapshot[@"inputUserID"] isEqual:returnedUserID]),
                @"candidateScopedAfterOuterInitializerReturned":@YES,
                @"selector":snapshot[@"source"] ?: @"", @"selectorEncoding":NCCEncoding(result, snapshot[@"source"] ?: @""),
                @"resultUserMatchesObservedUser":@([NCCUserID(result) isEqual:context[@"observedUserID"]]),
                @"resultUserMatchesTarget":@([context[@"targetMatched"] boolValue] &&
                    [NCCUserID(result) isEqual:context[@"targetUserID"]]),
                @"snapshotAfterOuterInitializerReturned":@YES, @"returnedObjectIsSendSuccessEvidence":@NO } context:context
                key:[NSString stringWithFormat:@"chat-init/%@/%@", snapshot[@"source"], NCCSnapshotKey(shape)]];
        } @catch (__unused NSException *exception) { }
    });
    } @catch (__unused NSException *exception) { }
}

- (void)observeLookupUserID:(id)userID result:(id)result source:(NSString *)source isUser:(BOOL)isUser context:(NSDictionary *)context {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            @try { [self observeLookupUserID:userID result:result source:source isUser:isUser context:context]; }
            @catch (__unused NSException *exception) { }
        }); return;
    }
    if (self.observing || ![self contextCurrent:context]) return;
    self.observing = YES;
    @try {
        NSString *identity = NCCIdentity(userID);
        NSDictionary *scoped = [self contextForObservedUserID:identity capturedContext:context];
        if (!scoped) return;
        context = scoped;
        NSDictionary *shape = NCCShape(result);
        NSString *returnedUser = NCCUserID(result);
        NSString *owner = NCCString(result, @"ownerUserId");
        if (!owner.length) owner = NCCString(result, @"local_user_id");
        NSMutableDictionary *detail = [@{@"source":source, @"requestedUserID":identity,
            @"targetMatched":context[@"targetMatched"] ?: @NO,
            @"lookupArgumentClass":NCCClass(userID), @"result":shape,
            @"returnedUserMatchesObservedUser":@(returnedUser.length && [returnedUser isEqual:identity]),
            @"returnedUserMatchesTarget":@([context[@"targetMatched"] boolValue] &&
                returnedUser.length && [returnedUser isEqual:identity]),
            @"ownerAccountKnown":@(owner.length > 0), @"ownerMatchesCurrentAccount":@(owner.length && [owner isEqual:context[@"accountID"]]),
            @"returnedObjectIsActionSuccessEvidence":@NO} mutableCopy];
        if (!isUser && NCCABI(result, @"asUserModel", "@16@0:8")) {
            id wrapper = NCCObject(result, @"asUserModel");
            detail[@"asUserModel"] = NCCShape(wrapper);
            detail[@"asUserModelMatchesObservedUser"] = @([NCCUserID(wrapper) isEqual:identity]);
            detail[@"asUserModelMatchesTarget"] = @([context[@"targetMatched"] boolValue] &&
                [NCCUserID(wrapper) isEqual:identity]);
        }
        NSString *name = isUser ? @"native_user_cache_lookup_observed" : @"native_chat_cache_lookup_observed";
        NSString *key = [NSString stringWithFormat:@"lookup/%@/%@/%@", source, identity, NCCSnapshotKey(detail)];
        [self event:name detail:detail context:context key:key];
    } @finally { self.observing = NO; }
}

- (void)observeChatLookupForUserID:(NSString *)userID result:(id)result source:(NSString *)source {
    [self observeChatLookupForUserID:userID result:result source:source capturedContext:[self captureContextForHostCall]];
}

- (void)observeChatLookupForUserID:(NSString *)userID result:(id)result source:(NSString *)source capturedContext:(NSDictionary *)context {
    @try {
        if (context) [self observeLookupUserID:userID result:result source:source ?: @"chat_lookup" isUser:NO context:context];
    } @catch (__unused NSException *exception) { }
}

- (void)observeObject:(id)object role:(NSString *)role {
    @try {
        NSDictionary *context = [self contextForObservedUserID:NCCUserID(object)];
        if (context && object) [self observeObject:object role:role ?: @"" context:context];
    } @catch (__unused NSException *exception) { }
}

- (void)observeObject:(id)object role:(NSString *)role context:(NSDictionary *)context {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            @try { [self observeObject:object role:role context:context]; }
            @catch (__unused NSException *exception) { }
        }); return;
    }
    if (self.observing || ![self contextCurrent:context]) return;
    self.observing = YES;
    @try {
        NSString *identity = NCCUserID(object);
        if (!identity.length || ![identity isEqual:context[@"observedUserID"]]) return;
        NSDictionary *shape = NCCShape(object);
        NSString *key = [NSString stringWithFormat:@"object/%@/%@/%@", role, identity, NCCSnapshotKey(shape)];
        [self event:@"native_capture_object_observed" detail:@{@"role":role,
            @"targetMatched":context[@"targetMatched"] ?: @NO, @"object":shape}
            context:context key:key];
    } @finally { self.observing = NO; }
}

- (void)observeMappedComment:(id)comment interaction:(id)interaction source:(NSString *)source {
    @try {
        id user = NCCObject(comment, @"user");
        NSString *userID = NCCUserID(user);
        if (!userID.length) userID = NCCUserID(NCCObject(interaction, @"userInfo"));
        NSDictionary *context = [self contextForObservedUserID:userID];
        if (context) [self observeMappedComment:comment interaction:interaction source:source ?: @"" context:context];
    } @catch (__unused NSException *exception) { }
}

- (void)observeMappedComment:(id)comment interaction:(id)interaction source:(NSString *)source context:(NSDictionary *)context {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            @try { [self observeMappedComment:comment interaction:interaction source:source context:context]; }
            @catch (__unused NSException *exception) { }
        }); return;
    }
    if (self.observing || ![self contextCurrent:context]) return;
    self.observing = YES;
    @try {
        NSString *commentID = NCCString(comment, @"commentId");
        NSString *noteID = NCCString(comment, @"noteId");
        NSMutableArray *mappedCandidates = [NSMutableArray array];
        for (NSDictionary *fact in context[@"candidateTriples"] ?: @[]) {
            if ([fact[@"commentID"] isEqual:commentID] &&
                (!noteID.length || [fact[@"noteID"] isEqual:noteID])) [mappedCandidates addObject:fact];
        }
        if (!commentID.length || !mappedCandidates.count) return;
        BOOL boundMatch = [context[@"targetMatched"] boolValue] && [commentID isEqual:context[@"commentID"]] &&
            (!noteID.length || [noteID isEqual:context[@"noteID"]]);
        if (!boundMatch && [context[@"targetMatched"] boolValue]) {
            NSMutableDictionary *accurate = context.mutableCopy;
            accurate[@"targetMatched"] = @NO;
            accurate[@"associationLevel"] = @"candidate_mapped_comment";
            context = accurate.copy;
        }
        id user = NCCObject(comment, @"user");
        NSDictionary *detail = @{@"source":source, @"interactionClass":NCCClass(interaction), @"comment":NCCShape(comment),
            @"commentUser":NCCShape(user), @"mappedCandidateTriples":mappedCandidates.copy,
            @"mappedCommentMatchesTarget":@(boundMatch),
            @"mappedUserMatchesObservedUser":@([NCCUserID(user) isEqual:context[@"observedUserID"]]),
            @"mappedUserMatchesTarget":@(boundMatch && [NCCUserID(user) isEqual:context[@"targetUserID"]]),
            @"mappedCommentIsSendReadyEvidence":@NO};
        [self event:@"native_capture_mapped_comment_observed" detail:detail context:context
            key:[NSString stringWithFormat:@"mapped/%@/%@", source, commentID]];
    } @finally { self.observing = NO; }
}

@end
