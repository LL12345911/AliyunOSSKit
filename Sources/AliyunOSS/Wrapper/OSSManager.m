//
//  OSSManager.m
//  AliyunOSSSDK-iOS-Example
//
//  Created by huaixu on 2018/10/23.
//  Copyright © 2018 aliyun. All rights reserved.
//

#import "OSSManager.h"
#import <AliyunOSSiOS/AliyunOSSiOS.h>

@implementation OSSManager

/**
 全局单例，持有唯一的 OSSClient 实例。

 仅做「客户端容器」用：真正的鉴权与配置由 OSSProviderManager 完成后
 写入 defaultClient，上传流程统一从 self.defaultClient 取连接。
 调用前需确保已完成一次初始化（universalOSSTokenCredentialProvider 或
 OSSStsTokenCredentialProvider），否则 defaultClient 为 nil。

 @return 单例对象，线程安全
 */
+ (instancetype)sharedManager {
    static OSSManager *_manager = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        _manager = [[OSSManager alloc] init];
    });
    
    return _manager;
}

@end
