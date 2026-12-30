//
//  AliyunOSSConfiguration.m
//  AliyunOSSKit
//

#import "AliyunOSSConfiguration.h"
#import <UIKit/UIKit.h>

@implementation AliyunOSSConfiguration

+ (instancetype)sharedConfiguration {
    static AliyunOSSConfiguration *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[self alloc] initPrivate];
    });
    return instance;
}

- (instancetype)initPrivate {
    return [super init];
}

- (BOOL)isClientConfigured {
    return self.accessKeyId.length > 0 &&
           self.secretKeyId.length > 0 &&
           self.endpoint.length > 0;
}

@end

#pragma mark - 图片水印调度

/// 递归清理水印元数据中的空值：nil / NSNull / 空字符串 / 空数组 / 空字典均不写入。
static id _Nullable AliyunOSSWatermarkSanitizedValue(id _Nullable value) {
    if (!value || value == [NSNull null]) {
        return nil;
    }
    if ([value isKindOfClass:[NSString class]]) {
        return [(NSString *)value length] > 0 ? value : nil;
    }
    if ([value isKindOfClass:[NSNumber class]]) {
        return value;
    }
    if ([value isKindOfClass:[NSDictionary class]]) {
        NSMutableDictionary *result = [NSMutableDictionary dictionary];
        [(NSDictionary *)value enumerateKeysAndObjectsUsingBlock:^(id key, id obj, BOOL *stop) {
            if (![key isKindOfClass:[NSString class]] || [(NSString *)key length] == 0) {
                return;
            }
            id safeValue = AliyunOSSWatermarkSanitizedValue(obj);
            if (safeValue) {
                result[key] = safeValue;
            }
        }];
        return result.count > 0 ? result : nil;
    }
    if ([value isKindOfClass:[NSArray class]]) {
        NSMutableArray *result = [NSMutableArray array];
        for (id item in (NSArray *)value) {
            id safeValue = AliyunOSSWatermarkSanitizedValue(item);
            if (safeValue) {
                [result addObject:safeValue];
            }
        }
        return result.count > 0 ? result : nil;
    }
    return [[value description] length] > 0 ? [value description] : nil;
}

UIImage * _Nullable AliyunOSSApplyImageWatermarkWithResult(UIImage * _Nullable image,
                                                           NSString * _Nullable objectKey,
                                                           NSString * _Nullable nameFlag,
                                                           BOOL * _Nullable watermarkApplied) {
    if (watermarkApplied) {
        *watermarkApplied = NO;
    }
    if (!image) {
        return nil;
    }
    AliyunOSSConfiguration *config = [AliyunOSSConfiguration sharedConfiguration];
    AliyunOSSImageWatermarkHandler handler = config.imageWatermarkHandler;
    if (!handler) {
        return image;
    }

    NSMutableDictionary<NSString *, id> *metadata = [NSMutableDictionary dictionary];
    if (config.imageWatermarkMetadataProvider) {
        NSDictionary<NSString *, id> *extra = config.imageWatermarkMetadataProvider();
        if ([extra isKindOfClass:[NSDictionary class]] && extra.count > 0) {
            [extra enumerateKeysAndObjectsUsingBlock:^(id key, id obj, BOOL *stop) {
                if (![key isKindOfClass:[NSString class]] || [(NSString *)key length] == 0) {
                    return;
                }
                id safeValue = AliyunOSSWatermarkSanitizedValue(obj);
                if (safeValue) {
                    metadata[key] = safeValue;
                }
            }];
        }
    }
    if (config.companyCodeProvider) {
        NSString *value = config.companyCodeProvider();
        if (value.length > 0) metadata[@"companyCode"] = value;
    }
    if (config.companyIdProvider) {
        NSString *value = config.companyIdProvider();
        if (value.length > 0) metadata[@"companyId"] = value;
    }
    if (config.userIdProvider) {
        NSString *value = config.userIdProvider();
        if (value.length > 0) metadata[@"userId"] = value;
    }
    if (config.appVersion.length > 0) metadata[@"appVersion"] = config.appVersion;
    if (config.appBuildNumber.length > 0) metadata[@"appBuildNumber"] = config.appBuildNumber;
    if (objectKey.length > 0) {
        // objectKey 已包含完整目录路径，不再额外写入 folder 字段，避免水印元数据重复占容量
        metadata[@"objectKey"] = objectKey;
    }
    if (nameFlag.length > 0) metadata[@"nameFlag"] = nameFlag;

    // 水印嵌入是 CPU/内存密集型操作，串行执行避免多张大图同时处理把内存打满。
    static dispatch_queue_t watermarkQueue = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        watermarkQueue = dispatch_queue_create("com.carolkit.oss.image-watermark", DISPATCH_QUEUE_SERIAL);
    });

    __block UIImage *result = image;
    __block BOOL applied = NO;
    dispatch_sync(watermarkQueue, ^{
        @autoreleasepool {
            @try {
                UIImage *watermarked = handler(image, [metadata copy]);
                if ([watermarked isKindOfClass:[UIImage class]] && watermarked.CGImage != NULL) {
                    result = watermarked;
                    // 处理器直接返回原图对象视为未产生有效水印，避免文件名误标 -WM。
                    applied = (watermarked != image);
                } else {
                    NSLog(@"[OSS][Watermark] 水印处理未返回有效图片，已回退原图");
                }
            } @catch (NSException *exception) {
                NSLog(@"[OSS][Watermark] 水印处理异常，已回退原图：%@", exception.reason ?: exception.name);
                result = image;
                applied = NO;
            }
        }
    });
    if (watermarkApplied) {
        *watermarkApplied = applied;
    }
    return result;
}

UIImage * _Nullable AliyunOSSApplyImageWatermark(UIImage * _Nullable image,
                                               NSString * _Nullable objectKey,
                                               NSString * _Nullable nameFlag) {
    return AliyunOSSApplyImageWatermarkWithResult(image, objectKey, nameFlag, NULL);
}

void AliyunOSSNotifyImageWatermarkRecord(NSDictionary<NSString *, id> * _Nullable metadata) {
    if (![metadata isKindOfClass:[NSDictionary class]] || metadata.count == 0) {
        return;
    }
    AliyunOSSConfiguration *config = [AliyunOSSConfiguration sharedConfiguration];
    void (^handler)(NSDictionary<NSString *, id> *) = config.imageWatermarkRecordHandler;
    if (!handler) {
        return;
    }
    NSDictionary<NSString *, id> *snapshot = [metadata copy];
    // 独立串行队列异步回调：避免宿主记录/上报逻辑（日志或网络请求准备）阻塞图片水印嵌入的串行队列。
    static dispatch_queue_t recordQueue = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        recordQueue = dispatch_queue_create("com.carolkit.oss.image-watermark-record", DISPATCH_QUEUE_SERIAL);
    });
    dispatch_async(recordQueue, ^{
        @try {
            handler(snapshot);
        } @catch (NSException *exception) {
            NSLog(@"[OSS][Watermark] 完整元数据记录回调异常：%@", exception.reason ?: exception.name);
        }
    });
}
