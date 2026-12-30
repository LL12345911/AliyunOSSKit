//
//  OSSProviderManager.m
//  EngineeringCool
//
//  Created by Mars on 2025/8/27.
//  Copyright © 2025 Mars. All rights reserved.
//

#import "OSSProviderManager.h"
#import "OSSManager.h"
#import <AliyunOSSiOS/AliyunOSSiOS.h>
#import "AliyunOSSConfiguration.h"
#import "AliyunOSSInternal.h"


@implementation OSSProviderManager

/**
 全局单例，负责按需初始化 OSS 客户端。
 @return 单例对象，线程安全
 */
+ (instancetype)sharedManager {
    static OSSProviderManager *_manager = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        _manager = [[OSSProviderManager alloc] init];
        // 初始化方法
        //[_manager initialize];
    });
    
    return _manager;
}

/**
 统一的鉴权入口（对外推荐调用这一个）。

 当前实现走「明文 AccessKey 直连」（OSSConfiguration）；若后续改用 STS，
 只需把内部实现替换为 OSSStsTokenCredentialProvider 即可，调用方无需改动。
 初始化是一次性的，重复调用会覆盖 OSSManager 上的 defaultClient。
 */
- (void)universalOSSTokenCredentialProvider {
    [self OSSConfiguration];
}


#pragma mark - 阿里云初始化 1

/**
 用固定 AccessKey 初始化客户端（方式一，当前默认）。

 配置取值：重试 3 次、请求超时 30s、资源超时 24h、单客户端并发 9。
 关闭 HTTPDNS（内网/专网环境解析异常），开启 CRC64 校验用于完整性校验。

 @warning AccessKey 由宿主通过 AliyunOSSConfiguration 注入（accessKeyId / secretKeyId），
          组件不内置凭证；如需提审或对安全等级有要求，应换成 STS 临时凭证方案。
 */
- (void)OSSConfiguration{
    AliyunOSSConfiguration *config = [AliyunOSSConfiguration sharedConfiguration];
    if (!config.isClientConfigured) {
        AliyunOSSLog(@"[AliyunOSS] 缺少必要配置（accessKeyId/secretKeyId/endpoint），跳过 OSSClient 创建");
        return;
    }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    OSSPlainTextAKSKPairCredentialProvider *provider = [[OSSPlainTextAKSKPairCredentialProvider alloc] initWithPlainTextAccessKey:config.accessKeyId secretKey:config.secretKeyId];
    OSSClientConfiguration *conf = [[OSSClientConfiguration alloc] init];
    conf.maxRetryCount = 3;
    conf.timeoutIntervalForRequest = 30;
    conf.isHttpdnsEnable = NO;
    conf.crc64Verifiable = YES;
    conf.timeoutIntervalForResource = 24 * 60 * 60;
    conf.maxConcurrentRequestCount = 9;
    
    OSSClient *defaultClient = [[OSSClient alloc] initWithEndpoint:config.endpoint credentialProvider:provider clientConfiguration:conf];
    [OSSManager sharedManager].defaultClient = defaultClient;
#pragma clang diagnostic pop

}

#pragma mark - 阿里云初始化 2

/**
 用 STS 临时凭证初始化客户端（方式二）。

 先同步拉取一次 token，拉取失败（网络异常 / 服务端返回非成功）时自动降级到
 OSSConfiguration 的固定 AccessKey 方案，保证上传链路不至于整体不可用。
 与方式一相比并发上限降到 5，避免临时凭证过期前的请求堆积。

 注意：OSSFederationToken 有过期时间，本方法只在初始化时取一次，
 长时间运行的应用需要在外层定时重新调用。
 */
- (void)OSSStsTokenCredentialProvider {
    AliyunOSSConfiguration *config = [AliyunOSSConfiguration sharedConfiguration];
    OSSFederationToken *token = [self getOssFederationToken];
    if (token == nil) {
        [self OSSConfiguration];
        return;
    }
    if (!config.isClientConfigured) {
        AliyunOSSLog(@"[AliyunOSS] 缺少必要配置（accessKeyId/secretKeyId/endpoint），跳过 OSSClient 创建");
        return;
    }
    OSSClientConfiguration *conf = [[OSSClientConfiguration alloc] init];
    conf.maxRetryCount = 3;
    conf.timeoutIntervalForRequest = 30;
    conf.isHttpdnsEnable = NO;
    conf.crc64Verifiable = YES;
    conf.timeoutIntervalForResource = 24 * 60 * 60;
    conf.maxConcurrentRequestCount = 5;
    
    OSSStsTokenCredentialProvider *provider = [[OSSStsTokenCredentialProvider alloc] initWithAccessKeyId:token.tAccessKey
                                                                                             secretKeyId:token.tSecretKey
                                                                                           securityToken:token.tToken];
    
    
    OSSClient *defaultClient = [[OSSClient alloc] initWithEndpoint:config.endpoint credentialProvider:provider clientConfiguration:conf];
    [OSSManager sharedManager].defaultClient = defaultClient;
    
}

/**
 同步请求 STS 临时凭证。

 接口约定：`respResult == 1` 且 `Json` 数组非空才算成功，取 `Json[0]` 里的
 AccessKeyId / AccessKeySecret / SecurityToken 组装成 OSSFederationToken。

 @return 组装好的临时凭证；网络失败、返回码非 1、返回体为空时返回 nil
 @warning 本方法内部用 `waitUntilFinished` 阻塞当前线程等待网络返回，
          禁止在主线程调用，否则会卡住 UI（正常路径由 OSSProviderManager 在
          初始化阶段调用，请确认当时的线程上下文）。
 */
- (OSSFederationToken *)getOssFederationToken {
    NSString *stsTokenURL = [AliyunOSSConfiguration sharedConfiguration].stsTokenURL;
    if (stsTokenURL.length == 0) {
        return nil;
    }
    NSURL *url = [NSURL URLWithString:stsTokenURL];
    NSURLRequest * request = [NSURLRequest requestWithURL:url];
    OSSTaskCompletionSource * tcs = [OSSTaskCompletionSource taskCompletionSource];
    NSURLSession * session = [NSURLSession sharedSession];
    NSURLSessionTask * sessionTask = [session dataTaskWithRequest:request
                                                completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                                                    if (error) {
                                                        [tcs setError:error];
                                                        return;
                                                    }
                                                    [tcs setResult:data];
                                                }];
    [sessionTask resume];
    [tcs.task waitUntilFinished];
    if (tcs.task.error) {
        return nil;
    } else {
        NSData *data = tcs.task.result;
        NSDictionary *object = [NSJSONSerialization JSONObjectWithData:data
                                                                options:kNilOptions
                                                                  error:nil];
        int statusCode = [[object objectForKey:@"respResult"] intValue];
        if (statusCode == 1) {
            NSArray *tempArr = [object objectForKey:@"Json"];
            if (tempArr.count == 0) {
                return nil;
            }
            NSDictionary *dict = (NSDictionary *)tempArr[0];
            OSSFederationToken *token = [OSSFederationToken new];
            // All the entries below are mandatory.
            token.tAccessKey = [dict objectForKey:@"AccessKeyId"];
            token.tSecretKey = [dict objectForKey:@"AccessKeySecret"];
            token.tToken = [dict objectForKey:@"SecurityToken"];
            //token.expirationTimeInGMTFormat = [object objectForKey:@"Expiration"];
            AliyunOSSLog(@"[AliyunOSS] 获取 STS token 成功（有效期：%@）", token.expirationTimeInGMTFormat);
            return token;
        }else{
            return nil;
        }
        
    }
}



@end
