#import "XKCommon.h"

UIWindow *XKKeyWindow(void) {
    UIWindow *key = nil;
    for (UIWindow *w in UIApplication.sharedApplication.windows) {
        if (w.tag == 0x584B) continue;   // 插件自己的悬浮球窗口
        if (w.isKeyWindow) { key = w; break; }
    }
    if (!key) {
        for (UIWindow *w in UIApplication.sharedApplication.windows) {
            if (w.tag == 0x584B) continue;
            if (!w.hidden && w.alpha > 0.01) { key = w; break; }
        }
    }
    if (!key) {
        for (UIWindow *w in UIApplication.sharedApplication.windows) {
            if (w.tag != 0x584B) { key = w; break; }
        }
    }
    return key;
}

void XKWalkViewControllers(UIViewController *vc, NSInteger depth, void (^visit)(UIViewController *)) {
    if (!vc || depth > 14) return;
    visit(vc);
    if (vc.presentedViewController) XKWalkViewControllers(vc.presentedViewController, depth + 1, visit);
    for (UIViewController *child in vc.childViewControllers) XKWalkViewControllers(child, depth + 1, visit);
    if ([vc isKindOfClass:UINavigationController.class]) {
        XKWalkViewControllers(((UINavigationController *)vc).topViewController, depth + 1, visit);
    }
    if ([vc isKindOfClass:UITabBarController.class]) {
        XKWalkViewControllers(((UITabBarController *)vc).selectedViewController, depth + 1, visit);
    }
}

UIViewController *XKTopViewController(void) {
    UIViewController *vc = XKKeyWindow().rootViewController;
    while (vc) {
        if (vc.presentedViewController && !vc.presentedViewController.isBeingDismissed) {
            vc = vc.presentedViewController;
        } else if ([vc isKindOfClass:UINavigationController.class] && ((UINavigationController *)vc).topViewController) {
            vc = ((UINavigationController *)vc).topViewController;
        } else if ([vc isKindOfClass:UITabBarController.class] && ((UITabBarController *)vc).selectedViewController) {
            vc = ((UITabBarController *)vc).selectedViewController;
        } else if (vc.childViewControllers.count == 1) {
            vc = vc.childViewControllers.firstObject;
        } else {
            break;
        }
    }
    return vc;
}

NSString *XKDocumentsDir(void) {
    NSString *dir = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    return dir ?: NSTemporaryDirectory();
}

NSString *XKLogDirectory(void) {
    static NSString *dir = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        NSMutableArray<NSString *> *candidates = [NSMutableArray array];
        // App 沙盒 Documents 一定可写；/var/mobile/Documents 在 App 沙盒里实测写不进去（只是兜底）
        [candidates addObject:[XKDocumentsDir() stringByAppendingPathComponent:@"XHSKit"]];
        [candidates addObject:@"/var/mobile/Documents/XHSKit"];
        for (NSString *candidate in candidates) {
            [fm createDirectoryAtPath:candidate withIntermediateDirectories:YES attributes:nil error:nil];
            NSString *probe = [candidate stringByAppendingPathComponent:@".write_probe"];
            if ([@"ok" writeToFile:probe atomically:YES encoding:NSUTF8StringEncoding error:nil]) {
                [fm removeItemAtPath:probe error:nil];
                dir = candidate;
                break;
            }
        }
        if (!dir) dir = NSTemporaryDirectory();
    });
    return dir;
}

static NSDateFormatter *XKISOFormatter(void) {
    static NSDateFormatter *fmt = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        fmt = [NSDateFormatter new];
        fmt.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        fmt.dateFormat = @"yyyy-MM-dd'T'HH:mm:ss.SSSZ";
    });
    return fmt;
}

void XKLogEvent(NSDictionary *event) {
    NSMutableDictionary *dict = [event mutableCopy] ?: [NSMutableDictionary dictionary];
    if (!dict[@"time"]) dict[@"time"] = [XKISOFormatter() stringFromDate:NSDate.date];
    NSData *data = [NSJSONSerialization dataWithJSONObject:dict options:0 error:nil];
    if (!data) return;
    NSMutableData *line = [data mutableCopy];
    [line appendBytes:"\n" length:1];
    NSArray *paths = @[[XKLogDirectory() stringByAppendingPathComponent:@"events.jsonl"]];
    // 额外镜像一份到 /var/mobile/Media（USB 的 AFC 只开放这个目录，方便电脑直接拉）
    NSString *mediaDir = @"/var/mobile/Media/XHSKit";
    if ([[NSFileManager defaultManager] createDirectoryAtPath:mediaDir withIntermediateDirectories:YES attributes:nil error:nil]) {
        paths = [paths arrayByAddingObject:[mediaDir stringByAppendingPathComponent:@"events.jsonl"]];
    }
    for (NSString *path in paths) {
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
        if (!fh) {
            [[NSFileManager defaultManager] createFileAtPath:path contents:nil attributes:nil];
            fh = [NSFileHandle fileHandleForWritingAtPath:path];
        }
        if (!fh) continue;
        @try {
            [fh seekToEndOfFile];
            [fh writeData:line];
        } @catch (__unused NSException *e) { }
        [fh closeFile];
    }
}

void XKLog(NSString *fmt, ...) {
    va_list args;
    va_start(args, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:args];
    va_end(args);
    XKLogEvent(@{ @"tag": @"log", @"message": msg ?: @"" });
}

NSString *XKDescribe(id object, NSUInteger limit) {
    if (!object) return @"(nil)";
    NSString *text = nil;
    @try { text = [object description]; } @catch (__unused NSException *e) { text = nil; }
    if (!text) text = NSStringFromClass([object class]);
    if (text.length > limit) text = [[text substringToIndex:limit] stringByAppendingString:@"…"];
    return text;
}

NSArray<Class> *XKClassesMatching(NSString *pattern) {
    NSRegularExpression *rx = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:nil];
    NSMutableArray *out = [NSMutableArray array];
    int count = objc_getClassList(NULL, 0);
    if (count <= 0) return out;
    Class *classes = (Class *)malloc(sizeof(Class) * (NSUInteger)count);
    count = objc_getClassList(classes, count);
    for (int i = 0; i < count; i++) {
        Class cls = classes[i];
        const char *name = class_getName(cls);
        if (!name) continue;
        NSString *s = [NSString stringWithUTF8String:name];
        if (!s) continue;
        if ([rx firstMatchInString:s options:0 range:NSMakeRange(0, s.length)]) [out addObject:cls];
    }
    free(classes);
    return out;
}

BOOL XKClassLooksLikeChat(NSString *name) {
    if (!name.length) return NO;
    if ([name containsString:@"Chatset"] || [name containsString:@"ChatSet"]) return NO;
    if ([name containsString:@"MessageCenter"] || [name containsString:@"MessageList"]) return NO;
    return [name containsString:@"Chat"] || [name containsString:@"Conversation"];
}

static UIView *XKFindResponder(UIView *view) {
    if (!view) return nil;
    if (view.isFirstResponder) return view;
    for (UIView *sub in view.subviews) {
        UIView *found = XKFindResponder(sub);
        if (found) return found;
    }
    return nil;
}

UIView *XKFirstResponderInApp(void) {
    for (UIWindow *window in UIApplication.sharedApplication.windows) {
        if (window.tag == 0x584B) continue;   // 插件自己的窗口
        UIView *found = XKFindResponder(window);
        if (found) return found;
    }
    return nil;
}
