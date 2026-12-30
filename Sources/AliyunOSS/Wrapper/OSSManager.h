//
//  OSSManager.h
//  AliyunOSSSDK-iOS-Example
//
//  Created by huaixu on 2018/10/23.
//  Copyright © 2018 aliyun. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
@class OSSClient;

@interface OSSManager : NSObject

- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, strong) OSSClient *defaultClient;

+ (instancetype)sharedManager;

@end

NS_ASSUME_NONNULL_END
