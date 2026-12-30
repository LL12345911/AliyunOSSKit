//
//  CKDemoCatalog+OSS.m
//  AliyunOSSKitDemo
//
//  AliyunOSS subspec 示例
//  说明：OSS 上传需真实密钥与域名，因此部分示例以「配置 + API 调用代码」为主，
//  可运行的部分只做本地数据构造与界面展示，不触发网络敏感操作。
//

#import "CKDemoCatalog.h"
#import "CKOSSUploadViewController.h"

#import <AliyunOSSKit/AliyunOSSConfiguration.h>
#import <AliyunOSSKit/AliyunOSSManager.h>
#import <AliyunOSSKit/AliyunOSSFileRequest.h>
#import <AliyunOSSKit/AliyunOSSFolderManager.h>
#import <AliyunOSSKit/AliyunOSSUploadEngine.h>

@implementation CKDemoCatalog (OSS)

#pragma mark - AliyunOSS

+ (CKDemoSection *)ossSection {
    NSArray<CKDemoItem *> *items = @[
        [self oss_picker_upload],
        [self oss_config],
        [self oss_upload],
        [self oss_nameFlag],
    ];
    return [CKDemoSection sectionWithTitle:@"AliyunOSS · 阿里云上传" items:items];
}

+ (CKDemoItem *)oss_picker_upload {
    NSString *code =
        @"// 1) 宿主注入凭证（Demo 内由表单填写，存 UserDefaults）\n"
         "AliyunOSSConfiguration *cfg = [AliyunOSSConfiguration sharedConfiguration];\n"
         "cfg.accessKeyId    = ak;\n"
         "cfg.secretKeyId    = sk;\n"
         "cfg.endpoint       = @\"https://oss-cn-hangzhou.aliyuncs.com\";\n"
         "cfg.privateBucketName = bucket;\n"
         "cfg.publicBucketBaseURL = @\"https://your-public-domain\"; // 结尾不带 '/'\n"
         "[[OSSProviderManager sharedManager] universalOSSTokenCredentialProvider];\n\n"
         "// 2) 选择多张图片 / 多个文件（PHPicker / UIDocumentPicker）\n"
         "//    images: UIImage[]   files: NSURL[]（本地文件）\n\n"
         "// 3) 上传并拿到外网地址\n"
         "AliyunOSSFileRequest *req = [[AliyunOSSFileRequest alloc] init];\n"
         "req.imageArr    = images;\n"
         "req.imageFolder = @\"AppUpload/Demo/Images\";\n"
         "req.fileArr     = files;\n"
         "req.fileFolder  = @\"AppUpload/Demo/Files\";\n\n"
         "[[AliyunOSSManager sharedManager] uploadV2:req\n"
         "    progress:^(float p, NSUInteger done, NSUInteger total, int64_t up, int64_t all) {\n"
         "        // 刷新进度条：p(0~1)、done/total、up/all(字节)\n"
         "    }\n"
         "    success:^(NSArray *imgs, NSArray *hybrid, NSArray *files,\n"
         "              NSArray *videos, NSArray *totalURLs) {\n"
         "        // totalURLs 即上传后的外网地址（publicBaseURL + objectKey）\n"
         "        NSLog(@\"上传地址：%@\", totalURLs);\n"
         "    }\n"
         "    failure:^(NSArray *failed, NSArray *errors, NSArray *partial) {\n"
         "        NSLog(@\"失败：%@\", errors);\n"
         "    }];\n\n"
         "// 注意：objectKey / folder 不能以 '/' 开头，否则 OSS 报 Object key invalid";
    return [CKDemoItem itemWithTitle:@"选择图片/文件并上传"
                             subspec:@"AliyunOSS"
                             summary:@"完整演示：填凭证 → 选图/文件 → 上传 → 显示外网地址（可运行）"
                                code:code
                            runnable:YES
                            runBlock:^(UIViewController *hostVC, UIView *containerView) {
        CKOSSUploadViewController *uploadVC = [[CKOSSUploadViewController alloc] init];
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:uploadVC];
        nav.modalPresentationStyle = UIModalPresentationFullScreen;
        [hostVC presentViewController:nav animated:YES completion:nil];
    }];
}

+ (CKDemoItem *)oss_config {
    NSString *code = @"// 宿主启动时（OSS 初始化前）注入配置，密钥/域名只留在宿主\n"
                     "AliyunOSSConfiguration *cfg = [AliyunOSSConfiguration sharedConfiguration];\n"
                     "cfg.accessKeyId = @\"<AccessKeyId>\";\n"
                     "cfg.secretKeyId = @\"<SecretKeyId>\";\n"
                     "cfg.endpoint = @\"https://oss-cn-hangzhou.aliyuncs.com\";\n"
                     "cfg.privateBucketName = @\"<bucket>\";\n"
                     "cfg.publicBucketBaseURL = @\"https://<public-domain>\";\n"
                     "cfg.stsTokenURL = @\"https://<api-host>/GetSTS\";\n"
                     "cfg.appVersion = @\"1.0.0\";\n"
                     "cfg.appBuildNumber = @\"1\";\n"
                     "cfg.companyCodeProvider = ^NSString * { return @\"C17\"; };\n"
                     "cfg.userIdProvider = ^NSString * { return @\"U18\"; };\n"
                     "cfg.companyIdProvider = ^NSString * { return @\"17\"; };\n\n"
                     "// 未配置时 isClientConfigured == NO，组件记 CKLog 并跳过初始化";
    return [CKDemoItem itemWithTitle:@"AliyunOSSConfiguration"
                             subspec:@"AliyunOSS"
                             summary:@"宿主配置注入（密钥 / 域名 / 账号 Provider）"
                                code:code
                            runnable:NO
                            runBlock:nil];
}

+ (CKDemoItem *)oss_upload {
    NSString *code = @"// V2 统一上传入口（推荐）\n"
                     "AliyunOSSFileRequest *request = [[AliyunOSSFileRequest alloc] init];\n"
                     "request.imageArr = @[annotatedImage, plainImage];\n"
                     "request.imageFolder = @\"AppUpload/Images/2026/12/18\";\n"
                     "request.imageNameFlagArr = @[AliyunOSSNameFlagAnnotated,\n"
                     "                             AliyunOSSNameFlagUnannotated];\n\n"
                     "[[AliyunOSSManager sharedManager] uploadV2:request\n"
                     "    progress:^(float p, NSUInteger done, NSUInteger total,\n"
                     "               int64_t uploaded, int64_t all) {\n"
                     "        NSLog(@\"进度 %.0f%%\", p * 100);\n"
                     "    }\n"
                     "    success:^(NSArray *images, NSArray *hybrid, NSArray *files,\n"
                     "              NSArray *videos, NSArray *total) {\n"
                     "        NSLog(@\"上传成功：%@\", images);\n"
                     "    }\n"
                     "    failure:^(NSArray *failedURLs, NSArray *errors, NSArray *partial) {\n"
                     "        NSLog(@\"上传失败：%@\", errors);\n"
                     "    }];\n\n"
                     "// 便捷接口：uploadPHAssetImage / uploadFilePath / uploadTasks\n"
                     "// 注意 objectKey 不能以 '/' 开头，否则 OSS 报 Object key invalid";
    return [CKDemoItem itemWithTitle:@"AliyunOSSManager 上传"
                             subspec:@"AliyunOSS"
                             summary:@"uploadV2 批量上传（图片/文件/视频，带进度）"
                                code:code
                            runnable:NO
                            runBlock:nil];
}

+ (CKDemoItem *)oss_nameFlag {
    NSString *code = @"// objectKey 名称标记（-ANN 已标注 / -RAW 原图）\n"
                     "NSString *key = @\"AppUpload/Images/photo.jpg\";\n"
                     "NSString *flagged = AliyunOSSObjectKeyByAppendingNameFlag(\n"
                     "    key, AliyunOSSNameFlagAnnotated);\n"
                     "// => @\"AppUpload/Images/photo-ANN.jpg\"\n\n"
                     "// 过滤非法字符（只保留 - 字母 数字 下划线）\n"
                     "NSString *safe = AliyunOSSSanitizedNameFlag(@\"-ANN/坏字符\");";
    return [CKDemoItem itemWithTitle:@"名称标记工具"
                             subspec:@"AliyunOSS"
                             summary:@"objectKey 名称标记拼接与非法字符过滤"
                                code:code
                            runnable:YES
                            runBlock:^(UIViewController *hostVC, UIView *containerView) {
        NSString *key = @"AppUpload/Images/photo.jpg";
        NSString *flagged = AliyunOSSObjectKeyByAppendingNameFlag(key, AliyunOSSNameFlagAnnotated);
        NSString *safe = AliyunOSSSanitizedNameFlag(@"-ANN/非法");
        CKDemoShowResult(hostVC, @"名称标记工具",
                         [NSString stringWithFormat:@"原始：%@\n加标记：%@\n过滤后：%@", key, flagged, safe]);
    }];
}

@end
