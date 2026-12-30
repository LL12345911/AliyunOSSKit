//
//  OSSProviderManager.h
//  EngineeringCool
//
//  Created by Mars on 2025/8/27.
//  Copyright © 2025 Mars. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// oss  访问凭证配置
@interface OSSProviderManager : NSObject

- (instancetype)init NS_UNAVAILABLE;

/// 初始化
+ (instancetype)sharedManager;

/**
 通用OSS 初始化方法
 */
- (void)universalOSSTokenCredentialProvider;



@end

NS_ASSUME_NONNULL_END
