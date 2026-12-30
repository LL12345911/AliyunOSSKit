//
//  CKDemoCatalog.m
//  AliyunOSSKitDemo
//

#import "CKDemoCatalog.h"
#import "CKDemoTheme.h"

void CKDemoShowResult(UIViewController *hostVC, NSString *title, NSString *result) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:result
                                                            preferredStyle:UIAlertControllerStyleAlert];
    if (result.length > 0) {
        [alert addAction:[UIAlertAction actionWithTitle:@"复制结果"
                                                  style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction * _Nonnull action) {
            [UIPasteboard generalPasteboard].string = result;
            CKDemoShowToast(hostVC.view, @"已复制运行结果");
        }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
    [hostVC presentViewController:alert animated:YES completion:nil];
}

UIWindow * _Nullable CKDemoActiveWindow(UIViewController * _Nullable hostVC) {
    if (hostVC && hostVC.isViewLoaded && hostVC.view.window) {
        return hostVC.view.window;
    }
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) {
            continue;
        }
        UIWindowScene *windowScene = (UIWindowScene *)scene;
        for (UIWindow *window in windowScene.windows) {
            if (window.isKeyWindow) {
                return window;
            }
        }
    }
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) {
            continue;
        }
        UIWindowScene *windowScene = (UIWindowScene *)scene;
        if (windowScene.windows.firstObject) {
            return windowScene.windows.firstObject;
        }
    }
    return nil;
}

@implementation CKDemoCategory

+ (instancetype)categoryWithKey:(NSString *)key
                          title:(NSString *)title
                       subtitle:(NSString *)subtitle
                       sections:(NSArray<CKDemoSection *> *)sections {
    CKDemoCategory *category = [[self alloc] init];
    category.key = key ?: @"";
    category.title = title ?: @"";
    category.subtitle = subtitle ?: @"";
    category.sections = sections ?: @[];
    return category;
}

- (NSInteger)sectionCount {
    return (NSInteger)self.sections.count;
}

- (NSInteger)itemCount {
    NSInteger total = 0;
    for (CKDemoSection *section in self.sections) {
        total += (NSInteger)section.items.count;
    }
    return total;
}

@end

@implementation CKDemoCatalog

+ (NSArray<CKDemoSection *> *)allSections {
    return @[[self ossSection]];
}

+ (NSArray<CKDemoCategory *> *)categories {
    return @[
        [CKDemoCategory categoryWithKey:@"oss"
                                  title:@"阿里云上传"
                               subtitle:@"凭证注入、图片/文件上传与水印、结果回显"
                               sections:@[[self ossSection]]],
    ];
}

@end
