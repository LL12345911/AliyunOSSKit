#import "SceneDelegate.h"
#import "DemoViewController.h"
#import "CKDemoTheme.h"

@implementation SceneDelegate

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)connectionOptions {
    if (![scene isKindOfClass:[UIWindowScene class]]) {
        return;
    }
    [CKDemoTheme applyGlobalAppearance];
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    window.rootViewController = [[UINavigationController alloc] initWithRootViewController:[DemoViewController new]];
    self.window = window;
    [window makeKeyAndVisible];
}

@end
