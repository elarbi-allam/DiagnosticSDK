#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSNotificationName const DiagnosticSDKStatusBarAppearanceUpdateNotification;
FOUNDATION_EXPORT NSNotificationName const DiagnosticSDKSupportedInterfaceOrientationsMayHaveChangedNotification;

@interface UIViewController (DiagnosticSDK)

+ (void)diagnosticSDK_swizzleLifecycle;

@end

NS_ASSUME_NONNULL_END
