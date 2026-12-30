//
//  AliyunOSSFileRequest.m
//  EngineeringCool
//
//  Created by Mars on 2021/6/3.
//  Copyright © 2021 Mars. All rights reserved.
//

#import "AliyunOSSFileRequest.h"

#pragma mark - 名称标记

NSString * const AliyunOSSNameFlagAnnotated   = @"-ANN";
NSString * const AliyunOSSNameFlagUnannotated = @"-RAW";
NSString * const AliyunOSSNameFlagWatermark   = @"-WM";

/**
 过滤名称标记中的非法字符，保证其可以直接拼进 objectKey。

 保留白名单：`-`、a-z、A-Z、0-9、`_`。
 必要性：
 - objectKey 中出现 `/` 会被 OSS 当作目录分隔符，可能触发 `Object key invalid`；
 - 空格、`?`、`#` 等字符会让最终 URL 解析异常；
 - 中文等多字节字符部分场景下会被网关二次转义，导致回读时名字对不上。

 实现上先做一次全量校验：全部合法时直接返回原串，避免无谓的字符串重建
 （该函数在每张图上都会调用，属于热点路径）。

 @param nameFlag 待过滤的标记，可为 nil
 @return 过滤后的标记；nameFlag 为 nil/空串时返回 `@""`
 */
NSString *AliyunOSSSanitizedNameFlag(NSString *nameFlag) {
    if (nameFlag.length == 0) return @"";

    // 白名单：`-`、字母、数字、下划线
    static NSCharacterSet *allowedSet = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        allowedSet = [NSCharacterSet characterSetWithCharactersInString:
                      @"-ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_"];
    });

    // 纯 ASCII 且合法时直接返回，避免无谓的字符串重建
    BOOL needFilter = NO;
    NSUInteger length = nameFlag.length;
    for (NSUInteger i = 0; i < length; i++) {
        if (![allowedSet characterIsMember:[nameFlag characterAtIndex:i]]) {
            needFilter = YES;
            break;
        }
    }
    if (!needFilter) return nameFlag;

    NSMutableString *safe = [NSMutableString stringWithCapacity:length];
    for (NSUInteger i = 0; i < length; i++) {
        unichar c = [nameFlag characterAtIndex:i];
        if ([allowedSet characterIsMember:c]) {
            [safe appendFormat:@"%C", c];
        }
    }
    return safe;
}

/**
 在 objectKey 的文件名末尾、扩展名之前追加名称标记。

 例：`dir/a.jpg` + `-ANN` → `dir/a-ANN.jpg`。
 无扩展名时直接追加到末尾（`dir/a` → `dir/a-ANN`）；
 objectKey 或标记为空时原样返回，不会产生空路径。
 标记内部会先经过 `AliyunOSSSanitizedNameFlag` 过滤。

 @param objectKey 原始 OSS 存储路径
 @param nameFlag 名称标记，nil 表示不追加
 @return 追加标记后的 objectKey
 */
NSString *AliyunOSSObjectKeyByAppendingNameFlag(NSString *objectKey, NSString *nameFlag) {
    NSString *flag = AliyunOSSSanitizedNameFlag(nameFlag);
    if (objectKey.length == 0 || flag.length == 0) return objectKey ?: @"";

    NSString *extension = [objectKey pathExtension];
    if (extension.length == 0) {
        // 没有扩展名：直接追加在末尾
        return [objectKey stringByAppendingString:flag];
    }
    // 插在扩展名之前：dir/name.jpg → dir/name-ANN.jpg
    NSString *base = [objectKey stringByDeletingPathExtension];
    return [NSString stringWithFormat:@"%@%@.%@", base, flag, extension];
}

/**
 在名称标记末尾追加水印标记 `-WM`。

 例：`nil` → `-WM`；`-ANN` → `-ANN-WM`；已含 `-WM` 时原样返回，避免重复。
 原始标记会先经过 `AliyunOSSSanitizedNameFlag` 过滤。

 @param nameFlag 原始名称标记，可为 nil
 @return 带水印标记的名称标记
 */
NSString *AliyunOSSNameFlagByAppendingWatermark(NSString *nameFlag) {
    NSString *sanitized = AliyunOSSSanitizedNameFlag(nameFlag);
    if (sanitized.length == 0) {
        return AliyunOSSNameFlagWatermark;
    }
    if ([sanitized hasSuffix:AliyunOSSNameFlagWatermark]) {
        return sanitized;
    }
    return [sanitized stringByAppendingString:AliyunOSSNameFlagWatermark];
}

/**
 在 objectKey 的文件名末尾、扩展名之前追加水印标记 `-WM`，已有则原样返回。

 例：`dir/a.jpg` → `dir/a-WM.jpg`；`dir/a-ANN.jpg` → `dir/a-ANN-WM.jpg`。
 @param objectKey 原始 objectKey，可为 nil
 @return 追加水印标记后的 objectKey
 */
NSString *AliyunOSSObjectKeyByAppendingWatermarkNameFlag(NSString *objectKey) {
    if (objectKey.length == 0) return objectKey ?: @"";

    NSString *extension = [objectKey pathExtension];
    NSString *base = extension.length > 0 ? [objectKey stringByDeletingPathExtension] : objectKey;
    if ([base hasSuffix:AliyunOSSNameFlagWatermark]) {
        return objectKey;
    }
    return AliyunOSSObjectKeyByAppendingNameFlag(objectKey, AliyunOSSNameFlagWatermark);
}

/**
 解析第 index 个元素应使用的名称标记。

 优先级：逐项标记 > 兜底标记 > 无标记（nil）。
 逐项数组允许夹带 `NSNull` 表示「这一张不标记，但仍走兜底」，
 下标越界同样回退到兜底值 —— 调用方按顺序塞标记即可，
 数量不足时不会错位到别的文件上。

 @param flagArr 逐项标记数组，可为 nil
 @param index 当前元素下标
 @param defaultNameFlag 兜底标记，可为 nil
 @return 解析后的标记，可能为 nil
 */
NSString *AliyunOSSResolveNameFlag(NSArray *flagArr, NSUInteger index, NSString *defaultNameFlag) {
    if (index < flagArr.count) {
        id flag = flagArr[index];
        if ([flag isKindOfClass:[NSString class]] && [(NSString *)flag length] > 0) {
            return (NSString *)flag;
        }
    }
    // 逐项标记缺失（含 NSNull）→ 回退兜底标记
    return defaultNameFlag;
}


#pragma mark - AliyunOSSFileRequest

@implementation AliyunOSSFileRequest

/**
 初始化请求对象，并为图片/文件/视频写入按天分目录的默认路径。

 默认目录形如 `AppUpload/Images/2026/12/01`，调用方通常无需手动指定 folder；
 同时写入 V2 引擎的默认参数（并发数、去重、分片、压缩质量）。
 */
- (instancetype)init {
    if (self = [super init]) {
        _imageFolder = [NSString stringWithFormat:@"AppUpload/Images/%@", [self getCurrentTimes:@"yyyy/MM/dd"]];
        _fileFolder = [NSString stringWithFormat:@"AppUpload/Files/%@", [self getCurrentTimes:@"yyyy/MM/dd"]];
        _videoFolder = [NSString stringWithFormat:@"AppUpload/Vedio/%@", [self getCurrentTimes:@"yyyy/MM/dd"]];

        // V2 默认配置
        _maxConcurrentCount = 0;  // 0 表示使用全局引擎默认值
        _deduplicationEnabled = YES;
        _multipartUploadEnabled = YES;
        _imageCompressionQuality = 0.9;
    }
    return self;
}

/**
 供 Manager 内部调用：按「逐项 > 兜底 > 无标记」解析某个下标元素的标记。

 @param index 元素下标
 @param flagArr 逐项标记数组，可为 nil
 @return 名称标记，可能为 nil
 @note 等价于 `AliyunOSSResolveNameFlag(flagArr, index, self.defaultNameFlag)`
 */
- (NSString *)nameFlagForElementAtIndex:(NSUInteger)index flagArr:(NSArray<NSString *> *)flagArr {
    return AliyunOSSResolveNameFlag(flagArr, index, self.defaultNameFlag);
}

/**
 按指定格式取当前时间字符串，用于拼接存储路径与文件名。

 固定使用 `en_US_POSIX` + ISO8601 日历，避免用户切换 12/24 小时制或
 佛历/民国纪年等非公历设置时把目录名写歪（这类问题在跨地区版本里偶发）。

 @param format 日期格式，如 `yyyyMMddHHmmssSSS`、`yyyy/MM/dd`
 @return 格式化后的当前时间
 */
- (NSString *)getCurrentTimes:(NSString *)format{
    @autoreleasepool {
        NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
        formatter.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"]; // [NSLocale systemLocale];
        //dateFormatter.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
        formatter.timeZone = [NSTimeZone localTimeZone];
        formatter.calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierISO8601];
        [formatter setDateFormat:format];
                
        NSDate *datenow = [NSDate date];
        NSString *currentTimeString = [formatter stringFromDate:datenow];
        return currentTimeString;
    }
}

@end
