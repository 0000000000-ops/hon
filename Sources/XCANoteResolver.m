#import "XCANoteResolver.h"
#import "XCARuntime.h"
#import "XCAStore.h"
#import "XCAVersion.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <string.h>
#import <pthread.h>

static id (*gNoteDetailRead)(id, SEL, id);
static id (*gNoteDetailAPI)(id, SEL, id);
typedef id (*XCANACardInitIMP)(id __attribute__((ns_consumed)), SEL, id, id) __attribute__((ns_returns_retained));
static XCANACardInitIMP gCommentCardInit;
typedef id (*XCANACardDefaultInitIMP)(id __attribute__((ns_consumed)), SEL) __attribute__((ns_returns_retained));
static XCANACardDefaultInitIMP gCommentCardDefaultInit;
static id (*gCommentCardSerialize)(id, SEL);
static _Thread_local unsigned int gCardInitDepth;
static pthread_mutex_t gCardObservationLock = PTHREAD_MUTEX_INITIALIZER;
static unsigned int gPendingCardObservations;

static BOOL XCANAReserveCardObservation(void) {
    pthread_mutex_lock(&gCardObservationLock);
    BOOL accepted = gPendingCardObservations < 64;
    if (accepted) ++gPendingCardObservations;
    pthread_mutex_unlock(&gCardObservationLock);
    return accepted;
}

static void XCANAReleaseCardObservation(void) {
    pthread_mutex_lock(&gCardObservationLock);
    --gPendingCardObservations;
    pthread_mutex_unlock(&gCardObservationLock);
}

static BOOL XCANAEnabled(void) {
    return XCARuntime.shared.analyzing &&
        (!XCARuntime.shared.lightweightIntakeEnabled || XCARuntime.shared.cardConstructionProbeActive) &&
        UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
}

static id XCANAObject(id object, NSString *name) {
    if (!object || !name.length) return nil;
    Method method = class_getInstanceMethod(object_getClass(object), NSSelectorFromString(name));
    const char *encoding = method ? method_getTypeEncoding(method) : NULL;
    if (!encoding || strcmp(encoding, "@16@0:8") != 0) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(name)); }
    @catch (__unused NSException *exception) { return nil; }
}

static NSString *XCANAString(id object, NSString *name) {
    id value = XCANAObject(object, name);
    return [value isKindOfClass:NSString.class] && [value length] <= 192 ? value : nil;
}

static NSString *XCANAUserID(id object) {
    return XCANAString(object, @"userId") ?: XCANAString(object, @"userid");
}

static NSString *XCANAAccount(void) {
    id session = XCANAObject((id)NSClassFromString(@"XYSessionManager"), @"sharedManager");
    return XCANAUserID(XCANAObject(session, @"user")) ?: @"";
}

static BOOL XCANAObservationCurrent(NSTimeInterval at, NSString *account) {
    if (!XCANAEnabled() || !account.length || ![account isEqualToString:XCANAAccount()]) return NO;
    NSTimeInterval start = [XCARuntime.shared.diagnostics[@"runStart"] doubleValue];
    return start > 0 && at >= start;
}

static void XCANACapture(BOOL *enabled, NSTimeInterval *at, NSString *__strong *account) {
    @try {
        *enabled = XCANAEnabled();
        if (*enabled) { *at = NSDate.date.timeIntervalSince1970; *account = XCANAAccount(); }
    } @catch (__unused NSException *exception) { *enabled = NO; }
}

static BOOL XCANAIsClass(id object, NSString *name) {
    Class cls = NSClassFromString(name);
    return object && cls && [object isKindOfClass:cls];
}

static NSDictionary *XCANACardCaptureContext(void) {
    @try {
        BOOL enabled = NO; NSTimeInterval at = 0; NSString *account = @"";
        XCANACapture(&enabled, &at, &account);
        NSString *run = XCARuntime.shared.diagnostics[@"runID"];
        if (!enabled || !account.length || !run.length) return nil;
        return @{@"capturedAt":@(at), @"accountID":account, @"runID":run,
            @"cardConstructionByProbe":@(XCARuntime.shared.cardConstructionProbeActive)};
    } @catch (__unused NSException *exception) { return nil; }
}

static BOOL XCANACardContextCurrent(NSDictionary *context) {
    return context && [context[@"runID"] isEqualToString:XCARuntime.shared.diagnostics[@"runID"]] &&
        XCANAObservationCurrent([context[@"capturedAt"] doubleValue], context[@"accountID"]);
}

static NSDictionary *XCANAURLShape(NSString *value) {
    if (value.length > 8192) return @{@"present":@YES, @"length":@(value.length), @"truncated":@YES};
    NSURLComponents *parts = [NSURLComponents componentsWithString:value];
    NSMutableDictionary *identityQuery = [NSMutableDictionary dictionary];
    for (NSURLQueryItem *item in parts.queryItems) {
        if ([@[@"noteId", @"note_id", @"commentId", @"comment_id", @"type"] containsObject:item.name] &&
            item.value.length <= 192) identityQuery[item.name] = item.value ?: @"";
    }
    return @{@"present":@(value.length > 0), @"length":@(value.length),
        @"scheme":parts.scheme ?: @"", @"host":parts.host ?: @"",
        @"path":parts.path.length <= 1024 ? (parts.path ?: @"") : @"",
        @"identityQuery":identityQuery.copy, @"otherQueryValuesRecorded":@NO};
}

static NSDictionary *XCANACardFieldValue(id value, NSString *field) {
    if (!value) return @{@"kind":@"nil", @"present":@NO};
    if ([value isKindOfClass:NSString.class]) {
        NSUInteger limit = [@[@"commentContent", @"realCommentContent", @"noteTitle"] containsObject:field] ? 4096 : 1024;
        if ([@[@"link", @"cover", @"commentImageUrl"] containsObject:field])
            return @{@"kind":@"url", @"value":XCANAURLShape(value)};
        return @{@"kind":@"string", @"value":[value length] <= limit ? value : [value substringToIndex:limit],
            @"length":@([value length]), @"truncated":@([value length] > limit)};
    }
    if ([value isKindOfClass:NSNumber.class]) return @{@"kind":@"number", @"value":value};
    if (XCANAIsClass(value, @"XYPHNoteComment")) return @{@"kind":@"native_comment",
        @"commentID":XCANAString(value, @"commentId") ?: @"", @"noteID":XCANAString(value, @"noteId") ?: @"",
        @"userID":XCANAUserID(XCANAObject(value, @"user")) ?: @"", @"class":NSStringFromClass([value class])};
    NSMutableDictionary *shape = [@{@"kind":@"object", @"class":NSStringFromClass([value class]), @"present":@YES} mutableCopy];
    if ([value isKindOfClass:NSArray.class] || [value isKindOfClass:NSDictionary.class]) shape[@"count"] = @([value count]);
    return shape.copy;
}

static NSDictionary *XCANACardFields(id card) {
    NSMutableDictionary *fields = [NSMutableDictionary dictionary];
    if (!XCANAIsClass(card, @"_TtC12XYMessageKit30ShareToMessageNoteCommentModel")) return fields.copy;
    for (NSString *field in @[@"commentId", @"noteId", @"noteType", @"messageTypeStr", @"commentVersion", @"channel",
        @"comment", @"commentContent", @"realCommentContent", @"noteTitle", @"nickname", @"link", @"cover",
        @"commentImageUrl", @"commentImageWidth", @"commentImageHeight", @"commentImages", @"commentVoiceInfo", @"commentHashTags"])
        fields[field] = XCANACardFieldValue(XCANAObject(card, field), field);
    return fields.copy;
}

static NSDictionary *XCANACardSerialization(id result) {
    if (![result isKindOfClass:NSString.class]) return @{@"returnedClass":result ? NSStringFromClass([result class]) : @"nil",
        @"parsed":@NO, @"serializedValueRecorded":@NO};
    NSMutableDictionary *shape = [@{@"returnedClass":@"NSString", @"length":@([result length]),
        @"parsed":@NO, @"serializedValueRecorded":@NO} mutableCopy];
    if ([result length] > 65536) { shape[@"overLimit"] = @YES; return shape.copy; }
    id object = [NSJSONSerialization JSONObjectWithData:[result dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    if (![object isKindOfClass:NSDictionary.class] || [object count] > 64) return shape.copy;
    NSMutableDictionary *fields = [NSMutableDictionary dictionary];
    NSArray *allowed = @[@"commentId", @"comment_id", @"noteId", @"note_id", @"type", @"noteType", @"note_type",
        @"messageTypeStr", @"message_type", @"commentVersion", @"comment_version", @"channel", @"commentContent",
        @"comment_content", @"realCommentContent", @"noteTitle", @"note_title", @"nickname", @"link", @"cover",
        @"commentImageUrl", @"commentImageWidth", @"commentImageHeight"];
    for (NSString *field in allowed) if (object[field]) fields[field] = XCANACardFieldValue(object[field], field);
    NSMutableArray *keys = [NSMutableArray array];
    for (id key in [object allKeys]) if ([key isKindOfClass:NSString.class] && [key length] <= 128) [keys addObject:key];
    shape[@"parsed"] = @YES; shape[@"keys"] = keys.copy; shape[@"fields"] = fields.copy;
    return shape.copy;
}

@interface XCANoteResolver ()
@property(nonatomic,copy) NSString *accountID;
@property(nonatomic,strong) NSMutableDictionary *notes;
@property(nonatomic,strong) NSMutableDictionary *owners;
@property(nonatomic,strong) NSMutableDictionary *noteReads;
@property(nonatomic,strong) NSMutableDictionary *cards;
@property(nonatomic,strong) NSMutableDictionary *cardModels;
@property(nonatomic,strong) NSMutableDictionary *hooks;
@property(nonatomic,strong) NSMutableArray *cardCaptureEvidence;
@property(nonatomic) NSUInteger cardCaptureSequence;
@property(nonatomic,strong) NSMutableSet *conflicts;
@property(nonatomic,strong) NSMutableSet *eventKeys;
@property(nonatomic) BOOL observing;
@property(nonatomic) BOOL installed;
- (void)observeObject:(id)object role:(NSString *)role capturedAt:(NSTimeInterval)at accountID:(NSString *)account;
- (void)observeHostRead:(id)argument result:(id)result source:(NSString *)source capturedAt:(NSTimeInterval)at accountID:(NSString *)account;
- (void)observeHostCard:(id)card comment:(id)comment note:(id)note capturedAt:(NSTimeInterval)at accountID:(NSString *)account;
- (void)observeCardEvent:(NSString *)kind card:(id)card detail:(NSDictionary *)detail context:(NSDictionary *)context;
@end

static void XCANAScheduleCardEvent(NSString *kind, id card, NSDictionary *detail, NSDictionary *context) {
    if (!context || !XCANAReserveCardObservation()) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        @try { [XCANoteResolver.shared observeCardEvent:kind card:card detail:detail context:context]; }
        @catch (__unused NSException *exception) { }
        @finally { XCANAReleaseCardObservation(); }
    });
}

static void XCANACardSetterObserved(id card, SEL selector, NSDictionary *value, NSDictionary *context, NSString *identity) {
    if (!context) return;
    // Setters can run inside a Swift initializer. Only inspect the initialized result later.
    XCANAScheduleCardEvent(@"native_comment_card_field_observed", gCardInitDepth ? nil : card,
        @{@"selector":NSStringFromSelector(selector), @"argument":value ?: @{}, @"cardObjectIdentity":identity,
            @"initializerInProgress":@(gCardInitDepth > 0)}, context);
}

#define XCANA_CARD_SETTER(symbol, fieldName) \
    static void (*g##symbol)(id, SEL, id); \
    static void symbol(id self, SEL selector, id value) { \
        NSDictionary *context = XCANACardCaptureContext(); \
        NSDictionary *argument = nil; \
        NSString *identity = nil; \
        @try { if (context) { argument = XCANACardFieldValue(value, @fieldName); \
            identity = [NSString stringWithFormat:@"%p", (__bridge void *)self]; } } \
        @catch (__unused NSException *exception) { context = nil; } \
        if (g##symbol) g##symbol(self, selector, value); \
        @try { XCANACardSetterObserved(self, selector, argument, context, identity); } \
        @catch (__unused NSException *exception) { } \
    }

XCANA_CARD_SETTER(XCANACardSetCommentID, "commentId")
XCANA_CARD_SETTER(XCANACardSetNoteID, "noteId")
XCANA_CARD_SETTER(XCANACardSetNoteType, "noteType")
XCANA_CARD_SETTER(XCANACardSetMessageType, "messageTypeStr")
XCANA_CARD_SETTER(XCANACardSetVersion, "commentVersion")
XCANA_CARD_SETTER(XCANACardSetComment, "comment")
XCANA_CARD_SETTER(XCANACardSetChannel, "channel")
XCANA_CARD_SETTER(XCANACardSetLink, "link")
XCANA_CARD_SETTER(XCANACardSetCover, "cover")
XCANA_CARD_SETTER(XCANACardSetContent, "commentContent")
XCANA_CARD_SETTER(XCANACardSetRealContent, "realCommentContent")
XCANA_CARD_SETTER(XCANACardSetTitle, "noteTitle")
XCANA_CARD_SETTER(XCANACardSetNickname, "nickname")
XCANA_CARD_SETTER(XCANACardSetImageURL, "commentImageUrl")
XCANA_CARD_SETTER(XCANACardSetImageWidth, "commentImageWidth")
XCANA_CARD_SETTER(XCANACardSetImageHeight, "commentImageHeight")
XCANA_CARD_SETTER(XCANACardSetImages, "commentImages")
XCANA_CARD_SETTER(XCANACardSetVoice, "commentVoiceInfo")
XCANA_CARD_SETTER(XCANACardSetHashTags, "commentHashTags")
#undef XCANA_CARD_SETTER

static id XCANARead(id self, SEL selector, id argument) {
    BOOL enabled = NO; NSTimeInterval at = 0; NSString *account = @"";
    XCANACapture(&enabled, &at, &account);
    id result = gNoteDetailRead ? gNoteDetailRead(self, selector, argument) : nil;
    @try {
        if (enabled) [XCANoteResolver.shared observeHostRead:argument result:result
            source:@"XYNoteAPI.fetchNoteDetailWithNoteId:" capturedAt:at accountID:account];
    } @catch (__unused NSException *exception) { }
    return result;
}

static id XCANAReadAPI(id self, SEL selector, id argument) {
    BOOL enabled = NO; NSTimeInterval at = 0; NSString *account = @"";
    XCANACapture(&enabled, &at, &account);
    id result = gNoteDetailAPI ? gNoteDetailAPI(self, selector, argument) : nil;
    @try {
        if (enabled) [XCANoteResolver.shared observeHostRead:argument result:result
            source:@"XYAPINoteRouter.makeFetchNoteDetailAPI:" capturedAt:at accountID:account];
    } @catch (__unused NSException *exception) { }
    return result;
}

static id XCANACardInit(id self __attribute__((ns_consumed)), SEL selector, id comment, id note) __attribute__((ns_returns_retained));
static id XCANACardInit(id self __attribute__((ns_consumed)), SEL selector, id comment, id note) {
    NSDictionary *context = XCANACardCaptureContext();
    id result;
    ++gCardInitDepth;
    @try { result = gCommentCardInit ? gCommentCardInit(self, selector, comment, note) : nil; }
    @finally { --gCardInitDepth; }
    @try {
        if (context) {
            BOOL initialized = gCardInitDepth == 0;
            XCANAScheduleCardEvent(@"native_comment_card_lifecycle_observed", initialized ? result : nil,
                @{@"selector":NSStringFromSelector(selector), @"cardConstructedByHost":@YES,
                    @"cardObjectIdentity":[NSString stringWithFormat:@"%p", (__bridge void *)result],
                    @"initializerInProgress":@(!initialized),
                    @"commentArgument":XCANACardFieldValue(comment, @"comment"),
                    @"noteArgumentClass":note ? NSStringFromClass([note class]) : @"nil"}, context);
            if (initialized && XCANAReserveCardObservation()) dispatch_async(dispatch_get_main_queue(), ^{
                @try {
                    if (XCANACardContextCurrent(context)) [XCANoteResolver.shared observeHostCard:result
                        comment:comment note:note capturedAt:[context[@"capturedAt"] doubleValue] accountID:context[@"accountID"]];
                } @catch (__unused NSException *exception) { }
                @finally { XCANAReleaseCardObservation(); }
            });
        }
    } @catch (__unused NSException *exception) { }
    return result;
}

static id XCANACardDefaultInit(id self __attribute__((ns_consumed)), SEL selector) __attribute__((ns_returns_retained));
static id XCANACardDefaultInit(id self __attribute__((ns_consumed)), SEL selector) {
    NSDictionary *context = XCANACardCaptureContext();
    id result;
    ++gCardInitDepth;
    @try { result = gCommentCardDefaultInit ? gCommentCardDefaultInit(self, selector) : nil; }
    @finally { --gCardInitDepth; }
    @try {
        if (context) XCANAScheduleCardEvent(@"native_comment_card_lifecycle_observed", gCardInitDepth ? nil : result,
            @{@"selector":NSStringFromSelector(selector), @"cardConstructedByHost":@YES,
                @"cardObjectIdentity":[NSString stringWithFormat:@"%p", (__bridge void *)result],
                @"initializerInProgress":@(gCardInitDepth > 0)}, context);
    } @catch (__unused NSException *exception) { }
    return result;
}

static id XCANACardSerialize(id self, SEL selector) {
    NSDictionary *context = XCANACardCaptureContext();
    id result = gCommentCardSerialize ? gCommentCardSerialize(self, selector) : nil;
    @try {
        if (context) XCANAScheduleCardEvent(@"native_comment_card_serialization_observed", gCardInitDepth ? nil : self,
            @{@"selector":NSStringFromSelector(selector), @"serialization":XCANACardSerialization(result),
                @"cardObjectIdentity":[NSString stringWithFormat:@"%p", (__bridge void *)self],
                @"initializerInProgress":@(gCardInitDepth > 0), @"serializationInvokedByObserver":@NO}, context);
    } @catch (__unused NSException *exception) { }
    return result;
}

static BOOL XCANAInstall(Class cls, SEL selector, const char *expected, IMP replacement, IMP *original,
                        NSString *name, NSMutableDictionary *diagnostics) {
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    diagnostics[[name stringByAppendingString:@".ABI"]] = actual ? [NSString stringWithUTF8String:actual] : @"missing";
    if (!actual || strcmp(actual, expected) != 0) { diagnostics[name] = @NO; return NO; }
    class_addMethod(cls, selector, method_getImplementation(method), actual);
    method = class_getInstanceMethod(cls, selector);
    IMP current = method_getImplementation(method);
    if (current != replacement) {
        typedef void (*HookFn)(Class, SEL, IMP, IMP *);
        HookFn cooperative = (HookFn)dlsym(RTLD_DEFAULT, "MSHookMessageEx");
        if (cooperative) cooperative(cls, selector, replacement, original);
        else { *original = current; method_setImplementation(method, replacement); }
    }
    diagnostics[name] = @YES;
    return YES;
}

@implementation XCANoteResolver

+ (instancetype)shared {
    static XCANoteResolver *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [self new]; });
    return instance;
}

- (instancetype)init {
    if ((self = [super init])) {
        _notes = [NSMutableDictionary dictionary]; _owners = [NSMutableDictionary dictionary];
        _noteReads = [NSMutableDictionary dictionary]; _cards = [NSMutableDictionary dictionary];
        _cardModels = [NSMutableDictionary dictionary];
        _cardCaptureEvidence = [NSMutableArray array];
        _hooks = [NSMutableDictionary dictionary]; _conflicts = [NSMutableSet set]; _eventKeys = [NSMutableSet set];
        _accountID = @"";
    }
    return self;
}

- (void)installPassiveHooks {
    if (self.installed) return;
    self.installed = YES;
    XCANAInstall(object_getClass(NSClassFromString(@"XYNoteAPI")), NSSelectorFromString(@"fetchNoteDetailWithNoteId:"),
        "@24@0:8@16", (IMP)XCANARead, (IMP *)&gNoteDetailRead, @"XYNoteAPI.fetchNoteDetailWithNoteId:", self.hooks);
    XCANAInstall(NSClassFromString(@"XYAPINoteRouter"), NSSelectorFromString(@"makeFetchNoteDetailAPI:"),
        "@24@0:8@16", (IMP)XCANAReadAPI, (IMP *)&gNoteDetailAPI, @"XYAPINoteRouter.makeFetchNoteDetailAPI:", self.hooks);
    Class card = NSClassFromString(@"_TtC12XYMessageKit30ShareToMessageNoteCommentModel");
    XCANAInstall(card,
        NSSelectorFromString(@"initWithCommentModel:noteModel:"), "@32@0:8@16@24", (IMP)XCANACardInit,
        (IMP *)&gCommentCardInit, @"ShareToMessageNoteCommentModel.initWithCommentModel:noteModel:", self.hooks);
    XCANAInstall(card, @selector(init), "@16@0:8", (IMP)XCANACardDefaultInit,
        (IMP *)&gCommentCardDefaultInit, @"ShareToMessageNoteCommentModel.init", self.hooks);
    XCANAInstall(card, NSSelectorFromString(@"associateCommentJsonString"), "@16@0:8", (IMP)XCANACardSerialize,
        (IMP *)&gCommentCardSerialize, @"ShareToMessageNoteCommentModel.associateCommentJsonString", self.hooks);
#define XCANA_INSTALL_CARD_SETTER(selectorName, symbol) \
    XCANAInstall(card, NSSelectorFromString(@selectorName), "v24@0:8@16", (IMP)symbol, \
        (IMP *)&g##symbol, @"ShareToMessageNoteCommentModel." selectorName, self.hooks)
    XCANA_INSTALL_CARD_SETTER("setCommentId:", XCANACardSetCommentID);
    XCANA_INSTALL_CARD_SETTER("setNoteId:", XCANACardSetNoteID);
    XCANA_INSTALL_CARD_SETTER("setNoteType:", XCANACardSetNoteType);
    XCANA_INSTALL_CARD_SETTER("setMessageTypeStr:", XCANACardSetMessageType);
    XCANA_INSTALL_CARD_SETTER("setCommentVersion:", XCANACardSetVersion);
    XCANA_INSTALL_CARD_SETTER("setComment:", XCANACardSetComment);
    XCANA_INSTALL_CARD_SETTER("setChannel:", XCANACardSetChannel);
    XCANA_INSTALL_CARD_SETTER("setLink:", XCANACardSetLink);
    XCANA_INSTALL_CARD_SETTER("setCover:", XCANACardSetCover);
    XCANA_INSTALL_CARD_SETTER("setCommentContent:", XCANACardSetContent);
    XCANA_INSTALL_CARD_SETTER("setRealCommentContent:", XCANACardSetRealContent);
    XCANA_INSTALL_CARD_SETTER("setNoteTitle:", XCANACardSetTitle);
    XCANA_INSTALL_CARD_SETTER("setNickname:", XCANACardSetNickname);
    XCANA_INSTALL_CARD_SETTER("setCommentImageUrl:", XCANACardSetImageURL);
    XCANA_INSTALL_CARD_SETTER("setCommentImageWidth:", XCANACardSetImageWidth);
    XCANA_INSTALL_CARD_SETTER("setCommentImageHeight:", XCANACardSetImageHeight);
    XCANA_INSTALL_CARD_SETTER("setCommentImages:", XCANACardSetImages);
    XCANA_INSTALL_CARD_SETTER("setCommentVoiceInfo:", XCANACardSetVoice);
    XCANA_INSTALL_CARD_SETTER("setCommentHashTags:", XCANACardSetHashTags);
#undef XCANA_INSTALL_CARD_SETTER
}

- (void)reset {
    [self.notes removeAllObjects]; [self.owners removeAllObjects]; [self.noteReads removeAllObjects];
    [self.cards removeAllObjects]; [self.cardModels removeAllObjects]; [self.conflicts removeAllObjects]; [self.eventKeys removeAllObjects];
    [self.cardCaptureEvidence removeAllObjects]; self.cardCaptureSequence = 0;
    self.accountID = XCANAAccount();
}

- (BOOL)checkAccount {
    NSString *account = XCANAAccount();
    if (!account.length) return NO;
    if (![account isEqualToString:self.accountID]) [self reset];
    return YES;
}

- (void)event:(NSString *)name detail:(NSDictionary *)detail key:(NSString *)key {
    if (!XCANAEnabled() || !NSThread.isMainThread || ![self checkAccount] || [self.eventKeys containsObject:key]) return;
    if (self.eventKeys.count >= 512) return;
    [self.eventKeys addObject:key];
    NSMutableDictionary *safe = [detail mutableCopy];
    safe[@"accountID"] = self.accountID; safe[@"passiveObservation"] = @YES;
    safe[@"runID"] = XCARuntime.shared.diagnostics[@"runID"] ?: @"";
    safe[@"scenario"] = XCARuntime.shared.analysisScenario ?: @"";
    safe[@"pluginVersion"] = XCAPluginVersion;
    safe[@"pluginInitiatedRequest"] = @NO; safe[@"cardOrMessageSentByObserver"] = @NO;
    [XCAStore.shared appendEvent:name detail:safe];
}

- (void)observeObject:(id)object role:(NSString *)role {
    if (!object) return;
    @try {
        BOOL enabled = NO; NSTimeInterval at = 0; NSString *account = @"";
        XCANACapture(&enabled, &at, &account);
        if (enabled) [self observeObject:object role:role capturedAt:at accountID:account];
    } @catch (__unused NSException *exception) { }
}

- (void)observeObject:(id)object role:(NSString *)role capturedAt:(NSTimeInterval)at accountID:(NSString *)account {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            @try { [self observeObject:object role:role capturedAt:at accountID:account]; }
            @catch (__unused NSException *exception) { }
        }); return;
    }
    if (self.observing || !XCANAObservationCurrent(at, account) || ![self checkAccount]) return;
    self.observing = YES;
    @try {
        if (XCANAIsClass(object, @"_TtC12XYMessageKit30ShareToMessageNoteCommentModel")) {
            NSString *noteID = XCANAString(object, @"noteId") ?: @"";
            NSString *commentID = XCANAString(object, @"commentId") ?: @"";
            NSDictionary *evidence = @{@"noteID":noteID, @"commentID":commentID,
                @"modelClass":NSStringFromClass([object class]), @"source":role ?: @"",
                @"capturedAt":@(at),
                @"noteIdentityAvailable":@(noteID.length > 0), @"commentIdentityAvailable":@(commentID.length > 0),
                @"cardConstructedByObserver":@NO};
            if (noteID.length && self.cardModels.count < 64) self.cardModels[noteID] = evidence;
            [self event:@"native_comment_card_model_observed" detail:evidence
                key:[NSString stringWithFormat:@"cardmodel/%@/%@", noteID, commentID]];
            return;
        }
        if (!XCANAIsClass(object, @"XYPHBaseNote")) return;
        NSString *note = XCANAString(object, @"noteId");
        NSString *owner = XCANAUserID(XCANAObject(object, @"user"));
        if (!note.length || !owner.length) return;
        NSString *previous = self.owners[note];
        if (previous.length && ![previous isEqualToString:owner]) [self.conflicts addObject:note];
        if (self.owners.count >= 64 && !previous) {
            NSString *first = self.owners.allKeys.firstObject;
            [self.owners removeObjectForKey:first]; [self.notes removeObjectForKey:first];
            [self.conflicts removeObject:first];
        }
        self.owners[note] = owner;
        if ([owner isEqualToString:self.accountID] && ![self.conflicts containsObject:note]) self.notes[note] = object;
        else [self.notes removeObjectForKey:note];
        [self event:@"native_note_context_observed" detail:@{@"noteID":note, @"ownerID":owner,
            @"ownerMatched":@([owner isEqualToString:self.accountID]), @"ownerConflict":@([self.conflicts containsObject:note]),
            @"modelClass":NSStringFromClass([object class]), @"source":role ?: @"", @"capturedAt":@(at)}
            key:[NSString stringWithFormat:@"note/%@/%@", note, owner]];
    } @catch (__unused NSException *exception) {
    } @finally { self.observing = NO; }
}

- (void)observeHostRead:(id)argument result:(id)result source:(NSString *)source capturedAt:(NSTimeInterval)at accountID:(NSString *)account {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            @try { [self observeHostRead:argument result:result source:source capturedAt:at accountID:account]; }
            @catch (__unused NSException *exception) { }
        }); return;
    }
    if (!XCANAObservationCurrent(at, account) || ![self checkAccount]) return;
    NSString *note = [argument isKindOfClass:NSString.class] && [argument length] <= 192 ? argument : @"";
    NSMutableDictionary *identities = [NSMutableDictionary dictionary];
    if ([argument isKindOfClass:NSDictionary.class]) {
        for (NSString *field in @[@"note_id", @"noteId", @"id"]) {
            id value = argument[field];
            if ([value isKindOfClass:NSString.class] && [value length] <= 192) identities[field] = value;
        }
        // A generic id remains diagnostic only; its semantics are unproven.
        note = identities[@"note_id"] ?: identities[@"noteId"] ?: @"";
    }
    NSString *argumentClass = argument ? NSStringFromClass([argument class]) : @"nil";
    NSString *resultClass = result ? NSStringFromClass([result class]) : @"nil";
    BOOL returnedNote = XCANAIsClass(result, @"XYPHBaseNote");
    NSString *returnedNoteID = returnedNote ? (XCANAString(result, @"noteId") ?: @"") : @"";
    NSString *returnedOwnerID = returnedNote ? (XCANAUserID(XCANAObject(result, @"user")) ?: @"") : @"";
    BOOL identityMatched = note.length && [note isEqualToString:returnedNoteID];
    NSDictionary *evidence = @{@"noteID":note, @"argumentClass":argumentClass, @"returnedClass":resultClass,
        @"argumentIdentityFields":identities.copy, @"argumentsFullyRecorded":@NO,
        @"returnedNoteID":returnedNoteID, @"returnedOwnerID":returnedOwnerID, @"identityMatched":@(identityMatched),
        @"returnedNativeNote":@(returnedNote), @"source":source, @"capturedAt":@(at),
        @"subscriptionAdded":@NO, @"nativeReadResultResolved":@(returnedNote && identityMatched && returnedOwnerID.length > 0)};
    if (note.length && self.noteReads.count < 64) self.noteReads[note] = evidence;
    [self event:@"native_note_read_invocation_observed" detail:evidence
        key:[NSString stringWithFormat:@"read/%@/%@/%@", source, note, resultClass]];
    if (returnedNote) [self observeObject:result role:source capturedAt:at accountID:account];
}

- (void)observeHostCard:(id)card comment:(id)comment note:(id)note capturedAt:(NSTimeInterval)at accountID:(NSString *)account {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            @try { [self observeHostCard:card comment:comment note:note capturedAt:at accountID:account]; }
            @catch (__unused NSException *exception) { }
        }); return;
    }
    if (!XCANAObservationCurrent(at, account) || ![self checkAccount]) return;
    [self observeObject:note role:@"host_comment_card_constructor" capturedAt:at accountID:account];
    NSString *noteID = XCANAString(note, @"noteId") ?: @"";
    NSString *commentID = XCANAString(comment, @"commentId") ?: @"";
    NSString *cardNoteID = XCANAString(card, @"noteId") ?: @"";
    NSString *cardCommentID = XCANAString(card, @"commentId") ?: @"";
    BOOL identitiesMatch = noteID.length && commentID.length && [noteID isEqualToString:cardNoteID] &&
        [commentID isEqualToString:cardCommentID];
    NSDictionary *evidence = @{@"noteID":noteID, @"commentID":commentID, @"cardNoteID":cardNoteID,
        @"cardCommentID":cardCommentID, @"identityMatched":@(identitiesMatch),
        @"ownerMatched":@([self.owners[noteID] isEqualToString:self.accountID] && ![self.conflicts containsObject:noteID]),
        @"noteClass":note ? NSStringFromClass([note class]) : @"nil",
        @"commentClass":comment ? NSStringFromClass([comment class]) : @"nil",
        @"returnedCardClass":card ? NSStringFromClass([card class]) : @"nil",
        @"capturedAt":@(at), @"cardConstructedByHost":@YES};
    if (noteID.length && self.cards.count < 64) self.cards[noteID] = evidence;
    [self event:@"native_comment_card_constructor_observed" detail:evidence
        key:[NSString stringWithFormat:@"card/%@/%@", noteID, commentID]];
}

- (void)observeCardEvent:(NSString *)kind card:(id)card detail:(NSDictionary *)detail context:(NSDictionary *)context {
    if (!NSThread.isMainThread || self.observing || !XCANACardContextCurrent(context) || ![self checkAccount]) return;
    self.observing = YES;
    @try {
        NSMutableDictionary *evidence = [detail mutableCopy];
        evidence[@"capturedAt"] = context[@"capturedAt"];
        evidence[@"observedAt"] = @(NSDate.date.timeIntervalSince1970);
        evidence[@"snapshotDeferredUntilInitialized"] = @YES;
        evidence[@"cardSnapshotAvailable"] = @(card != nil);
        if ([context[@"cardConstructionByProbe"] boolValue]) {
            evidence[@"cardConstructedByHost"]=@NO; evidence[@"cardConstructedByObserver"]=@YES;
            evidence[@"cardConstructionOrigin"]=@"local_calibration_dry_run";
            evidence[@"serializationInvokedByObserver"]=@([kind isEqual:@"native_comment_card_serialization_observed"]);
            evidence[@"persistentNativeObjectRetention"]=@NO;
            evidence[@"temporaryCaptureRetention"]=@(card != nil);
            evidence[@"cardOrMessageSentByObserver"]=@NO;
        }
        evidence[@"modelClass"] = card ? NSStringFromClass([card class]) : @"not_inspected_during_initializer";
        NSString *commentID = XCANAString(card, @"commentId") ?: @"";
        NSString *noteID = XCANAString(card, @"noteId") ?: @"";
        evidence[@"commentID"] = commentID; evidence[@"noteID"] = noteID;
        evidence[@"noteIdentityAvailable"] = @(noteID.length > 0);
        NSDictionary *target = XCARuntime.shared.captureSummary;
        NSString *selectedComment = target[@"targetCommentID"];
        if (selectedComment.length && commentID.length && ![selectedComment isEqualToString:commentID]) return;
        evidence[@"commentTargetMatched"] = @(commentID.length && [commentID isEqualToString:target[@"targetCommentID"]]);
        evidence[@"noteTargetMatched"] = @(noteID.length && [noteID isEqualToString:target[@"targetNoteID"]]);
        if (![kind isEqualToString:@"native_comment_card_field_observed"]) evidence[@"fields"] = XCANACardFields(card);
        evidence[@"sequence"] = @(++self.cardCaptureSequence);
        if (self.cardCaptureEvidence.count >= 64) [self.cardCaptureEvidence removeObjectAtIndex:0];
        [self.cardCaptureEvidence addObject:evidence.copy];
        [self event:kind detail:evidence key:[NSString stringWithFormat:@"cardcapture/%lu", (unsigned long)self.cardCaptureSequence]];
    } @finally { self.observing = NO; }
}

- (id)cachedOwnNoteForID:(NSString *)noteID accountID:(NSString *)accountID {
    if (!NSThread.isMainThread || !noteID.length || ![self checkAccount] || !accountID.length || ![accountID isEqualToString:self.accountID] ||
        [self.conflicts containsObject:noteID]) return nil;
    id note = self.notes[noteID];
    return [XCANAString(note, @"noteId") isEqualToString:noteID] &&
        [XCANAUserID(XCANAObject(note, @"user")) isEqualToString:accountID] ? note : nil;
}

- (NSDictionary *)diagnosticsForNoteID:(NSString *)noteID accountID:(NSString *)accountID {
    if (!NSThread.isMainThread) return @{@"reason":@"note_diagnostics_requires_main_thread", @"pluginInitiatedRequest":@NO};
    noteID = noteID ?: @"";
    id note = [self cachedOwnNoteForID:noteID accountID:accountID];
    NSString *reason = note ? @"own_native_note_context_available" :
        ([self.conflicts containsObject:noteID] ? @"native_note_owner_conflict" :
            @"own_native_note_context_not_observed");
    return @{@"noteID":noteID ?: @"", @"accountID":accountID ?: @"", @"hasOwnNativeNoteContext":@(note != nil),
        @"ownerID":self.owners[noteID] ?: @"", @"ownerConflict":@([self.conflicts containsObject:noteID]),
        @"hostReadInvocation":self.noteReads[noteID] ?: @{}, @"hostCardConstructor":self.cards[noteID] ?: @{},
        @"hostCardModel":self.cardModels[noteID] ?: @{},
        @"cardConstructionObservations":self.cardCaptureEvidence.copy,
        @"cardCaptureLimit":@64,
        @"hooks":self.hooks.copy, @"reason":reason, @"pluginInitiatedRequest":@NO,
        @"headlessNoteReaderVerified":@NO, @"completeAutomationVerified":@NO};
}

@end
