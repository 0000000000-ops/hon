#import "XKHeadlessComment.h"
#import "XKNetHarvest.h"
#import "XKProspect.h"
#import "XKCommon.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <string.h>

#pragma mark - 工具（定义在前，避免前置声明问题）

static id XKHCall0(id object, NSString *name) {
    if (!object || ![object respondsToSelector:NSSelectorFromString(name)]) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(name)); }
    @catch (__unused NSException *exception) { return nil; }
}

static NSString *XKHStr(id object, NSString *key) {
    if (!object || ![object respondsToSelector:NSSelectorFromString(key)]) return nil;
    @try {
        id v = ((id (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(key));
        return [v isKindOfClass:NSString.class] ? v : nil;
    } @catch (__unused NSException *exception) { return nil; }
}

static BOOL XKHMethodABI(Class cls, NSString *name, const char *expected) {
    if (!cls) return NO;
    Method m = class_getInstanceMethod(cls, NSSelectorFromString(name));
    if (!m) return NO;
    const char *enc = method_getTypeEncoding(m);
    return enc && strcmp(enc, expected) == 0;
}

static void XKHLog(NSString *step, NSDictionary *detail) {
    NSMutableDictionary *event = [detail mutableCopy] ?: [NSMutableDictionary dictionary];
    event[@"tag"] = @"headless";
    event[@"step"] = step;
    XKLogEvent(event);
}

#pragma mark - XKHeadlessComment

@implementation XKHeadlessComment

+ (instancetype)shared {
    static XKHeadlessComment *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [[self alloc] init]; });
    return instance;
}

- (BOOL)hasTemplate {
    NSDictionary *t = [[XKNetHarvest shared] commentTemplate];
    return t && [t[@"query"] isKindOfClass:NSDictionary.class] && [t[@"query"][@"note_id"] length];
}

- (void)harvestCommentsForNoteID:(NSString *)noteID completion:(void (^)(NSUInteger, NSString *))completion {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self harvestCommentsForNoteID:noteID completion:completion];
        });
        return;
    }
    NSDictionary *template = [[XKNetHarvest shared] commentTemplate];
    NSDictionary *baseQuery = [template[@"query"] isKindOfClass:NSDictionary.class] ? template[@"query"] : nil;
    if (!baseQuery) {
        XKHLog(@"no-template", @{@"noteId":noteID ?: @""});
        if (completion) completion(0, @"no-template");
        return;
    }

    // 1) 用模板 query，替换 note_id，清掉分页 cursor（从第一页开始）
    NSMutableDictionary *query = [baseQuery mutableCopy];
    query[@"note_id"] = noteID ?: @"";
    [query removeObjectForKey:@"cursor"];
    [query removeObjectForKey:@"start"];
    [query removeObjectForKey:@"top_comment_id_v2"];
    [query removeObjectForKey:@"page_context"];
    query[@"top_comment_id_v2"] = @"";

    NSString *host = template[@"host"] ?: @"edith.xiaohongshu.com";
    NSString *path = template[@"path"] ?: @"/api/sns/v5/note/comment/list";
    NSURLComponents *components = [NSURLComponents componentsWithString:[NSString stringWithFormat:@"https://%@", host]];
    components.path = path;
    NSMutableArray<NSURLQueryItem *> *items = [NSMutableArray array];
    for (NSString *key in query) {
        [items addObject:[NSURLQueryItem queryItemWithName:key value:[NSString stringWithFormat:@"%@", query[key]]]];
    }
    components.queryItems = items;
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:components.URL];
    request.HTTPMethod = template[@"httpMethod"] ?: @"GET";

    // 2) 用 App 自带的 WSRURL 通道，让 App 自动签名（与 README 拉黑同思路）
    Class wsrClass = NSClassFromString(@"_TtC12XYWorldSnake6WSRURL");
    Class dataReqClass = NSClassFromString(@"_TtC12XYWorldSnake21WorldSnakeDataRequest");
    if (!XKHMethodABI(wsrClass, @"initWithUrlRequest:", "@24@0:8@16") ||
        !XKHMethodABI(wsrClass, @"xypm_data", "@16@0:8") ||
        !XKHMethodABI(dataReqClass, @"rac_signalForJSONResponse", "@16@0:8")) {
        XKHLog(@"abi-mismatch", @{@"noteId":noteID ?: @"", @"wsr":@(wsrClass != nil), @"dataReq":@(dataReqClass != nil)});
        if (completion) completion(0, @"abi-mismatch");
        return;
    }
    id wsr = nil;
    @try {
        wsr = ((id (*)(id, SEL, id))objc_msgSend)([[wsrClass alloc] init], NSSelectorFromString(@"initWithUrlRequest:"), request);
    } @catch (NSException *exception) {
        XKHLog(@"wsr-init-throw", @{@"noteId":noteID ?: @"", @"error":exception.reason ?: @""});
    }
    if (!wsr) { if (completion) completion(0, @"wsr-init-failed"); return; }

    id dataReq = XKHCall0(wsr, @"xypm_data");
    if (!dataReq) { if (completion) completion(0, @"xypm-data-nil"); return; }
    id signal = XKHCall0(dataReq, @"rac_signalForJSONResponse");
    if (!signal || ![signal isKindOfClass:NSClassFromString(@"RACSignal")]) {
        XKHLog(@"signal-nil", @{@"noteId":noteID ?: @"", @"class":signal ? NSStringFromClass([signal class]) : @"nil"});
        if (completion) completion(0, @"signal-nil");
        return;
    }

    __block BOOL finished = NO;
    void (^next)(id) = ^(id json) {
        if (finished) return;
        NSDictionary *root = [json isKindOfClass:NSDictionary.class] ? json : nil;
        NSDictionary *data = [root[@"data"] isKindOfClass:NSDictionary.class] ? root[@"data"] : nil;
        NSArray *comments = [data[@"comments"] isKindOfClass:NSArray.class] ? data[@"comments"] : nil;
        XKHLog(@"response", @{@"noteId":noteID ?: @"", @"count":@(comments.count)});
        NSMutableArray *rows = [NSMutableArray array];
        for (id item in comments) {
            if (![item isKindOfClass:NSDictionary.class]) continue;
            NSDictionary *row = (NSDictionary *)item;
            NSDictionary *user = [row[@"user"] isKindOfClass:NSDictionary.class] ? row[@"user"] : nil;
            NSString *uid = XKHStr(user, @"userid") ?: XKHStr(user, @"userId") ?: XKHStr(user, @"user_id");
            NSString *cid = XKHStr(row, @"id") ?: XKHStr(row, @"commentId");
            if (!uid.length || !cid.length) continue;
            [rows addObject:@{@"userID":uid, @"commentID":cid, @"noteID":noteID ?: @"",
                              @"nickname":XKHStr(user, @"nickname") ?: @""}];
        }
        if (rows.count) {
            [[XKProspect shared] ingestNetworkComments:rows.copy noteID:noteID];
            XKHLog(@"ingested", @{@"noteId":noteID ?: @"", @"count":@(rows.count)});
        }
        finished = YES;
        if (completion) completion(rows.count, @"ok");
    };
    void (^error)(NSError *) = ^(NSError *e) {
        if (finished) return;
        finished = YES;
        XKHLog(@"error", @{@"noteId":noteID ?: @"", @"error":e.localizedDescription ?: @""});
        if (completion) completion(0, e.localizedDescription ?: @"error");
    };
    void (^completed)(void) = ^{
        if (finished) return;
        finished = YES;
        XKHLog(@"completed-empty", @{@"noteId":noteID ?: @""});
        if (completion) completion(0, @"completed");
    };
    @try {
        ((void (*)(id, SEL, id, id, id))objc_msgSend)(signal, NSSelectorFromString(@"subscribeNext:error:completed:"), next, error, completed);
    } @catch (NSException *exception) {
        finished = YES;
        XKHLog(@"subscribe-throw", @{@"noteId":noteID ?: @"", @"error":exception.reason ?: @""});
        if (completion) completion(0, @"subscribe-throw");
    }
}

@end
