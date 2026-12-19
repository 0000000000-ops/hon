#import "XCASystemNotificationV21.h"
#import "XCAPayloadV9.h"
#import "XCAStore.h"
#import "XCAVersion.h"
#import <UIKit/UIKit.h>
#import <UserNotifications/UserNotifications.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <math.h>
#import <string.h>

static NSString * const SNArchiveName = @"xhs-notification-v21.json";
static const NSUInteger SNEnvelopeCapacity = 128;
static NSMutableDictionary<NSString *, NSValue *> *SNOriginals;
static NSMutableDictionary<NSString *, NSString *> *SNCoverage;
static __thread NSUInteger SNForwardDepth;
static __thread Class SNForwardClasses[32];
static __thread SEL SNForwardSelectors[32];
static __thread const void *SNForwardObjects[32];

static NSString *SNText(id value, NSUInteger limit) {
    if (![value isKindOfClass:NSString.class] || [value length] > limit) return @"";
    return value;
}

static NSString *SNID(id value) {
    NSString *s = SNText(value, 192);
    if ([s rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location != NSNotFound ||
        [s rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) return @"";
    return s;
}

static BOOL SNAppProcess(void) {
    NSBundle *bundle = NSBundle.mainBundle;
    NSString *identifier = bundle.bundleIdentifier.lowercaseString ?: @"";
    return ![bundle.bundlePath.pathExtension.lowercaseString isEqual:@"appex"] &&
        ([identifier isEqual:@"com.xingin.discover"] || [identifier hasPrefix:@"com.xingin.discover."]);
}

static BOOL SNAppOwnedClass(Class cls) {
    if (!cls) return NO;
    const char *image = class_getImageName(cls);
    NSString *path = image ? [NSString stringWithUTF8String:image] : @"";
    NSString *root = [NSBundle.mainBundle.bundlePath stringByAppendingString:@"/"];
    return path.length && [path hasPrefix:root];
}

static id SNObject(id object, NSString *selector) {
    Method method = object ? class_getInstanceMethod(object_getClass(object), NSSelectorFromString(selector)) : NULL;
    const char *encoding = method ? method_getTypeEncoding(method) : NULL;
    if (!encoding || strcmp(encoding, "@16@0:8")) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(selector)); }
    @catch (__unused NSException *exception) { return nil; }
}

static NSString *SNAccount(void) {
    id manager = SNObject((id)NSClassFromString(@"XYSessionManager"), @"sharedManager");
    id user = SNObject(manager, @"user");
    NSString *account = SNID(SNObject(user, @"userId"));
    return account.length ? account : SNID(SNObject(user, @"userid"));
}

static NSString *SNState(NSInteger state) {
    if (state == UIApplicationStateActive) return @"active";
    if (state == UIApplicationStateBackground) return @"background";
    if (state == UIApplicationStateInactive) return @"inactive";
    return @"unknown";
}

static BOOL SNCredentialKey(NSString *key) {
    NSString *s = key.lowercaseString;
    if ([s isEqual:@"author"] || [s isEqual:@"authorid"] || [s isEqual:@"author_id"] ||
        [s isEqual:@"noteauthorid"] || [s isEqual:@"note_author_id"]) return NO;
    for (NSString *word in @[@"auth", @"token", @"cookie", @"phone", @"mobile", @"password", @"secret", @"device", @"session", @"credential", @"signature", @"apikey", @"api_key", @"header"])
        if ([s containsString:word]) return YES;
    return NO;
}

static NSDictionary *SNURLShape(NSString *value) {
    NSURLComponents *parts = [NSURLComponents componentsWithString:value];
    if (!parts.scheme.length) return @{};
    NSMutableDictionary *out = [@{@"scheme":SNText(parts.scheme, 32), @"host":SNText(parts.host, 128),
        @"path":SNText(parts.path, 256), @"queryPresent":@(parts.query.length > 0), @"queryRecorded":@NO,
        @"userinfoRecorded":@NO, @"fragmentRecorded":@NO} mutableCopy];
    NSMutableDictionary *identities = [NSMutableDictionary dictionary];
    BOOL aliasConflict = NO;
    NSDictionary *aliases = @{@"comment_id":@"commentID", @"commentId":@"commentID", @"commentID":@"commentID",
        @"note_id":@"noteID", @"noteId":@"noteID", @"noteID":@"noteID", @"user_id":@"userID", @"userId":@"userID",
        @"userID":@"userID", @"comment_user_id":@"userID", @"parent_id":@"parentID", @"parentId":@"parentID",
        @"reference_id":@"parentID", @"referenceId":@"parentID"};
    for (NSURLQueryItem *item in parts.queryItems) {
        NSString *canonical = aliases[item.name], *candidate = SNID(item.value);
        if (!canonical || !candidate.length) continue;
        NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-:."].invertedSet;
        if ([candidate rangeOfCharacterFromSet:bad].location != NSNotFound) continue;
        if (identities[canonical] && ![identities[canonical] isEqual:candidate]) aliasConflict = YES;
        else identities[canonical] = candidate;
    }
    if ([parts.scheme.lowercaseString isEqual:@"xhsdiscover"] && [parts.host.lowercaseString isEqual:@"item"] &&
        [parts.path hasPrefix:@"/discovery."] && !parts.user.length && !parts.password.length) {
        NSString *note = [parts.path substringFromIndex:11];
        NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet;
        if (note.length == 24 && [note rangeOfCharacterFromSet:bad].location == NSNotFound) {
            out[@"linkNoteCandidateID"] = note.lowercaseString;
            if (identities[@"noteID"] && ![identities[@"noteID"] isEqual:note.lowercaseString]) aliasConflict = YES;
        }
    }
    out[@"recognizedIdentityQueryCandidates"] = identities.copy;
    out[@"identityAliasConflict"] = @(aliasConflict);
    out[@"structuralCandidateOnly"] = @YES;
    out[@"classificationProven"] = @NO;
    return out.copy;
}

static NSDictionary *SNNotificationTextShape(NSString *text) {
    NSString *s = SNText(text, 4096);
    NSString *category = @"unrecognized";
    BOOL ownComment = [s containsString:@"评论了你的笔记"], reply = [s containsString:@"回复了你的评论"];
    if (ownComment && !reply) category = @"comment_on_your_note_candidate";
    if (reply && !ownComment) category = @"reply_to_your_comment_candidate";
    if (ownComment && reply) category = @"ambiguous_native_phrase_candidates";
    return @{@"present":@(s.length > 0), @"characterCount":@(text.length), @"textRecorded":@NO,
        @"semanticCategory":category, @"semanticCategoryIsCandidateOnly":@YES, @"classificationProven":@NO};
}

static id SNRedact(id value, NSString *key, NSUInteger depth, NSUInteger *budget) {
    if (!*budget || depth > 6) return nil;
    (*budget)--;
    if (SNCredentialKey(key ?: @"")) return @"[redacted]";
    if ([value isKindOfClass:NSString.class]) {
        NSString *s = SNText(value, 4096);
        NSString *lower = key.lowercaseString;
        BOOL label = [@[@"title", @"subtitle", @"body", @"alert", @"text"] containsObject:lower];
        if (label) return SNNotificationTextShape(s);
        NSString *lastLine = [[s componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet] firstObject] ?: @"";
        NSURLComponents *parts = s.length ? [NSURLComponents componentsWithString:s] : nil;
        if (parts.scheme.length && ([s containsString:@"://"] || [lower containsString:@"url"] || [lower containsString:@"link"])) {
            NSDictionary *shape = SNURLShape(s);
            if (shape.count) return shape;
        }
        if (s.length && (s.UTF8String[0] == '{' || s.UTF8String[0] == '[')) {
            id decoded = [NSJSONSerialization JSONObjectWithData:[s dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
            if (decoded) return SNRedact(decoded, key, depth + 1, budget);
        }
        if ([s containsString:@"token="] || [s containsString:@"auth="] || [s containsString:@"signature="] ||
            [s containsString:@"password="] || ![lastLine isEqual:s])
            return @{@"present":@(s.length > 0), @"characterCount":@(s.length), @"valueRecorded":@NO};
        return s;
    }
    if ([value isKindOfClass:NSNumber.class]) return isfinite([value doubleValue]) ? value : nil;
    if (value == NSNull.null) return NSNull.null;
    if ([value isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary *out = [NSMutableDictionary dictionary];
        NSUInteger count = 0;
        for (id rawKey in value) {
            if (count++ >= 64 || !*budget) break;
            if (![rawKey isKindOfClass:NSString.class] || [rawKey length] > 128) continue;
            id safe = SNRedact(value[rawKey], rawKey, depth + 1, budget);
            if (safe) out[rawKey] = safe;
        }
        return out.copy;
    }
    if ([value isKindOfClass:NSArray.class]) {
        NSMutableArray *out = [NSMutableArray array];
        for (NSUInteger i = 0; i < MIN([(NSArray *)value count], 32U) && *budget; i++) {
            id safe = SNRedact(value[i], key, depth + 1, budget);
            if (safe) [out addObject:safe];
        }
        return out.copy;
    }
    return nil;
}

static NSDictionary *SNSafePayload(id payload) {
    NSDictionary *snapshot = XCAPayloadV9Snapshot(payload);
    NSUInteger budget = 256;
    id safe = SNRedact(snapshot[@"decodedFields"], @"", 0, &budget);
    NSMutableDictionary *out = [@{@"parsed":snapshot[@"parsed"] ?: @NO,
        @"parsedAs":snapshot[@"parsedAs"] ?: @"unknown", @"originalType":snapshot[@"originalType"] ?: @"unknown",
        @"truncated":snapshot[@"truncated"] ?: @NO, @"rawPayloadRecorded":@NO,
        @"urlQueryRecorded":@NO, @"credentialFieldsRecorded":@NO} mutableCopy];
    if (safe) out[@"decodedFields"] = safe;
    return out.copy;
}

static NSDictionary *SNContentEnvelope(UNNotificationContent *content, NSString *identifier) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    if (!content) return out.copy;
    out[@"userInfo"] = SNSafePayload(content.userInfo ?: @{})[@"decodedFields"] ?: @{};
    out[@"contentShape"] = @{@"titlePresent":@(content.title.length > 0), @"titleCharacterCount":@(content.title.length),
        @"subtitlePresent":@(content.subtitle.length > 0), @"subtitleCharacterCount":@(content.subtitle.length),
        @"bodyPresent":@(content.body.length > 0), @"bodyCharacterCount":@(content.body.length),
        @"titleSemanticShape":SNNotificationTextShape(content.title), @"bodySemanticShape":SNNotificationTextShape(content.body),
        @"notificationTextRecorded":@NO, @"attachmentCount":@(content.attachments.count),
        @"hasSound":@(content.sound != nil), @"hasBadge":@(content.badge != nil),
        @"categoryIdentifierPresent":@(content.categoryIdentifier.length > 0), @"threadIdentifierPresent":@(content.threadIdentifier.length > 0)};
    out[@"requestIdentifierShape"] = @{@"present":@(identifier.length > 0), @"length":@(identifier.length), @"rawIdentifierRecorded":@NO};
    NSMutableArray *attachments = [NSMutableArray array];
    for (UNNotificationAttachment *attachment in content.attachments) {
        if (attachments.count >= 8) break;
        [attachments addObject:@{@"class":NSStringFromClass(object_getClass(attachment)) ?: @"unknown",
            @"identifierPresent":@(attachment.identifier.length > 0), @"identifierLength":@(attachment.identifier.length),
            @"type":SNText(attachment.type, 128), @"URLRecorded":@NO, @"imageLoaded":@NO}];
    }
    out[@"attachments"] = attachments.copy;
    return out.copy;
}

static NSString *SNHookKey(Class cls, SEL selector) { return [NSString stringWithFormat:@"%@/%@", NSStringFromClass(cls) ?: @"nil", NSStringFromSelector(selector)]; }

static IMP SNBeginForward(id self, SEL selector) {
    Class after = Nil;
    for (NSUInteger i = SNForwardDepth; i > 0; i--) {
        if (SNForwardSelectors[i - 1] == selector && SNForwardObjects[i - 1] == (__bridge const void *)self) {
            after = SNForwardClasses[i - 1]; break;
        }
    }
    @synchronized (SNOriginals) {
        for (Class cls = after ? class_getSuperclass(after) : object_getClass(self); cls; cls = class_getSuperclass(cls)) {
            NSValue *value = SNOriginals[SNHookKey(cls, selector)];
            if (value) {
                if (SNForwardDepth < 32) {
                    SNForwardClasses[SNForwardDepth] = cls;
                    SNForwardSelectors[SNForwardDepth] = selector;
                    SNForwardObjects[SNForwardDepth] = (__bridge const void *)self;
                    SNForwardDepth++;
                }
                return [value pointerValue];
            }
        }
    }
    return NULL;
}

static void SNEndForward(void) { if (SNForwardDepth) SNForwardDepth--; }

static BOOL SNHook(Class cls, NSString *selectorName, const char *encoding, IMP wrapper) {
    if (!cls) return NO;
    SEL selector = NSSelectorFromString(selectorName);
    NSString *key = SNHookKey(cls, selector);
    @synchronized (SNOriginals) {
        if (SNOriginals[key]) return YES;
        NSString *suffix = [@"/" stringByAppendingString:selectorName];
        for (NSString *existingKey in SNOriginals) {
            if (![existingKey hasSuffix:suffix]) continue;
            NSString *name = [existingKey substringToIndex:existingKey.length - suffix.length];
            for (Class ancestor = class_getSuperclass(NSClassFromString(name)); ancestor; ancestor = class_getSuperclass(ancestor)) {
                if (ancestor == cls) { SNCoverage[key] = @"skipped_existing_subclass_hook"; return NO; }
            }
        }
        Method method = class_getInstanceMethod(cls, selector);
        if (!method) { SNCoverage[key] = @"missing"; return NO; }
        const char *actual = method_getTypeEncoding(method);
        if (!actual || strcmp(actual, encoding)) { SNCoverage[key] = @"abi_mismatch"; return NO; }
        IMP original = method_getImplementation(method);
        if (original == wrapper) { SNCoverage[key] = @"inherited_existing_wrapper"; return YES; }
        if (!class_addMethod(cls, selector, wrapper, actual)) method_setImplementation(method, wrapper);
        SNOriginals[key] = [NSValue valueWithPointer:original];
        SNCoverage[key] = @"installed";
        return YES;
    }
}

static void SNObserveUNDelegate(id delegate);
static void SNRecord(id payload, NSString *source, NSString *family) {
    @try {
        [XCASystemNotificationV21.shared recordEnvelope:payload ?: @{} source:source pathFamily:family
            captureState:UIApplication.sharedApplication.applicationState];
    } @catch (__unused NSException *exception) {}
}

static void SNRemote(id self, SEL selector, UIApplication *application, NSDictionary *payload) {
    SNRecord(payload, NSStringFromSelector(selector), @"UIApplication.remote_notification");
    IMP original = SNBeginForward(self, selector);
    @try { if (original) ((void (*)(id, SEL, id, id))original)(self, selector, application, payload); }
    @finally { if (original) SNEndForward(); }
}

static void SNRemoteFetch(id self, SEL selector, UIApplication *application, NSDictionary *payload, id completion) {
    SNRecord(payload, NSStringFromSelector(selector), @"UIApplication.remote_notification_fetch");
    IMP original = SNBeginForward(self, selector);
    @try { if (original) ((void (*)(id, SEL, id, id, id))original)(self, selector, application, payload, completion); }
    @finally { if (original) SNEndForward(); }
}

static BOOL SNLaunch(id self, SEL selector, UIApplication *application, NSDictionary *options) {
    @try {
        id payload = options[UIApplicationLaunchOptionsRemoteNotificationKey];
        if (payload) SNRecord(payload, NSStringFromSelector(selector), @"UIApplication.launch_remote_notification");
    } @catch (__unused NSException *exception) {}
    IMP original = SNBeginForward(self, selector);
    @try { return original ? ((BOOL (*)(id, SEL, id, id))original)(self, selector, application, options) : NO; }
    @finally { if (original) SNEndForward(); }
}

static void SNUNPresent(id self, SEL selector, UNUserNotificationCenter *center, UNNotification *notification, id completion) {
    @try { SNRecord(SNContentEnvelope(notification.request.content, notification.request.identifier), NSStringFromSelector(selector), @"UNUserNotificationCenter.will_present"); }
    @catch (__unused NSException *exception) {}
    IMP original = SNBeginForward(self, selector);
    @try { if (original) ((void (*)(id, SEL, id, id, id))original)(self, selector, center, notification, completion); }
    @finally { if (original) SNEndForward(); }
}

static void SNUNResponse(id self, SEL selector, UNUserNotificationCenter *center, UNNotificationResponse *response, id completion) {
    @try {
        NSMutableDictionary *envelope = [SNContentEnvelope(response.notification.request.content, response.notification.request.identifier) mutableCopy];
        envelope[@"responseShape"] = @{@"actionIdentifierPresent":@(response.actionIdentifier.length > 0),
            @"actionIdentifierLength":@(response.actionIdentifier.length), @"openedByUser":@YES};
        SNRecord(envelope, NSStringFromSelector(selector), @"UNUserNotificationCenter.response");
    } @catch (__unused NSException *exception) {}
    IMP original = SNBeginForward(self, selector);
    @try { if (original) ((void (*)(id, SEL, id, id, id))original)(self, selector, center, response, completion); }
    @finally { if (original) SNEndForward(); }
}

static void SNUNSetDelegate(id self, SEL selector, id delegate) {
    @try { SNObserveUNDelegate(delegate); } @catch (__unused NSException *exception) {}
    IMP original = SNBeginForward(self, selector);
    @try { if (original) ((void (*)(id, SEL, id))original)(self, selector, delegate); }
    @finally { if (original) SNEndForward(); }
}

static void SNUNAddRequest(id self, SEL selector, UNNotificationRequest *request, id completion) {
    @try { SNRecord(SNContentEnvelope(request.content, request.identifier), NSStringFromSelector(selector), @"UNUserNotificationCenter.host_local_submission"); }
    @catch (__unused NSException *exception) {}
    IMP original = SNBeginForward(self, selector);
    @try { if (original) ((void (*)(id, SEL, id, id))original)(self, selector, request, completion); }
    @finally { if (original) SNEndForward(); }
}

static void SNUIApplicationSetDelegate(id self, SEL selector, id delegate);
static void SNObserveApplicationDelegate(id delegate) {
    if (!delegate || !SNAppProcess() || !SNAppOwnedClass(object_getClass(delegate))) return;
    Class cls = object_getClass(delegate);
    SNHook(cls, @"application:didReceiveRemoteNotification:", "v32@0:8@16@24", (IMP)SNRemote);
    SNHook(cls, @"application:didReceiveRemoteNotification:fetchCompletionHandler:", "v40@0:8@16@24@?32", (IMP)SNRemoteFetch);
    SNHook(cls, @"application:didFinishLaunchingWithOptions:", "B32@0:8@16@24", (IMP)SNLaunch);
}

static void SNUIApplicationSetDelegate(id self, SEL selector, id delegate) {
    @try { SNObserveApplicationDelegate(delegate); } @catch (__unused NSException *exception) {}
    IMP original = SNBeginForward(self, selector);
    @try { if (original) ((void (*)(id, SEL, id))original)(self, selector, delegate); }
    @finally { if (original) SNEndForward(); }
}

static void SNObserveUNDelegate(id delegate) {
    if (!delegate || !SNAppProcess() || !SNAppOwnedClass(object_getClass(delegate))) return;
    Class cls = object_getClass(delegate);
    SNHook(cls, @"userNotificationCenter:willPresentNotification:withCompletionHandler:", "v40@0:8@16@24@?32", (IMP)SNUNPresent);
    SNHook(cls, @"userNotificationCenter:didReceiveNotificationResponse:withCompletionHandler:", "v40@0:8@16@24@?32", (IMP)SNUNResponse);
}

@interface XCASystemNotificationV21 ()
@property(nonatomic, copy) NSDictionary *context;
@property(nonatomic, strong) NSMutableArray *observations;
@property(nonatomic, strong) NSMutableArray *persistedUnbound;
@property(nonatomic, strong) NSMutableArray *pendingUnbound;
@property(nonatomic, strong) NSMutableDictionary *callbackCounts;
@property(nonatomic) BOOL installed;
@property(nonatomic) NSUInteger resumeCount;
@property(nonatomic, strong) dispatch_queue_t archiveQueue;
@property(nonatomic, copy) NSArray *embeddedExtensionCatalog;
@end

@implementation XCASystemNotificationV21
+ (instancetype)shared {
    static XCASystemNotificationV21 *shared; static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [self new]; });
    return shared;
}

- (instancetype)init {
    if ((self = [super init])) {
        _context = @{}; _observations = [NSMutableArray array]; _persistedUnbound = [NSMutableArray array];
        _pendingUnbound = [NSMutableArray array]; _callbackCounts = [NSMutableDictionary dictionary];
        _archiveQueue = dispatch_queue_create("XHSBackendArrivalAnalysisV21.notificationArchive", DISPATCH_QUEUE_SERIAL);
        NSMutableArray *extensions = [NSMutableArray array];
        NSURL *plugins = [NSBundle.mainBundle.bundleURL URLByAppendingPathComponent:@"PlugIns" isDirectory:YES];
        for (NSURL *url in [NSFileManager.defaultManager contentsOfDirectoryAtURL:plugins includingPropertiesForKeys:nil options:0 error:NULL]) {
            if (![url.pathExtension.lowercaseString isEqual:@"appex"] || extensions.count >= 16) continue;
            NSBundle *bundle = [NSBundle bundleWithURL:url];
            NSDictionary *extension = [bundle.infoDictionary[@"NSExtension"] isKindOfClass:NSDictionary.class] ? bundle.infoDictionary[@"NSExtension"] : @{};
            [extensions addObject:@{@"bundleIdentifier":SNText(bundle.bundleIdentifier, 192),
                @"extensionPointIdentifier":SNText(extension[@"NSExtensionPointIdentifier"], 192),
                @"principalClass":SNText(extension[@"NSExtensionPrincipalClass"], 192), @"collectorLoadedInExtension":@NO}];
        }
        _embeddedExtensionCatalog = extensions.copy;
        NSData *data = [NSData dataWithContentsOfURL:[self archiveURL]];
        if (data.length <= 1024 * 1024) {
            id loaded = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
            if ([loaded isKindOfClass:NSArray.class])
                for (id value in loaded) if ([value isKindOfClass:NSDictionary.class] && _persistedUnbound.count < SNEnvelopeCapacity) {
                    NSMutableDictionary *unbound = [value mutableCopy];
                    unbound[@"loadedFromPreviousProcess"] = @YES;
                    unbound[@"currentRunBound"] = @NO;
                    unbound[@"historicalDiagnosticOnly"] = @YES;
                    [_persistedUnbound addObject:unbound.copy];
                }
        }
    }
    return self;
}

- (NSURL *)archiveURL {
    NSURL *directory = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    if (!directory) return nil;
    directory = [directory URLByAppendingPathComponent:@"XHSBackendArrivalAnalysisV21" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:NULL];
    return [directory URLByAppendingPathComponent:SNArchiveName];
}

- (void)persist {
    NSMutableArray *values = [NSMutableArray array];
    for (NSDictionary *value in self.persistedUnbound) [values addObject:value];
    for (NSDictionary *value in self.pendingUnbound) [values addObject:value];
    for (NSDictionary *value in self.observations) [values addObject:value];
    if (values.count > SNEnvelopeCapacity) [values removeObjectsInRange:NSMakeRange(0, values.count - SNEnvelopeCapacity)];
    NSArray *snapshot = values.copy;
    NSURL *archive = [self archiveURL];
    dispatch_async(self.archiveQueue, ^{
        NSData *data = [NSJSONSerialization dataWithJSONObject:snapshot options:0 error:NULL];
        if (data.length && data.length <= 1024 * 1024) [data writeToURL:archive options:NSDataWritingAtomic error:NULL];
    });
}

- (void)install {
    if (!NSThread.isMainThread || !SNAppProcess() || self.installed) return;
    self.installed = YES;
    if (!SNOriginals) SNOriginals = [NSMutableDictionary dictionary];
    if (!SNCoverage) SNCoverage = [NSMutableDictionary dictionary];
    SNHook(UIApplication.class, @"setDelegate:", "v24@0:8@16", (IMP)SNUIApplicationSetDelegate);
    SNObserveApplicationDelegate(UIApplication.sharedApplication.delegate);
    SNHook(UNUserNotificationCenter.class, @"setDelegate:", "v24@0:8@16", (IMP)SNUNSetDelegate);
    SNHook(UNUserNotificationCenter.class, @"addNotificationRequest:withCompletionHandler:", "v32@0:8@16@?24", (IMP)SNUNAddRequest);
    SNObserveUNDelegate(UNUserNotificationCenter.currentNotificationCenter.delegate);
}

- (void)startRun:(NSDictionary *)context {
    if (!NSThread.isMainThread || !SNAppProcess()) return;
    @synchronized (self) {
        for (NSDictionary *observation in self.observations) {
            NSMutableDictionary *unbound = [observation mutableCopy];
            unbound[@"currentRunBound"] = @NO; unbound[@"historicalDiagnosticOnly"] = @YES;
            [self.persistedUnbound addObject:unbound.copy];
        }
        if (self.persistedUnbound.count > SNEnvelopeCapacity)
            [self.persistedUnbound removeObjectsInRange:NSMakeRange(0, self.persistedUnbound.count - SNEnvelopeCapacity)];
        [self.observations removeAllObjects];
        self.context = @{@"runID":SNID(context[@"runID"]), @"accountID":SNID(context[@"accountID"]),
            @"runStart":context[@"runStart"] ?: @0};
        [self.callbackCounts removeAllObjects]; self.resumeCount = 0;
        [self persist];
    }
}

- (void)stopRun {
    @synchronized (self) { self.context = @{}; [self persist]; }
}

- (void)recordResume {
    @synchronized (self) { self.resumeCount++; [self persist]; }
}

- (void)recordEnvelope:(id)payload source:(NSString *)source pathFamily:(NSString *)family captureState:(NSInteger)state {
    if (!SNAppProcess()) return;
    NSTimeInterval at = NSDate.date.timeIntervalSince1970;
    NSDictionary *safe = SNSafePayload(payload);
    NSDictionary *fields = [safe[@"decodedFields"] isKindOfClass:NSDictionary.class] ? safe[@"decodedFields"] : @{};
    NSDictionary *record = nil;
    XCASystemNotificationEnvelopeObserver observer = nil;
    @synchronized (self) {
        NSString *run = SNID(self.context[@"runID"]), *account = SNID(self.context[@"accountID"]);
        BOOL current = run.length && account.length && isfinite(at) &&
            [self.context[@"runStart"] isKindOfClass:NSNumber.class] && at >= [self.context[@"runStart"] doubleValue] &&
            [account isEqual:SNAccount()];
        NSMutableDictionary *out = [@{@"pluginVersion":XCAPluginVersion, @"capturedAt":@(at), @"runID":current ? run : @"", @"accountID":current ? account : @"",
            @"eventSource":SNText(source, 256), @"pathFamily":SNText(family, 128), @"appState":SNState(state),
            @"currentRunBound":@(current), @"historicalDiagnosticOnly":@(!current),
            @"arrivalOrigin":@"existing_XHS_process_callback", @"hostInvocationOnly":@YES,
            @"payload":safe, @"pluginRequestedNotification":@NO, @"completionBlockChanged":@NO,
            @"systemNotificationQueryInvoked":@NO, @"navigationInvoked":@NO, @"followOrSendInvoked":@NO} mutableCopy];
        record = out.copy;
        NSString *countKey = SNText(family, 128);
        self.callbackCounts[countKey] = @([self.callbackCounts[countKey] unsignedIntegerValue] + 1);
        NSMutableArray *target = current ? self.observations : self.pendingUnbound;
        if (target.count >= SNEnvelopeCapacity) [target removeObjectAtIndex:0];
        [target addObject:record];
        [self persist];
        if (current) observer = self.envelopeObserved;
    }
    if (state != UIApplicationStateActive) dispatch_sync(self.archiveQueue, ^{});
    [XCAStore.shared appendEvent:@"backend_system_notification_observed" detail:record];
    if (observer) observer(fields, record);
}

- (NSDictionary *)diagnostics {
    @synchronized (self) {
        return @{@"mode":@"XHS_existing_system_notification_callbacks_v21", @"installed":@(self.installed),
            @"activeRun":self.context ?: @{}, @"observations":self.observations.copy,
            @"currentRunEnvelopeCount":@(self.observations.count), @"unboundColdStartEnvelopes":self.pendingUnbound.copy,
            @"historicalEnvelopes":self.persistedUnbound.copy, @"callbackCounts":self.callbackCounts.copy,
            @"callbackCoverage":SNCoverage.copy ?: @{}, @"capacityPerCategory":@(SNEnvelopeCapacity),
            @"resumeCount":@(self.resumeCount), @"systemNotificationQueryInvoked":@NO,
            @"embeddedExtensionCatalog":self.embeddedExtensionCatalog ?: @[],
            @"persistedDiagnostics":@{@"redactedEnvelopesPersisted":@YES, @"currentRunBindingReusedAfterRestart":@NO,
                @"loadedHistoryDiagnosticOnly":@YES, @"coldStartBeforeRunDiagnosticOnly":@YES},
            @"pluginRequestedNotification":@NO, @"notificationPermissionRequested":@NO,
            @"backgroundTaskCreated":@NO, @"appBundleFilter":@"com.xingin.discover_main_process",
            @"processBoundary":@{@"extensionBundleLoaded":@NO, @"notificationServiceExtensionNeedsSeparateInjection":@YES,
                @"forceQuitProcessCannotRunCollector":@YES, @"suspendedProcessHasNoExecution":@YES,
                @"backgroundObservationRequiresExistingHostCallback":@YES,
                @"remoteAPNsSystemDeliveryDoesNotRequireHostLocalSubmission":@YES}};
    }
}
@end
