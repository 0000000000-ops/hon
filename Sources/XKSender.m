#import "XKSender.h"
#import "XKCommon.h"
#import <math.h>

@implementation XKSender

/// 实测：聊天页是 XYPMChatViewController / XYPMChatGroupViewController，
/// 两者都实现 sendText:withReferenceMessage:；消息列表页 XYPMMessageCenterViewController 不实现。
+ (UIViewController *)chatViewController {
    __block UIViewController *found = nil;
    SEL sel = NSSelectorFromString(@"sendText:withReferenceMessage:");
    for (UIWindow *window in UIApplication.sharedApplication.windows) {
        if (window.tag == 0x584B) continue;     // 跳过插件自己的悬浮球窗口
        XKWalkViewControllers(window.rootViewController, 0, ^(UIViewController *vc) {
            if (found) return;
            if ([vc respondsToSelector:sel]) found = vc;
        });
        if (found) break;
    }
    return found;
}

+ (id)chatModelForController:(UIViewController *)vc {
    if (!vc) return nil;
    for (NSString *key in @[@"chatModel", @"baseChatModel", @"chatGroupModel", @"chatUserModel", @"conversationModel"]) {
        id value = nil;
        @try { value = [vc valueForKey:key]; } @catch (__unused NSException *e) { value = nil; }
        if (value && value != NSNull.null) return value;
    }
    return nil;
}

+ (id)sendManager {
    Class cls = NSClassFromString(@"XYPMMessageSendManager");
    if (!cls) return nil;
    SEL shared = NSSelectorFromString(@"sharedManager");
    if (![cls respondsToSelector:shared]) {
        @try { return [cls new]; } @catch (__unused NSException *e) { return nil; }
    }
    return ((id (*)(id, SEL))objc_msgSend)(cls, shared);
}

+ (BOOL)sendText:(NSString *)text error:(NSString **)error {
    if (!text.length) { if (error) *error = @"文字为空"; return NO; }

    UIViewController *vc = [self chatViewController];
    XKLogEvent(@{ @"tag": @"send", @"kind": @"text", @"len": @(text.length),
                  @"vc": vc ? NSStringFromClass(vc.class) : @"nil" });
    if (!vc) {
        if (error) *error = @"请先打开一个私信会话";
        return NO;
    }

    @try {
        // 1) 原生输入框走的就是这一条（实测）
        SEL vcSend = NSSelectorFromString(@"sendText:withReferenceMessage:");
        if ([vc respondsToSelector:vcSend]) {
            ((void (*)(id, SEL, id, id))objc_msgSend)(vc, vcSend, text, nil);
            return YES;
        }

        // 2) 兜底：走 SendManager，但文字接口要的是 UserModel / GroupModel，不是 ChatModel
        id manager = [self sendManager];
        if (!manager) { if (error) *error = @"没有 XYPMMessageSendManager"; return NO; }

        id chatModel = [self chatModelForController:vc];
        BOOL isGroup = [NSStringFromClass([vc class]) containsString:@"Group"];
        if (isGroup) {
            id groupModel = nil;
            @try { groupModel = [vc valueForKey:@"chatGroupModel"]; } @catch (__unused NSException *e) { }
            SEL sel = NSSelectorFromString(@"sendTextMessageWithText:chatGroupModel:");
            if (groupModel && [manager respondsToSelector:sel]) {
                ((id (*)(id, SEL, id, id))objc_msgSend)(manager, sel, text, groupModel);
                return YES;
            }
        } else {
            id userModel = nil;
            SEL asUser = NSSelectorFromString(@"asUserModel");
            if (chatModel && [chatModel respondsToSelector:asUser]) {
                userModel = ((id (*)(id, SEL))objc_msgSend)(chatModel, asUser);
            }
            SEL sel = NSSelectorFromString(@"sendTextMessageWithText:chatUserModel:");
            if (userModel && [manager respondsToSelector:sel]) {
                ((id (*)(id, SEL, id, id))objc_msgSend)(manager, sel, text, userModel);
                return YES;
            }
        }
    } @catch (NSException *e) {
        if (error) *error = e.reason ?: @"发送异常";
        XKLogEvent(@{ @"tag": @"send", @"kind": @"text", @"error": e.reason ?: @"" });
        return NO;
    }

    if (error) *error = @"当前版本没有可用的文字发送方法";
    return NO;
}

+ (BOOL)sendVoiceAtPath:(NSString *)path duration:(double)duration error:(NSString **)error {
    if (!path.length || ![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        if (error) *error = @"语音文件不存在";
        return NO;
    }
    UIViewController *vc = [self chatViewController];
    id model = [self chatModelForController:vc];
    if (!model) { if (error) *error = @"没拿到当前会话模型（请先打开一个私信会话）"; return NO; }

    id manager = [self sendManager];
    SEL sel = NSSelectorFromString(@"sendVoiceMessageWithvoicePath:voiceType:duration:chatModel:");
    if (!manager || ![manager respondsToSelector:sel]) {
        if (error) *error = @"当前版本没有 sendVoiceMessageWithvoicePath 方法";
        return NO;
    }

    NSInteger ms = (NSInteger)llround(MAX(0.1, duration) * 1000.0);
    ms = MIN(MAX(ms, 100), 600000);
    XKLogEvent(@{ @"tag": @"send", @"kind": @"voice", @"path": path.lastPathComponent,
                  @"dur": @(duration), @"model": NSStringFromClass([model class]) });
    @try {
        // 实测参数：voiceType = public.mpeg-4，duration 单位毫秒
        ((void (*)(id, SEL, id, id, NSInteger, id))objc_msgSend)(manager, sel, path, @"public.mpeg-4", ms, model);
        return YES;
    } @catch (NSException *e) {
        if (error) *error = e.reason ?: @"语音发送异常";
        XKLogEvent(@{ @"tag": @"send", @"kind": @"voice", @"error": e.reason ?: @"" });
        return NO;
    }
}

@end
