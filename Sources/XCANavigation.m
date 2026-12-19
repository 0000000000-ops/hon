#import "XCANavigation.h"
#import "XCANavigationPolicyV12.h"

#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>

static BOOL XCANHasABI(id object, NSString *selectorName, const char *encoding) {
    if (!object) return NO;
    Method method = class_getInstanceMethod(object_getClass(object), NSSelectorFromString(selectorName));
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    return actual && strcmp(actual, encoding) == 0;
}

static id XCANObject(id object, NSString *selectorName) {
    if (!XCANHasABI(object, selectorName, "@16@0:8")) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(selectorName)); }
    @catch (__unused NSException *exception) { return nil; }
}

static BOOL XCANKind(id object, NSString *className) {
    Class cls = NSClassFromString(className);
    return cls && [object isKindOfClass:cls];
}

static BOOL XCANIsCommentList(UIViewController *controller) {
    for (NSString *name in @[@"_TtC14XYMessageUIKit33InteractCommentAndATViewConroller",
        @"XYMessageUIKit.InteractCommentAndATViewConroller"]) {
        if (XCANKind(controller, name) || [NSStringFromClass(controller.class) isEqualToString:name]) return YES;
    }
    return NO;
}

static NSArray<NSString *> *XCANControllerClasses(NSArray<UIViewController *> *controllers) {
    NSMutableArray<NSString *> *classes = [NSMutableArray array];
    for (UIViewController *controller in controllers) [classes addObject:NSStringFromClass(controller.class)];
    return classes.copy;
}

static NSArray<UIWindow *> *XCANWindows(void) {
    NSMutableArray *windows = [NSMutableArray array];
    if ([UIDevice.currentDevice.systemVersion compare:@"13.0" options:NSNumericSearch] != NSOrderedAscending) {
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if ([scene isKindOfClass:UIWindowScene.class] && scene.activationState == UISceneActivationStateForegroundActive)
                [windows addObjectsFromArray:((UIWindowScene *)scene).windows];
        }
    } else [windows addObjectsFromArray:UIApplication.sharedApplication.windows];
    return windows;
}

static UIWindow *XCANWindow(void) {
    UIWindow *fallback = nil;
    for (UIWindow *window in XCANWindows()) {
        if (window.hidden || window.alpha < 0.01 || window.windowLevel != UIWindowLevelNormal || !window.rootViewController) continue;
        if (window.isKeyWindow) return window;
        if (!fallback || window.bounds.size.width * window.bounds.size.height > fallback.bounds.size.width * fallback.bounds.size.height)
            fallback = window;
    }
    return fallback;
}

static CGRect XCANVisibleRect(UIView *view, UIWindow *window) {
    if (!view || view.window != window) return CGRectZero;
    CGRect result = [view convertRect:view.bounds toView:window];
    for (UIView *ancestor = view; ancestor; ancestor = ancestor.superview) {
        if (ancestor.hidden || ancestor.alpha < 0.01) return CGRectZero;
        if (ancestor.clipsToBounds || ancestor == window) {
            result = CGRectIntersection(result, [ancestor convertRect:ancestor.bounds toView:window]);
            if (CGRectIsNull(result) || CGRectIsEmpty(result)) return CGRectZero;
        }
    }
    return CGRectIntersection(result, window.bounds);
}

static BOOL XCANViewVisible(UIViewController *controller, UIWindow *window) {
    CGRect rect = XCANVisibleRect(controller.viewIfLoaded, window);
    return !CGRectIsNull(rect) && !CGRectIsEmpty(rect) && rect.size.width > 1 && rect.size.height > 1;
}

static BOOL XCANDescendant(UIViewController *child, UIViewController *parent) {
    for (UIViewController *item = child; item; item = item.parentViewController) if (item == parent) return YES;
    return child.viewIfLoaded && parent.viewIfLoaded && [child.viewIfLoaded isDescendantOfView:parent.viewIfLoaded];
}

static UIViewController *XCANSelectedChild(UIViewController *controller, UIWindow *window, NSString **source, NSMutableArray *notes) {
    UIViewController *presented = controller.presentedViewController;
    if (presented && !presented.isBeingDismissed) { *source = @"presentedViewController"; return presented; }
    if ([controller isKindOfClass:UINavigationController.class]) {
        *source = @"UINavigationController.topViewController";
        return ((UINavigationController *)controller).topViewController;
    }
    if ([controller isKindOfClass:UITabBarController.class]) {
        *source = @"UITabBarController.selectedViewController";
        return ((UITabBarController *)controller).selectedViewController;
    }
    if ([controller isKindOfClass:UIPageViewController.class]) {
        NSArray *pages = ((UIPageViewController *)controller).viewControllers;
        if (pages.count == 1) { *source = @"UIPageViewController.singleSelectedPage"; return pages.firstObject; }
        if (pages.count > 1) [notes addObject:@{@"reason":@"multiple_selected_pages", @"class":NSStringFromClass(controller.class)}];
        return nil;
    }

    // The app's home controller is a custom container, not a UIKit tab controller.
    if (XCANKind(controller, @"XYPHClassicHomeViewController")) {
        id tabbar = XCANObject(controller, @"tabbarController");
        [notes addObject:@{@"probe":@"XYPHClassicHomeViewController.tabbarController",
            @"getterABIValid":@(XCANHasABI(controller, @"tabbarController", "@16@0:8")),
            @"resultClass":tabbar ? NSStringFromClass([tabbar class]) : @""}];
        if ([tabbar isKindOfClass:UIViewController.class] && tabbar != controller &&
            XCANDescendant(tabbar, controller) && XCANViewVisible(tabbar, window) &&
            ([tabbar isKindOfClass:UITabBarController.class] || XCANHasABI(tabbar, @"selectedViewController", "@16@0:8"))) {
            *source = @"XYPHClassicHomeViewController.tabbarController";
            return tabbar;
        }
    }
    for (NSString *className in @[@"XYPHHomeTabbarController", @"XYTabbarController"]) {
        if (!XCANKind(controller, className)) continue;
        id selected = XCANObject(controller, @"selectedViewController");
        [notes addObject:@{@"probe":[className stringByAppendingString:@".selectedViewController"],
            @"getterABIValid":@(XCANHasABI(controller, @"selectedViewController", "@16@0:8")),
            @"resultClass":selected ? NSStringFromClass([selected class]) : @""}];
        if ([selected isKindOfClass:UIViewController.class] && selected != controller &&
            XCANDescendant(selected, controller) && XCANViewVisible(selected, window)) {
            *source = [className stringByAppendingString:@".selectedViewController"];
            return selected;
        }
        return nil;
    }
    for (NSString *className in @[@"XYPHClassicHomeViewController", @"XYPHHomeViewController", @"XYPKHomeTabBarController"]) {
        if (!XCANKind(controller, className)) continue;
        id current = XCANObject(controller, @"currentViewController");
        [notes addObject:@{@"probe":[className stringByAppendingString:@".currentViewController"],
            @"getterABIValid":@(XCANHasABI(controller, @"currentViewController", "@16@0:8")),
            @"resultClass":current ? NSStringFromClass([current class]) : @""}];
        if ([current isKindOfClass:UIViewController.class] && current != controller &&
            XCANDescendant(current, controller) && XCANViewVisible(current, window)) {
            *source = [className stringByAppendingString:@".currentViewController"];
            return current;
        }
    }
    if (XCANKind(controller, @"XYMHomeViewController")) {
        id current = XCANObject(controller, @"currentChildVC");
        if ([current isKindOfClass:UIViewController.class] && current != controller &&
            XCANDescendant(current, controller) && XCANViewVisible(current, window)) {
            *source = @"XYMHomeViewController.currentChildVC";
            return current;
        }
    }

    NSMutableArray *visible = [NSMutableArray array];
    CGFloat screenArea = window.bounds.size.width * window.bounds.size.height;
    for (UIViewController *child in controller.childViewControllers) {
        CGRect rect = XCANVisibleRect(child.viewIfLoaded, window);
        if (CGRectIsNull(rect) || CGRectIsEmpty(rect) || rect.size.width * rect.size.height < screenArea * 0.2) continue;
        [visible addObject:child];
    }
    if (visible.count == 1) { *source = @"singleVisibleContentChild"; return visible.firstObject; }
    if (visible.count > 1) {
        NSMutableArray *classes = [NSMutableArray array];
        for (UIViewController *child in visible) [classes addObject:NSStringFromClass(child.class)];
        [notes addObject:@{@"reason":@"ambiguous_visible_content_children", @"class":NSStringFromClass(controller.class), @"children":classes}];
    }
    return nil;
}

static NSArray<UIViewController *> *XCANVisiblePath(NSMutableArray *notes) {
    if (!NSThread.isMainThread) return @[];
    UIWindow *window = XCANWindow();
    UIViewController *controller = window.rootViewController;
    NSMutableArray *path = [NSMutableArray array];
    for (NSUInteger depth = 0; controller && depth < 32; depth++) {
        if ([path containsObject:controller]) { [notes addObject:@{@"reason":@"controller_cycle"}]; break; }
        [path addObject:controller];
        NSString *source = @"leaf";
        UIViewController *next = XCANSelectedChild(controller, window, &source, notes);
        [notes addObject:@{@"class":NSStringFromClass(controller.class), @"selection":source,
            @"viewAttached":@(controller.viewIfLoaded.window == window),
            @"parentClass":controller.parentViewController ? NSStringFromClass(controller.parentViewController.class) : @""}];
        if (!next || next == controller) break;
        controller = next;
    }
    return path;
}

static NSDictionary *XCANSnapshot(NSArray<UIViewController *> *path, NSArray *notes) {
    NSMutableArray *classes = [NSMutableArray array], *windows = [NSMutableArray array], *stacks = [NSMutableArray array];
    for (UIViewController *controller in path) {
        [classes addObject:NSStringFromClass(controller.class)];
        if ([controller isKindOfClass:UINavigationController.class] && stacks.count < 8) {
            UINavigationController *navigation = (UINavigationController *)controller;
            [stacks addObject:@{@"navigationClass":NSStringFromClass(navigation.class),
                @"stackClasses":XCANControllerClasses(navigation.viewControllers),
                @"transitionActive":@(navigation.transitionCoordinator != nil)}];
        }
    }
    for (UIWindow *window in XCANWindows()) {
        if (windows.count >= 8) break;
        [windows addObject:@{@"class":NSStringFromClass(window.class), @"key":@(window.isKeyWindow),
            @"hidden":@(window.hidden), @"level":@(window.windowLevel),
            @"rootClass":window.rootViewController ? NSStringFromClass(window.rootViewController.class) : @""}];
    }
    return @{@"visibleControllerPath":classes, @"containment":notes ?: @[], @"windows":windows, @"visibleNavigationStacks":stacks,
        @"visibleScreen":classes.lastObject ?: @"unknown", @"resolverVersion":@"V13"};
}

NSDictionary *XCANavigationDiagnostics(void) {
    NSMutableArray *notes = [NSMutableArray array];
    NSArray *path = XCANVisiblePath(notes);
    return XCANSnapshot(path, notes);
}

UIViewController *XCANavigationTopController(void) { return XCANVisiblePath([NSMutableArray array]).lastObject; }

BOOL XCANavigationControllerIsVisible(UIViewController *controller) {
    if (!controller) return NO;
    NSArray<UIViewController *> *path = XCANVisiblePath([NSMutableArray array]);
    if (![path containsObject:controller] || !XCANViewVisible(controller, XCANWindow())) return NO;
    NSUInteger index = [path indexOfObjectIdenticalTo:controller];
    for (NSUInteger i = index; i + 1 < path.count; i++) {
        if (path[i].presentedViewController == path[i + 1]) return NO;
    }
    return YES;
}

UIViewController *XCANavigationStackAnchor(UIViewController *content, UINavigationController *navigation) {
    if (!content || !navigation) return nil;
    for (UIViewController *parent = content; parent; parent = parent.parentViewController) {
        if ([navigation.viewControllers containsObject:parent]) return parent;
    }
    UIViewController *top = navigation.topViewController;
    return XCANDescendant(content, top) ? top : nil;
}

UIViewController *XCAResolveVisibleCommentList(void) {
    for (UIViewController *controller in [XCANVisiblePath([NSMutableArray array]) reverseObjectEnumerator]) {
        if (XCANIsCommentList(controller) &&
            XCANavigationControllerIsVisible(controller)) return controller;
    }
    return nil;
}

@interface XCANObservedSection : NSObject
@property(nonatomic, weak) id section;
@property(nonatomic, weak) UIView *cell;
@end
@implementation XCANObservedSection
@end

static NSMutableArray<XCANObservedSection *> *gObservedSections;

void XCAObserveInteractionSection(id section, id cell) {
    if (!NSThread.isMainThread || !XCANKind(section, @"_TtC14XYMessageUIKit38MessageCenterInteractSectionController") ||
        ![cell isKindOfClass:UIView.class] || !XCANHasABI(section, @"didClickCommentAndAt", "v16@0:8")) return;
    if (!gObservedSections) gObservedSections = [NSMutableArray array];
    for (XCANObservedSection *record in gObservedSections.copy) {
        if (!record.section || !record.cell || (record.section == section && record.cell == cell)) [gObservedSections removeObject:record];
    }
    XCANObservedSection *record = [XCANObservedSection new]; record.section = section; record.cell = cell;
    [gObservedSections addObject:record];
    if (gObservedSections.count > 32) [gObservedSections removeObjectAtIndex:0];
}

static UIViewController *XCANCellController(UIView *cell) {
    for (UIResponder *responder = cell; responder; responder = responder.nextResponder)
        if ([responder isKindOfClass:UIViewController.class]) return (UIViewController *)responder;
    return nil;
}

@interface XCANFrozenNavigation : NSObject
@property(nonatomic, weak) UINavigationController *navigation;
@property(nonatomic, copy) NSArray<UIViewController *> *originalStack;
@property(nonatomic) NSUInteger visiblePathIndex;
@end
@implementation XCANFrozenNavigation
@end

static NSArray<XCANFrozenNavigation *> *XCANFreezeNavigations(NSArray<UIViewController *> *path, UIViewController *content) {
    NSMutableArray<XCANFrozenNavigation *> *snapshots = [NSMutableArray array];
    for (NSUInteger i = 0; i < path.count; i++) {
        UIViewController *controller = path[i];
        if (![controller isKindOfClass:UINavigationController.class] || !XCANDescendant(content, controller)) continue;
        UINavigationController *navigation = (UINavigationController *)controller;
        NSArray<UIViewController *> *stack = navigation.viewControllers;
        if (snapshots.count >= 8 || !stack.count || stack.count > 64) return nil;
        XCANFrozenNavigation *snapshot = [XCANFrozenNavigation new];
        snapshot.navigation = navigation; snapshot.originalStack = stack.copy; snapshot.visiblePathIndex = i;
        [snapshots addObject:snapshot];
    }
    return snapshots.copy;
}

static BOOL XCANFrozenNavigationsUnchanged(NSArray<XCANFrozenNavigation *> *snapshots) {
    if (!snapshots.count || snapshots.count > 8) return NO;
    for (XCANFrozenNavigation *snapshot in snapshots) {
        UINavigationController *navigation = snapshot.navigation;
        if (!navigation || navigation.transitionCoordinator ||
            ![navigation.viewControllers isEqualToArray:snapshot.originalStack]) return NO;
    }
    return YES;
}

@interface XCAMessageRoute ()
@property(nonatomic, readwrite, weak) UIViewController *contentController;
@property(nonatomic, readwrite, weak) UIViewController *stackAnchor;
@property(nonatomic, readwrite, weak) UINavigationController *navigationController;
@property(nonatomic, readwrite, copy) NSArray<UIViewController *> *originalStack;
@property(nonatomic, readwrite, strong) id interactionSection;
@property(nonatomic, readwrite, copy) NSDictionary *diagnostics;
@property(nonatomic, copy) NSArray<UIViewController *> *visiblePath;
@property(nonatomic, copy) NSArray<XCANFrozenNavigation *> *frozenNavigations;
@property(nonatomic, weak) UIView *entryView;
@property(nonatomic) BOOL requiresEntryView;
@property(nonatomic) BOOL requiresSectionGetter;
@property(nonatomic) BOOL openedComments;
@end

@implementation XCAMessageRoute
- (BOOL)isVisible {
    UINavigationController *navigation = self.navigationController;
    BOOL bindingMatches = !self.requiresSectionGetter || XCANObject(self.contentController, @"interactSectionController") == self.interactionSection;
    BOOL entryVisible = !self.requiresEntryView || (self.entryView && !CGRectIsEmpty(XCANVisibleRect(self.entryView, XCANWindow())));
    NSArray<UIViewController *> *current = navigation.viewControllers;
    if (current.count > 64 || self.originalStack.count > 64) return NO;
    uintptr_t currentIDs[64] = {0}, originalIDs[64] = {0};
    for (NSUInteger i = 0; i < current.count; i++) currentIDs[i] = (uintptr_t)(__bridge void *)current[i];
    for (NSUInteger i = 0; i < self.originalStack.count; i++) originalIDs[i] = (uintptr_t)(__bridge void *)self.originalStack[i];
    return XCANFrozenNavigationsUnchanged(self.frozenNavigations) &&
        XCANavigationRouteCurrent(navigation && self.contentController && self.stackAnchor,
        XCANavigationControllerIsVisible(self.contentController),
        [XCANVisiblePath([NSMutableArray array]) isEqualToArray:self.visiblePath], bindingMatches && entryVisible,
        navigation.transitionCoordinator != nil, currentIDs, current.count, originalIDs, self.originalStack.count,
        (uintptr_t)(__bridge void *)self.stackAnchor);
}
- (BOOL)openComments {
    if (![self isVisible] || !XCANHasABI(self.interactionSection, @"didClickCommentAndAt", "v16@0:8")) return NO;
    NSArray<XCANFrozenNavigation *> *snapshots = XCANFreezeNavigations(self.visiblePath, self.contentController);
    if (!snapshots.count || !XCANFrozenNavigationsUnchanged(snapshots)) return NO;
    self.frozenNavigations = snapshots;
    self.openedComments = YES;
    @try { ((void (*)(id, SEL))objc_msgSend)(self.interactionSection, NSSelectorFromString(@"didClickCommentAndAt")); return YES; }
    @catch (__unused NSException *exception) { self.openedComments = NO; return NO; }
}
@end

static UINavigationController *XCANOwnedPushedList(XCAMessageRoute *route, UIViewController *list, NSMutableDictionary *diagnostics) {
    NSArray<UIViewController *> *path = XCANVisiblePath([NSMutableArray array]);
    UINavigationController *navigation = list.navigationController;
    UIViewController *anchor = XCANavigationStackAnchor(list, navigation);
    BOOL contentVisible = list && XCANIsCommentList(list) && path.lastObject == list && XCANavigationControllerIsVisible(list);
    NSMutableArray *stackDetails = [NSMutableArray array];
    XCANavigationFrozenStack frozen[8] = {0};
    uintptr_t currentIDs[8][64] = {{0}}, originalIDs[8][64] = {{0}};
    BOOL snapshotsValid = route.frozenNavigations.count && route.frozenNavigations.count <= 8;
    BOOL prefixMatches = NO;
    NSUInteger index = 0;
    for (XCANFrozenNavigation *snapshot in route.frozenNavigations) {
        if (index >= 8) { snapshotsValid = NO; break; }
        UINavigationController *ancestor = snapshot.navigation;
        NSArray<UIViewController *> *stack = ancestor.viewControllers;
        if (!ancestor || !stack.count || stack.count > 64 || !snapshot.originalStack.count || snapshot.originalStack.count > 64) {
            snapshotsValid = NO;
        } else {
            frozen[index].navigationID = (uintptr_t)(__bridge void *)ancestor;
            frozen[index].currentStack = currentIDs[index]; frozen[index].currentCount = stack.count;
            frozen[index].originalStack = originalIDs[index]; frozen[index].originalCount = snapshot.originalStack.count;
            frozen[index].transitionActive = ancestor.transitionCoordinator != nil;
            for (NSUInteger i = 0; i < stack.count; i++) currentIDs[index][i] = (uintptr_t)(__bridge void *)stack[i];
            for (NSUInteger i = 0; i < snapshot.originalStack.count; i++) originalIDs[index][i] = (uintptr_t)(__bridge void *)snapshot.originalStack[i];
            if (ancestor == navigation && snapshot.visiblePathIndex < path.count && snapshot.visiblePathIndex < route.visiblePath.count) {
                prefixMatches = YES;
                for (NSUInteger i = 0; i <= snapshot.visiblePathIndex; i++) {
                    if (path[i] != route.visiblePath[i]) { prefixMatches = NO; break; }
                }
            }
        }
        [stackDetails addObject:@{@"navigationClass":ancestor ? NSStringFromClass(ancestor.class) : @"released",
            @"originalStackClasses":XCANControllerClasses(snapshot.originalStack),
            @"currentStackClasses":XCANControllerClasses(stack ?: @[]),
            @"originalPathIndex":@(snapshot.visiblePathIndex), @"isListNavigation":@(ancestor && ancestor == navigation),
            @"stackUnchanged":@([stack isEqualToArray:snapshot.originalStack]),
            @"transitionActive":@(ancestor.transitionCoordinator != nil)}];
        index++;
    }
    BOOL owned = route.openedComments && snapshotsValid &&
        XCANavigationNestedListOwned(frozen, index, (uintptr_t)(__bridge void *)navigation,
            (uintptr_t)(__bridge void *)anchor, contentVisible, prefixMatches);
    if (diagnostics) {
        diagnostics[@"frozenNavigationStacks"] = stackDetails;
        diagnostics[@"listClass"] = list ? NSStringFromClass(list.class) : @"";
        diagnostics[@"listNavigationClass"] = navigation ? NSStringFromClass(navigation.class) : @"";
        diagnostics[@"listStackAnchorClass"] = anchor ? NSStringFromClass(anchor.class) : @"";
        diagnostics[@"visibleControllerPath"] = XCANControllerClasses(path);
        diagnostics[@"messageControllerPath"] = XCANControllerClasses(route.visiblePath ?: @[]);
        diagnostics[@"nativeEntryCalled"] = @(route.openedComments);
        diagnostics[@"sameVisiblePathPrefix"] = @(prefixMatches);
        diagnostics[@"listVisible"] = @(contentVisible);
        diagnostics[@"ownedPushedList"] = @(owned);
        diagnostics[@"resolverVersion"] = @"V13";
        if (!owned) diagnostics[@"failureReason"] = !route.openedComments ? @"native_entry_not_called" :
            (!contentVisible ? @"expected_list_not_visible" : (!snapshotsValid ? @"ancestor_snapshot_invalid" :
            (!prefixMatches ? @"list_navigation_not_frozen_or_visible_prefix_changed" : @"ancestor_stack_changed_or_transition_active")));
    }
    return owned ? navigation : nil;
}

UINavigationController *XCANavigationPushedListController(XCAMessageRoute *route, UIViewController *list) {
    return XCANOwnedPushedList(route, list, nil);
}

BOOL XCANavigationOwnsPushedList(XCAMessageRoute *route, UIViewController *list) {
    return XCANavigationPushedListController(route, list) != nil;
}

NSDictionary *XCANavigationPushedListDiagnostics(XCAMessageRoute *route, UIViewController *list) {
    NSMutableDictionary *diagnostics = [NSMutableDictionary dictionary];
    XCANOwnedPushedList(route, list, diagnostics);
    return diagnostics.copy;
}

XCAMessageRoute *XCAResolveMessagesRoute(NSDictionary **diagnostics) {
    NSMutableArray *notes = [NSMutableArray array];
    NSArray<UIViewController *> *path = XCANVisiblePath(notes);
    NSMutableDictionary *detail = [XCANSnapshot(path, notes) mutableCopy];
    UIViewController *content = nil;
    UIView *entryView = nil;
    id section = nil;
    NSString *source = @"unavailable";
    for (UIViewController *controller in [path reverseObjectEnumerator]) {
        if (!XCANavigationControllerIsVisible(controller)) continue;
        id nativeSection = XCANObject(controller, @"interactSectionController");
        if (XCANKind(nativeSection, @"_TtC14XYMessageUIKit38MessageCenterInteractSectionController") &&
            XCANHasABI(nativeSection, @"didClickCommentAndAt", "v16@0:8")) {
            content = controller; section = nativeSection; source = @"visibleController.interactSectionController"; break;
        }
        if (XCANKind(controller, @"XYPMMessageCenterViewController") && XCANHasABI(controller, @"didClickCommentAndAt", "v16@0:8")) {
            content = controller; section = controller; source = @"XYPMMessageCenterViewController.didClickCommentAndAt"; break;
        }
    }
    if (!section) {
        for (XCANObservedSection *record in [gObservedSections reverseObjectEnumerator]) {
            UIViewController *owner = XCANCellController(record.cell);
            if (!record.section || !owner || ![path containsObject:owner] ||
                !XCANavigationControllerIsVisible(owner) || CGRectIsEmpty(XCANVisibleRect(record.cell, XCANWindow()))) continue;
            content = owner; section = record.section; entryView = record.cell;
            source = @"observedInteractionSection.visibleCellOwner"; break;
        }
    }
    UINavigationController *navigation = content.navigationController;
    if (!navigation) for (UIViewController *controller in [path reverseObjectEnumerator]) {
        if ([controller isKindOfClass:UINavigationController.class] && XCANDescendant(content, controller)) {
            navigation = (UINavigationController *)controller; break;
        }
    }
    UIViewController *anchor = XCANavigationStackAnchor(content, navigation);
    NSArray<XCANFrozenNavigation *> *frozenNavigations = XCANFreezeNavigations(path, content);
    BOOL found = content && section && navigation && anchor && navigation.topViewController == anchor && frozenNavigations.count;
    detail[@"messagesContentClass"] = content ? NSStringFromClass(content.class) : @"";
    detail[@"navigationClass"] = navigation ? NSStringFromClass(navigation.class) : @"";
    detail[@"stackAnchorClass"] = anchor ? NSStringFromClass(anchor.class) : @"";
    detail[@"interactionSectionClass"] = section ? NSStringFromClass([section class]) : @"";
    detail[@"nativeEntrySource"] = source;
    detail[@"messagesRouteFound"] = @(found);
    if (!found) detail[@"failureReason"] = !content ? @"visible_messages_entry_not_found" :
        (!navigation ? @"messages_navigation_controller_unavailable" : (!frozenNavigations.count ?
            @"messages_ancestor_snapshot_unavailable" : @"messages_stack_anchor_mismatch"));
    if (diagnostics) *diagnostics = detail.copy;
    if (!found) return nil;
    XCAMessageRoute *route = [XCAMessageRoute new];
    route.contentController = content; route.stackAnchor = anchor; route.navigationController = navigation;
    route.originalStack = navigation.viewControllers.copy; route.interactionSection = section; route.diagnostics = detail.copy;
    route.visiblePath = path.copy; route.entryView = entryView; route.requiresEntryView = entryView != nil;
    route.frozenNavigations = frozenNavigations;
    route.requiresSectionGetter = [source isEqualToString:@"visibleController.interactSectionController"];
    return route;
}
