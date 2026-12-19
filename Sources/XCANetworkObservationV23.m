#import "XCANetworkObservationV23.h"
#import "XCAPayloadV9.h"
#import "XCARuntime.h"
#import "XCAStore.h"
#import "XCAVersion.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>
#import <math.h>

static const NSUInteger NWBodyLimit = 256 * 1024;
static const NSUInteger NWTaskLimit = 128;
static const NSUInteger NWCatalogLimit = 192;
static NSMutableDictionary *NWOriginals;
static NSMutableDictionary *NWCoverage;
static char NWTaskContextKey;
static __thread NSUInteger NWForwardDepth;
static __thread Class NWForwardClasses[32];
static __thread SEL NWForwardSelectors[32];
static __thread const void *NWForwardObjects[32];

static NSString *NWText(id value, NSUInteger max) {
    return [value isKindOfClass:NSString.class] && [value length] <= max ? value : @"";
}
static NSString *NWID(id value) {
    NSString *s = NWText(value, 192);
    NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-:."].invertedSet;
    return s.length && [s rangeOfCharacterFromSet:bad].location == NSNotFound ? s : @"";
}
static BOOL NWProcess(void) {
    return [NSBundle.mainBundle.bundleIdentifier.lowercaseString isEqual:@"com.xingin.discover"] &&
        ![NSBundle.mainBundle.bundlePath.pathExtension.lowercaseString isEqual:@"appex"];
}
static id NWObject(id object, NSString *name) {
    Method method = object ? class_getInstanceMethod(object_getClass(object), NSSelectorFromString(name)) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    if (!actual || strcmp(actual, "@16@0:8")) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(name)); }
    @catch (__unused NSException *exception) { return nil; }
}
static NSString *NWAccount(void) {
    id manager = NWObject((id)NSClassFromString(@"XYSessionManager"), @"sharedManager");
    id user = NWObject(manager, @"user");
    NSString *account = NWID(NWObject(user, @"userId"));
    return account.length ? account : NWID(NWObject(user, @"userid"));
}
static NSString *NWKey(Class cls, SEL selector) { return [NSString stringWithFormat:@"%@/%@", NSStringFromClass(cls), NSStringFromSelector(selector)]; }
static IMP NWBeginForward(id object, SEL selector) {
    Class after = Nil;
    for (NSUInteger i = NWForwardDepth; i > 0; i--)
        if (NWForwardSelectors[i - 1] == selector && NWForwardObjects[i - 1] == (__bridge const void *)object) { after = NWForwardClasses[i - 1]; break; }
    @synchronized (NWOriginals) {
        for (Class cls = after ? class_getSuperclass(after) : object_getClass(object); cls; cls = class_getSuperclass(cls)) {
            NSValue *original = NWOriginals[NWKey(cls, selector)];
            if (!original) continue;
            if (NWForwardDepth < 32) {
                NWForwardClasses[NWForwardDepth] = cls; NWForwardSelectors[NWForwardDepth] = selector;
                NWForwardObjects[NWForwardDepth] = (__bridge const void *)object; NWForwardDepth++;
            }
            return original.pointerValue;
        }
    }
    return NULL;
}
static void NWEndForward(void) { if (NWForwardDepth) NWForwardDepth--; }
static BOOL NWCreationNested(id object) {
    for (NSUInteger i = 0; i < NWForwardDepth; i++)
        if (NWForwardObjects[i] == (__bridge const void *)object &&
            [NSStringFromSelector(NWForwardSelectors[i]) hasPrefix:@"dataTaskWith"]) return YES;
    return NO;
}
static BOOL NWOwnsSelector(Class cls, SEL selector) {
    unsigned count = 0; Method *methods = class_copyMethodList(cls, &count); BOOL found = NO;
    for (unsigned i = 0; i < count; i++) if (method_getName(methods[i]) == selector) { found = YES; break; }
    free(methods); return found;
}
static BOOL NWHook(Class cls, NSString *name, const char *encoding, IMP wrapper) {
    SEL selector = NSSelectorFromString(name);
    NSString *key = NWKey(cls, selector);
    @synchronized (NWOriginals) {
        if (NWOriginals[key]) return YES;
        if (!NWOwnsSelector(cls, selector)) {
            NWCoverage[key] = class_getInstanceMethod(cls, selector) ? @"inherited_not_owned" : @"missing";
            return NO;
        }
        Method method = class_getInstanceMethod(cls, selector);
        const char *actual = method ? method_getTypeEncoding(method) : NULL;
        if (!actual || strcmp(actual, encoding)) { NWCoverage[key] = @"abi_mismatch"; return NO; }
        IMP original = method_getImplementation(method);
        if (original == wrapper) return NO;
        NWOriginals[key] = [NSValue valueWithPointer:original];
        method_setImplementation(method, wrapper); NWCoverage[key] = @"installed"; return YES;
    }
}
static BOOL NWHost(NSString *host) {
    NSString *s = host.lowercaseString;
    for (NSString *root in @[@"xiaohongshu.com", @"xingin.com", @"xhscdn.com"])
        if ([s isEqual:root] || [s hasSuffix:[@"." stringByAppendingString:root]]) return YES;
    return NO;
}
static BOOL NWRequestSensitiveName(NSString *key) {
    NSString *lower = key.lowercaseString;
    for (NSString *part in @[@"auth", @"token", @"cookie", @"phone", @"mobile", @"password", @"secret", @"device", @"session", @"credential", @"signature", @"apikey", @"api_key", @"header"])
        if ([lower containsString:part]) return YES;
    return NO;
}
static NSString *NWPathShape(NSString *rawPath) {
    if (!rawPath.length || rawPath.length > 2048) return @"";
    NSMutableArray *segments = [NSMutableArray array]; BOOL sensitiveNext = NO;
    NSCharacterSet *safe = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-."];
    for (NSString *component in rawPath.pathComponents) {
        if ([component isEqual:@"/"]) continue;
        BOOL opaque = component.length > 48 || [component rangeOfCharacterFromSet:safe.invertedSet].location != NSNotFound;
        NSCharacterSet *nonHex = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet;
        opaque = opaque || (component.length >= 16 && [component rangeOfCharacterFromSet:nonHex].location == NSNotFound);
        [segments addObject:(sensitiveNext || opaque) ? @"[redacted-segment]" : component];
        sensitiveNext = NWRequestSensitiveName(component);
        if (segments.count >= 24) break;
    }
    return [@"/" stringByAppendingString:[segments componentsJoinedByString:@"/"]];
}
static NSDictionary *NWCatalogRequestShape(NSURLRequest *request) {
    if (![request isKindOfClass:NSURLRequest.class]) return nil;
    NSURLComponents *parts = [NSURLComponents componentsWithURL:request.URL resolvingAgainstBaseURL:NO];
    NSString *method = request.HTTPMethod.uppercaseString ?: @"GET";
    if (!NWHost(parts.host) || ![@[@"http", @"https"] containsObject:parts.scheme.lowercaseString] ||
        parts.user.length || parts.password.length) return nil;
    NSString *path = NWPathShape(parts.path), *lower = parts.path.lowercaseString;
    BOOL mutation = NO, explicitRead = NO;
    NSArray *segments = lower.pathComponents;
    for (NSString *segment in segments) {
        if ([@[@"send", @"delete", @"remove", @"add", @"create", @"update", @"publish", @"follow", @"unfollow", @"report", @"mark_read", @"markread", @"upload", @"like", @"unlike", @"collect", @"uncollect"] containsObject:segment]) mutation = YES;
        if ([@[@"list", @"detail", @"details", @"query", @"fetch", @"get", @"search", @"unread", @"count", @"counts", @"history", @"inbox", @"notification_list", @"comment_list", @"message_list", @"interact_list"] containsObject:segment]) explicitRead = YES;
    }
    BOOL route = NO;
    for (NSString *term in @[@"message", @"comment", @"interact", @"notification", @"mention"])
        if ([lower containsString:term]) { route = YES; break; }
    NSString *reason = @"selected_read_route";
    BOOL eligible = route && !mutation && ([@[@"GET", @"HEAD"] containsObject:method] || ([method isEqual:@"POST"] && explicitRead));
    if (!route) reason = @"unrelated_read_family";
    else if (mutation) reason = @"mutating_route_segment";
    else if (![@[@"GET", @"HEAD", @"POST"] containsObject:method]) reason = @"method_not_observed_read";
    else if ([method isEqual:@"POST"] && !explicitRead) reason = @"post_read_intent_unverified";
    NSMutableArray *keys = [NSMutableArray array]; NSMutableDictionary *identities = [NSMutableDictionary dictionary];
    NSDictionary *aliases = @{@"comment_id":@"commentID", @"commentId":@"commentID", @"commentID":@"commentID",
        @"note_id":@"noteID", @"noteId":@"noteID", @"noteID":@"noteID",
        @"user_id":@"userID", @"userId":@"userID", @"userID":@"userID", @"comment_user_id":@"userID",
        @"cursor":@"cursorCandidate", @"last_id":@"cursorCandidate"};
    BOOL conflict = NO;
    for (NSURLQueryItem *item in parts.queryItems) {
        if (keys.count < 32 && item.name.length <= 64 && !NWRequestSensitiveName(item.name)) [keys addObject:item.name];
        NSString *field = eligible ? aliases[item.name] : nil, *candidate = field ? NWID(item.value) : @"";
        if (!field || !candidate.length) continue;
        if (identities[field] && ![identities[field] isEqual:candidate]) conflict = YES;
        else identities[field] = candidate;
    }
    return @{@"host":parts.host.lowercaseString ?: @"", @"path":path, @"method":method, @"queryKeyNames":keys.copy,
        @"inputIdentityCandidates":identities.copy, @"inputAliasConflict":@(conflict), @"inputClassificationProof":@NO,
        @"queryValuesRecorded":@NO, @"headersRecorded":@NO, @"cookiesRecorded":@NO, @"requestBodyRecorded":@NO,
        @"responseObservationEligible":@(eligible), @"routeSelectionReason":reason,
        @"passiveReadRouteCandidateOnly":@YES, @"replaySafetyClaimed":@NO, @"pathRedacted":@YES};
}
static NSDictionary *NWRequestShape(NSURLRequest *request) {
    NSDictionary *shape = NWCatalogRequestShape(request);
    return [shape[@"responseObservationEligible"] boolValue] ? shape : nil;
}
static BOOL NWSensitive(NSString *key) {
    NSString *lower = key.lowercaseString;
    if ([lower isEqual:@"author"] || [lower isEqual:@"author_id"] || [lower isEqual:@"authorid"] || [lower isEqual:@"note_author_id"] || [lower isEqual:@"noteauthorid"]) return NO;
    for (NSString *part in @[@"auth", @"token", @"cookie", @"phone", @"mobile", @"password", @"secret", @"device", @"session", @"credential", @"signature", @"apikey", @"api_key", @"header"])
        if ([lower containsString:part]) return YES;
    return NO;
}
static id NWRedact(id value, NSString *key, NSUInteger depth, NSUInteger *budget) {
    if (!*budget || depth > 6) return nil; (*budget)--;
    if (NWSensitive(key ?: @"")) return @"[redacted]";
    if ([value isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary *result = [NSMutableDictionary dictionary]; NSUInteger count = 0;
        for (NSString *field in value) {
            if (++count > 64 || !*budget) break;
            if (![field isKindOfClass:NSString.class] || field.length > 128) continue;
            id item = NWRedact(value[field], field, depth + 1, budget); if (item) result[field] = item;
        }
        return result.copy;
    }
    if ([value isKindOfClass:NSArray.class]) {
        NSMutableArray *result = [NSMutableArray array];
        for (NSUInteger i = 0; i < MIN([value count], 32U) && *budget; i++) {
            id item = NWRedact(value[i], key, depth + 1, budget); if (item) [result addObject:item];
        }
        return result.copy;
    }
    if ([value isKindOfClass:NSString.class]) {
        NSString *text = NWText(value, 4096);
        if (text.length && ([text hasPrefix:@"{"] || [text hasPrefix:@"["])) {
            id parsed = [NSJSONSerialization JSONObjectWithData:[text dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
            if (parsed) return NWRedact(parsed, key, depth + 1, budget);
        }
        NSURLComponents *parts = text.length ? [NSURLComponents componentsWithString:text] : nil;
        if (parts.scheme.length && [text containsString:@"://"]) {
            NSMutableDictionary *shape = [@{@"present":@YES, @"scheme":NWText(parts.scheme, 32), @"host":NWText(parts.host, 128),
                @"path":NWPathShape(parts.path), @"queryPresent":@(parts.query.length > 0), @"queryRecorded":@NO} mutableCopy];
            if ([parts.scheme.lowercaseString isEqual:@"xhsdiscover"] && [parts.host.lowercaseString isEqual:@"item"] && [parts.path hasPrefix:@"/discovery."]) {
                NSString *note = NWID([parts.path substringFromIndex:11]);
                NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet;
                if (note.length == 24 && [note rangeOfCharacterFromSet:bad].location == NSNotFound) shape[@"linkNoteCandidateID"] = note.lowercaseString;
            }
            NSDictionary *aliases = @{@"comment_id":@"commentID", @"commentId":@"commentID", @"commentID":@"commentID",
                @"note_id":@"noteID", @"noteId":@"noteID", @"noteID":@"noteID", @"user_id":@"userID", @"userId":@"userID",
                @"userID":@"userID", @"comment_user_id":@"userID", @"parent_id":@"parentID", @"parentId":@"parentID",
                @"reference_id":@"parentID", @"referenceId":@"parentID"};
            NSMutableDictionary *ids = [NSMutableDictionary dictionary]; BOOL conflict = NO;
            for (NSURLQueryItem *item in parts.queryItems) {
                NSString *canonical = aliases[item.name], *candidate = NWID(item.value);
                if (!canonical || !candidate.length) continue;
                if (ids[canonical] && ![ids[canonical] isEqual:candidate]) conflict = YES;
                else ids[canonical] = candidate;
            }
            if (shape[@"linkNoteCandidateID"] && ids[@"noteID"] && ![shape[@"linkNoteCandidateID"] isEqual:ids[@"noteID"]]) conflict = YES;
            shape[@"recognizedIdentityQueryCandidates"] = ids.copy; shape[@"identityAliasConflict"] = @(conflict);
            shape[@"structuralCandidateOnly"] = @YES; shape[@"classificationProof"] = @NO;
            return shape.copy;
        }
        if ([@[@"body", @"text", @"content", @"title", @"nickname"] containsObject:key.lowercaseString]) {
            NSString *semantic = [text containsString:@"评论了你的笔记"] ? @"comment_on_your_note_candidate" :
                ([text containsString:@"回复了你的评论"] ? @"reply_to_your_comment_candidate" : @"unrecognized");
            return @{@"present":@(text.length > 0), @"length":@([value length]), @"semanticCategory":semantic,
                @"classificationProof":@NO, @"rawTextRecorded":@NO};
        }
        if ([text.lowercaseString containsString:@"token="] || [text.lowercaseString containsString:@"auth="] ||
            [text.lowercaseString containsString:@"password="] || [text.lowercaseString containsString:@"signature="])
            return @{@"present":@(text.length > 0), @"length":@([value length]), @"valueRecorded":@NO};
        return text;
    }
    if ([value isKindOfClass:NSNumber.class]) return isfinite([value doubleValue]) ? value : nil;
    return value == NSNull.null ? NSNull.null : nil;
}

@interface XCANetworkObservationV23 ()
@property(nonatomic, copy) NSDictionary *context;
@property(nonatomic, strong) NSMutableArray *observations;
@property(nonatomic) BOOL installed;
@property(nonatomic) NSUInteger candidateReadRoutes;
@property(nonatomic) NSUInteger responseCount;
@property(nonatomic) NSUInteger staleDiscarded;
@property(nonatomic) NSUInteger nilCompletionCount;
@property(nonatomic) NSUInteger delegateDataCount;
@property(nonatomic) BOOL calibrating;
@property(nonatomic, strong) NSMutableArray *requestCatalog;
@property(nonatomic, strong) NSMutableSet *catalogSignatures;
@property(nonatomic, strong) NSMutableDictionary *catalogReasonCounts;
@property(nonatomic, strong) NSMutableDictionary *requestCountsBySource;
@property(nonatomic) NSUInteger allTaskConstructorCount;
@property(nonatomic) NSUInteger xhsRequestCount;
@property(nonatomic) NSUInteger outsideDomainCount;
@property(nonatomic) NSUInteger selectedRouteCapacityDrops;
@property(nonatomic) NSUInteger catalogCapacityDrops;
@property(nonatomic) NSUInteger installerScanCount;
@property(nonatomic) NSUInteger scannedClassCount;
@property(nonatomic) NSUInteger sessionCandidateClassCount;
@property(nonatomic) NSUInteger delegateCandidateClassCount;
- (nullable NSMutableDictionary *)captureRequest:(NSURLRequest *)request origin:(NSString *)origin;
- (void)recordNilCompletion;
- (void)recordDelegateData;
- (void)captureResponse:(nullable NSData *)data response:(nullable NSURLResponse *)response error:(nullable NSError *)error context:(NSDictionary *)capture;
- (void)captureResponse:(nullable NSData *)data decodedPayload:(nullable id)decoded
               response:(nullable NSURLResponse *)response error:(nullable NSError *)error context:(NSDictionary *)capture;
@end

static void NWAttachDelegateCapture(id task, NSMutableDictionary *capture) {
    @try {
        if (!capture || ![task isKindOfClass:NSURLSessionTask.class]) return;
        [XCANetworkObservationV23.shared recordNilCompletion];
        capture[@"delegateBuffer"] = [NSMutableData data];
        objc_setAssociatedObject(task, &NWTaskContextKey, capture, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } @catch (__unused NSException *exception) {}
}

static id NWCreateRequestTask(id object, SEL selector, NSURLRequest *request, void (^completion)(NSData *, NSURLResponse *, NSError *)) {
    BOOL nested = NWCreationNested(object); IMP original = NWBeginForward(object, selector);
    if (!original) return nil;
    NSMutableDictionary *capture = nil;
    @try { if (!nested) capture = [XCANetworkObservationV23.shared captureRequest:request origin:NSStringFromSelector(selector)]; }
    @catch (__unused NSException *exception) {}
    void (^forwarded)(NSData *, NSURLResponse *, NSError *) = completion;
    if (capture && completion) {
        forwarded = ^(NSData *data, NSURLResponse *response, NSError *error) {
            @try { [XCANetworkObservationV23.shared captureResponse:data response:response error:error context:capture]; }
            @catch (__unused NSException *exception) {}
            completion(data, response, error);
        };
    }
    @try {
        id task = ((id (*)(id, SEL, id, id))original)(object, selector, request, forwarded);
        if (!completion) NWAttachDelegateCapture(task, capture);
        return task;
    } @finally { NWEndForward(); }
}
static id NWCreateURLTask(id object, SEL selector, NSURL *URL, void (^completion)(NSData *, NSURLResponse *, NSError *)) {
    BOOL nested = NWCreationNested(object); IMP original = NWBeginForward(object, selector);
    if (!original) return nil;
    NSMutableDictionary *capture = nil;
    @try { if (!nested && [URL isKindOfClass:NSURL.class]) capture = [XCANetworkObservationV23.shared captureRequest:[NSURLRequest requestWithURL:URL] origin:NSStringFromSelector(selector)]; }
    @catch (__unused NSException *exception) {}
    void (^forwarded)(NSData *, NSURLResponse *, NSError *) = completion;
    if (capture && completion) forwarded = ^(NSData *data, NSURLResponse *response, NSError *error) {
        @try { [XCANetworkObservationV23.shared captureResponse:data response:response error:error context:capture]; }
        @catch (__unused NSException *exception) {}
        completion(data, response, error);
    };
    @try {
        id task = ((id (*)(id, SEL, id, id))original)(object, selector, URL, forwarded);
        if (!completion) NWAttachDelegateCapture(task, capture);
        return task;
    } @finally { NWEndForward(); }
}
static id NWCreateDelegateRequestTask(id object, SEL selector, NSURLRequest *request) {
    BOOL nested = NWCreationNested(object); IMP original = NWBeginForward(object, selector);
    if (!original) return nil;
    NSMutableDictionary *capture = nil;
    @try { if (!nested) capture = [XCANetworkObservationV23.shared captureRequest:request origin:NSStringFromSelector(selector)]; }
    @catch (__unused NSException *exception) {}
    @try {
        id task = ((id (*)(id, SEL, id))original)(object, selector, request);
        NWAttachDelegateCapture(task, capture);
        return task;
    } @finally { NWEndForward(); }
}
static id NWCreateDelegateURLTask(id object, SEL selector, NSURL *URL) {
    BOOL nested = NWCreationNested(object); IMP original = NWBeginForward(object, selector);
    if (!original) return nil;
    NSMutableDictionary *capture = nil;
    @try { if (!nested && [URL isKindOfClass:NSURL.class]) capture = [XCANetworkObservationV23.shared captureRequest:[NSURLRequest requestWithURL:URL] origin:NSStringFromSelector(selector)]; }
    @catch (__unused NSException *exception) {}
    @try {
        id task = ((id (*)(id, SEL, id))original)(object, selector, URL);
        NWAttachDelegateCapture(task, capture);
        return task;
    } @finally { NWEndForward(); }
}
static void NWDelegateData(id object, SEL selector, NSURLSession *session, NSURLSessionDataTask *task, NSData *data) {
    @try {
        NSMutableDictionary *capture = objc_getAssociatedObject(task, &NWTaskContextKey);
        if (capture && [data isKindOfClass:NSData.class]) @synchronized (capture) {
            [XCANetworkObservationV23.shared recordDelegateData];
            NSMutableData *buffer = capture[@"delegateBuffer"];
            if (buffer.length + data.length <= NWBodyLimit && ![capture[@"bodyOverLimit"] boolValue]) [buffer appendData:data];
            else { capture[@"bodyOverLimit"] = @YES; [buffer setLength:0]; }
        }
    } @catch (__unused NSException *exception) {}
    IMP original = NWBeginForward(object, selector);
    @try { if (original) ((void (*)(id, SEL, id, id, id))original)(object, selector, session, task, data); }
    @finally { if (original) NWEndForward(); }
}
static void NWDelegateComplete(id object, SEL selector, NSURLSession *session, NSURLSessionTask *task, NSError *error) {
    @try {
        NSMutableDictionary *capture = objc_getAssociatedObject(task, &NWTaskContextKey);
        if (capture) {
            @synchronized (capture) {
                [XCANetworkObservationV23.shared captureResponse:[capture[@"bodyOverLimit"] boolValue] ? nil : [capture[@"delegateBuffer"] copy]
                    response:task.response error:error context:capture];
            }
            objc_setAssociatedObject(task, &NWTaskContextKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    } @catch (__unused NSException *exception) {}
    IMP original = NWBeginForward(object, selector);
    @try { if (original) ((void (*)(id, SEL, id, id, id))original)(object, selector, session, task, error); }
    @finally { if (original) NWEndForward(); }
}

@implementation XCANetworkObservationV23
+ (instancetype)shared {
    static XCANetworkObservationV23 *shared; static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [self new]; }); return shared;
}
- (instancetype)init {
    if ((self = [super init])) {
        _context = @{}; _observations = [NSMutableArray array]; _requestCatalog = [NSMutableArray array];
        _catalogSignatures = [NSMutableSet set]; _catalogReasonCounts = [NSMutableDictionary dictionary];
        _requestCountsBySource = [NSMutableDictionary dictionary];
    }
    return self;
}
- (void)install {
    if (!NSThread.isMainThread || !NWProcess()) return;
    self.installed = YES;
    if (!NWOriginals) NWOriginals = [NSMutableDictionary dictionary];
    if (!NWCoverage) NWCoverage = [NSMutableDictionary dictionary];
    self.installerScanCount++;
    self.sessionCandidateClassCount = self.delegateCandidateClassCount = 0;
    unsigned count = 0; Class *classes = objc_copyClassList(&count);
    self.scannedClassCount = count;
    for (unsigned i = 0; i < count; i++) {
        Class cls = classes[i]; BOOL session = cls == NSURLSession.class;
        for (Class ancestor = class_getSuperclass(cls); ancestor; ancestor = class_getSuperclass(ancestor))
            if (ancestor == NSURLSession.class) { session = YES; break; }
        if (session) {
            self.sessionCandidateClassCount++;
            NWHook(cls, @"dataTaskWithRequest:completionHandler:", "@32@0:8@16@?24", (IMP)NWCreateRequestTask);
            NWHook(cls, @"dataTaskWithURL:completionHandler:", "@32@0:8@16@?24", (IMP)NWCreateURLTask);
            NWHook(cls, @"dataTaskWithRequest:", "@24@0:8@16", (IMP)NWCreateDelegateRequestTask);
            NWHook(cls, @"dataTaskWithURL:", "@24@0:8@16", (IMP)NWCreateDelegateURLTask);
        }
        const char *image = class_getImageName(cls);
        NSString *imagePath = image ? [NSString stringWithUTF8String:image] : @"";
        if ([imagePath hasPrefix:[NSBundle.mainBundle.bundlePath stringByAppendingString:@"/"]] &&
            (NWOwnsSelector(cls, NSSelectorFromString(@"URLSession:dataTask:didReceiveData:")) ||
             NWOwnsSelector(cls, NSSelectorFromString(@"URLSession:task:didCompleteWithError:")))) {
            self.delegateCandidateClassCount++;
            NWHook(cls, @"URLSession:dataTask:didReceiveData:", "v40@0:8@16@24@32", (IMP)NWDelegateData);
            NWHook(cls, @"URLSession:task:didCompleteWithError:", "v40@0:8@16@24@32", (IMP)NWDelegateComplete);
        }
    }
    free(classes);
}
- (void)startRun:(NSDictionary *)context {
    if (!NSThread.isMainThread || !NWProcess()) return;
    [self install];
    @synchronized (self) {
        self.context = @{@"runID":NWID(context[@"runID"]), @"accountID":NWID(context[@"accountID"]), @"runStart":context[@"runStart"] ?: @0};
        self.calibrating = context[@"calibrating"] ? [context[@"calibrating"] boolValue] : YES;
        [self.observations removeAllObjects]; self.candidateReadRoutes = self.responseCount = self.staleDiscarded = self.nilCompletionCount = self.delegateDataCount = 0;
        [self.requestCatalog removeAllObjects]; [self.catalogSignatures removeAllObjects]; [self.catalogReasonCounts removeAllObjects];
        [self.requestCountsBySource removeAllObjects];
        self.allTaskConstructorCount = self.xhsRequestCount = self.outsideDomainCount = self.selectedRouteCapacityDrops = self.catalogCapacityDrops = 0;
    }
}
- (void)stopRun { @synchronized (self) { self.context = @{}; } }
- (void)recordNilCompletion { @synchronized (self) { self.nilCompletionCount++; } }
- (void)recordDelegateData { @synchronized (self) { self.delegateDataCount++; } }
- (NSDictionary *)captureExistingHostRequest:(NSURLRequest *)request source:(NSString *)source {
    return [self captureRequest:request origin:source];
}
- (void)observeExistingHostResponseData:(NSData *)data decodedPayload:(id)decoded response:(NSURLResponse *)response
                                 error:(NSError *)error capturedContext:(NSDictionary *)capture {
    [self captureResponse:data decodedPayload:decoded response:response error:error context:capture];
}
- (NSMutableDictionary *)captureRequest:(NSURLRequest *)request origin:(NSString *)origin {
    if (!NWProcess() || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return nil;
    @synchronized (self) {
        NSString *run = NWID(self.context[@"runID"]), *account = NWID(self.context[@"accountID"]);
        if (!run.length || !account.length || ![account isEqual:NWAccount()] ||
            ![self.context[@"runStart"] isKindOfClass:NSNumber.class] || !isfinite([self.context[@"runStart"] doubleValue]) ||
            [self.context[@"runStart"] doubleValue] <= 0 || NSDate.date.timeIntervalSince1970 < [self.context[@"runStart"] doubleValue]) return nil;
        self.allTaskConstructorCount++;
        NSString *source = NWText(origin, 192);
        self.requestCountsBySource[source] = @([self.requestCountsBySource[source] unsignedIntegerValue] + 1);
        NSDictionary *shape = NWCatalogRequestShape(request);
        if (!shape) { self.outsideDomainCount++; return nil; }
        self.xhsRequestCount++;
        NSString *reason = shape[@"routeSelectionReason"] ?: @"unknown";
        self.catalogReasonCounts[reason] = @([self.catalogReasonCounts[reason] unsignedIntegerValue] + 1);
        if (self.calibrating) {
            NSString *signature = [NSString stringWithFormat:@"%@/%@/%@/%@", shape[@"host"], shape[@"method"], shape[@"path"], shape[@"queryKeyNames"]];
            if (![self.catalogSignatures containsObject:signature]) {
                if (self.requestCatalog.count < NWCatalogLimit) {
                    [self.catalogSignatures addObject:signature];
                    NSMutableDictionary *catalog = [shape mutableCopy];
                    [catalog removeObjectForKey:@"inputIdentityCandidates"];
                    catalog[@"runID"] = run; catalog[@"accountID"] = account;
                    catalog[@"eventSource"] = origin ?: @"NSURLSession";
                    catalog[@"capturedAt"] = @(NSDate.date.timeIntervalSince1970);
                    catalog[@"pluginVersion"] = XCAPluginVersion;
                    catalog[@"catalogOnly"] = @YES;
                    [self.requestCatalog addObject:catalog.copy];
                    [XCAStore.shared appendEvent:@"backend_network_request_catalog_observed" detail:catalog.copy];
                } else self.catalogCapacityDrops++;
            }
        }
        if (![shape[@"responseObservationEligible"] boolValue]) return nil;
        if (self.candidateReadRoutes >= NWTaskLimit) { self.selectedRouteCapacityDrops++; return nil; }
        self.candidateReadRoutes++;
        NSString *page = NSThread.isMainThread ? (NSStringFromClass(object_getClass(XCATopController())) ?: @"unknown") : @"nonmain_request_origin_page_unavailable";
        NSMutableDictionary *capture = [@{@"runID":run, @"accountID":account, @"capturedAt":@(NSDate.date.timeIntervalSince1970), @"request":shape,
            @"eventSource":origin ?: @"NSURLSession", @"originPage":page, @"appState":@"active",
            @"pageContextVerified":@(NSThread.isMainThread),
            @"pageContaminated":@([page containsString:@"InteractCommentAndATViewConroller"] || [page containsString:@"XYPFUser"])} mutableCopy];
        [XCAStore.shared appendEvent:@"backend_network_request_observed" detail:capture.copy];
        return capture;
    }
}
- (void)captureResponse:(NSData *)data response:(NSURLResponse *)response error:(NSError *)error context:(NSDictionary *)capture {
    [self captureResponse:data decodedPayload:nil response:response error:error context:capture];
}
- (void)captureResponse:(NSData *)data decodedPayload:(id)decoded response:(NSURLResponse *)response error:(NSError *)error context:(NSDictionary *)capture {
    @synchronized (self) {
        if (![capture[@"runID"] isEqual:self.context[@"runID"]] || ![capture[@"accountID"] isEqual:self.context[@"accountID"]] ||
            ![capture[@"accountID"] isEqual:NWAccount()]) { self.staleDiscarded++; return; }
    }
    NSMutableURLRequest *finalRequest = response.URL ? [NSMutableURLRequest requestWithURL:response.URL] : nil;
    finalRequest.HTTPMethod = capture[@"request"][@"method"] ?: @"GET";
    NSDictionary *finalRoute = finalRequest ? NWRequestShape(finalRequest) : nil;
    BOOL responseRouteVerified = finalRoute != nil;
    BOOL hasRawData = [data isKindOfClass:NSData.class] && data.length > 0;
    NSDictionary *snapshot = @{};
    if (responseRouteVerified && hasRawData && data.length <= NWBodyLimit) snapshot = XCAPayloadV9Snapshot(data);
    else if (responseRouteVerified && !hasRawData &&
        ([decoded isKindOfClass:NSDictionary.class] || [decoded isKindOfClass:NSArray.class])) snapshot = XCAPayloadV9Snapshot(decoded);
    NSUInteger budget = 256; id safe = NWRedact(snapshot[@"decodedFields"], @"", 0, &budget);
    NSDictionary *payload = [safe isKindOfClass:NSDictionary.class] ? safe : @{};
    XCANetworkPayloadObserverV23 observer = nil; NSDictionary *metadata = nil;
    @synchronized (self) {
        BOOL current = [capture[@"runID"] isEqual:self.context[@"runID"]] && [capture[@"accountID"] isEqual:self.context[@"accountID"]] &&
            [capture[@"accountID"] isEqual:NWAccount()];
        if (!current) { self.staleDiscarded++; return; }
        self.responseCount++;
        NSMutableDictionary *record = [capture mutableCopy]; [record removeObjectForKey:@"delegateBuffer"];
        record[@"pluginVersion"] = XCAPluginVersion; record[@"responseAt"] = @(NSDate.date.timeIntervalSince1970);
        record[@"responseByteCount"] = @(data.length); record[@"responseBodyOverLimit"] = @(data.length > NWBodyLimit || [capture[@"bodyOverLimit"] boolValue]);
        record[@"finalResponseReadRouteVerified"] = @(responseRouteVerified);
        if (finalRoute) record[@"finalResponseRoute"] = finalRoute;
        record[@"bodyParsed"] = snapshot[@"parsed"] ?: @NO; record[@"bodyParseTruncated"] = snapshot[@"truncated"] ?: @NO;
        record[@"payloadSource"] = hasRawData ? @"host_response_data_argument" : @"host_already_decoded_result";
        record[@"payloadIdentityJoinedWithRequest"] = @NO;
        record[@"errorPresent"] = @(error != nil); record[@"errorCode"] = error ? @(error.code) : @0;
        record[@"statusCode"] = [response isKindOfClass:NSHTTPURLResponse.class] ? @([(NSHTTPURLResponse *)response statusCode]) : @0;
        record[@"hostRequestOnly"] = @YES; record[@"pluginRequestedNetwork"] = @NO;
        record[@"headersRecorded"] = @NO; record[@"rawBodyRecorded"] = @NO;
        record[@"redactedPayload"] = payload; metadata = record.copy;
        if (self.observations.count < NWTaskLimit) [self.observations addObject:metadata];
        observer = self.payloadObserved;
    }
    [XCAStore.shared appendEvent:@"backend_network_response_observed" detail:metadata];
    if (observer && payload.count) observer(payload, metadata);
}
- (NSDictionary *)diagnostics {
    @synchronized (self) {
        NSMutableDictionary *coverageCounts = [NSMutableDictionary dictionary];
        for (NSString *state in NWCoverage.allValues)
            coverageCounts[state] = @([coverageCounts[state] unsignedIntegerValue] + 1);
        return @{@"mode":@"XHS_real_request_route_calibration_v23", @"installed":@(self.installed), @"activeRun":self.context ?: @{},
            @"selectedCandidateReadRouteCount":@(self.candidateReadRoutes), @"responseCount":@(self.responseCount), @"staleResponseDiscardedCount":@(self.staleDiscarded),
            @"nilCompletionCount":@(self.nilCompletionCount), @"delegateDataCount":@(self.delegateDataCount),
            @"callbackCoverage":NWCoverage.copy ?: @{}, @"observations":self.observations.copy, @"taskCapacity":@(NWTaskLimit),
            @"installerCoverageUntruncated":NWCoverage.copy ?: @{}, @"calibrating":@(self.calibrating),
            @"installerCoverageCounts":coverageCounts.copy,
            @"installerScanCount":@(self.installerScanCount), @"installerLastScannedClassCount":@(self.scannedClassCount),
            @"sessionCandidateClassCount":@(self.sessionCandidateClassCount), @"delegateCandidateClassCount":@(self.delegateCandidateClassCount),
            @"allTaskConstructorCount":@(self.allTaskConstructorCount), @"xhsRequestCount":@(self.xhsRequestCount),
            @"requestObservationCountsBySource":self.requestCountsBySource.copy, @"countsAreNotUniqueHTTPRequests":@YES,
            @"nonXHSOrUnsupportedURLCount":@(self.outsideDomainCount), @"requestCatalog":self.requestCatalog.copy,
            @"requestCatalogCount":@(self.requestCatalog.count),
            @"requestCatalogReasonCounts":self.catalogReasonCounts.copy, @"requestCatalogCapacity":@(NWCatalogLimit),
            @"requestCatalogCapacityDropCount":@(self.catalogCapacityDrops), @"selectedRouteCapacityDropCount":@(self.selectedRouteCapacityDrops),
            @"catalogCannotConsumeSelectedResponseBudget":@YES,
            @"responseBodyLimit":@(NWBodyLimit), @"noObservedHostReadRequest":@(self.candidateReadRoutes == 0),
            @"captureGETHEADAndExplicitReadPOST":@YES, @"postReadIntentIsPassiveCandidateOnly":@YES,
            @"replaySafetyClaimed":@NO, @"pluginRequestedNetwork":@NO, @"taskResumeInvoked":@NO,
            @"taskCancelInvoked":@NO, @"navigationInvoked":@NO, @"followOrSendInvoked":@NO,
            @"requestHeadersRecorded":@NO, @"requestQueryValuesRecorded":@NO, @"liveTaskRetention":@NO};
    }
}
@end
