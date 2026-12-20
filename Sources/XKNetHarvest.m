#import "XKNetHarvest.h"
#import "XKProspect.h"
#import "XKCommon.h"
#import <objc/runtime.h>
#import <objc/message.h>

/// 内置抓包实现说明：
/// 小红书评论列表走 NSURLSession，响应是 JSON：data.comments[]，每条
///   { "user": {"userid"/"userId": "24位hex", "nickname": ...}, "id"/"commentId": ..., "note_id": ... }
/// 本模块 hook 两个创建 task 的方法，把它们的 completion block 包一层：
///   - 先调用原始 completion（不影响 App 正常逻辑）
///   - 再检查 response.URL.path 是否评论列表接口，是则解析 JSON 抓评论者
/// 与 XCARuntime 的 XCANetworkObservationV33 hook 形成链：先保存当前 IMP，
/// 调用它拿到 task，我们的 wrapper 只负责旁路，不改返回值。

static NSMutableDictionary<NSString *, NSValue *> *gNHOriginals = nil;
static NSMutableDictionary<NSString *, NSString *> *gNHCoverage = nil;
/// delegate 模式下，用 associated object 在每个 task 上攒响应 body
static char gNHDelegateBufferKey;
static char gNHDelegateURLKey;

/// 防递归 + 沿继承链找 original（照抄 XCANetworkObservationV33 的 NWBeginForward 机制）
/// 关键：hook 装在父类，运行时实例是子类时，必须沿 superclass 链找，否则查不到 original。
static NSUInteger gNHForwardDepth = 0;
static Class gNHForwardClasses[32];
static SEL gNHForwardSelectors[32];
static const void *gNHForwardObjects[32];

static NSString *NHKey(Class cls, SEL sel) {
    return [NSString stringWithFormat:@"%@|%@", NSStringFromClass(cls), NSStringFromSelector(sel)];
}

static IMP NHBeginForward(id object, SEL selector) {
    Class after = Nil;
    for (NSUInteger i = gNHForwardDepth; i > 0; i--)
        if (gNHForwardSelectors[i-1] == selector && gNHForwardObjects[i-1] == (__bridge const void *)object) {
            after = gNHForwardClasses[i-1]; break;
        }
    @synchronized (gNHOriginals) {
        for (Class cls = after ? class_getSuperclass(after) : object_getClass(object); cls; cls = class_getSuperclass(cls)) {
            NSValue *original = gNHOriginals[NHKey(cls, selector)];
            if (!original) continue;
            if (gNHForwardDepth < 32) {
                gNHForwardClasses[gNHForwardDepth] = cls;
                gNHForwardSelectors[gNHForwardDepth] = selector;
                gNHForwardObjects[gNHForwardDepth] = (__bridge const void *)object;
                gNHForwardDepth++;
            }
            return original.pointerValue;
        }
    }
    return NULL;
}
static void NHEndForward(void) { if (gNHForwardDepth) gNHForwardDepth--; }

static BOOL NHIsCommentPath(NSString *path) {
    if (!path.length) return NO;
    NSString *lower = path.lowercaseString;
    // 评论列表：/api/sns/v5/note/comment/list；也兼容其它版本的 note/comment 路径
    return [lower containsString:@"/note/comment/list"] ||
           [lower containsString:@"/note/comments"] ||
           ([lower containsString:@"/comment"] && [lower containsString:@"/note"]);
}

static NSString *NHString(id obj, NSArray<NSString *> *keys) {
    if (!obj || ![obj respondsToSelector:NSSelectorFromString(@"objectForKey:")]) return nil;
    for (NSString *key in keys) {
        id v = nil;
        @try { v = [obj objectForKey:key]; } @catch (__unused NSException *e) { continue; }
        if ([v isKindOfClass:NSString.class] && [(NSString *)v length]) return v;
        if ([v isKindOfClass:NSNumber.class]) return [(NSNumber *)v stringValue];
    }
    return nil;
}

@interface XKNetHarvest ()
@property(nonatomic) NSUInteger responsesSeen;
@property(nonatomic) NSUInteger commentResponses;
@property(nonatomic) NSUInteger commentsFound;
/// 最近一次抓到的评论请求模板（完整 URL + 关键 header），供后台 headless 复用
@property(nonatomic, strong) NSDictionary *commentRequestTemplate;
- (void)recordCommentRequest:(NSURLRequest *)request;
@end

@implementation XKNetHarvest

+ (instancetype)shared {
    static XKNetHarvest *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [[self alloc] init]; });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    if (!gNHOriginals) gNHOriginals = [NSMutableDictionary dictionary];
    if (!gNHCoverage) gNHCoverage = [NSMutableDictionary dictionary];
    return self;
}

/// 通用 hook：只 hook 类自己实现的方法（NWOwnsSelector 语义），保存当前 IMP 并替换。
static BOOL NHHook(Class cls, NSString *name, const char *encoding, IMP wrapper) {
    SEL sel = NSSelectorFromString(name);
    NSString *key = NHKey(cls, sel);
    @synchronized (gNHOriginals) {
        if (gNHOriginals[key]) return YES;               // 已 hook
        Method m = class_getInstanceMethod(cls, sel);
        if (!m) { gNHCoverage[key] = @"missing"; return NO; }
        // 必须是类自己实现的方法（不是继承的），避免误伤父类
        unsigned int count = 0;
        Method *methods = class_copyMethodList(cls, &count);
        BOOL owned = NO;
        for (unsigned int i = 0; i < count; i++) if (method_getName(methods[i]) == sel) { owned = YES; break; }
        free(methods);
        if (!owned) { gNHCoverage[key] = @"inherited"; return NO; }
        const char *actual = method_getTypeEncoding(m);
        if (!actual || strcmp(actual, encoding)) {
            gNHCoverage[key] = [NSString stringWithFormat:@"abi:%@", actual ? [NSString stringWithUTF8String:actual] : @"nil"];
            return NO;
        }
        IMP original = method_getImplementation(m);
        if (original == wrapper) return NO;
        gNHOriginals[key] = [NSValue valueWithPointer:original];
        method_setImplementation(m, wrapper);
        gNHCoverage[key] = @"installed";
        return YES;
    }
}

/// 记录评论请求模板：完整 query 参数 + 签名 header 的 key 列表。
/// 供后台 headless 复用（改 note_id 重新发），这是"不跳页主动抓评论"的基础。
- (void)recordCommentRequest:(NSURLRequest *)request {
    NSURL *url = request.URL;
    if (!url || !NHIsCommentPath(url.path)) return;
    NSMutableDictionary *query = [NSMutableDictionary dictionary];
    for (NSURLQueryItem *item in [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].queryItems ?: @[]) {
        if (item.name.length) query[item.name] = item.value ?: @"";
    }
    NSArray *headerKeys = [[request.allHTTPHeaderFields allKeys] sortedArrayUsingSelector:@selector(compare:)];
    NSDictionary *template = @{@"scheme":url.scheme ?: @"", @"host":url.host ?: @"",
        @"path":url.path ?: @"", @"query":query.copy, @"headerKeys":headerKeys ?: @[],
        @"httpMethod":request.HTTPMethod ?: @"GET"};
    self.commentRequestTemplate = template;
    // 日志：完整 query（含 note_id/cursor 真实值）+ header key 名。签名 header 的值不打印。
    [XKProspect harvestLog:@"hv-request-template" detail:@{@"query":query.copy, @"headerKeys":headerKeys ?: @[],
        @"host":url.host ?: @"", @"path":url.path ?: @""}];
}

/// 解析评论 JSON 并旁路入队。data 可以是 NSData 或已解码的 NSDictionary。
- (void)harvestResponseData:(id)payload URL:(NSURL *)url {
    XKNetHarvest *strong = self;
    strong.responsesSeen += 1;
    NSString *path = url.path ?: @"";
    if (!NHIsCommentPath(path)) return;
    strong.commentResponses += 1;

    id decoded = payload;
    if ([payload isKindOfClass:NSData.class]) {
        NSData *data = (NSData *)payload;
        if (!data.length || data.length > 8 * 1024 * 1024) {
            [XKProspect harvestLog:@"hv-body-skip" detail:@{@"bytes":@(data.length)}];
            return;
        }
        decoded = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    }
    NSDictionary *root = [decoded isKindOfClass:NSDictionary.class] ? decoded : nil;
    NSDictionary *data = [root[@"data"] isKindOfClass:NSDictionary.class] ? root[@"data"] : nil;
    NSArray *comments = [data[@"comments"] isKindOfClass:NSArray.class] ? data[@"comments"] :
                        ([root[@"comments"] isKindOfClass:NSArray.class] ? root[@"comments"] : nil);
    if (!comments) {
        [XKProspect harvestLog:@"hv-no-comments" detail:@{@"path":path,
             @"keys":[[root allKeys] componentsJoinedByString:@","]}];
        return;
    }

    NSMutableArray *rows = [NSMutableArray array];
    for (id item in comments) {
        if (![item isKindOfClass:NSDictionary.class]) continue;
        NSDictionary *row = (NSDictionary *)item;
        NSDictionary *user = [row[@"user"] isKindOfClass:NSDictionary.class] ? row[@"user"] : nil;
        NSString *userID = NHString(user, @[@"userid", @"userId", @"user_id"]);
        NSString *commentID = NHString(row, @[@"id", @"commentId", @"comment_id"]);
        NSString *noteID = NHString(row, @[@"note_id", @"noteId", @"noteID"]);
        NSString *nick = NHString(user, @[@"nickname", @"nick"]) ?: @"";
        if (!userID.length || !commentID.length) continue;
        [rows addObject:@{@"userID":userID, @"commentID":commentID,
                          @"noteID":noteID ?: @"", @"nickname":nick}];
    }
    NSDictionary *sample = rows.firstObject ?: @{};
    [XKProspect harvestLog:@"hv-parsed" detail:@{@"path":path,
        @"rawCount":@(comments.count), @"validCount":@(rows.count),
        @"sampleUid":sample[@"userID"] ?: @"", @"sampleCid":sample[@"commentID"] ?: @"",
        @"sampleNick":sample[@"nickname"] ?: @""}];
    strong.commentsFound += rows.count;
    [[XKProspect shared] ingestNetworkComments:rows.copy noteID:nil];
}

/// 采样所有经过 hook 的请求路径（限频），用于判断 hook 是否真的在抓包
static NSUInteger gNHSampleCount = 0;
static NSTimeInterval gNHSampleLastTime = 0;
- (void)samplePath:(NSURL *)url {
    NSString *path = url.path ?: @"(nil)";
    gNHSampleCount += 1;
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    if (gNHSampleCount <= 12 || now - gNHSampleLastTime > 3.0) {
        gNHSampleLastTime = now;
        [XKProspect harvestLog:@"hv-path" detail:@{@"path":path, @"n":@(gNHSampleCount)}];
    }
}

- (NSDictionary *)diagnostics {
    return @{@"responsesSeen":@(self.responsesSeen), @"commentResponses":@(self.commentResponses),
             @"commentsFound":@(self.commentsFound), @"coverage":gNHCoverage.copy ?: @{}};
}

- (NSDictionary *)commentTemplate {
    return self.commentRequestTemplate;
}

#pragma mark - completion 包装

/// dataTaskWithRequest:completionHandler: 的 completion 签名：void(^)(NSData*, NSURLResponse*, NSError*)
typedef void (^NHCompletionBlock)(NSData * _Nullable, NSURLResponse * _Nullable, NSError * _Nullable);

static id NHWrapRequestCompletion(id originalCompletion, NSURLRequest *request) {
    if (!originalCompletion) return nil;
    NSURL *capturedURL = request.URL;
    NHCompletionBlock cb = [originalCompletion copy];
    NHCompletionBlock wrapped = ^(NSData *data, NSURLResponse *response, NSError *error) {
        if (cb) cb(data, response, error);
        NSURL *url = response.URL ?: capturedURL;
        @try {
            XKNetHarvest *h = [XKNetHarvest shared];
            [h samplePath:url];
            [h harvestResponseData:data URL:url];
        }
        @catch (NSException *e) { [XKProspect harvestLog:@"hv-throw" detail:@{@"error":e.reason ?: @""}]; }
    };
    return wrapped;
}

static id NHWrapURLCompletion(id originalCompletion, NSURL *URL) {
    if (!originalCompletion) return nil;
    NSURL *capturedURL = URL;
    NHCompletionBlock cb = [originalCompletion copy];
    NHCompletionBlock wrapped = ^(NSData *data, NSURLResponse *response, NSError *error) {
        if (cb) cb(data, response, error);
        NSURL *url = response.URL ?: capturedURL;
        @try {
            XKNetHarvest *h = [XKNetHarvest shared];
            [h samplePath:url];
            [h harvestResponseData:data URL:url];
        }
        @catch (NSException *e) { [XKProspect harvestLog:@"hv-throw" detail:@{@"error":e.reason ?: @""}]; }
    };
    return wrapped;
}

/// hook dataTaskWithRequest:completionHandler:  (-> NSURLSessionDataTask*)
static id NHDataTaskWithRequestCompletion(id self, SEL selector, NSURLRequest *request, id completion) {
    IMP original = NHBeginForward(self, selector);
    id wrapped = NHWrapRequestCompletion(completion, request);
    // 记录评论请求模板（完整 query + header key），供后台 headless 复用
    @try { [[XKNetHarvest shared] recordCommentRequest:request]; }
    @catch (__unused NSException *e) {}
    if (!original) return nil;   // 找不到 original 不能硬调，否则递归
    id result = ((id (*)(id, SEL, id, id))original)(self, selector, request, wrapped);
    NHEndForward();
    return result;
}

static id NHDataTaskWithURLCompletion(id self, SEL selector, NSURL *URL, id completion) {
    IMP original = NHBeginForward(self, selector);
    id wrapped = NHWrapURLCompletion(completion, URL);
    if (!original) return nil;
    id result = ((id (*)(id, SEL, id, id))original)(self, selector, URL, wrapped);
    NHEndForward();
    return result;
}

/// 不带 completion 的创建方法（delegate 模式）：拿到 task 后把 URL 关联上，
/// 这样 didCompleteWithError 里即使 task.response 为空也能知道请求的接口路径。
static id NHDataTaskWithRequestPlain(id self, SEL selector, NSURLRequest *request) {
    @try { [[XKNetHarvest shared] recordCommentRequest:request]; }
    @catch (__unused NSException *e) {}
    IMP original = NHBeginForward(self, selector);
    if (!original) return nil;
    id task = ((id (*)(id, SEL, id))original)(self, selector, request);
    NHEndForward();
    @try {
        if ([task isKindOfClass:NSURLSessionTask.class] && request.URL) {
            objc_setAssociatedObject(task, &gNHDelegateURLKey, request.URL, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    } @catch (__unused NSException *e) {}
    return task;
}

static id NHDataTaskWithURLPlain(id self, SEL selector, NSURL *URL) {
    IMP original = NHBeginForward(self, selector);
    if (!original) return nil;
    id task = ((id (*)(id, SEL, id))original)(self, selector, URL);
    NHEndForward();
    @try {
        if ([task isKindOfClass:NSURLSessionTask.class] && URL) {
            objc_setAssociatedObject(task, &gNHDelegateURLKey, URL, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    } @catch (__unused NSException *e) {}
    return task;
}

#pragma mark - delegate 路径 hook（小红书评论接口多走这条）

/// URLSession:dataTask:didReceiveData: —— 攒 body
static void NHDelegateData(id object, SEL selector, NSURLSession *session, NSURLSessionDataTask *task, NSData *data) {
    @try {
        if ([task isKindOfClass:NSURLSessionTask.class] && [data isKindOfClass:NSData.class]) {
            NSMutableData *buffer = objc_getAssociatedObject(task, &gNHDelegateBufferKey);
            if (!buffer) {
                buffer = [NSMutableData data];
                objc_setAssociatedObject(task, &gNHDelegateBufferKey, buffer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            if (buffer.length + data.length <= 8 * 1024 * 1024) [buffer appendData:data];
        }
    } @catch (__unused NSException *e) {}
    IMP original = NHBeginForward(object, selector);
    if (original) ((void (*)(id, SEL, id, id, id))original)(object, selector, session, task, data);
    NHEndForward();
}

/// URLSession:task:didCompleteWithError: —— 请求结束，解析攒下来的 body
static void NHDelegateComplete(id object, SEL selector, NSURLSession *session, NSURLSessionTask *task, NSError *error) {
    @try {
        if ([task isKindOfClass:NSURLSessionTask.class]) {
            NSMutableData *buffer = objc_getAssociatedObject(task, &gNHDelegateBufferKey);
            NSURL *url = task.response.URL ?: objc_getAssociatedObject(task, &gNHDelegateURLKey);
            NSURL *effective = url ?: [task.originalRequest URL];
            if (effective) {
                XKNetHarvest *h = [XKNetHarvest shared];
                [h samplePath:effective];
                if (buffer.length) {
                    @try { [h harvestResponseData:buffer.copy URL:effective]; }
                    @catch (NSException *e) { [XKProspect harvestLog:@"hv-throw" detail:@{@"error":e.reason ?: @""}]; }
                }
            }
            objc_setAssociatedObject(task, &gNHDelegateBufferKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    } @catch (__unused NSException *e) {}
    IMP original = NHBeginForward(object, selector);
    if (original) ((void (*)(id, SEL, id, id, id))original)(object, selector, session, task, error);
    NHEndForward();
}

- (void)install {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self install]; });
        return;
    }
    // NSURLSession 及其子类里"自己实现"这两个方法的类
    unsigned int count = 0;
    Class *classes = objc_copyClassList(&count);
    NSMutableArray<Class> *targets = [NSMutableArray array];
    for (unsigned int i = 0; i < count; i++) {
        Class cls = classes[i];
        BOOL isSession = NO;
        for (Class a = cls; a; a = class_getSuperclass(a)) if (a == NSURLSession.class) { isSession = YES; break; }
        if (isSession) [targets addObject:cls];
    }
    free(classes);

    for (Class cls in targets) {
        NHHook(cls, @"dataTaskWithRequest:completionHandler:", "@32@0:8@16@?24", (IMP)NHDataTaskWithRequestCompletion);
        NHHook(cls, @"dataTaskWithURL:completionHandler:", "@32@0:8@16@?24", (IMP)NHDataTaskWithURLCompletion);
        NHHook(cls, @"dataTaskWithRequest:", "@24@0:8@16", (IMP)NHDataTaskWithRequestPlain);
        NHHook(cls, @"dataTaskWithURL:", "@24@0:8@16", (IMP)NHDataTaskWithURLPlain);
    }

    // delegate 模式：hook 实现 URLSession:dataTask:didReceiveData: 的类（通常是 App 内部代理）
    unsigned int dcount = 0;
    Class *allClasses = objc_copyClassList(&dcount);
    NSUInteger delegateHooked = 0;
    for (unsigned int i = 0; i < dcount; i++) {
        Class cls = allClasses[i];
        const char *image = class_getImageName(cls);
        NSString *imagePath = image ? [NSString stringWithUTF8String:image] : @"";
        // 只 hook App 自己的类（跟 V33 一样的过滤），避免动系统类
        if (![imagePath hasPrefix:[NSBundle.mainBundle.bundlePath stringByAppendingString:@"/"]]) continue;
        Method dm = class_getInstanceMethod(cls, NSSelectorFromString(@"URLSession:dataTask:didReceiveData:"));
        Method cm = class_getInstanceMethod(cls, NSSelectorFromString(@"URLSession:task:didCompleteWithError:"));
        if (dm && cm) {
            if (NHHook(cls, @"URLSession:dataTask:didReceiveData:", "v40@0:8@16@24@32", (IMP)NHDelegateData)) delegateHooked += 1;
            NHHook(cls, @"URLSession:task:didCompleteWithError:", "v40@0:8@16@24@32", (IMP)NHDelegateComplete);
        }
    }
    free(allClasses);

    // 易读摘要：把每个候选 hook 的结果单独打一行，方便面板上看清（字典在面板会被显示成一长串）
    NSUInteger installedCount = 0, abiMismatch = 0, inheritedCount = 0, missingCount = 0;
    for (NSString *k in gNHCoverage) {
        NSString *v = gNHCoverage[k];
        if ([v isEqualToString:@"installed"]) installedCount += 1;
        else if ([v hasPrefix:@"abi:"]) abiMismatch += 1;
        else if ([v isEqualToString:@"inherited"]) inheritedCount += 1;
        else if ([v isEqualToString:@"missing"]) missingCount += 1;
        [XKProspect harvestLog:@"hv-hook" detail:@{@"key":k, @"r":v}];
    }
    [XKProspect harvestLog:@"hv-installed" detail:@{@"candidates":@(targets.count),
        @"delegateHooked":@(delegateHooked), @"installed":@(installedCount), @"abiBad":@(abiMismatch),
        @"inherited":@(inheritedCount), @"missing":@(missingCount)}];
}

@end
