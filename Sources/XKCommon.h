#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

NS_ASSUME_NONNULL_BEGIN

UIWindow *XKKeyWindow(void);
UIViewController *XKTopViewController(void);
NSString *XKDocumentsDir(void);
NSString *XKLogDirectory(void);
void XKLog(NSString *fmt, ...);
void XKLogEvent(NSDictionary *event);
NSString *XKDescribe(id _Nullable object, NSUInteger limit);
NSArray<Class> *XKClassesMatching(NSString *pattern);
BOOL XKClassLooksLikeChat(NSString *name);
void XKWalkViewControllers(UIViewController *vc, NSInteger depth, void (^visit)(UIViewController *vc));
UIView * _Nullable XKFirstResponderInApp(void);

NS_ASSUME_NONNULL_END
