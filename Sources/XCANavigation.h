#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface XCAMessageRoute : NSObject
@property(nonatomic, readonly, weak) UIViewController *contentController;
@property(nonatomic, readonly, weak) UIViewController *stackAnchor;
@property(nonatomic, readonly, weak) UINavigationController *navigationController;
@property(nonatomic, readonly, copy) NSArray<UIViewController *> *originalStack;
@property(nonatomic, readonly, strong) id interactionSection;
@property(nonatomic, readonly, copy) NSDictionary *diagnostics;
- (BOOL)isVisible;
- (BOOL)openComments;
@end

FOUNDATION_EXPORT XCAMessageRoute * _Nullable XCAResolveMessagesRoute(NSDictionary * _Nullable * _Nullable diagnostics);
FOUNDATION_EXPORT UIViewController * _Nullable XCANavigationTopController(void);
FOUNDATION_EXPORT UIViewController * _Nullable XCAResolveVisibleCommentList(void);
FOUNDATION_EXPORT UIViewController * _Nullable XCANavigationStackAnchor(UIViewController *content, UINavigationController *navigation);
FOUNDATION_EXPORT BOOL XCANavigationControllerIsVisible(UIViewController *controller);
FOUNDATION_EXPORT UINavigationController * _Nullable XCANavigationPushedListController(XCAMessageRoute *route, UIViewController * _Nullable list);
FOUNDATION_EXPORT BOOL XCANavigationOwnsPushedList(XCAMessageRoute *route, UIViewController * _Nullable list);
FOUNDATION_EXPORT NSDictionary *XCANavigationPushedListDiagnostics(XCAMessageRoute *route, UIViewController * _Nullable list);
FOUNDATION_EXPORT NSDictionary *XCANavigationDiagnostics(void);
FOUNDATION_EXPORT void XCAObserveInteractionSection(id section, id _Nullable cell);

NS_ASSUME_NONNULL_END
