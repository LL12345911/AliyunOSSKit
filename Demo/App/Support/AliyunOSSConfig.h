//
//  AliyunOSSConfig.h
//  AliyunOSSKitDemo
//
//  宿主侧 Aliyun OSS 接入配置。
//  密钥、Endpoint、Bucket、外网域名与账号信息只保留在宿主工程内，
//  通过 AliyunOSSKit 的 AliyunOSSConfiguration 注入给组件库。
//

#ifndef AliyunOSSConfig_h
#define AliyunOSSConfig_h

#import <Foundation/Foundation.h>
#import <AliyunOSSKit/AliyunOSSConfiguration.h>

// 本地敏感配置（被 .gitignore 忽略，禁止提交到 Git），复制 AliyunOSSSecrets.example.h 填写
#if __has_include("AliyunOSSSecrets.h")
#import "AliyunOSSSecrets.h"
#endif
#ifndef ALIYUN_OSS_ACCESS_KEY_ID
#define ALIYUN_OSS_ACCESS_KEY_ID @""
#endif
#ifndef ALIYUN_OSS_SECRET_KEY_ID
#define ALIYUN_OSS_SECRET_KEY_ID @""
#endif
#ifndef ALIYUN_OSS_ENDPOINT
#define ALIYUN_OSS_ENDPOINT @""
#endif
#ifndef ALIYUN_OSS_PRIVATE_BUCKET
#define ALIYUN_OSS_PRIVATE_BUCKET @""
#endif
#ifndef ALIYUN_OSS_PUBLIC_BASE_URL
#define ALIYUN_OSS_PUBLIC_BASE_URL @""
#endif
#ifndef ALIYUN_OSS_STS_TOKEN_URL
#define ALIYUN_OSS_STS_TOKEN_URL @""
#endif
#if __has_include("UserSessionManager.h")
#import "UserSessionManager.h"
#define ALIYUN_OSS_DEMO_HAS_USER_SESSION 1
#else
#define ALIYUN_OSS_DEMO_HAS_USER_SESSION 0
#endif

#if __has_include(<QcoreScanKit/QCWatermark.h>)
#import <UIKit/UIKit.h>
#import <QcoreScanKit/QCWatermark.h>

/// 上传水印载荷预算（UTF-8 字节）：
/// - 0（默认）：自动取图片可用容量（MAX(推荐容量, 扩展容量)），优先完整嵌入精简元数据 JSON（约 335 字节，
///   800×600 及以上图片可完整容纳，走扩展自由水印）；
/// - 也可显式设置预算上限，容量不足时按字段重要性逐级丢弃（始终保留合法 JSON）：
///   objectKey → image → app → device → uploadTime → owner → schema，最终至少保留 traceId。
/// 开启 ALIYUN_OSS_WATERMARK_DOWNSCALE_ROBUST=1 时预算自动限制到 58 字节固定帧。
#ifndef ALIYUN_OSS_WATERMARK_PAYLOAD_BUDGET
#define ALIYUN_OSS_WATERMARK_PAYLOAD_BUDGET 0
#endif

/// 是否启用下采样鲁棒（默认 0）：开启后 0.5× 下采样仍可提取，但仅对 ≤58 字节固定帧生效；
/// 会自动把载荷预算限制到 58 字节并只保留 traceId。
#ifndef ALIYUN_OSS_WATERMARK_DOWNSCALE_ROBUST
#define ALIYUN_OSS_WATERMARK_DOWNSCALE_ROBUST 0
#endif

NS_ASSUME_NONNULL_BEGIN

/// 递归过滤 nil / NSNull / 空字符串，保证生成合法 JSON。
static inline id _Nullable AliyunOSSQcoreJSONValue(id _Nullable value) {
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
            id safeValue = AliyunOSSQcoreJSONValue(obj);
            if (safeValue) {
                result[key] = safeValue;
            }
        }];
        return result.count > 0 ? result : nil;
    }
    if ([value isKindOfClass:[NSArray class]]) {
        NSMutableArray *result = [NSMutableArray array];
        for (id item in (NSArray *)value) {
            id safeValue = AliyunOSSQcoreJSONValue(item);
            if (safeValue) {
                [result addObject:safeValue];
            }
        }
        return result.count > 0 ? result : nil;
    }
    return [value description];
}

/// 只包含标准 JSON 类型的字典（自动去掉无效字段）。
static inline NSMutableDictionary *AliyunOSSQcoreSanitizedDictionary(NSDictionary *dictionary) {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    [dictionary enumerateKeysAndObjectsUsingBlock:^(id key, id obj, BOOL *stop) {
        if (![key isKindOfClass:[NSString class]] || [(NSString *)key length] == 0) {
            return;
        }
        id safeValue = AliyunOSSQcoreJSONValue(obj);
        if (safeValue) {
            result[key] = safeValue;
        }
    }];
    return result;
}

/// 将画面按 EXIF 方向归一化为正向像素，避免大图扩展水印提取时方向不一致。
static inline UIImage * _Nullable AliyunOSSQcoreNormalizedImage(UIImage *image) {
    if (!image || !image.CGImage) {
        return nil;
    }
    if (image.imageOrientation == UIImageOrientationUp) {
        return image;
    }
    CGSize size = image.size;
    if (size.width <= 0 || size.height <= 0) {
        return image;
    }
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = image.scale;
    format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext * _Nonnull context) {
        [image drawInRect:CGRectMake(0, 0, size.width, size.height)];
    }];
}

/// 运行环境系统名：Mac Catalyst 下返回 MacCatalyst（与 objectKey 命名规则一致），
/// 其余环境沿用 UIDevice.systemName（如 iPadOS / iOS）。
static inline NSString *AliyunOSSQcoreSystemName(void) {
    if (@available(iOS 14.0, *)) {
        if ([NSProcessInfo processInfo].isMacCatalystApp) {
            return @"MacCatalyst";
        }
    }
    NSString *name = [UIDevice currentDevice].systemName;
    return name.length > 0 ? name : @"iOS";
}

/// 设备信息合并为单字段：model/system/version，例如 iPad/iPadOS/27.3、iPad/MacCatalyst/27.3。
static inline NSString * _Nullable AliyunOSSQcoreDeviceString(void) {
    UIDevice *device = [UIDevice currentDevice];
    NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithCapacity:3];
    if (device.model.length > 0) {
        [parts addObject:device.model];
    }
    NSString *system = AliyunOSSQcoreSystemName();
    if (system.length > 0) {
        [parts addObject:system];
    }
    if (device.systemVersion.length > 0) {
        [parts addObject:device.systemVersion];
    }
    return parts.count > 0 ? [parts componentsJoinedByString:@"/"] : nil;
}

/// 应用标识合并为单字段：应用名称/版本号(编译号)，例如 微信/1.0(1)、CarolKitDemo/1.0(1)。
/// 名称优先取 CFBundleDisplayName，其次 CFBundleName，都取不到才回退 bundleId；
/// 版本号与编译号优先使用注入的 appVersion / appBuildNumber，缺失时读取 Info.plist。
static inline NSString * _Nullable AliyunOSSQcoreAppString(NSDictionary *metadata) {
    NSBundle *bundle = [NSBundle mainBundle];
    NSDictionary *info = bundle.infoDictionary ?: @{};
    id displayName = info[@"CFBundleDisplayName"];
    id bundleName = info[@"CFBundleName"];
    NSString *name = [displayName isKindOfClass:[NSString class]] ? displayName : nil;
    if (name.length == 0 && [bundleName isKindOfClass:[NSString class]]) {
        name = bundleName;
    }
    if (name.length == 0) {
        name = bundle.bundleIdentifier;
    }
    if (name.length == 0) {
        return nil;
    }
    id injectedVersion = metadata[@"appVersion"];
    id injectedBuild = metadata[@"appBuildNumber"];
    NSString *version = [injectedVersion isKindOfClass:[NSString class]] && [(NSString *)injectedVersion length] > 0
        ? injectedVersion
        : ([info[@"CFBundleShortVersionString"] isKindOfClass:[NSString class]] ? info[@"CFBundleShortVersionString"] : nil);
    NSString *build = [injectedBuild isKindOfClass:[NSString class]] && [(NSString *)injectedBuild length] > 0
        ? injectedBuild
        : ([info[@"CFBundleVersion"] isKindOfClass:[NSString class]] ? info[@"CFBundleVersion"] : nil);
    if (version.length > 0 && build.length > 0) {
        return [NSString stringWithFormat:@"%@/%@(%@)", name, version, build];
    }
    if (version.length > 0) {
        return [NSString stringWithFormat:@"%@/%@", name, version];
    }
    return name;
}

/// 归属合并为单字段：companyCode/userId，例如 C17/U18。
static inline NSString * _Nullable AliyunOSSQcoreOwnerString(NSDictionary *metadata) {
    NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithCapacity:2];
    for (NSString *key in @[@"companyCode", @"userId"]) {
        id value = metadata[key];
        if ([value isKindOfClass:[NSString class]]) {
            NSString *trimmed = [(NSString *)value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (trimmed.length > 0) {
                [parts addObject:trimmed];
            }
        }
    }
    return parts.count > 0 ? [parts componentsJoinedByString:@"/"] : nil;
}

/// 当前上传图片对应的完整水印元数据（精简结构，供服务端按 traceId 索引与日志排查）：
/// schema / traceId / uploadTime / app / device / owner / image(width,height) / objectKey。
/// 已删除 PII（realName、userName、companyName）、companyId、locale、timeZone、truncated、version、nameFlag 与 image.scale，
/// 并将 companyCode+userId 合并为 owner、device 与 app 合并为单字段。
static inline NSDictionary *AliyunOSSQcoreFullMetadata(NSDictionary *metadata, CGImageRef imageRef) {
    NSMutableDictionary *full = [NSMutableDictionary dictionary];
    full[@"schema"] = @1;
    NSISO8601DateFormatter *formatter = [[NSISO8601DateFormatter alloc] init];
    // 上传日期使用设备当前时区，避免默认输出 UTC 导致日期跨天
    formatter.timeZone = [NSTimeZone localTimeZone];
    full[@"uploadTime"] = [formatter stringFromDate:[NSDate date]];
    full[@"traceId"] = [NSUUID UUID].UUIDString;

    NSString *app = AliyunOSSQcoreAppString(metadata);
    if (app.length > 0) {
        full[@"app"] = app;
    }
    NSString *device = AliyunOSSQcoreDeviceString();
    if (device.length > 0) {
        full[@"device"] = device;
    }
    NSString *owner = AliyunOSSQcoreOwnerString(metadata);
    if (owner.length > 0) {
        full[@"owner"] = owner;
    }
    full[@"image"] = @{
        @"width": @(CGImageGetWidth(imageRef)),
        @"height": @(CGImageGetHeight(imageRef)),
    };

    // 已由本函数生成、已合并或明确删除的字段不再从入参透传，避免 PII / 冗余字段回流。
    NSSet<NSString *> *excludedKeys = [NSSet setWithArray:@[
        @"schema", @"version", @"truncated", @"folder", @"locale", @"timeZone", @"nameFlag",
        @"realName", @"userName", @"companyName", @"companyId",
        @"companyCode", @"userId", @"appVersion", @"appBuildNumber",
        @"app", @"device", @"owner", @"image", @"traceId", @"uploadTime",
    ]];
    NSDictionary *extra = AliyunOSSQcoreSanitizedDictionary(metadata ?: @{});
    for (NSString *key in extra) {
        if ([excludedKeys containsObject:key]) {
            continue;
        }
        full[key] = extra[key];
    }
    return full;
}

/// 将字典序列化为紧凑 JSON（按 key 排序且不转义斜杠，便于稳定生成并节省字节）。
static inline NSData * _Nullable AliyunOSSQcoreJSONData(NSDictionary *dictionary) {
    if (![NSJSONSerialization isValidJSONObject:dictionary]) {
        return nil;
    }
    return [NSJSONSerialization dataWithJSONObject:dictionary
                                           options:NSJSONWritingSortedKeys | NSJSONWritingWithoutEscapingSlashes
                                             error:nil];
}

/// 按容量裁剪载荷字段（始终输出合法 JSON）。
/// 丢弃顺序（最不重要 → 最重要）：objectKey → image → app → device → uploadTime → owner → schema，traceId 始终保留。
/// @param metadata 完整元数据字典。
/// @param capacityBytes 允许的最大 UTF-8 字节数。
/// @param outDropped 是否发生了字段裁剪，可为 NULL。
/// @return 可容纳的紧凑 JSON 数据；即使仅剩 traceId 仍超限时返回 nil。
static inline NSData * _Nullable AliyunOSSQcorePayloadDataFittingCapacity(NSDictionary<NSString *, id> *metadata,
                                                                         NSUInteger capacityBytes,
                                                                         BOOL * _Nullable outDropped) {
    if (outDropped) {
        *outDropped = NO;
    }
    if (![metadata isKindOfClass:[NSDictionary class]] || metadata.count == 0 || capacityBytes == 0) {
        return nil;
    }
    NSData *payload = AliyunOSSQcoreJSONData(metadata);
    if (!payload) {
        return nil;
    }
    if (payload.length <= capacityBytes) {
        return payload;
    }
    NSMutableDictionary *working = [metadata mutableCopy];
    NSArray<NSString *> *dropOrder = @[@"objectKey", @"image", @"app", @"device", @"uploadTime", @"owner", @"schema"];
    for (NSString *key in dropOrder) {
        if (working[key] == nil) {
            continue;
        }
        [working removeObjectForKey:key];
        payload = AliyunOSSQcoreJSONData(working);
        if (!payload) {
            return nil;
        }
        if (payload.length <= capacityBytes) {
            if (outDropped) {
                *outDropped = YES;
            }
            return payload;
        }
    }
    return nil;
}

/// 按图片容量嵌入精简后的完整元数据 JSON（放不下时按重要性逐级裁剪字段，保证最终始终是合法 JSON），
/// 同时通过 AliyunOSSNotifyImageWatermarkRecord 把完整元数据交给服务端按 traceId 索引；
/// 无法嵌入时返回 nil，由上传层回退原图。
static inline UIImage * _Nullable AliyunOSSQcoreWatermarkImage(UIImage *image,
                                                                NSDictionary<NSString *, id> *metadata) {
    @autoreleasepool {
        // 方向归一化前先做像素保护，避免超大图在旋转绘制阶段就申请整张 RGBA 缓冲。
        CGImageRef sourceRef = image.CGImage;
        if (!sourceRef) {
            return nil;
        }
        int sourceWidth = (int)CGImageGetWidth(sourceRef);
        int sourceHeight = (int)CGImageGetHeight(sourceRef);
        if ((uint64_t)sourceWidth * (uint64_t)sourceHeight > 64ULL * 1000ULL * 1000ULL) {
            NSLog(@"[OSS][Watermark] 图片像素过大（%dx%d），跳过水印并按原图上传", sourceWidth, sourceHeight);
            return nil;
        }

        UIImage *normalized = AliyunOSSQcoreNormalizedImage(image);
        CGImageRef cgImage = normalized.CGImage;
        if (!cgImage) {
            return nil;
        }

        int width = (int)CGImageGetWidth(cgImage);
        int height = (int)CGImageGetHeight(cgImage);
        // 水印载荷：直接嵌入精简元数据 JSON；图片容量不足时按重要性逐步丢弃次要字段（objectKey → image → app → device
        // → uploadTime → owner → schema），始终输出合法 JSON 且至少保留 traceId。
        // 开启 downscaleRobust 时预算限制到 58 字节固定帧（0.5× 下采样仍可提取）。
        NSUInteger recommended = QCWatermarkRecommendedPayloadCapacity(width, height);
        NSUInteger extended = QCWatermarkExtendedMaxPayloadBytes(width, height);
        NSUInteger capacity = MAX(recommended, extended);
        if (capacity == 0) {
            return nil;
        }
        BOOL downscaleRobust = ALIYUN_OSS_WATERMARK_DOWNSCALE_ROBUST ? YES : NO;
        NSUInteger budgetCap = (NSUInteger)ALIYUN_OSS_WATERMARK_PAYLOAD_BUDGET;
        NSUInteger budget = (budgetCap > 0) ? MIN(capacity, budgetCap) : capacity;
        if (downscaleRobust) {
            budget = MIN(budget, (NSUInteger)QCWatermarkMaxPayloadBytes);
        }

        NSDictionary *fullMetadata = AliyunOSSQcoreFullMetadata(metadata, cgImage);
        id traceId = fullMetadata[@"traceId"];
        if (![traceId isKindOfClass:[NSString class]] || [(NSString *)traceId length] == 0) {
            return nil;
        }
        BOOL fieldsDropped = NO;
        NSData *payload = AliyunOSSQcorePayloadDataFittingCapacity(fullMetadata, budget, &fieldsDropped);
        if (payload.length == 0 || payload.length > budget) {
            NSLog(@"[OSS][Watermark] 图片容量不足（预算 %lu 字节，可用容量 %lu 字节），即使仅保留 traceId 也无法嵌入，跳过水印并按原图上传",
                  (unsigned long)budget, (unsigned long)capacity);
            return nil;
        }
        if (fieldsDropped) {
            NSLog(@"[OSS][Watermark] 容量受限（预算 %lu 字节），已按重要性裁剪水印字段：%@",
                  (unsigned long)budget,
                  [[NSString alloc] initWithData:payload encoding:NSUTF8StringEncoding] ?: @"");
        }

        NSString *payloadText = [[NSString alloc] initWithData:payload encoding:NSUTF8StringEncoding];
        if (payloadText.length == 0) {
            return nil;
        }

        QCWatermarkOptions options = QCWatermarkOptionsDefault();
        options.algorithm = QCWatermarkAlgorithmBlindDWT;
        options.strength = 24.0;
        options.lumaOnly = YES;
        options.downscaleRobust = downscaleRobust && payload.length <= (NSUInteger)QCWatermarkMaxPayloadBytes;
        NSError *error = nil;
        CGImageRef outputRef = QCWatermarkEmbedImage(cgImage, payloadText, &options, &error);
        if (!outputRef) {
            NSLog(@"[OSS][Watermark] 嵌入失败，已回退原图：%@", error.localizedDescription ?: @"未知错误");
            return nil;
        }
        UIImage *output = [UIImage imageWithCGImage:outputRef
                                               scale:image.scale
                                         orientation:UIImageOrientationUp];
        CGImageRelease(outputRef);
        AliyunOSSNotifyImageWatermarkRecord(fullMetadata);
        return output;
    }
}
NS_ASSUME_NONNULL_END
#endif

/**
 把宿主侧的 OSS 配置注入 AliyunOSSKit。

 须在首次调用 `OSSProviderManager` / `AliyunOSSManager` 之前执行：
 - `AppDelegate` / `RegimeAppDelegate` 在 OSS 初始化前调用；
 - 单元测试在 `+setUp` 中调用。

 可重复调用（幂等赋值，账号信息用 Block 动态取当前登录会话）。
 */
static inline void AliyunOSSConfigureHost(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        AliyunOSSConfiguration *config = [AliyunOSSConfiguration sharedConfiguration];
        config.accessKeyId = ALIYUN_OSS_ACCESS_KEY_ID.length > 0 ? ALIYUN_OSS_ACCESS_KEY_ID : nil;
        config.secretKeyId = ALIYUN_OSS_SECRET_KEY_ID.length > 0 ? ALIYUN_OSS_SECRET_KEY_ID : nil;
        config.endpoint = ALIYUN_OSS_ENDPOINT.length > 0 ? ALIYUN_OSS_ENDPOINT : nil;
        config.privateBucketName = ALIYUN_OSS_PRIVATE_BUCKET.length > 0 ? ALIYUN_OSS_PRIVATE_BUCKET : nil;
        config.publicBucketBaseURL = ALIYUN_OSS_PUBLIC_BASE_URL.length > 0 ? ALIYUN_OSS_PUBLIC_BASE_URL : nil;
        config.stsTokenURL = ALIYUN_OSS_STS_TOKEN_URL.length > 0 ? ALIYUN_OSS_STS_TOKEN_URL : nil;
        NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
        config.appVersion = [info objectForKey:@"CFBundleShortVersionString"] ?: @"";
        config.appBuildNumber = [info objectForKey:@"CFBundleVersion"] ?: @"";
#if ALIYUN_OSS_DEMO_HAS_USER_SESSION
        config.companyCodeProvider = ^NSString * _Nullable {
            return [UserSessionManager companyCode];
        };
        config.userIdProvider = ^NSString * _Nullable {
            return [UserSessionManager userId];
        };
        config.companyIdProvider = ^NSString * _Nullable {
            return [UserSessionManager companyId];
        };
#else
        config.companyCodeProvider = ^NSString * _Nullable {
            return @"17";
        };
        config.userIdProvider = ^NSString * _Nullable {
            return @"18";
        };
        config.companyIdProvider = ^NSString * _Nullable {
            return @"demo-company";
        };
#endif
#if __has_include(<QcoreScanKit/QCWatermark.h>)
        // 只有宿主同时接入 QcoreScanKit/Watermark 时才注册水印实现；未接入时保持 nil，上传流程完全不变。
        config.imageWatermarkHandler = ^UIImage * _Nullable(UIImage *image, NSDictionary<NSString *, id> *metadata) {
            return AliyunOSSQcoreWatermarkImage(image, metadata);
        };
        config.imageWatermarkRecordHandler = ^(NSDictionary<NSString *, id> *watermarkMetadata) {
            // 服务端索引接入点：后端接口就绪后在此按 traceId 保存完整元数据，供图片提取 traceId 后反查。
            // 当前先输出日志，不阻塞上传；后续替换为异步上报请求即可。
            NSLog(@"[OSS][Watermark] 水印完整元数据 traceId=%@ uploadTime=%@ metadata=%@",
                  watermarkMetadata[@"traceId"], watermarkMetadata[@"uploadTime"], watermarkMetadata);
        };
#endif
    });
}

#endif /* AliyunOSSConfig_h */
