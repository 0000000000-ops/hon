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

static NSString *NHKey(Class cls, SEL sel) {
    return [NSString stringWithFormat:@"%@|%@", NSStringFromClass(cls), NSStringFromSelector(sel)];
}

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
    [XKProspect harvestLog:@"hv-parsed" detail:@{@"path":path,
        @"rawCount":@(comments.count), @"validCount":@(rows.count)}];
    strong.commentsFound += rows.count;
    [[XKProspect shared] ingestNetworkComments:rows.copy noteID:nil];
}

- (NSDictionary *)diagnostics {
    return @{@"responsesSeen":@(self.responsesSeen), @"commentResponses":@(self.commentResponses),
             @"commentsFound":@(self.commentsFound), @"coverage":gNHCoverage.copy ?: @{}};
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
        @try { [[XKNetHarvest shared] harvestResponseData:data URL:url]; }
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
        @try { [[XKNetHarvest shared] harvestResponseData:data URL:url]; }
        @catch (NSException *e) { [XKProspect harvestLog:@"hv-throw" detail:@{@"error":e.reason ?: @""}]; }
    };
    return wrapped;
}

/// hook dataTaskWithRequest:completionHandler:  (-> NSURLSessionDataTask*)
static id NHDataTaskWithRequestCompletion(id self, SEL selector, NSURLRequest *request, id completion) {
    NSString *key = NHKey(object_getClass(self), selector);
    NSValue *boxed = nil;
    @synchronized (gNHOriginals) { boxed = gNHOriginals[key]; }
    IMP original = boxed ? (IMP)boxed.pointerValue : NULL;
    id wrapped = NHWrapRequestCompletion(completion, request);
    if (!original) return nil;   // 不应发生：hook 时一定保存了 original
    // 直接调用保存的 original IMP（不能再用 objc_msgSend(self, selector)，会递归）
    return ((id (*)(id, SEL, id, id))original)(self, selector, request, wrapped);
}

static id NHDataTaskWithURLCompletion(id self, SEL selector, NSURL *URL, id completion) {
    NSString *key = NHKey(object_getClass(self), selector);
    NSValue *boxed = nil;
    @synchronized (gNHOriginals) { boxed = gNHOriginals[key]; }
    IMP original = boxed ? (IMP)boxed.pointerValue : NULL;
    id wrapped = NHWrapURLCompletion(completion, URL);
    if (!original) return nil;
    return ((id (*)(id, SEL, id, id))original)(self, selector, URL, wrapped);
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
    NSValue *boxed = nil;
    NSString *key = NHKey(object_getClass(object), selector);
    @synchronized (gNHOriginals) { boxed = gNHOriginals[key]; }
    IMP original = boxed ? (IMP)boxed.pointerValue : NULL;
    if (original) ((void (*)(id, SEL, id, id, id))original)(object, selector, session, task, data);
}

/// URLSession:task:didCompleteWithError: —— 请求结束，解析攒下来的 body
static void NHDelegateComplete(id object, SEL selector, NSURLSession *session, NSURLSessionTask *task, NSError *error) {
    @try {
        if ([task isKindOfClass:NSURLSessionTask.class]) {
            NSMutableData *buffer = objc_getAssociatedObject(task, &gNHDelegateBufferKey);
            NSURL *url = task.response.URL ?: objc_getAssociatedObject(task, &gNHDelegateURLKey);
            NSURL *effective = url ?: [task.originalRequest URL];
            if (buffer.length && effective) {
                @try { [[XKNetHarvest shared] harvestResponseData:buffer.copy URL:effective]; }
                @catch (NSException *e) { [XKProspect harvestLog:@"hv-throw" detail:@{@"error":e.reason ?: @""}]; }
            }
            objc_setAssociatedObject(task, &gNHDelegateBufferKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    } @catch (__unused NSException *e) {}
    NSValue *boxed = nil;
    NSString *key = NHKey(object_getClass(object), selector);
    @synchronized (gNHOriginals) { boxed = gNHOriginals[key]; }
    IMP original = boxed ? (IMP)boxed.pointerValue : NULL;
    if (original) ((void (*)(id, SEL, id, id, id))original)(object, selector, session, task, error);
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

    // 保存请求 URL：hook dataTaskWithRequest: 把 URL 关联到 task，delegate 完成时可取
    [XKProspect harvestLog:@"hv-installed" detail:@{@"candidates":@(targets.count),
        @"delegateHooked":@(delegateHooked), @"coverage":gNHCoverage.copy ?: @{}}];
}

@end
