//
//  AliyunOSSManager.m
//  EngineeringCool
//
//  Created by Mars on 2021/3/8.
//  Copyright © 2021 Mars. All rights reserved.
//

#import "AliyunOSSManager.h"
#import <AliyunOSSiOS/AliyunOSSiOS.h>
#import "OSSManager.h"
#import <Photos/Photos.h>
#import "MACAddressGenerator.h"
#import "AliyunOSSConfiguration.h"
#import "AliyunOSSInternal.h"

/// 任务分类标签（用于跟踪混合分组和文件类型）
typedef NS_ENUM(NSInteger, AliyunOSSUploadTaskTag) {
    AliyunOSSUploadTaskTagImage  = 0,   // 图片
    AliyunOSSUploadTaskTagVideo  = 1,   // 视频
    AliyunOSSUploadTaskTagFile   = 2,   // 通用文件
    AliyunOSSUploadTaskTagHybrid = 3,   // 混合分组
};


#pragma mark - objectKey 命名工具

/**
 规范化 OSS 目录。

 目录来自业务（`imageFolder` / `hybridFolderArr` 等），可能是 nil、空串或带多余斜杠：
 - nil / 空串 → 返回空串，表示「落到 bucket 根目录」；
 - 去掉首尾的 `/`，避免拼出 `//xxx` 或以 `/` 开头的 objectKey
   （OSS 会对以 `/` 开头的 key 直接报 `Object key invalid`）。

 @param folder 原始目录
 @return 规范化后的目录，可能为空串
 */
static NSString *AliyunOSSNormalizedFolder(NSString * _Nullable folder) {
    if (![folder isKindOfClass:[NSString class]] || folder.length == 0) {
        return @"";
    }
    NSString *result = [folder stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    while ([result hasPrefix:@"/"]) {
        result = [result substringFromIndex:1];
    }
    while ([result hasSuffix:@"/"]) {
        result = [result substringToIndex:result.length - 1];
    }
    return result;
}

/**
 拼接 objectKey：`目录/文件名`，目录为空时只返回文件名。

 空目录直接拼 `%@/%@` 会得到 `/文件名`（以斜杠开头），OSS 会拒绝；
 这里统一收口，所有 objectKey 都走这一个入口。
 @param folder 目录（可为 nil）
 @param fileName 文件名（含扩展名与名称标记）
 @return 合法的 objectKey
 */
static NSString *AliyunOSSObjectKeyByJoining(NSString * _Nullable folder, NSString *fileName) {
    NSString *normalized = AliyunOSSNormalizedFolder(folder);
    if (normalized.length == 0) {
        return fileName ?: @"";
    }
    return [NSString stringWithFormat:@"%@/%@", normalized, fileName ?: @""];
}

/**
 从本地文件 URL 取「干净的文件名」（含扩展名）。

 ⚠️ 不能用 `absoluteString` 做路径运算：相册视频的 URL 可能带 `#bplist...`
 （iOS 空间视频的沉浸模式元数据，实测 iOS 26 / Mac Catalyst 27.2 会带）。
 字符串取 `pathExtension` 会把**整段 fragment 当成扩展名**，拼出
 `xxx.mp4#YnBsaXN0MDD...` 这样的 objectKey —— OSS 对象名带 `#` 之后，
 公网 URL 访问时 `#` 及其后面的内容按规范属于 fragment、不会发给服务端，
 结果是「上传成功但视频永远 404」，而且这个脏名字还会被原样提交给业务接口。

 `NSURL.path` 不含 query / fragment，且已做百分号解码，从这里取文件名是安全的。
 非 file:// URL（极少见）兜底按字符串切掉 fragment / query。

 @param fileURL 本地文件 URL
 @return 文件名（至少为 `file`），不含 `#` / `?`
 */
static NSString *AliyunOSSFileNameFromFileURL(NSURL *fileURL) {
    NSString *path = fileURL.path;

    if (path.length == 0) {
        NSString *raw = fileURL.absoluteString ?: @"";
        NSRange hashRange = [raw rangeOfString:@"#"];
        if (hashRange.location != NSNotFound) {
            raw = [raw substringToIndex:hashRange.location];
        }
        NSRange queryRange = [raw rangeOfString:@"?"];
        if (queryRange.location != NSNotFound) {
            raw = [raw substringToIndex:queryRange.location];
        }
        path = raw;
    }

    NSString *fileName = path.lastPathComponent;
    if (fileName.length == 0) {
        fileName = @"file";
    }
    // 兜底：文件名里出现这两个字符时，URL 语义会把它当 fragment / query
    fileName = [fileName stringByReplacingOccurrencesOfString:@"#" withString:@""];
    fileName = [fileName stringByReplacingOccurrencesOfString:@"?" withString:@""];
    return fileName.length > 0 ? fileName : @"file";
}

/**
 生成「毫秒时间戳 + 毫秒内自增序号」组成的唯一时间令牌。

 旧实现直接用 `yyyyMMddHHmmssSSS`：同一毫秒内连续生成多个 key 会得到完全相同的字符串，
 批量上传时后一张图会把前一张覆盖掉（实测 200 次连续生成只有 23 个唯一 key，
  真实上传 3 张相册图只产生 2 条不同 URL）。

 这里在毫秒时间戳后追加 4 位自增序号：同一毫秒内递增、跨毫秒归零，
 既能保证唯一，又保持文件名按时间升序排列。

 @return 21 位数字字符串，形如 `202612011324567890000`
 @note 令牌在串行队列上生成，多线程并发调用不会拿到重复值；
       4 位序号意味着单毫秒最多 10000 个文件，回绕后才会重复（正常业务量不会触发）。
 */
static NSString *AliyunOSSUniqueTimeToken(void) {
    static dispatch_queue_t tokenQueue;
    static NSDateFormatter *formatter;
    static NSString *lastTimePart;
    static NSUInteger sequence;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        tokenQueue = dispatch_queue_create("cn.carol.aliyunoss.objectkey.token", DISPATCH_QUEUE_SERIAL);
        formatter = [[NSDateFormatter alloc] init];
        formatter.dateFormat = @"yyyyMMddHHmmssSSS";
        // 固定 en_US_POSIX，避免用户切换 12/24 小时制或佛历等日历导致时间串变形
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    });

    __block NSString *token = nil;
    dispatch_sync(tokenQueue, ^{
        NSString *timePart = [formatter stringFromDate:[NSDate date]];
        if (lastTimePart.length > 0 && [timePart isEqualToString:lastTimePart]) {
            sequence = (sequence + 1) % 10000;
        } else {
            sequence = 0;
            lastTimePart = [timePart copy];
        }
        token = [NSString stringWithFormat:@"%@%04lu", timePart, (unsigned long)sequence];
    });
    return token ?: @"";
}

/**
 取混合分组第 index 组对应的目录。

 - index 在范围内：返回该组目录；
 - 越界但有可用目录：回退到第 0 个（接口层承诺的兼容行为）；
 - 数组为 nil / 空（含显式传入的 `@[]`）：返回空串，落到 bucket 根目录。

 旧实现越界时直接取 `hybridFolderArr[0]`，传入空数组会抛
 `-[__NSArray0 objectAtIndex:]: index 0 beyond bounds for empty array`。

 @param folderArr 目录数组，可为 nil
 @param index 组下标
 @return 目录（可能为空串）
 */
static NSString *AliyunOSSGroupFolder(NSArray<NSString *> * _Nullable folderArr, NSUInteger index) {
    if (![folderArr isKindOfClass:[NSArray class]] || folderArr.count == 0) {
        return @"";
    }
    id folder = (index < folderArr.count) ? folderArr[index] : folderArr.firstObject;
    return AliyunOSSNormalizedFolder([folder isKindOfClass:[NSString class]] ? folder : nil);
}

/**
 判断本地文件 URL 是否指向视频。

 hybridArr 里的 NSURL 无法靠类型区分图片/视频/文件，只能看扩展名；
 漏判的后果是视频被当普通文件，业务去 `vediosArr` 里找不到。
 @param url 本地文件 URL
 @return 是常见视频扩展名时返回 YES
 */
static BOOL AliyunOSSIsVideoFileURL(NSURL *url) {
    static NSSet<NSString *> *videoExtensions;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        videoExtensions = [NSSet setWithArray:@[@"mp4", @"mov", @"m4v", @"avi", @"mkv",
                                                @"3gp", @"flv", @"wmv", @"rmvb", @"mts", @"ts"]];
    });
    NSString *ext = url.pathExtension.lowercaseString;
    return ext.length > 0 && [videoExtensions containsObject:ext];
}

@interface AliyunOSSManager()

/**
 上传的文件路径URL字符串
 */
@property (nonatomic, strong) NSMutableArray *uploadTotalArr;
/// 针对特殊的上传对象 数组包含数组
@property (nonatomic, strong) NSMutableArray *uploadHybridArr;
@property (nonatomic, strong) NSMutableArray *uploadImageArr;
@property (nonatomic, strong) NSMutableArray *uploadFilesArr;
@property (nonatomic, strong) NSMutableArray *uploadVideoArr;

/// 进度条相关数据
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *fileProgressDict;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *fileSizeDict;
@property (nonatomic, copy) TotalProgressBlock progressBarBlock;


/**
 错误文件数量
 */
@property (nonatomic, strong) NSMutableArray *errorKeyArr;

/**
 上传文件数量
 */
@property (nonatomic, assign) NSInteger fileNumber;
/**
 错误的原因
 */
@property (nonatomic, strong) NSError *error;

/**
 设备标识符
 */
@property (nonatomic, copy) NSString *filename;

/// 新版上传引擎
@property (nonatomic, strong) AliyunOSSUploadEngine *uploadEngine;

@end

@implementation AliyunOSSManager

/**
 全局单例。

 首次访问时创建实例并执行 `initialize` 完成鉴权与引擎准备；
 后续所有上传入口都从这里取实例。
 @return 单例对象，线程安全
 */
+ (instancetype)sharedManager {
    static AliyunOSSManager *_manager = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        _manager = [[AliyunOSSManager alloc] init];
        // 初始化方法
        [_manager initialize];
    });
    
    return _manager;
}


#pragma mark - 便捷属性代理
// 以下 setter/getter 全部直接转发到 uploadEngine，Manager 本身不存状态，
// 这样业务侧既能通过 Manager 统一配置，也能直接操作引擎，不会出现两份配置不一致。

/**
 懒加载上传引擎（全局单例）。
 @return 上传引擎实例
 */
- (AliyunOSSUploadEngine *)uploadEngine {
    if (!_uploadEngine) {
        _uploadEngine = [AliyunOSSUploadEngine sharedEngine];
    }
    return _uploadEngine;
}

/// 设置引擎最大并发上传数（转发到引擎）
/// @param maxConcurrentCount 并发上限，最小 1
- (void)setMaxConcurrentCount:(NSUInteger)maxConcurrentCount {
    self.uploadEngine.maxConcurrentCount = maxConcurrentCount;
}

/// 读取引擎最大并发上传数
/// @return 当前并发上限
- (NSUInteger)maxConcurrentCount {
    return self.uploadEngine.maxConcurrentCount;
}

/// 设置分片上传阈值（转发到引擎：超过该字节数走分片）
/// @param multipartUploadThreshold 阈值（字节）
- (void)setMultipartUploadThreshold:(int64_t)multipartUploadThreshold {
    self.uploadEngine.multipartUploadThreshold = multipartUploadThreshold;
}

/// 读取分片上传阈值
/// @return 阈值（字节）
- (int64_t)multipartUploadThreshold {
    return self.uploadEngine.multipartUploadThreshold;
}

/// 开关文件去重（转发到引擎）
/// @param deduplicationEnabled YES 开启：相同内容/路径的图复用已有 objectKey
- (void)setDeduplicationEnabled:(BOOL)deduplicationEnabled {
    self.uploadEngine.deduplicationEnabled = deduplicationEnabled;
}

/// 去重开关当前状态
/// @return YES 表示已开启
- (BOOL)deduplicationEnabled {
    return self.uploadEngine.deduplicationEnabled;
}

/**
 取消全部上传任务（转发到引擎）。

 页面退出、切换病害记录时调用，避免旧批次的回调打到已释放的界面上。
 @note 已发出的网络请求不会被立刻中断，只是结果被丢弃；并发计数会被复位。
 */
- (void)cancelAllUploads {
    [self.uploadEngine cancelAllTasks];
}


#pragma mark - =====================================================
#pragma mark - V2 统一上传入口
#pragma mark - =====================================================

/**
 上传文件到阿里云 (V2 统一入口，推荐使用)
 
 支持图片(UIImage/PHAsset)、文件(NSURL)、视频(NSURL)、混合数组，
 内部使用 UploadEngine 实现并发控制、分片上传、实时进度、文件去重、自动重试。
 
 @param request  AliyunOSSFileRequest 上传配置对象
 @param progress 批量进度回调 (progress: 总进度 0.0~1.0, completedCount: 已完成文件数（含成功+失败）, totalCount: 总文件数, uploadedBytes: 已上传字节, totalBytes: 总字节)
 @param success  成功回调 (imagesArr: 图片URL, hybridArr: 混合分组URL, filesArr: 文件URL, vediosArr: 视频URL, totalFileArr: 全部URL)
 @param failure  失败回调 (failedURLs: 失败的文件URL, errors: 对应错误信息, partialSuccessURLs: 部分成功时的URL列表)
 @note success 与 failure **只会回调其中一个**：只要有一个文件失败就走 failure，
       已经传成功的部分通过 partialSuccessURLs 带回，调用方不必再处理「成功+失败同时到达」。
       混合结果 `hybridArr` 的组数与入参 `request.hybridArr` 一致，整组失败时该组为空数组而不是被截断。
 */
- (void)uploadV2:(AliyunOSSFileRequest *)request
        progress:(AliyunOSSBatchProgressBlock _Nullable)progress
         success:(void(^_Nullable)(NSArray<NSString *> *imagesArr,
                                   NSArray<NSArray<NSString *> *> *hybridArr,
                                   NSArray<NSString *> *filesArr,
                                   NSArray<NSString *> *vediosArr,
                                   NSArray<NSString *> *totalFileArr))success
         failure:(void(^_Nullable)(NSArray<NSString *> *failedURLs,
                                   NSArray<NSError *> *errors,
                                   NSArray<NSString *> *partialSuccessURLs))failure {
    
    // 空请求保护
    if (!request) {
        if (failure) {
            NSError *err = [NSError errorWithDomain:@"AliyunOSS" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"request 为空"}];
            failure(@[], @[err], @[]);
        }
        return;
    }
    
    // 应用 request 级别的配置到引擎
    [self _applyRequestConfig:request];
    
    // 将 FileRequest 转换为 UploadTask 数组，同时记录元数据
    NSMutableArray<AliyunOSSUploadTask *> *tasks = [NSMutableArray array];
    // taskMeta[i] = @{@"tag": @(tag), @"hybridIndex": @(hIdx), @"hybridSubIndex": @(sIdx)}
    NSMutableArray<NSDictionary *> *taskMeta = [NSMutableArray array];
    // 入参的混合组数：结果按组数占位，某组整组失败时不会把后面的组挤掉
    NSInteger hybridGroupCount = (NSInteger)request.hybridArr.count;
    
    [self _buildTasksFromRequest:request intoTasks:tasks taskMeta:taskMeta];
    
    // 空任务保护
    if (tasks.count == 0) {
        if (success) {
            success(@[], @[], @[], @[], @[]);
        }
        return;
    }
    
    // 5. 执行批量上传
    [self.uploadEngine uploadTasks:tasks progress:progress completion:^(NSArray<NSString *> *successURLs, NSArray<AliyunOSSUploadTask *> *failedTasks) {
        
        // 分类结果
        NSMutableArray<NSString *> *imageResults = [NSMutableArray array];
        NSMutableArray<NSString *> *fileResults  = [NSMutableArray array];
        NSMutableArray<NSString *> *vedioResults = [NSMutableArray array];
        NSMutableArray<NSString *> *totalResults = [NSMutableArray array];
        
        // 构建混合分组索引：hybridGroupMap[hIdx] = [url1, url2, ...]
        NSMutableDictionary<NSNumber *, NSMutableArray<NSString *> *> *hybridGroupMap = [NSMutableDictionary dictionary];
        
        // 遍历所有任务，根据 taskMeta 分类
        for (NSUInteger i = 0; i < tasks.count; i++) {
            AliyunOSSUploadTask *task = tasks[i];
            NSDictionary *meta = taskMeta[i];
            AliyunOSSUploadTaskTag tag = (AliyunOSSUploadTaskTag)[meta[@"tag"] integerValue];
            
            if (task.state == AliyunOSSUploadTaskStateCompleted && task.fileURL) {
                [totalResults addObject:task.fileURL];
                
                switch (tag) {
                    case AliyunOSSUploadTaskTagImage:
                        [imageResults addObject:task.fileURL];
                        break;
                        
                    case AliyunOSSUploadTaskTagVideo:
                        [vedioResults addObject:task.fileURL];
                        break;
                        
                    case AliyunOSSUploadTaskTagFile:
                        [fileResults addObject:task.fileURL];
                        break;
                        
                    case AliyunOSSUploadTaskTagHybrid: {
                        NSInteger hIdx = [meta[@"hybridIndex"] integerValue];
                        if (!hybridGroupMap[@(hIdx)]) {
                            hybridGroupMap[@(hIdx)] = [NSMutableArray array];
                        }
                        [hybridGroupMap[@(hIdx)] addObject:task.fileURL];
                        break;
                    }
                }
            }
        }
        
        // 按入参组数构建 hybridArr：某组整组失败时保留空数组占位，
        // 否则调用方按 hybridArr[1] 取原图备份会取到 nil/错位。
        NSMutableArray<NSArray<NSString *> *> *hybridResults = [NSMutableArray array];
        for (NSInteger i = 0; i < hybridGroupCount; i++) {
            NSArray<NSString *> *group = hybridGroupMap[@(i)] ?: @[];
            [hybridResults addObject:group];
        }
        
        // 处理失败
        if (failedTasks.count > 0) {
            NSMutableArray<NSString *> *failedURLs = [NSMutableArray array];
            NSMutableArray<NSError *> *failedErrors = [NSMutableArray array];
            for (AliyunOSSUploadTask *t in failedTasks) {
                NSString *url = t.fileURL ?: t.objectKey ?: @"unknown";
                [failedURLs addObject:url];
                [failedErrors addObject:t.error ?: [NSError errorWithDomain:@"AliyunOSS" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"上传失败"}]];
            }
            
            // 只回调一次：有失败就走 failure，已成功的 URL 放在 partialSuccessURLs 里。
            // 旧实现 success + failure 双回调，业务会「既提交成功又弹上传失败」。
            if (failure) {
                failure(failedURLs, failedErrors, totalResults);
            } else if (success) {
                success(imageResults, hybridResults, fileResults, vedioResults, totalResults);
            }
            return;
        }
        
        // 全部成功
        if (success) {
            success(imageResults, hybridResults, fileResults, vedioResults, totalResults);
        }
    }];
}


/**
 上传仅文件到阿里云 (V2 统一入口，推荐使用)
 
 仅上传 fileArr 中的文件(NSURL)，适用于金山交建等纯文件上传场景。
 
 @param request  AliyunOSSFileRequest 上传配置对象（仅使用 fileArr / fileFolder）
 @param progress 批量进度回调 (progress: 总进度 0.0~1.0, completedCount: 已完成文件数（含成功+失败）, totalCount: 总文件数, uploadedBytes: 已上传字节, totalBytes: 总字节)
 @param success  成功回调 (filesArr: 文件URL, totalFileArr: 全部URL)
 @param failure  失败回调
 */
- (void)uploadOnlyFileV2:(AliyunOSSFileRequest *)request
                progress:(AliyunOSSBatchProgressBlock _Nullable)progress
                 success:(void(^_Nullable)(NSArray<NSString *> *filesArr, NSArray<NSString *> *totalFileArr))success
                 failure:(void(^_Nullable)(NSArray<NSString *> *failedURLs, NSArray<NSError *> *errors))failure {
    
    if (!request || !request.fileArr || request.fileArr.count == 0) {
        if (success) success(@[], @[]);
        return;
    }
    
    // 应用 request 级别的配置
    [self _applyRequestConfig:request];
    
    // 构建任务
    NSMutableArray<AliyunOSSUploadTask *> *tasks = [NSMutableArray arrayWithCapacity:request.fileArr.count];
    for (NSUInteger i = 0; i < request.fileArr.count; i++) {
        NSURL *fileUrl = request.fileArr[i];
        NSString *objectKey = [self _getObjectKeyForFileURL:fileUrl rootFolder:request.fileFolder];
        NSString *nameFlag = [request nameFlagForElementAtIndex:i flagArr:request.fileNameFlagArr];
        AliyunOSSUploadTask *task = [AliyunOSSUploadTask taskWithFileURL:fileUrl
                                                               objectKey:objectKey
                                                                fileType:AliyunOSSFileTypeFile
                                                                nameFlag:nameFlag];
        [tasks addObject:task];
    }
    
    [self.uploadEngine uploadTasks:tasks progress:progress completion:^(NSArray<NSString *> *successURLs, NSArray<AliyunOSSUploadTask *> *failedTasks) {
        
        NSMutableArray<NSString *> *fileResults = [NSMutableArray array];
        
        for (AliyunOSSUploadTask *task in tasks) {
            if (task.state == AliyunOSSUploadTaskStateCompleted && task.fileURL) {
                [fileResults addObject:task.fileURL];
            }
        }
        
        if (failedTasks.count > 0) {
            NSMutableArray<NSString *> *failedURLs = [NSMutableArray array];
            NSMutableArray<NSError *> *failedErrors = [NSMutableArray array];
            for (AliyunOSSUploadTask *t in failedTasks) {
                [failedURLs addObject:t.fileURL ?: t.objectKey ?: @"unknown"];
                [failedErrors addObject:t.error ?: [NSError errorWithDomain:@"AliyunOSS" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"上传失败"}]];
            }
            if (failure) failure(failedURLs, failedErrors);
            return;
        }
        
        if (success) success(fileResults, [fileResults copy]);
    }];
}


#pragma mark - 便捷上传：PHAsset / 文件路径
// 这一组是「单文件直传」的便捷封装：不经过 FileRequest，自己拼 objectKey 并立即入队。
// 每个接口都有带 nameFlag 和不带 nameFlag 两个版本，后者等价于 nameFlag:nil（保持旧命名）。

/**
 上传单张相册图片（不带名称标记）。
 @param asset 相册资源
 @param objectKey OSS 存储路径
 @param progressBlock 进度回调，可为 nil
 @param completionBlock 完成回调，可为 nil
 */
- (void)uploadPHAssetImage:(PHAsset *)asset
                 objectKey:(NSString *)objectKey
                  progress:(AliyunOSSUploadTaskProgressBlock)progressBlock
                completion:(AliyunOSSUploadTaskCompletionBlock)completionBlock {
    [self uploadPHAssetImage:asset objectKey:objectKey nameFlag:nil progress:progressBlock completion:completionBlock];
}

/**
 上传单张相册图片，可在文件名末尾追加标记（如 `-ANN`）。
 @param asset 相册资源
 @param objectKey OSS 存储路径（不带标记）
 @param nameFlag 名称标记，nil 表示不标记
 @param progressBlock 进度回调，可为 nil
 @param completionBlock 完成回调，可为 nil
 */
- (void)uploadPHAssetImage:(PHAsset *)asset
                 objectKey:(NSString *)objectKey
                  nameFlag:(NSString *)nameFlag
                  progress:(AliyunOSSUploadTaskProgressBlock)progressBlock
                completion:(AliyunOSSUploadTaskCompletionBlock)completionBlock {
    AliyunOSSUploadTask *task = [AliyunOSSUploadTask taskWithPHAsset:asset
                                                           objectKey:objectKey
                                                            fileType:AliyunOSSFileTypeImage
                                                            nameFlag:nameFlag];
    [self.uploadEngine uploadTask:task progress:progressBlock completion:completionBlock];
}

/**
 上传单个相册视频（不带名称标记）。
 @param asset 相册视频资源
 @param objectKey OSS 存储路径
 @param progressBlock 进度回调，可为 nil
 @param completionBlock 完成回调，可为 nil
 */
- (void)uploadPHAssetVideo:(PHAsset *)asset
                 objectKey:(NSString *)objectKey
                  progress:(AliyunOSSUploadTaskProgressBlock)progressBlock
                completion:(AliyunOSSUploadTaskCompletionBlock)completionBlock {
    [self uploadPHAssetVideo:asset objectKey:objectKey nameFlag:nil progress:progressBlock completion:completionBlock];
}

/**
 上传单个相册视频，可在文件名末尾追加标记。
 @param asset 相册视频资源
 @param objectKey OSS 存储路径（不带标记）
 @param nameFlag 名称标记，nil 表示不标记
 @param progressBlock 进度回调，可为 nil
 @param completionBlock 完成回调，可为 nil
 */
- (void)uploadPHAssetVideo:(PHAsset *)asset
                 objectKey:(NSString *)objectKey
                  nameFlag:(NSString *)nameFlag
                  progress:(AliyunOSSUploadTaskProgressBlock)progressBlock
                completion:(AliyunOSSUploadTaskCompletionBlock)completionBlock {
    AliyunOSSUploadTask *task = [AliyunOSSUploadTask taskWithPHAsset:asset
                                                           objectKey:objectKey
                                                            fileType:AliyunOSSFileTypeVideo
                                                            nameFlag:nameFlag];
    [self.uploadEngine uploadTask:task progress:progressBlock completion:completionBlock];
}

/**
 按本地路径上传单个文件（不带名称标记）。
 @param filePath 本地文件绝对路径
 @param objectKey OSS 存储路径
 @param fileType 文件类型
 @param progressBlock 进度回调，可为 nil
 @param completionBlock 完成回调，可为 nil
 */
- (void)uploadFilePath:(NSString *)filePath
             objectKey:(NSString *)objectKey
              fileType:(AliyunOSSFileType)fileType
              progress:(AliyunOSSUploadTaskProgressBlock)progressBlock
            completion:(AliyunOSSUploadTaskCompletionBlock)completionBlock {
    [self uploadFilePath:filePath objectKey:objectKey fileType:fileType nameFlag:nil progress:progressBlock completion:completionBlock];
}

/**
 按本地路径上传单个文件，可在文件名末尾追加标记。
 @param filePath 本地文件绝对路径
 @param objectKey OSS 存储路径（不带标记）
 @param fileType 文件类型
 @param nameFlag 名称标记，nil 表示不标记
 @param progressBlock 进度回调，可为 nil
 @param completionBlock 完成回调，可为 nil
 */
- (void)uploadFilePath:(NSString *)filePath
             objectKey:(NSString *)objectKey
              fileType:(AliyunOSSFileType)fileType
              nameFlag:(NSString *)nameFlag
              progress:(AliyunOSSUploadTaskProgressBlock)progressBlock
            completion:(AliyunOSSUploadTaskCompletionBlock)completionBlock {
    NSURL *fileURL = [NSURL fileURLWithPath:filePath];
    AliyunOSSUploadTask *task = [AliyunOSSUploadTask taskWithFileURL:fileURL
                                                           objectKey:objectKey
                                                            fileType:fileType
                                                            nameFlag:nameFlag];
    [self.uploadEngine uploadTask:task progress:progressBlock completion:completionBlock];
}

/**
 批量上传相册资源到同一目录（不带名称标记）。
 @param assets 相册资源数组
 @param folder OSS 目录
 @param progressBlock 批量进度回调，可为 nil
 @param completionBlock 批量完成回调，可为 nil
 */
- (void)uploadPHAssets:(NSArray<PHAsset *> *)assets
                folder:(NSString *)folder
              progress:(AliyunOSSBatchProgressBlock)progressBlock
            completion:(AliyunOSSBatchCompletionBlock)completionBlock {
    [self uploadPHAssets:assets folder:folder nameFlagArr:nil defaultNameFlag:nil progress:progressBlock completion:completionBlock];
}

/**
 批量上传相册资源，并支持逐项名称标记。

 图片与视频会自动识别类型（按 asset.mediaType）：
 - 图片走 `generateImageStorageObjectKey:` 生成 `.jpg` 路径；
 - 视频沿用资源原始扩展名（取不到时用 mp4）。
 标记通过 `AliyunOSSResolveNameFlag` 解析：下标对齐则用逐项标记，
 否则回退 `defaultNameFlag`，数量不足不会错位。

 @param assets 相册资源数组；为空时直接回调空结果
 @param folder OSS 目录
 @param nameFlagArr 逐项标记数组（元素可为 NSString 或 NSNull），可为 nil
 @param defaultNameFlag 兜底标记，可为 nil
 @param progressBlock 批量进度回调，可为 nil
 @param completionBlock 批量完成回调，可为 nil
 */
- (void)uploadPHAssets:(NSArray<PHAsset *> *)assets
                folder:(NSString *)folder
           nameFlagArr:(NSArray<NSString *> *)nameFlagArr
       defaultNameFlag:(NSString *)defaultNameFlag
              progress:(AliyunOSSBatchProgressBlock)progressBlock
            completion:(AliyunOSSBatchCompletionBlock)completionBlock {
    if (!assets || assets.count == 0) {
        if (completionBlock) completionBlock(@[], @[]);
        return;
    }
    
    NSMutableArray<AliyunOSSUploadTask *> *tasks = [NSMutableArray arrayWithCapacity:assets.count];
    for (NSUInteger i = 0; i < assets.count; i++) {
        PHAsset *asset = assets[i];
        // 自动识别类型
        AliyunOSSFileType type = (asset.mediaType == PHAssetMediaTypeVideo) ? AliyunOSSFileTypeVideo : AliyunOSSFileTypeImage;
        
        // 生成 objectKey（不带标记，标记由 Task 工厂拼接）
        NSString *objectKey;
        if (type == AliyunOSSFileTypeImage) {
            objectKey = [self generateImageStorageObjectKey:folder];
        } else {
            // 导出格式固定为 MPEG4（见 Engine 的 _exportVideoFromAsset:），后缀统一用 mp4，
            // 否则会出现「内容 mp4、后缀 mov」的错配
            NSString *ext = @"mp4";
            NSString *fileName = [NSString stringWithFormat:@"%@-%@.%@", AliyunOSSUniqueTimeToken(), _filename, ext];
            objectKey = AliyunOSSObjectKeyByJoining(folder, fileName);
        }
        
        NSString *nameFlag = AliyunOSSResolveNameFlag(nameFlagArr, i, defaultNameFlag);
        AliyunOSSUploadTask *task = [AliyunOSSUploadTask taskWithPHAsset:asset
                                                               objectKey:objectKey
                                                                fileType:type
                                                                nameFlag:nameFlag];
        [tasks addObject:task];
    }
    
    [self.uploadEngine uploadTasks:tasks progress:progressBlock completion:completionBlock];
}


#pragma mark - 单任务 / 批量任务上传

/**
 直接上传一个已构造好的任务（最底层入口，不做任何参数校验与目录推导）。
 @param task 上传任务
 @param progressBlock 进度回调，可为 nil
 @param completionBlock 完成回调，可为 nil
 @note 任务中的 objectKey 必须已经包含全部路径与标记，本方法不会再加工。
 */
- (void)uploadTask:(AliyunOSSUploadTask *)task
          progress:(AliyunOSSUploadTaskProgressBlock _Nullable)progressBlock
        completion:(AliyunOSSUploadTaskCompletionBlock _Nullable)completionBlock {
    [self.uploadEngine uploadTask:task progress:progressBlock completion:completionBlock];
}

/**
 批量上传一组已构造好的任务。
 @param tasks 任务数组
 @param progressBlock 汇总进度回调，可为 nil
 @param completionBlock 全部结束回调（成功 URL 数组、失败任务数组），可为 nil
 */
- (void)uploadTasks:(NSArray<AliyunOSSUploadTask *> *)tasks
           progress:(AliyunOSSBatchProgressBlock _Nullable)progressBlock
         completion:(AliyunOSSBatchCompletionBlock _Nullable)completionBlock {
    [self.uploadEngine uploadTasks:tasks progress:progressBlock completion:completionBlock];
}


#pragma mark - V2 辅助方法

/// 将 request 中的四类内容转换为待上传任务（顺序：混合分组 → 图片 → 文件 → 视频）
/// @param request 上传配置
/// @param tasks 输出：任务数组
/// @param taskMeta 输出：与 tasks 一一对应的元数据（tag / hybridIndex / hybridSubIndex）
/// @note 名称标记在此统一解析：逐项标记优先，缺失时回退 request.defaultNameFlag
- (void)_buildTasksFromRequest:(AliyunOSSFileRequest *)request
                     intoTasks:(NSMutableArray<AliyunOSSUploadTask *> *)tasks
                      taskMeta:(NSMutableArray<NSDictionary *> *)taskMeta {
    // 1. 混合文件
    [self _buildTasksFromHybridArr:request.hybridArr
                   hybridFolderArr:request.hybridFolderArr
                       nameFlagArr:request.hybridNameFlagArr
                   defaultNameFlag:request.defaultNameFlag
                         intoTasks:tasks
                          taskMeta:taskMeta];
    
    // 2. 图片
    for (NSUInteger i = 0; i < request.imageArr.count; i++) {
        id obj = request.imageArr[i];
        NSString *nameFlag = [request nameFlagForElementAtIndex:i flagArr:request.imageNameFlagArr];
        AliyunOSSUploadTask *task = [self _createUploadTaskFromObject:obj
                                                          rootFolder:request.imageFolder
                                                         defaultType:AliyunOSSFileTypeImage
                                                            nameFlag:nameFlag];
        if (task) {
            [tasks addObject:task];
            [taskMeta addObject:@{@"tag": @(AliyunOSSUploadTaskTagImage)}];
        }
    }
    
    // 3. 文件
    for (NSUInteger i = 0; i < request.fileArr.count; i++) {
        NSURL *fileUrl = request.fileArr[i];
        NSString *objectKey = [self _getObjectKeyForFileURL:fileUrl rootFolder:request.fileFolder];
        NSString *nameFlag = [request nameFlagForElementAtIndex:i flagArr:request.fileNameFlagArr];
        AliyunOSSUploadTask *task = [AliyunOSSUploadTask taskWithFileURL:fileUrl
                                                               objectKey:objectKey
                                                                fileType:AliyunOSSFileTypeFile
                                                                nameFlag:nameFlag];
        [tasks addObject:task];
        [taskMeta addObject:@{@"tag": @(AliyunOSSUploadTaskTagFile)}];
    }
    
    // 4. 视频
    for (NSUInteger i = 0; i < request.videoArr.count; i++) {
        NSURL *vedioUrl = request.videoArr[i];
        NSString *objectKey = [self _getObjectKeyForFileURL:vedioUrl rootFolder:request.videoFolder];
        NSString *nameFlag = [request nameFlagForElementAtIndex:i flagArr:request.videoNameFlagArr];
        AliyunOSSUploadTask *task = [AliyunOSSUploadTask taskWithFileURL:vedioUrl
                                                               objectKey:objectKey
                                                                fileType:AliyunOSSFileTypeVideo
                                                                nameFlag:nameFlag];
        [tasks addObject:task];
        [taskMeta addObject:@{@"tag": @(AliyunOSSUploadTaskTagVideo)}];
    }
}

/**
 把 FileRequest 上的批次级配置应用到引擎。

 - `maxConcurrentCount > 0` 才覆盖（0 表示沿用引擎默认值，这也是 Request 的默认）；
 - 去重开关与 PHAsset 图片压缩质量每次都会覆盖。
 @param request 上传配置
 @note 引擎是全局单例，因此这里是「本次批次生效」而非「按请求隔离」，
       并发上传两个配置不同的批次时，后设置的会作用于先前的批次。
 */
- (void)_applyRequestConfig:(AliyunOSSFileRequest *)request {
    if (request.maxConcurrentCount > 0) {
        self.uploadEngine.maxConcurrentCount = request.maxConcurrentCount;
    }
    self.uploadEngine.deduplicationEnabled = request.deduplicationEnabled;
    self.uploadEngine.phAssetImageCompressionQuality = request.imageCompressionQuality;
}

/**
 把混合数组（数组套数组）转换为上传任务，并记录分组信息。

 结构约定：`hybridArr[i]` 是第 i 组，对应目录 `hybridFolderArr[i]`，
 对应标记数组 `nameFlagArr[i]`（同样逐项对应组内元素）。
 - 目录下标越界时回退到第 0 个目录；目录数组为 nil / 空时落到 bucket 根目录（不再崩）；
 - 组内元素类型自动判定：UIImage / PHAsset 视为图片，NSURL 按扩展名判视频，其余按 defaultType；
 - 组内标记数量不足时回退 `defaultNameFlag`，不会错位；
 - 任务上会写入 `hybridGroupIndex`，供上传完成后按组还原 URL。

 @param hybridArr 混合内容（二维数组）
 @param hybridFolderArr 每组对应的目录
 @param nameFlagArr 每组对应的逐项标记（二维数组），可为 nil
 @param defaultNameFlag 兜底标记，可为 nil
 @param tasks 输出：任务数组
 @param taskMeta 输出：与 tasks 一一对应的元数据（tag / hybridIndex / hybridSubIndex）
 */
- (void)_buildTasksFromHybridArr:(NSArray<NSArray *> *)hybridArr
                 hybridFolderArr:(NSArray<NSString *> *)hybridFolderArr
                     nameFlagArr:(NSArray<NSArray *> * _Nullable)nameFlagArr
                 defaultNameFlag:(NSString * _Nullable)defaultNameFlag
                       intoTasks:(NSMutableArray<AliyunOSSUploadTask *> *)tasks
                        taskMeta:(NSMutableArray<NSDictionary *> *)taskMeta {
    for (NSUInteger hIdx = 0; hIdx < hybridArr.count; hIdx++) {
        NSArray *arr = hybridArr[hIdx];
        
        // 目录地址（越界回退第 0 个；数组为空时落到 bucket 根目录）
        NSString *rootFolder = AliyunOSSGroupFolder(hybridFolderArr, hIdx);
        
        // 该组的名称标记（可为空：不标记，保持旧命名）
        NSArray *groupFlags = (hIdx < nameFlagArr.count) ? nameFlagArr[hIdx] : nil;
        
        for (NSUInteger sIdx = 0; sIdx < arr.count; sIdx++) {
            id obj = arr[sIdx];
            
            // 逐张标记：组内数量不足时回退兜底标记，不会错位到别的图片上
            NSString *nameFlag = AliyunOSSResolveNameFlag(groupFlags, sIdx, defaultNameFlag);
            
            // 判断默认类型
            AliyunOSSFileType defaultType = AliyunOSSFileTypeFile;
            if ([obj isKindOfClass:[UIImage class]] || [obj isMemberOfClass:[UIImage class]]) {
                defaultType = AliyunOSSFileTypeImage;
            } else if ([obj isKindOfClass:[PHAsset class]] || [obj isMemberOfClass:[PHAsset class]]) {
                defaultType = AliyunOSSFileTypeImage;
            } else if ([obj isKindOfClass:[NSURL class]] || [obj isMemberOfClass:[NSURL class]]) {
                // hybrid 里混入视频时，按扩展名识别，避免被当成普通文件归类到 filesArr
                defaultType = AliyunOSSIsVideoFileURL((NSURL *)obj) ? AliyunOSSFileTypeVideo : AliyunOSSFileTypeFile;
            }
            
            AliyunOSSUploadTask *task = [self _createUploadTaskFromObject:obj rootFolder:rootFolder defaultType:defaultType nameFlag:nameFlag];
            if (task) {
                task.hybridGroupIndex = (NSInteger)hIdx;
                [tasks addObject:task];
                [taskMeta addObject:@{
                    @"tag": @(AliyunOSSUploadTaskTagHybrid),
                    @"hybridIndex": @(hIdx),
                    @"hybridSubIndex": @(sIdx)
                }];
            }
        }
    }
}

/**
 将 id（UIImage / PHAsset / NSURL）转换为上传任务（不带名称标记）。

 @param obj 待上传对象
 @param rootFolder OSS 目录
 @param defaultType obj 为 NSURL 时使用的文件类型
 @return 构造好的任务；类型不支持时返回 nil
 @note 等价于带 `nameFlag:nil` 的版本，保留给不关心标记的旧调用方。
 */
- (AliyunOSSUploadTask * _Nullable)_createUploadTaskFromObject:(id)obj rootFolder:(NSString *)rootFolder defaultType:(AliyunOSSFileType)defaultType {
    return [self _createUploadTaskFromObject:obj rootFolder:rootFolder defaultType:defaultType nameFlag:nil];
}

/**
 将 id（UIImage / PHAsset / NSURL）转换为上传任务，并支持名称标记。

 - UIImage：以 JPEG(质量 1.0) 编码为 NSData，路径 `.jpg`；
 - PHAsset：图片按 `.jpg`，视频沿用资源原始扩展名（取不到用 mp4）；
 - NSURL：沿用原文件名与扩展名（做百分号解码，避免中文名变乱码）。

 @param obj 待上传对象
 @param rootFolder OSS 目录
 @param defaultType obj 为 NSURL 时使用的文件类型
 @param nameFlag 名称标记，nil 表示不标记
 @return 构造好的任务；类型不支持时返回 nil
 @note 名称标记统一交给 Task 工厂方法拼接（这里传的 objectKey 不带标记），
       避免「生成时拼一次 + 工厂再拼一次」产生 `-ANN-ANN.jpg`。
 */
- (AliyunOSSUploadTask * _Nullable)_createUploadTaskFromObject:(id)obj
                                                    rootFolder:(NSString *)rootFolder
                                                   defaultType:(AliyunOSSFileType)defaultType
                                                      nameFlag:(NSString * _Nullable)nameFlag {
    if ([obj isKindOfClass:[UIImage class]] || [obj isMemberOfClass:[UIImage class]]) {
        @autoreleasepool {
            NSString *objectKey = [self generateImageStorageObjectKey:rootFolder];
            // 宿主注册了水印处理器时，延迟到上传引擎后台队列再嵌入水印并编码，避免阻塞调用线程。
            if ([AliyunOSSConfiguration sharedConfiguration].imageWatermarkHandler != nil) {
                return [AliyunOSSUploadTask taskWithImage:obj
                                                objectKey:objectKey
                                                 fileType:AliyunOSSFileTypeImage
                                                 nameFlag:nameFlag];
            }
            NSData *imageData = UIImageJPEGRepresentation(obj, 1);
            return [AliyunOSSUploadTask taskWithData:imageData
                                          objectKey:objectKey
                                           fileType:AliyunOSSFileTypeImage
                                           nameFlag:nameFlag];
        }
    } else if ([obj isKindOfClass:[PHAsset class]] || [obj isMemberOfClass:[PHAsset class]]) {
        @autoreleasepool {
            PHAsset *asset = (PHAsset *)obj;
            AliyunOSSFileType type = (asset.mediaType == PHAssetMediaTypeVideo) ? AliyunOSSFileTypeVideo : AliyunOSSFileTypeImage;
            
            NSString *objectKey;
            if (type == AliyunOSSFileTypeImage) {
                objectKey = [self generateImageStorageObjectKey:rootFolder];
            } else {
                // 导出格式固定为 MPEG4（见 Engine 的 _exportVideoFromAsset:），后缀统一用 mp4，
                // 否则会出现「内容 mp4、后缀 mov」的错配
                NSString *ext = @"mp4";
                NSString *fileName = [NSString stringWithFormat:@"%@-%@.%@", AliyunOSSUniqueTimeToken(), _filename, ext];
                objectKey = AliyunOSSObjectKeyByJoining(rootFolder, fileName);
            }
            
            return [AliyunOSSUploadTask taskWithPHAsset:asset
                                             objectKey:objectKey
                                              fileType:type
                                              nameFlag:nameFlag];
        }
    } else if ([obj isKindOfClass:[NSURL class]] || [obj isMemberOfClass:[NSURL class]]) {
        @autoreleasepool {
            NSURL *fileURL = (NSURL *)obj;
            NSString *objectKey = [self _getObjectKeyForFileURL:fileURL rootFolder:rootFolder];
            return [AliyunOSSUploadTask taskWithFileURL:fileURL
                                             objectKey:objectKey
                                              fileType:defaultType
                                              nameFlag:nameFlag];
        }
    }
    return nil;
}

/**
 由本地文件 URL 生成 objectKey：`目录/原文件名.扩展名`。

 用 `absoluteString` 而非 `path` 取文件名，是因为 OSS 允许文件名带中文等字符，
 这里做一次 `stringByRemovingPercentEncoding` 还原，避免存储层出现 `%E4%B8%AD...`。
 没有扩展名时不再补一个空的 `.`（旧实现会生成 `noext.` 这种多尾点的名字）。
 @param fileURL 本地文件 URL
 @param rootFolder OSS 目录
 @return 拼好的 objectKey（不含名称标记，标记由 Task 工厂追加）
 @warning 不同目录下的同名文件会互相覆盖（objectKey 完全由文件名决定），
          同一批次里出现重名请换用 `generateImageStorageObjectKey:` 的时间令牌命名。
 */
- (NSString *)_getObjectKeyForFileURL:(NSURL *)fileURL rootFolder:(NSString *)rootFolder {
    // 文件名统一从 fileURL.path 取，不能用 absoluteString（相册视频会带 `#bplist...`，
    // 会把整段 fragment 当成扩展名，拼出带 `#` 的 objectKey —— 上传成功但永远 404）
    return AliyunOSSObjectKeyByJoining(rootFolder, AliyunOSSFileNameFromFileURL(fileURL));
}


#pragma mark - =====================================================
#pragma mark - 旧版接口（已弃用，保留兼容）
#pragma mark - =====================================================

//#pragma clang diagnostic push
//#pragma clang diagnostic ignored "-Wdeprecated-declarations"


#pragma mark - 上传图片到阿里云
/**
 上传文件到阿里云（旧版接口，非 V2）。

 @param request 上传配置
 @param progressBarBlock 总进度回调（按字节加权），会保存为实例属性供内部上报
 @param successBlock 成功回调：imagesArr / hybridArr / filesArr / vediosArr / totalFileArr
 @param error 错误回调
 @warning 已由 `uploadV2:progress:success:failure:` 取代，新代码请勿使用。
          旧接口不支持名称标记、不支持分片与去重统计，且进度回调是单例级别的，
          并发批次会互相覆盖。
 */
- (void)uploadOSSFileRequest:(AliyunOSSFileRequest *)request
                    progressBar:(TotalProgressBlock)progressBarBlock
                     success:(void(^)(NSArray *imagesArr, NSArray *hybridArr, NSArray *filesArr, NSArray *vediosArr, NSArray *totalFileArr))successBlock
                       error:(void(^)(NSError *error))error {
    
    _progressBarBlock = progressBarBlock;
    
    [self uploadOSSFileRequest:request progress:nil success:successBlock error:error];
    
}

/**
 上传文件到阿里云 (通用）
 
 @param request AliyunOSSFileRequest 上传文件对象
 @param progressBlock 进度block
 @param successBlock 成功回调。imagesArr图片地址、hybridArr 针对特殊的上传对象 数组包含数组、filesArr 文件地址、vediosArr视频地址、 totalFileArr 所有文件地址数组
 @param error 错误回调
 
 @discussion successBlock 成功回调。imagesArr图片地址、hybridArr 针对特殊的上传对象 数组包含数组、filesArr 文件地址、vediosArr视频地址、 totalFileArr 所有文件地址数组
 */
- (void)uploadOSSFileRequest:(AliyunOSSFileRequest *)request progress:(void(^)(void))progressBlock success:(void(^)(NSArray *imagesArr, NSArray *hybridArr, NSArray *filesArr, NSArray *vediosArr, NSArray *totalFileArr))successBlock error:(void(^)(NSError *error))error {
    
    if (progressBlock) {
        progressBlock();
    }
    // 创建信号量
   __weak __typeof(self) weakSelf = self;
    [self dispatchProcess:^(dispatch_queue_t queue, dispatch_group_t group, dispatch_semaphore_t semaphore) {
        dispatch_group_async(group, queue, ^{
            // 上传文件
            __strong typeof(weakSelf) strongSelf = weakSelf;
            //[strongSelf dealWithImagesArr:request.imageArr photoFolder:request.imageFolder photoArr:request.photoArr photoFolderArr:request.photoFolderArr fileArr:request.fileArr fileFolder:request.fileFolder videoArr:request.videoArr videoFolder:request.videoFolder semaphore:semaphore];
            [strongSelf dealWithAliyunOSSFileRequest:request semaphore:semaphore];
        });
    } wait:^(dispatch_semaphore_t semaphore) {
        // 信号量等待
        
        NSInteger totalCount = request.imageArr.count  + request.fileArr.count + request.videoArr.count;
        for (NSArray *arr in request.hybridArr) {
            totalCount += arr.count;
        }
        
        [weakSelf semaphoreWaitWithCount:totalCount semaphore:semaphore];
    
    } finish:^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf.uploadTotalArr.count == strongSelf.fileNumber) {
            AliyunOSSLog(@"上传文件成功！");
            if (successBlock) {
                successBlock(strongSelf.uploadImageArr, strongSelf.uploadHybridArr, strongSelf.uploadFilesArr, strongSelf.uploadVideoArr, strongSelf.uploadTotalArr);
            }
            
        }else{
            AliyunOSSLog(@"上传文件失败，请重新操作！");
            // [HUDTools showText:@"上传文件失败，请重新操作！"];
            if (strongSelf.errorKeyArr.count != 0) {
                error(strongSelf.error);
            }
        }
    }];
}


#pragma mark - 上传文件到阿里云 金山交建(通用）

/**
 上传文件到阿里云 金山交建（旧版接口，仅文件）。

 @param request 上传配置（只用 fileArr / fileFolder）
 @param progressBarBlock 总进度回调
 @param successBlock 成功回调：filesArr / totalFileArr
 @param error 错误回调
 @warning 已由 `uploadOnlyFileV2:progress:success:failure:` 取代。
 */
- (void)uploadOSSOnlyFileRequest:(AliyunOSSFileRequest *)request
                     progressBar:(TotalProgressBlock _Nullable)progressBarBlock
                         success:(void(^)(NSArray *filesArr, NSArray *totalFileArr))successBlock
                           error:(void(^)(NSError *error))error {
    _progressBarBlock = progressBarBlock;
    [self uploadOSSOnlyFileRequest:request progress:nil success:successBlock error:error];
}


/**
 上传文件到阿里云（旧版接口，仅文件，带进度回调）。

 走旧流程：`dispatchProcess:` 建并发队列 + dispatch_group + 信号量，
 内部调用 `dealWithAliyunOSSFileRequest:`，用实例上的计数数组判断是否全部完成。

 @param request 上传配置（只用 fileArr / fileFolder）
 @param progressBlock 开始前的无参进度回调（仅通知「开始」，不带进度值）
 @param successBlock 成功回调：filesArr / totalFileArr
 @param error 错误回调
 @warning 已由 `uploadOnlyFileV2:progress:success:failure:` 取代。
          旧流程依赖实例状态（uploadTotalArr / fileNumber / errorKeyArr），
          同一 Manager 上并发两个批次会互相污染计数。
 */
- (void)uploadOSSOnlyFileRequest:(AliyunOSSFileRequest *)request
                    progress:(void(^)(void))progressBlock
                     success:(void(^)(NSArray *filesArr, NSArray *totalFileArr))successBlock
                           error:(void(^)(NSError *error))error{
    
    if (progressBlock) {
        progressBlock();
    }
    // 创建信号量
   __weak __typeof(self) weakSelf = self;
    [self dispatchProcess:^(dispatch_queue_t queue, dispatch_group_t group, dispatch_semaphore_t semaphore) {
        dispatch_group_async(group, queue, ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            // 上传文件
            //[strongSelf dealWithFileArr:request.fileArr fileFolder:request.fileFolder semaphore:semaphore];
            [strongSelf dealWithAliyunOSSFileRequest:request semaphore:semaphore];
        });
    } wait:^(dispatch_semaphore_t semaphore) {
        // 信号量等待
        [weakSelf semaphoreWaitWithCount:request.fileArr.count semaphore:semaphore];
        
    } finish:^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf.uploadTotalArr.count == strongSelf.fileNumber) {
            if (successBlock) {
                successBlock(strongSelf.uploadFilesArr, strongSelf.uploadTotalArr);
            }
            
        }else{
            // [HUDTools showText:@"上传文件失败，请重新操作！"];
            if (strongSelf.errorKeyArr.count != 0) {
                error(strongSelf.error);
            }
        }
    }];
}


#pragma mark - 旧版 V2 兼容接口（已弃用）

/**
 兼容旧调用签名的薄封装：内部直接转发到 `uploadV2:progress:success:failure:`。

 唯一差异是错误模型：新接口的 failure 给的是「失败 URL 数组 + 错误数组」，
 旧接口只接受单个 NSError，因此这里取第一个错误回调。
 失败 URL 与部分成功 URL 信息在这条路径上会被丢弃。
 @warning 新代码请直接使用 `uploadV2:`。
 */
- (void)uploadOSSFileRequestV2:(AliyunOSSFileRequest *)request
                      progress:(AliyunOSSBatchProgressBlock _Nullable)progressBlock
                       success:(void(^)(NSArray *imagesArr, NSArray *hybridArr, NSArray *filesArr, NSArray *vediosArr, NSArray *totalFileArr))successBlock
                         error:(void(^)(NSError *error))error {
    // 转发到新 V2 接口
    [self uploadV2:request progress:progressBlock
          success:successBlock
          failure:^(NSArray<NSString *> *failedURLs, NSArray<NSError *> *errors, NSArray<NSString *> *partialSuccessURLs) {
        if (error && errors.count > 0) {
            error(errors.firstObject);
        }
    }];
}


//#pragma clang diagnostic pop


#pragma mark - 数据处理过程（旧版兼容）

/**
 旧版流程的总调度：重置计数后按「混合 → 图片 → 文件 → 视频」顺序发起上传。

 四类上传都是异步的，完成情况靠 `putDataWithImageData:` 里的信号量计数汇总，
 由 `semaphoreWaitWithCount:` 统一等待。

 @param request 上传配置
 @param semaphore 旧流程使用的信号量
 @warning 依赖实例上的累计数组（uploadTotalArr / uploadImageArr 等），
          因此同一 Manager 不能并行处理两个批次；新代码请用 `uploadV2:`。
 */
- (void)dealWithAliyunOSSFileRequest:(AliyunOSSFileRequest *)request semaphore:(dispatch_semaphore_t)semaphore{
    /// 重置所有数据
    [self resetAllValuesForRequest:request];

    // 上传混合文件
    [self uploadHybrid:request.hybridArr
       hybridFolderArr:request.hybridFolderArr
           nameFlagArr:request.hybridNameFlagArr
       defaultNameFlag:request.defaultNameFlag
             semaphore:semaphore];
    
    // 上传图片
    [self uploadImage:request.imageArr
          imageFolder:request.imageFolder
          nameFlagArr:request.imageNameFlagArr
      defaultNameFlag:request.defaultNameFlag
            semaphore:semaphore];

    // 上传文件
    [self uploadFile:request.fileArr
          fileFolder:request.fileFolder
          nameFlagArr:request.fileNameFlagArr
      defaultNameFlag:request.defaultNameFlag
           semaphore:semaphore];

    // 上传视频
    [self uploadVedio:request.videoArr
          videoFolder:request.videoFolder
          nameFlagArr:request.videoNameFlagArr
      defaultNameFlag:request.defaultNameFlag
            semaphore:semaphore];
}


#pragma mark - 图片上传前的批量处理（存储文件URL，文件判重处理、提交文件到OSS）（旧版兼容）
/**
 上传混合文件

 @param hybridArr  混合数组
 @param hybridFolderArr  混合目录
 @param nameFlagArr  逐组逐项的名称标记（可为 nil）
 @param defaultNameFlag  兜底名称标记（可为 nil）
 @param semaphore  信号量
 */
- (void)uploadHybrid:(NSArray *)hybridArr
     hybridFolderArr:(NSArray *)hybridFolderArr
         nameFlagArr:(NSArray *)nameFlagArr
     defaultNameFlag:(NSString *)defaultNameFlag
           semaphore:(dispatch_semaphore_t)semaphore{
   __weak __typeof(self) weakSelf = self;
    // 上传图片
    int index = 0;
    for (NSArray *arr in hybridArr) {

        // 目录越界回退第 0 个；目录数组为空时落到 bucket 根目录（旧实现会越界崩溃）
        NSString *rootFolder = AliyunOSSGroupFolder(hybridFolderArr, (NSUInteger)index);

        // 该组逐项标记
        NSArray *groupFlags = (index < nameFlagArr.count) ? nameFlagArr[index] : nil;

        NSMutableArray *tempArr = [NSMutableArray arrayWithCapacity:1];
        for (NSUInteger objIndex = 0; objIndex < arr.count; objIndex++) {
            id obj = arr[objIndex];
            NSString *nameFlag = AliyunOSSResolveNameFlag(groupFlags, objIndex, defaultNameFlag);

            if ([obj isMemberOfClass:[UIImage class]]) {
                @autoreleasepool {
                    NSString *objectKey = [self generateImageStorageObjectKey:rootFolder nameFlag:nameFlag];
                    NSString *candidateKey = AliyunOSSObjectKeyByAppendingWatermarkNameFlag(objectKey);
                    NSString *candidateFlag = AliyunOSSNameFlagByAppendingWatermark(nameFlag);
                    BOOL watermarked = NO;
                    UIImage *processedImage = AliyunOSSApplyImageWatermarkWithResult(obj, candidateKey, candidateFlag, &watermarked);
                    NSData *imageData = UIImageJPEGRepresentation(processedImage, 1.0);
                    if (!imageData) {
                        imageData = UIImageJPEGRepresentation(obj, 1.0);
                        watermarked = NO;
                    }
                    if (watermarked) {
                        objectKey = candidateKey;
                    }
                    NSString *url = [self getFileUrl:objectKey];
                    [_uploadImageArr addObject:url];
                    [tempArr addObject:url];
                    AliyunOSSLog(@" 1 UIImage ===  %@", objectKey);
                    [self putDataWithImageData:imageData uploadingFileURL:nil objectKey:objectKey semaphore:semaphore];
                }

            }else if ([obj isMemberOfClass:[PHAsset class]]) {
                @autoreleasepool {
                    [self getAssetFolder:obj block:^(NSURL *filePath, NSData *imageData, UIImage *resultImage) {

                        __strong typeof(weakSelf) strongSelf = weakSelf;
                        BOOL hasWatermark = [AliyunOSSConfiguration sharedConfiguration].imageWatermarkHandler != nil;
                        NSString *objectKey;
                        if (hasWatermark && resultImage) {
                            if (filePath) {
                                objectKey = AliyunOSSObjectKeyByAppendingNameFlag([strongSelf getFilePath:filePath rootFolder:rootFolder], nameFlag);
                                NSString *ext = objectKey.pathExtension.lowercaseString;
                                if (![ext isEqualToString:@"jpg"] && ![ext isEqualToString:@"jpeg"]) {
                                    objectKey = [strongSelf generateImageStorageObjectKey:rootFolder nameFlag:nameFlag];
                                }
                            } else {
                                objectKey = [strongSelf generateImageStorageObjectKey:rootFolder nameFlag:nameFlag];
                            }
                            NSString *candidateKey = AliyunOSSObjectKeyByAppendingWatermarkNameFlag(objectKey);
                            NSString *candidateFlag = AliyunOSSNameFlagByAppendingWatermark(nameFlag);
                            BOOL watermarked = NO;
                            NSData *processedData = [strongSelf legacyWatermarkedJPEGData:resultImage
                                                                                objectKey:candidateKey
                                                                                 nameFlag:candidateFlag
                                                                                 fallback:imageData
                                                                         watermarkApplied:&watermarked];
                            if (watermarked) {
                                objectKey = candidateKey;
                            }
                            NSString *url = [strongSelf getFileUrl:objectKey];
                            [strongSelf.uploadImageArr addObject:url];
                            [tempArr addObject:url];
                            AliyunOSSLog(@" 2 PHAsset(水印) ===  %@", objectKey);
                            [strongSelf putDataWithImageData:processedData uploadingFileURL:nil objectKey:objectKey semaphore:semaphore];
                        } else if (!filePath) {
                            objectKey = [strongSelf generateImageStorageObjectKey:rootFolder nameFlag:nameFlag];
                            
                            NSString *url = [strongSelf getFileUrl:objectKey];
                            [strongSelf.uploadImageArr addObject:url];
                            [tempArr addObject:url];
                            AliyunOSSLog(@" 2 PHAsset ===  %@", objectKey);
                            [strongSelf putDataWithImageData:imageData uploadingFileURL:nil objectKey:objectKey semaphore:semaphore];

                        }else{
                            objectKey = AliyunOSSObjectKeyByAppendingNameFlag([strongSelf getFilePath:filePath rootFolder:rootFolder], nameFlag);
                            NSString *url = [strongSelf getFileUrl:objectKey];
                            [strongSelf.uploadImageArr addObject:url];
                            [tempArr addObject:url];

                            // AliyunOSSLog(@"%@", objectKey);
                            [strongSelf putDataWithImageData:nil uploadingFileURL:filePath objectKey:objectKey semaphore:semaphore];

                        }
                    }];
                }
            }else if ([obj isMemberOfClass:[NSURL class]]) {
                @autoreleasepool {
                    NSString *objectKey = AliyunOSSObjectKeyByAppendingNameFlag([self getFilePath:obj rootFolder:rootFolder], nameFlag);
                    NSString *url = [self getFileUrl:objectKey];
                    [self.uploadFilesArr addObject:url];
                    [tempArr addObject:url];
                    AliyunOSSLog(@" 3  ===  %@", objectKey);
                    [self putDataWithImageData:nil uploadingFileURL:obj objectKey:objectKey semaphore:semaphore];
                }
            }
        }
        [_uploadHybridArr addObject:tempArr];
        index++;
    }
}



/**
 上传图片

 @param imageArr  图片数组
 @param imageFolder  图片目录
 @param nameFlagArr  逐项名称标记（可为 nil）
 @param defaultNameFlag  兜底名称标记（可为 nil）
 @param semaphore  信号量
 */
- (void)uploadImage:(NSArray *)imageArr
        imageFolder:(NSString *)imageFolder
        nameFlagArr:(NSArray *)nameFlagArr
    defaultNameFlag:(NSString *)defaultNameFlag
          semaphore:(dispatch_semaphore_t)semaphore{
   __weak __typeof(self) weakSelf = self;

    for (NSUInteger objIndex = 0; objIndex < imageArr.count; objIndex++) {
        id obj = imageArr[objIndex];
        NSString *nameFlag = AliyunOSSResolveNameFlag(nameFlagArr, objIndex, defaultNameFlag);
        if ([obj isMemberOfClass:[UIImage class]]) {
            @autoreleasepool {
                NSString *objectKey = [self generateImageStorageObjectKey:imageFolder nameFlag:nameFlag];
                NSString *candidateKey = AliyunOSSObjectKeyByAppendingWatermarkNameFlag(objectKey);
                NSString *candidateFlag = AliyunOSSNameFlagByAppendingWatermark(nameFlag);
                BOOL watermarked = NO;
                UIImage *processedImage = AliyunOSSApplyImageWatermarkWithResult(obj, candidateKey, candidateFlag, &watermarked);
                NSData *imageData = UIImageJPEGRepresentation(processedImage, 1.0);
                if (!imageData) {
                    imageData = UIImageJPEGRepresentation(obj, 1.0);
                    watermarked = NO;
                }
                if (watermarked) {
                    objectKey = candidateKey;
                }
                [_uploadImageArr addObject:[self getFileUrl:objectKey]];
                AliyunOSSLog(@" 1 UIImage ===  %@", objectKey);
                [self putDataWithImageData:imageData uploadingFileURL:nil objectKey:objectKey semaphore:semaphore];
            }

        }else if ([obj isMemberOfClass:[PHAsset class]]) {
            @autoreleasepool {
                [self getAssetFolder:obj block:^(NSURL *filePath, NSData *imageData, UIImage *resultImage) {
                    __strong typeof(weakSelf) strongSelf = weakSelf;
                    BOOL hasWatermark = [AliyunOSSConfiguration sharedConfiguration].imageWatermarkHandler != nil;
                    NSString *objectKey;
                    if (hasWatermark && resultImage) {
                        if (filePath) {
                            objectKey = AliyunOSSObjectKeyByAppendingNameFlag([strongSelf getFilePath:filePath rootFolder:imageFolder], nameFlag);
                            NSString *ext = objectKey.pathExtension.lowercaseString;
                            if (![ext isEqualToString:@"jpg"] && ![ext isEqualToString:@"jpeg"]) {
                                objectKey = [strongSelf generateImageStorageObjectKey:imageFolder nameFlag:nameFlag];
                            }
                        } else {
                            objectKey = [strongSelf generateImageStorageObjectKey:imageFolder nameFlag:nameFlag];
                        }
                        NSString *candidateKey = AliyunOSSObjectKeyByAppendingWatermarkNameFlag(objectKey);
                        NSString *candidateFlag = AliyunOSSNameFlagByAppendingWatermark(nameFlag);
                        BOOL watermarked = NO;
                        NSData *processedData = [strongSelf legacyWatermarkedJPEGData:resultImage
                                                                            objectKey:candidateKey
                                                                             nameFlag:candidateFlag
                                                                             fallback:imageData
                                                                     watermarkApplied:&watermarked];
                        if (watermarked) {
                            objectKey = candidateKey;
                        }
                        [strongSelf.uploadImageArr addObject:[strongSelf getFileUrl:objectKey]];
                        AliyunOSSLog(@" 2 PHAsset(水印) ===  %@", objectKey);
                        [strongSelf putDataWithImageData:processedData uploadingFileURL:nil objectKey:objectKey semaphore:semaphore];
                    } else if (!filePath) {
                        objectKey = [strongSelf generateImageStorageObjectKey:imageFolder nameFlag:nameFlag];
                        
                        [strongSelf.uploadImageArr addObject:[strongSelf getFileUrl:objectKey]];
                        AliyunOSSLog(@" 2 PHAsset ===  %@", objectKey);
                        [strongSelf putDataWithImageData:imageData uploadingFileURL:nil objectKey:objectKey semaphore:semaphore];

                    }else{
                        objectKey = AliyunOSSObjectKeyByAppendingNameFlag([strongSelf getFilePath:filePath rootFolder:imageFolder], nameFlag);
                        [strongSelf.uploadImageArr addObject:[strongSelf getFileUrl:objectKey]];
                        AliyunOSSLog(@" 2 PHAsset ===  %@", objectKey);
                        [strongSelf putDataWithImageData:nil uploadingFileURL:filePath objectKey:objectKey semaphore:semaphore];
                    }

                }];
            }
        }else if ([obj isMemberOfClass:[NSURL class]]) {
            @autoreleasepool {
                NSString *objectKey = AliyunOSSObjectKeyByAppendingNameFlag([self getFilePath:obj rootFolder:imageFolder], nameFlag);
                [self.uploadImageArr addObject:[self getFileUrl:objectKey]];
                AliyunOSSLog(@" 3 NSURL  ===  %@", objectKey);
                [self putDataWithImageData:nil uploadingFileURL:obj objectKey:objectKey semaphore:semaphore];
            }
        }
    }
}



/**
 上传文件

 @param fileArr  文件数组
 @param fileFolder  文件目录
 @param nameFlagArr  逐项名称标记（可为 nil）
 @param defaultNameFlag  兜底名称标记（可为 nil）
 @param semaphore  信号量
 */
- (void)uploadFile:(NSArray<NSURL *> *)fileArr
        fileFolder:(NSString *)fileFolder
        nameFlagArr:(NSArray *)nameFlagArr
    defaultNameFlag:(NSString *)defaultNameFlag
         semaphore:(dispatch_semaphore_t)semaphore{
    for (NSUInteger i = 0; i < fileArr.count; i++) {
        NSURL *fileUrl = fileArr[i];
        @autoreleasepool {
            NSString *nameFlag = AliyunOSSResolveNameFlag(nameFlagArr, i, defaultNameFlag);
            NSString *objectKey = AliyunOSSObjectKeyByAppendingNameFlag([self getFilePath:fileUrl rootFolder:fileFolder], nameFlag);
           // NSString *objectKey = [self getFilePathWithFileUrl:fileUrl rootFolder:fileFolder type:AliyunOSSFileTypeOther];
            [_uploadFilesArr addObject:[self getFileUrl:objectKey]];
            [self putDataWithImageData:nil uploadingFileURL:fileUrl objectKey:objectKey semaphore:semaphore];
        }
    }
}


/**
 上传视频文件

 @param videoArr  视频文件数组
 @param videoFolder  视频文件目录
 @param nameFlagArr  逐项名称标记（可为 nil）
 @param defaultNameFlag  兜底名称标记（可为 nil）
 @param semaphore  信号量
 */
- (void)uploadVedio:(NSArray<NSURL *> *)videoArr
        videoFolder:(NSString *)videoFolder
        nameFlagArr:(NSArray *)nameFlagArr
    defaultNameFlag:(NSString *)defaultNameFlag
          semaphore:(dispatch_semaphore_t)semaphore{
    for (NSUInteger i = 0; i < videoArr.count; i++) {
        NSURL *vedioUrl = videoArr[i];
        @autoreleasepool {
            NSString *nameFlag = AliyunOSSResolveNameFlag(nameFlagArr, i, defaultNameFlag);
            NSString *objectKey = AliyunOSSObjectKeyByAppendingNameFlag([self getFilePath:vedioUrl rootFolder:videoFolder], nameFlag);
           // NSString *objectKey = [self getFilePathWithFileUrl:vedioUrl rootFolder:videoFolder type:AliyunOSSFileTypeOther];
            [_uploadVideoArr addObject:[self getFileUrl:objectKey]];
            [self putDataWithImageData:nil uploadingFileURL:vedioUrl objectKey:objectKey semaphore:semaphore];
        }
    }
}


#pragma mark - oss 上传方法（旧版兼容）
/**
 旧版单文件上传：一次 putObject，并用信号量 + 累计数组汇报结果。

 @param data 文件二进制数据（与 uploadingFileURL 二选一）
 @param uploadingFileURL 文件原始地址
 @param objectKey 文件路径（已含目录与标记）
 @param semaphore 完成一个文件后 signal，由 semaphoreWaitWithCount: 统一等待
 @note 对象统一打标签 `never_expires=true`，否则桶策略会在五年后自动清理。
 @warning 本方法在 `putTask continueWithBlock:` 里通过 `self getFileUrl:`
          （用的是 self 而非 strongSelf）取 URL，属于旧代码的小疏漏：
          若 Manager 已被释放会得到 nil，请勿在新代码中照搬这个写法。
          新链路请使用 `uploadV2:`（引擎实现，回调派发到主线程且不依赖实例状态）。
 */
- (void)putDataWithImageData:(NSData *)data uploadingFileURL:(NSURL *)uploadingFileURL objectKey:(NSString *)objectKey semaphore:(dispatch_semaphore_t)semaphore{
    @autoreleasepool {
        OSSPutObjectRequest * put = [OSSPutObjectRequest new];
        // 配置必填字段，其中bucketName为存储空间名称；objectKey等同于objectName，
        // 表示将文件上传到OSS时需要指定包含文件后缀在内的完整路径，例如abc/efg/123.jpg。
        put.bucketName = [AliyunOSSConfiguration sharedConfiguration].privateBucketName ?: @"";
       // AliyunOSSLog(@"%@", objectKey);
        put.objectKey = objectKey;
        if (data) {
            put.uploadingData = data; // 直接上传NSData
        }else{
            put.uploadingFileURL = uploadingFileURL;//[NSURL fileURLWithPath:@"<filepath>"];
        }
        
        /**
         除非设置标签never_expires=true，否则五年后自动删除。
         第二种标签是设定有效期：expiration_days=180，后面的天数可以修改，配置相应的规则，到该天数后自动删除。
         */
        // 设置对象标签信息，例如标签的key为owner，value为John。
        NSDictionary *tagging = @{@"never_expires": @"true"};
        __weak __typeof(self) weakSelf = self;
        put.objectMeta = @{@"x-oss-tagging": [OSSUtil populateQueryStringFromParameter:tagging]};

        
        // 配置可选字段。
        put.uploadProgress = ^(int64_t bytesSent, int64_t totalByteSent, int64_t totalBytesExpectedToSend) {
            // 指定当前上传长度、当前已经上传总长度、待上传的总长度。
            AliyunOSSLog(@"%lld, %lld, %lld", bytesSent, totalByteSent, totalBytesExpectedToSend);
            if (![weakSelf.fileSizeDict.allKeys containsObject:objectKey]) {
                weakSelf.fileSizeDict[objectKey] = @(totalBytesExpectedToSend);
            }
            
            float progress = (float)totalByteSent / totalBytesExpectedToSend;
            weakSelf.fileProgressDict[objectKey] = @(progress);
            [weakSelf _updateTotalProgress];
            
        };
        
        OSSTask *putTask = [[OSSManager sharedManager].defaultClient putObject:put];
      
        [putTask continueWithBlock:^id(OSSTask *task) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            NSString *fileUrl = [self getFileUrl:objectKey];
            if (!task.error) {
                AliyunOSSLog(@"upload object success! \n\
                         \n************************************************************\n%@\
                         \n************************************************************\n", fileUrl);
                [strongSelf.uploadTotalArr addObject:fileUrl];
                // 重新上传成功，移除报错的文件
                if ([strongSelf.errorKeyArr containsObject:fileUrl]) {
                    [strongSelf.errorKeyArr removeObject:fileUrl];
                }
            } else {
                AliyunOSSLog(@"upload object failed, error: %@" , task.error);
                strongSelf.error = task.error;
                [strongSelf.errorKeyArr addObject:fileUrl];
            }
            dispatch_semaphore_signal(semaphore);
            return nil;
        }];
        // waitUntilFinished会阻塞当前线程，但是不会阻塞上传任务进程。
        // [putTask waitUntilFinished];
        // [put cancel];
    }
}


#pragma mark - oss 文件去重（旧版兼容）
/**
 取文件路径，并在「同名已存在」时自动追加 `_1`、`_2`… 去重。

 从 `fileUrl` 解析出文件名与扩展名，拼成 `目录/文件名.扩展名` 后，
 循环调用 `doesObjectExistInBucket:` 检查是否已存在，最多尝试 120 次。

 @param fileUrl 上传文件 URL
 @param rootFolder 主目录
 @return 可用的 objectKey（不含名称标记，标记由调用方追加）
 @warning 循环里是**同步网络请求**，最坏情况（同名文件极多）会在调用线程上
          串行发出上百次 HEAD 请求，可能造成明显卡顿；且方法本身不保证
          并发安全（两个线程同时查同一个名字会拿到相同结果）。
          新代码建议用时间戳命名（`generateImageStorageObjectKey:`）绕开查重。
 */
- (NSString *)getFilePath:(NSURL *)fileUrl rootFolder:(NSString *)rootFolder{
    // 文件名统一从 path 取（原因见 AliyunOSSFileNameFromFileURL），
    // 再拆成「主名 + 后缀」，后面查重时才能拼出 `name_2.jpg`
    NSString *fileName = AliyunOSSFileNameFromFileURL(fileUrl);
    NSString *suffix = fileName.pathExtension;
    if (suffix.length > 0) {
        fileName = [fileName stringByDeletingPathExtension];
    }
    // 无扩展名时不要补一个空的后缀（旧实现会生成 `noext.`）
    NSString *suffixPart = suffix.length > 0 ? [@"." stringByAppendingString:suffix] : @"";
    NSString *objectKey = AliyunOSSObjectKeyByJoining(rootFolder,
                                                     [NSString stringWithFormat:@"%@%@", fileName, suffixPart]);

    NSError * error = nil;
    for (int i = 1; i < 120; i++) {
        if (i == 1) {
            objectKey = AliyunOSSObjectKeyByJoining(rootFolder,
                                                   [NSString stringWithFormat:@"%@%@", fileName, suffixPart]);
        }else{
            objectKey = AliyunOSSObjectKeyByJoining(rootFolder,
                                                   [NSString stringWithFormat:@"%@_%d%@", fileName, i, suffixPart]);
        }
        
        NSString *bucketName = [AliyunOSSConfiguration sharedConfiguration].privateBucketName ?: @"";
        BOOL isExist = [[OSSManager sharedManager].defaultClient doesObjectExistInBucket:bucketName objectKey:objectKey error:&error];
        
        if (!error) {
            if(isExist) {
                AliyunOSSLog(@"======================================\n %@ File exists. \n======================================" , objectKey);
            } else {
                AliyunOSSLog(@"======================================\n %@ File not exists.\n======================================" , objectKey);
                break;
            }
        } else {
            AliyunOSSLog(@"Error!");
        }
    }
    return objectKey;
}



#pragma mark - 更新总进度（旧版兼容）
/**
 重算旧版总进度并回调。

 按 `fileProgressDict` / `fileSizeDict` 里记录的每个文件字节数加权求和，
 再把结果派发到主线程交给 `progressBarBlock`（已完成数 = 总数 - 错误数）。

 @note 两个字典由 `putDataWithImageData:` 的进度回调写入，key 为文件 URL；
       多线程写入依赖 NSMutableDictionary 本身的原子性，并非严格线程安全，
       这也是旧流程必须串行使用的原因之一。
 */
- (void)_updateTotalProgress {
    __block int64_t totalSent = 0;
    __block int64_t totalExpected = 0;
    
    [self.fileProgressDict enumerateKeysAndObjectsUsingBlock:^(NSString *url, NSNumber *progress, BOOL *stop) {
        int64_t fileSize = [self.fileSizeDict[url] longLongValue];
        totalSent += (int64_t)(progress.floatValue * fileSize);
        totalExpected += fileSize;
    }];
    
    float totalProgress = totalExpected > 0 ? (float)totalSent / totalExpected : 0;
    
    if (self.progressBarBlock) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self.progressBarBlock(totalProgress, self.fileNumber - self.errorKeyArr.count, self.fileNumber);
        });
    }
}




#pragma mark - private Method

/**
 进程内一次性初始化（由 sharedManager 调用）。

 做两件事：
 1. 创建旧流程用的累计容器（总数/图片/文件/视频/混合/错误）与进度字典；
 2. 取上传引擎单例，并生成 `_filename` 前缀。

 `_filename` 会拼进每个文件名，用于区分来源设备与版本，格式：
 - iOS：`iPhoneOS17.2V7.1.6(123)-<设备标识>`
 - Mac Catalyst：`MacCatalyst17.2V7.1.6(123)-<设备标识>`
 设备标识由 identifierForVendor 经 MAC 生成器哈希后去掉分隔符得到。
 @note 只在单例首次创建时执行一次，不对外暴露。
 */
- (void)initialize {
    _uploadTotalArr = [NSMutableArray arrayWithCapacity:1];
    _uploadImageArr = [NSMutableArray arrayWithCapacity:1];
    _uploadFilesArr = [NSMutableArray arrayWithCapacity:1];
    _uploadVideoArr = [NSMutableArray arrayWithCapacity:1];
    _uploadHybridArr = [NSMutableArray arrayWithCapacity:1];
    _errorKeyArr = [NSMutableArray arrayWithCapacity:1];

    _fileProgressDict = [NSMutableDictionary dictionaryWithCapacity:0];
    _fileSizeDict = [NSMutableDictionary dictionaryWithCapacity:0];
    
    // 初始化上传引擎
    _uploadEngine = [AliyunOSSUploadEngine sharedEngine];
    
    // 获取系统版本号
   NSString *systemVersion = [[UIDevice currentDevice] systemVersion];
    AliyunOSSLog(@"系统版本: %@", systemVersion);
    
    // 获取系统名称
    NSString *systemName = [[UIDevice currentDevice] systemName];
    AliyunOSSLog(@"系统名称: %@", systemName);
    
    // 获取应用版本号与构建号（宿主通过 AliyunOSSConfiguration 注入，组件不直接读取宿主 Bundle）
    AliyunOSSConfiguration *config = [AliyunOSSConfiguration sharedConfiguration];
    NSString *appVersion = config.appVersion ?: @"";
    NSString *buildNumber = config.appBuildNumber ?: @"";
    AliyunOSSLog(@"应用版本: %@", appVersion);
    AliyunOSSLog(@"构建号: %@", buildNumber);
    
    
    // 设备标识符
    NSUUID *uuid = [[UIDevice currentDevice] identifierForVendor];
//    uuidFV = [uuidFV stringByReplacingOccurrencesOfString:@"-" withString:@""];
    AliyunOSSLog(@"UUID: %@ %@", uuid, uuid.UUIDString);
   NSString *uuidFV = [MACAddressGenerator generateMACWithOUI:@"" uuid:uuid];
    uuidFV = [uuidFV stringByReplacingOccurrencesOfString:@":" withString:@""];
//    uuidFV = [self substring:uuidFV];
    AliyunOSSLog(@"UUID2: %@", uuidFV);
    
    
    if (@available(iOS 13.0, *)) {
        // 判断是不是 Mac Catalyst 环境
        if ([NSProcessInfo processInfo].isMacCatalystApp) {
            _filename = [NSString stringWithFormat:@"MacCatalyst%@V%@(%@)-%@", systemVersion, appVersion, buildNumber, uuidFV];
        }else{
            //middleHalf = [NSString stringWithFormat:@"iPhone%@", middleHalf];
            _filename = [NSString stringWithFormat:@"%@%@V%@(%@)-%@", systemName, systemVersion, appVersion, buildNumber, uuidFV];
        }
    }
}


/**
 重置旧流程的累计状态，准备开始新一轮上传。

 先按 request 统计总文件数（图片 + 混合各组成员 + 文件 + 视频），
 再清空所有累计数组、进度字典与错误列表。
 @param request 本次上传配置
 @warning 这是实例级共享状态，同一 Manager 上并发两个批次会互相清空对方的计数，
          因此旧接口必须串行调用；新链路（uploadV2）已不再使用这些字段。
 */
- (void)resetAllValuesForRequest:(AliyunOSSFileRequest *)request {
    // 有图片
    _fileNumber = request.imageArr.count;
    
    for (NSArray *arr in request.hybridArr) {
        _fileNumber += arr.count;
    }
    
    // 有文件
    if (request.fileArr.count > 0) {
        _fileNumber += request.fileArr.count;
    }
    // 有视频
    if (request.videoArr.count > 0) {
        _fileNumber += request.videoArr.count;
    }
    [_uploadTotalArr removeAllObjects];

    [_uploadImageArr removeAllObjects];
    [_uploadFilesArr removeAllObjects];
    [_uploadVideoArr removeAllObjects];
    [_uploadHybridArr removeAllObjects];
    
    // 移除进度相关数据
    [_fileProgressDict removeAllObjects];
    [_fileSizeDict removeAllObjects];

    [_errorKeyArr removeAllObjects];

    _error = nil;
}


/**
 等待 count 个上传完成的信号。

 每个文件上传结束都会 signal 一次，这里按文件总数逐个 wait，
 保证「全部完成」后再回调业务层；单次等待上限 50s，超时会打日志并自行 signal
 一次（避免整个流程永久卡死）。

 @param count 需要等待的信号数量，即本次上传的文件总数
 @param semaphore 信号量
 @warning 逐次等待是串行循环，正常路径下总耗时为「最慢那批文件」的时长；
          超时兜底会让流程继续往下走，但此时可能有文件尚未传完，
          业务侧收到的成功数组可能不完整。
 */
- (void)semaphoreWaitWithCount:(NSInteger)count semaphore:(dispatch_semaphore_t)semaphore {
    for (int i = 0; i < count; i++) {
        // 可扩展 dispatch_semaphore_wait添加超时逻辑，避免死锁：
        dispatch_time_t timeout = dispatch_time(DISPATCH_TIME_NOW, 50 * NSEC_PER_SEC);
        if (dispatch_semaphore_wait(semaphore, timeout) != 0) {
            AliyunOSSLog(@"等待超时，可能发生死锁");
            dispatch_semaphore_signal(semaphore);
        }
        //dispatch_semaphore_wait(semaphore, DISPATCH_TIME_FOREVER);
    }
}



/**
 取 PHAsset 的本地文件路径与原始数据。

 同步请求原图：能拿到 `PHImageFileURLKey` 时返回文件路径（可走文件上传，
 避免二次编码），拿不到则回退为 JPEG 数据。
 iCloud 资源通过 `networkAccessAllowed = YES` 允许联网下载。

 @param asset 相册资源
 @param block 结果回调（filePath 可能为 nil；imageData 为 JPEG 数据）
 @note 回调在任意队列执行，且 `options.synchronous = YES` 会阻塞当前线程等待
       图像解码完成，禁止在主线程调用。
 */
- (void)getAssetFolder:(PHAsset *)asset block:(void(^)(NSURL *filePath, NSData *imageData, UIImage *resultImage))block{
    PHImageManager *manager = [PHImageManager defaultManager];
    PHImageRequestOptions *options = [[PHImageRequestOptions alloc] init];
    options.version = PHImageRequestOptionsVersionOriginal;
    options.deliveryMode = PHImageRequestOptionsDeliveryModeOpportunistic;
    options.networkAccessAllowed = YES;
    // 同步获得图片, 只会返回1张图片
    options.synchronous = YES;
    
    // 3.Everything else. The result handler is called on an arbitrary queue.
    [manager requestImageForAsset:asset targetSize:PHImageManagerMaximumSize contentMode:PHImageContentModeDefault options:options resultHandler:^(UIImage * _Nullable result, NSDictionary * _Nullable info) {
        NSURL *filePath = info[@"PHImageFileURLKey"];
        //NSURL *fileURL = [photoData objectForKey:@"PHImageFileURLKey"];
        AliyunOSSLog(@" ***********  %@",filePath);
        NSData *imageData = UIImageJPEGRepresentation(result, 1);
        block(filePath, imageData, result);
    }];
}

#pragma mark - 旧版图片水印编码

/// 旧版上传流程：对 PHAsset 导出的 UIImage 应用水印并编码为 JPEG。
/// @param watermarkApplied 输出：水印是否实际嵌入成功（编码失败回退原图时为 NO）
- (NSData *)legacyWatermarkedJPEGData:(UIImage *)image
                           objectKey:(NSString *)objectKey
                            nameFlag:(NSString *)nameFlag
                            fallback:(NSData *)fallback
                    watermarkApplied:(BOOL *)watermarkApplied {
    BOOL applied = NO;
    UIImage *processed = AliyunOSSApplyImageWatermarkWithResult(image, objectKey, nameFlag, &applied);
    NSData *data = UIImageJPEGRepresentation(processed, 1.0);
    if (!data) {
        data = fallback ?: UIImageJPEGRepresentation(image, 1.0);
        applied = NO;
    }
    if (watermarkApplied) {
        *watermarkApplied = applied;
    }
    return data;
}

#pragma mark - 生成图片存储名称及路径

/**
 生成图片存储路径与文件名（不带名称标记）。

 @param imageFolder OSS 目录
 @return 完整 objectKey，形如 `目录/202612011324567890000-设备版本-C17(U18).jpg`
 @note 等价于带 `nameFlag:nil` 的版本，输出与历史命名完全一致。
 */
- (NSString *)generateImageStorageObjectKey:(NSString *)imageFolder {
    return [self generateImageStorageObjectKey:imageFolder nameFlag:nil];
}

/**
 生成图片存储路径与文件名（可带名称标记）。

 命名规则：`目录/时间令牌-设备与版本标识[-C公司编码(U用户ID)][-标记].jpg`
 例：`RoadDoctor/DiseaseReports/2026/202612011324567890000-iPhoneOS17.2V7.1.6(2)-13AA3A450B-C17(U18)-ANN.jpg`
 - 时间令牌 = 毫秒时间戳(17 位) + 毫秒内自增序号(4 位)，**保证同批次多张图不会重名互相覆盖**；
 - 公司编码/用户 ID 有则拼、无则省略；
 - 标记经 `AliyunOSSSanitizedNameFlag` 过滤，且**只在这里拼一次**；
 - 目录为 nil / 空时落到 bucket 根目录，不会生成以 `/` 开头的非法 key。

 @param imageFolder OSS 目录
 @param nameFlag 拼在扩展名之前的标记，如 `-ANN`（含标注）/ `-RAW`（原图）；nil 保持旧命名
 @return 完整 objectKey
 */
- (NSString *)generateImageStorageObjectKey:(NSString *)imageFolder nameFlag:(NSString * _Nullable)nameFlag {
    // 所属公司编码,用户ID（由宿主通过 AliyunOSSConfiguration 注入）
    AliyunOSSConfiguration *config = [AliyunOSSConfiguration sharedConfiguration];
    NSString *userId = config.userIdProvider ? (config.userIdProvider() ?: @"") : @"";
    NSString *companyId = config.companyIdProvider ? (config.companyIdProvider() ?: @"") : @"";
    NSString *userInfoStr = @"";
    // -C%@-U%@
    if (companyId.length > 0 && userId.length > 0) {
        userInfoStr = [NSString stringWithFormat:@"-C%@(U%@)", companyId, userId];
    }else{
        if (userId.length > 0) {
            userInfoStr = [NSString stringWithFormat:@"-U%@", userId];
        }
        // -C%@-U%@
        if (companyId.length > 0) {
            userInfoStr = [NSString stringWithFormat:@"-C%@", companyId];
        }
    }
//    return [NSString stringWithFormat:@"%@/%@-%@%@.jpg", imageFolder, [self getCurrentTimes:@"yyyyMMddHHmmssSSSSSS"], _filename, userInfoStr];
    
    NSString *fileName = [NSString stringWithFormat:@"%@-%@%@%@.jpg", AliyunOSSUniqueTimeToken(), _filename, userInfoStr, AliyunOSSSanitizedNameFlag(nameFlag)];
    return AliyunOSSObjectKeyByJoining(imageFolder, fileName);
}


/**
 * 获取文件外网地址（publicBucketBaseURL + objectKey）
 *
 * @param objectKey 文件路径
 * @return 文件路径
 */
- (NSString *)getFileUrl:(NSString *)objectKey {
    NSString *baseURL = [AliyunOSSConfiguration sharedConfiguration].publicBucketBaseURL ?: @"";
    return [NSString stringWithFormat:@"%@/%@", baseURL, objectKey];
}


/**
 取字符串「中间一段」用于生成设备标识。

 长度大于 4 时截取 `[length/4, length/2)` 区间的子串，否则原样返回。
 @param str 原始字符串
 @return 截取结果；str 为 nil 时返回 nil
 @note 生成 `_filename` 时已改为使用 MAC 哈希后的完整标识（见 initialize），
       本方法目前保留但未参与命名，属于历史遗留工具方法。
 */
- (NSString *)substring:(NSString *)str {
    if (!str){
        return nil;
    }
      
    NSInteger stringLength = [str length];
    // 确保字符串长度大于1，以避免除以2得到0
    if (stringLength > 4) {
        // 计算中间索引位置
        NSInteger middleIndex = stringLength / 4;
        NSInteger leng = stringLength / 2;
        // 获取中间一半的字符串
        NSString *middleHalf = [str substringWithRange:NSMakeRange(middleIndex, leng)];

        
        //if (@available(iOS 13.0, *)) {
        //    // 判断是不是 Mac Catalyst 环境
        //      if ([NSProcessInfo processInfo].isMacCatalystApp) {
        //          middleHalf = [NSString stringWithFormat:@"MacCatalyst%@App%@(%@)%@", _systemVersion, _appVersion, _buildNumber, middleHalf];
        //      }else{
        //          //middleHalf = [NSString stringWithFormat:@"iPhone%@", middleHalf];
        //          middleHalf = [NSString stringWithFormat:@"%@%@App%@(%@)%@", _systemName, _systemVersion, _appVersion, _buildNumber, middleHalf];
        //      }
        //  }
        return middleHalf;
    } else {
        return str;
    }
}



/**
 获取当前时间字符串
 
 @param format yyyyMMddHHmmssSSSSSS
 
 @return 时间字符串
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

#pragma mark - 创建信号量（旧版兼容）
/**
 旧版三段式调度：发起 → 等待 → 完成。

 流程：创建一个 0 值信号量与并发队列/group，执行 processBlock 发起上传；
 group 内任务全部返回后执行 waitBlock 逐个等待上传完成的信号；
 最后回到主线程执行 finishBlock（业务回调、刷新 UI）。

 @param processBlock 发起上传（参数为队列、group、信号量）
 @param waitBlock 等待上传完成（参数为信号量）
 @param finishBlock 全部结束后的收尾（在主线程执行）
 @warning 若某个上传既不 signal 也不 return，waitBlock 会一直阻塞在该组的
          全局队列线程上；本流程没有整体超时保护，请确保每个文件都有回调。
 */
- (void)dispatchProcess:(void(^)(dispatch_queue_t queue, dispatch_group_t group, dispatch_semaphore_t semaphore))processBlock wait:(void(^)(dispatch_semaphore_t semaphore))waitBlock finish:(void(^)(void))finishBlock{
    // 创建信号量
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    // 创建全局并行
    dispatch_queue_t queue = dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0);
    dispatch_group_t group = dispatch_group_create();
    
    processBlock(queue, group,semaphore);
    
    dispatch_group_notify(group, queue, ^{
        // 三个请求对应三次信号等待
        waitBlock(semaphore);
        
        //在这里 进行请求后的方法，回到主线程
        dispatch_async(dispatch_get_main_queue(), ^{
            AliyunOSSLog(@"更新UI操作");
            //更新UI操作
            finishBlock();
        });
    });
}




@end
