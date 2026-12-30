#import "AppDelegate.h"
#import "AliyunOSSConfig.h"
#import "SceneDelegate.h"
#import <AliyunOSSKit/OSSProviderManager.h>

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    // 加载 OSS 模块（先注入宿主配置，再初始化客户端）
    AliyunOSSConfigureHost();
    [[OSSProviderManager sharedManager] universalOSSTokenCredentialProvider];
    return YES;
}

// 自动生成的 Info.plist 通过 Scene Manifest 启用 UIScene 生命周期，
// 这里以代码方式指定 SceneDelegate，避免维护手写 Info.plist。
- (UISceneConfiguration *)application:(UIApplication *)application
    configurationForConnectingSceneSession:(UISceneSession *)connectingSceneSession
                                   options:(UISceneConnectionOptions *)options {
    UISceneConfiguration *configuration =
        [[UISceneConfiguration alloc] initWithName:@"Default Configuration"
                                       sessionRole:connectingSceneSession.role];
    configuration.delegateClass = [SceneDelegate class];
    return configuration;
}

@end
