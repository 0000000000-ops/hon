#import <UIKit/UIKit.h>
#import "Sources/XKHub.h"
#import "Sources/XKProbe.h"
#import "Sources/XKBlock.h"
#import "Sources/XKHook.h"
#import "Sources/XCARuntime.h"

static BOOL XKIsHost(void) {
    return [NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.xingin.discover"];
}

__attribute__((constructor)) static void XKEntry(void) {
    @autoreleasepool {
        NSString *bootPath = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/xk-boot.txt"];
        [[NSString stringWithFormat:@"boot pid=%d at=%@", getpid(), NSDate.date]
            writeToFile:bootPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
        if (!XKIsHost()) return;
        [[NSString stringWithFormat:@"host ok pid=%d", getpid()]
            writeToFile:[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/xk-boot2.txt"]
             atomically:YES encoding:NSUTF8StringEncoding error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{
            [[XKHook shared] install];      // 动态取证探针：只记录，不改原生行为
            [[XCARuntime shared] install];   // 自动化：原 V48 运行时，逻辑不变
            [[XKProbe shared] install];      // 删除接口探针
            [[XKHub shared] install];        // 悬浮球：自动化 / 语音 / 文字 / 删除
            // 动态分析：只有 Documents/XHSKit/diag.txt 存在时才跑，跑完删文件
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [[XKBlock shared] autoDiagnoseFromFile];
            });
        });
    }
}

