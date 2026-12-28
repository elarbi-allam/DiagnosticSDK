#import "UIViewController+DiagnosticSDK.h"
#import <objc/runtime.h>
#import <os/lock.h>

// MARK: - Swift Interop Workaround
// Since SPM enforces strict unidirectional dependencies (Swift depends on Obj-C),
// we cannot import the Swift auto-generated header here at compile time.
// Instead, I provide a local interface declaration to satisfy the compiler.
// At runtime, this correctly maps to our '@objc(DiagnosticContext)' Swift class.
@interface DiagnosticContext : NSObject
@property (nonatomic, readonly, nullable) NSString *currentScreen;
+ (instancetype)shared;
- (void)updateCurrentScreen:(NSString *)screenName;
@end

NSNotificationName const DiagnosticSDKStatusBarAppearanceUpdateNotification = @"com.diagnosticsdk.statusBarAppearanceUpdate";
NSNotificationName const DiagnosticSDKSupportedInterfaceOrientationsMayHaveChangedNotification = @"com.diagnosticsdk.supportedInterfaceOrientationsMayHaveChanged";
static const NSTimeInterval DSDK_LoadedScreenAppearanceDelay = 0.5;

static BOOL DSDK_ShouldIgnoreScreenName(NSString *name) {
    if (name == nil || name.length == 0) { return YES; }

    // The SDK's own screens must never appear in a trace. Swift mangles private
    // types as e.g. _TtC13DiagnosticSDKP33_<hash>38DiagnosticFloatingButtonViewController,
    // so matching the module name inside the mangled string covers every case.
    if ([name containsString:@"DiagnosticSDK"] ||
        [name hasPrefix:@"Diagnostic"] ||
        [name hasPrefix:@"DSDK"]) {
        return YES;
    }
    
    if ([name containsString:@"UIHostingController"] || [name containsString:@"SwiftUI"]) { return YES; }

    if ([name hasPrefix:@"_"] && ![name hasPrefix:@"_TtC"]) { return YES; }
    
    return NO;
}

static BOOL DSDK_IsContainerViewController(UIViewController *viewController) {
    return [viewController isKindOfClass:[UINavigationController class]]
        || [viewController isKindOfClass:[UITabBarController class]]
        || [viewController isKindOfClass:[UIPageViewController class]]
        || [viewController isKindOfClass:[UISplitViewController class]];
}

static BOOL DSDK_IsDefinedOutsideHostApp(Class viewControllerClass) {
    NSString *classBundlePath = [NSBundle bundleForClass:viewControllerClass].bundlePath;
    return ![classBundlePath hasPrefix:NSBundle.mainBundle.bundlePath];
}

static BOOL DSDK_ShouldIgnoreViewController(UIViewController *viewController, NSString *screenName) {
    static NSMutableDictionary<NSString *, NSNumber *> *ignoreDecisionsByScreenName;
    static os_unfair_lock ignoreDecisionsLock = OS_UNFAIR_LOCK_INIT;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        ignoreDecisionsByScreenName = [NSMutableDictionary dictionary];
    });

    os_unfair_lock_lock(&ignoreDecisionsLock);
    NSNumber *cachedIgnoreDecision = ignoreDecisionsByScreenName[screenName];
    os_unfair_lock_unlock(&ignoreDecisionsLock);
    if (cachedIgnoreDecision != nil) { return cachedIgnoreDecision.boolValue; }

    BOOL shouldIgnore = DSDK_ShouldIgnoreScreenName(screenName)
        || DSDK_IsContainerViewController(viewController)
        || DSDK_IsDefinedOutsideHostApp([viewController class]);

    os_unfair_lock_lock(&ignoreDecisionsLock);
    ignoreDecisionsByScreenName[screenName] = @(shouldIgnore);
    os_unfair_lock_unlock(&ignoreDecisionsLock);
    return shouldIgnore;
}

static NSString *DSDK_TrackedScreenName(UIViewController *viewController) {
    NSString *screenName = NSStringFromClass([viewController class]);
    return DSDK_ShouldIgnoreViewController(viewController, screenName) ? nil : screenName;
}

static NSPointerArray *DSDK_VisibleViewControllers(void) {
    static NSPointerArray *visibleViewControllers;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        visibleViewControllers = [NSPointerArray weakObjectsPointerArray];
    });
    return visibleViewControllers;
}

static BOOL DSDK_IsVisible(UIViewController *viewController) {
    return [DSDK_VisibleViewControllers().allObjects containsObject:viewController];
}

static void DSDK_RemoveVisibleViewController(UIViewController *viewController) {
    NSPointerArray *visibleViewControllers = DSDK_VisibleViewControllers();
    for (NSUInteger index = visibleViewControllers.count; index > 0; index--) {
        id visibleViewController = (__bridge id)[visibleViewControllers pointerAtIndex:index - 1];
        if (visibleViewController == nil || visibleViewController == viewController) {
            [visibleViewControllers removePointerAtIndex:index - 1];
        }
    }
}

static void DSDK_AddVisibleViewController(UIViewController *viewController) {
    DSDK_RemoveVisibleViewController(viewController);
    [DSDK_VisibleViewControllers() addPointer:(__bridge void *)viewController];
}

static void DSDK_RestoreVisibleScreenAfterLeaving(NSString *screenName) {
    DiagnosticContext *context = [DiagnosticContext shared];
    UIViewController *visibleViewController = DSDK_VisibleViewControllers().allObjects.lastObject;
    if (visibleViewController == nil || ![context.currentScreen isEqualToString:screenName]) { return; }
    [context updateCurrentScreen:NSStringFromClass([visibleViewController class])];
}

@implementation UIViewController (DiagnosticSDK)

+ (void)diagnosticSDK_swizzleLifecycle {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class class = [self class];
        
        // 1. Swizzle 'viewDidLoad'
        // This ensures we register the screen context immediately upon creation,
        // capturing any API requests triggered during initial load.
        SEL originalLoad = @selector(viewDidLoad);
        SEL swizzledLoad = @selector(diagnosticSDK_viewDidLoad);
        method_exchangeImplementations(class_getInstanceMethod(class, originalLoad),
                                       class_getInstanceMethod(class, swizzledLoad));

        // 2. Swizzle 'viewWillAppear:'
        // This ensures we properly update the context when a user navigates backward
        // (since 'viewDidLoad' is not called again when popping a controller).
        SEL originalAppear = @selector(viewWillAppear:);
        SEL swizzledAppear = @selector(diagnosticSDK_viewWillAppear:);
        method_exchangeImplementations(class_getInstanceMethod(class, originalAppear),
                                       class_getInstanceMethod(class, swizzledAppear));

        method_exchangeImplementations(class_getInstanceMethod(class, @selector(viewDidDisappear:)),
                                       class_getInstanceMethod(class, @selector(diagnosticSDK_viewDidDisappear:)));

        method_exchangeImplementations(class_getInstanceMethod(class, @selector(setNeedsStatusBarAppearanceUpdate)),
                                       class_getInstanceMethod(class, @selector(diagnosticSDK_setNeedsStatusBarAppearanceUpdate)));

        if (@available(iOS 16.0, *)) {
            method_exchangeImplementations(class_getInstanceMethod(class, @selector(setNeedsUpdateOfSupportedInterfaceOrientations)),
                                           class_getInstanceMethod(class, @selector(diagnosticSDK_setNeedsUpdateOfSupportedInterfaceOrientations)));
        }
    });
}

#pragma mark - Swizzled Implementations

- (void)diagnosticSDK_viewDidLoad {
    // Pre-register the screen in our SDK before the host app executes its logic.
    [self diagnosticSDK_updateScreenContext];
    [self diagnosticSDK_leaveScreenUnlessItAppears];

    // Resume the normal host app execution
    [self diagnosticSDK_viewDidLoad];
}

- (void)diagnosticSDK_viewWillAppear:(BOOL)animated {
    // Update the screen context to handle back-navigation
    [self diagnosticSDK_updateScreenContext];
    if (DSDK_TrackedScreenName(self) != nil) {
        DSDK_AddVisibleViewController(self);
    }

    // Resume the normal host app execution
    [self diagnosticSDK_viewWillAppear:animated];
    [self diagnosticSDK_announceSupportedInterfaceOrientationsMayHaveChanged];
}

- (void)diagnosticSDK_viewDidDisappear:(BOOL)animated {
    [self diagnosticSDK_viewDidDisappear:animated];
    [self diagnosticSDK_announceSupportedInterfaceOrientationsMayHaveChanged];

    NSString *screenName = DSDK_TrackedScreenName(self);
    if (screenName == nil) { return; }
    DSDK_RemoveVisibleViewController(self);
    DSDK_RestoreVisibleScreenAfterLeaving(screenName);
}

- (void)diagnosticSDK_setNeedsStatusBarAppearanceUpdate {
    [self diagnosticSDK_setNeedsStatusBarAppearanceUpdate];
    [NSNotificationCenter.defaultCenter postNotificationName:DiagnosticSDKStatusBarAppearanceUpdateNotification object:self];
}

- (void)diagnosticSDK_setNeedsUpdateOfSupportedInterfaceOrientations API_AVAILABLE(ios(16.0)) {
    [self diagnosticSDK_setNeedsUpdateOfSupportedInterfaceOrientations];
    [self diagnosticSDK_announceSupportedInterfaceOrientationsMayHaveChanged];
}

- (void)diagnosticSDK_announceSupportedInterfaceOrientationsMayHaveChanged {
    [NSNotificationCenter.defaultCenter postNotificationName:DiagnosticSDKSupportedInterfaceOrientationsMayHaveChangedNotification object:self];
}

#pragma mark - Context Management

/// I extract the screen name and forward it to our Swift singleton.
- (void)diagnosticSDK_updateScreenContext {
    NSString *screenName = DSDK_TrackedScreenName(self);
    if (screenName == nil) { return; }
    // Dynamically invoke the Swift singleton
    DiagnosticContext *context = [DiagnosticContext shared];
    [context updateCurrentScreen:screenName];
}

- (void)diagnosticSDK_leaveScreenUnlessItAppears {
    NSString *screenName = DSDK_TrackedScreenName(self);
    if (screenName == nil) { return; }
    __weak UIViewController *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(DSDK_LoadedScreenAppearanceDelay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIViewController *loadedViewController = weakSelf;
        if (loadedViewController != nil && DSDK_IsVisible(loadedViewController)) { return; }
        DSDK_RestoreVisibleScreenAfterLeaving(screenName);
    });
}

@end
