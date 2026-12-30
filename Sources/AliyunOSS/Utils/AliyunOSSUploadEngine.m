//
//  AliyunOSSUploadEngine.m
//  EngineeringCool
//
//  Created by Mars on 2026/4/24.
//  Copyright © 2026 Mars. All rights reserved.
//

#import "AliyunOSSUploadEngine.h"
#import <AliyunOSSiOS/AliyunOSSiOS.h>
#import "OSSManager.h"
#import <CommonCrypto/CommonDigest.h>
#import <Photos/Photos.h>
#import <PhotosUI/PhotosUI.h>
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import "AliyunOSSConfiguration.h"
#import "AliyunOSSFileRequest.h"
#import "AliyunOSSInternal.h"

/// 默认配置
static const NSUInteger kDefaultMaxConcurrentCount = 5;
static const int64_t kDefaultMultipartThreshold = 5 * 1024 * 1024;  // 5MB
static const NSUInteger kDefaultPartSize = 1 * 1024 * 1024;          // 1MB
static const NSUInteger kDefaultMaxRetryCount = 3;
static const NSTimeInterval kDefaultUploadTimeout = 60;

/**
 对任务图片应用可选水印，并在水印真正嵌入成功后才给文件名追加 `-WM`。

 传给水印处理器的 objectKey / nameFlag 使用候选名称（已带 `-WM`），
 这样水印元数据里的 objectKey 与最终实际上传的对象键保持一致；
 若水印跳过、失败或抛异常，则任务保持原名不变。
 @param image 原始图片
 @param task 上传任务
 @param outApplied 输出：水印是否实际嵌入成功，可为 NULL
 @return 处理后的图片；未嵌入或失败时返回原图
 */
static UIImage * _Nullable AliyunOSSApplyWatermarkForTask(UIImage * _Nullable image,
                                                           AliyunOSSUploadTask *task,
                                                           BOOL * _Nullable outApplied) {
    if (outApplied) {
        *outApplied = NO;
    }
    NSString *candidateObjectKey = AliyunOSSObjectKeyByAppendingWatermarkNameFlag(task.objectKey);
    NSString *candidateNameFlag = AliyunOSSNameFlagByAppendingWatermark(task.nameFlag);
    BOOL applied = NO;
    UIImage *processed = AliyunOSSApplyImageWatermarkWithResult(image,
                                                                candidateObjectKey,
                                                                candidateNameFlag,
                                                                &applied);
    if (applied) {
        task.objectKey = candidateObjectKey;
        task.nameFlag = candidateNameFlag;
    }
    if (outApplied) {
        *outApplied = applied;
    }
    return processed;
}

@interface AliyunOSSUploadEngine ()

/// 串行队列：管理任务状态变更
@property (nonatomic, strong) dispatch_queue_t managementQueue;

/// 并发队列：执行上传任务
@property (nonatomic, strong) dispatch_queue_t uploadQueue;

/// 信号量：控制并发数
@property (nonatomic, strong) dispatch_semaphore_t concurrencySemaphore;

/// 当前活跃任务字典 <taskIdentifier : AliyunOSSUploadTask>
@property (nonatomic, strong) NSMutableDictionary<NSString *, AliyunOSSUploadTask *> *activeTasks;

/// 等待队列
@property (nonatomic, strong) NSMutableArray<AliyunOSSUploadTask *> *waitingQueue;

/// 已完成字典 <taskIdentifier : AliyunOSSUploadTask>
@property (nonatomic, strong) NSMutableDictionary<NSString *, AliyunOSSUploadTask *> *completedTasks;

/// 去重缓存 <MD5Hex : objectKey>
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *deduplicationCache;

/// OSS 客户端
@property (nonatomic, weak, readonly) OSSClient *ossClient;

@end

@implementation AliyunOSSUploadEngine

#pragma mark - 单例

/**
 全局上传引擎单例。

 内部维护一个串行管理队列（任务状态变更）、一个并发工作队列（实际传输）
 以及一个信号量（限制并发数），三者配合实现「排队 + 限流 + 可取消」。
 必须通过本方法获取实例，`init` 不可用（用 initPrivate 阻断外部直接创建）。

 @return 单例对象
 */
+ (instancetype)sharedEngine {
    static AliyunOSSUploadEngine *_engine = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        _engine = [[AliyunOSSUploadEngine alloc] initPrivate];
    });
    return _engine;
}

/**
 私有初始化：写入默认参数并创建队列/信号量/容器。

 默认值：并发 5、分片阈值 5MB、分片大小 1MB、重试 3 次、开启去重、超时 60s、
 PHAsset 图片压缩质量 1.0（不压缩）、不限制最大边长。
 @return 初始化后的引擎实例
 */
- (instancetype)initPrivate {
    if (self = [super init]) {
        _maxConcurrentCount = kDefaultMaxConcurrentCount;
        _multipartUploadThreshold = kDefaultMultipartThreshold;
        _partSize = kDefaultPartSize;
        _maxRetryCount = kDefaultMaxRetryCount;
        _deduplicationEnabled = YES;
        _uploadTimeout = kDefaultUploadTimeout;
        _phAssetImageCompressionQuality = 1.0;//0.9;
        _phAssetImageMaxPixelSize = 0;

        _managementQueue = dispatch_queue_create("com.caroltech.oss.upload.management", DISPATCH_QUEUE_SERIAL);
        _uploadQueue = dispatch_queue_create("com.caroltech.oss.upload.worker", DISPATCH_QUEUE_CONCURRENT);
        _concurrencySemaphore = dispatch_semaphore_create((long)_maxConcurrentCount);

        _activeTasks = [NSMutableDictionary dictionary];
        _waitingQueue = [NSMutableArray array];
        _completedTasks = [NSMutableDictionary dictionary];
        _deduplicationCache = [NSMutableDictionary dictionary];
    }
    return self;
}


#pragma mark - 并发数更新

/**
 调整最大并发数（最小 1）。

 @param maxConcurrentCount 新的并发上限
 @warning 这里会重建信号量而不是补发/回收计数，因此**只应在没有任务在跑时调用**
          （通常由 uploadV2 在批次开始前设置）。运行中调用会丢失当前占用槽位，
          导致实际并发短暂突破上限，且旧槽位不会被释放。
 */
- (void)setMaxConcurrentCount:(NSUInteger)maxConcurrentCount {
    _maxConcurrentCount = MAX(1, maxConcurrentCount);
    _concurrencySemaphore = dispatch_semaphore_create((long)_maxConcurrentCount);
}


#pragma mark - OSS Client

/**
 实际使用的 OSS 客户端，转发自 OSSManager 的 defaultClient。

 @return OSSClient 实例；若尚未完成鉴权初始化则为 nil
 @note 声明为 weak 属性：客户端生命周期由 OSSManager 持有，引擎只借用引用。
 */
- (OSSClient *)ossClient {
    return [OSSManager sharedManager].defaultClient;
}


#pragma mark - 单任务上传

/**
 提交单个上传任务（带进度）。

 任务先入等待队列，由信号量控制何时真正开始传输；去重命中时不会真正上传，
 而是复用已有 objectKey 直接回调完成。
 回调由引擎派发到**主线程**，业务侧可直接刷新 UI。

 @param task 上传任务，为 nil 时直接返回
 @param progressBlock 进度回调（0~1、已传字节、总字节），可为 nil
 @param completionBlock 完成回调（objectKey、文件 URL、错误），可为 nil
 */
- (void)uploadTask:(AliyunOSSUploadTask *)task
          progress:(AliyunOSSUploadTaskProgressBlock)progressBlock
        completion:(AliyunOSSUploadTaskCompletionBlock)completionBlock {
    if (!task) return;

    task.taskProgressBlock = progressBlock;
    task.taskCompletionBlock = completionBlock;

    [self _enqueueTask:task];
}

/**
 提交单个上传任务（不需要进度），等价于 progress 传 nil。
 @param task 上传任务
 @param completionBlock 完成回调，可为 nil
 */
- (void)uploadTask:(AliyunOSSUploadTask *)task
        completion:(AliyunOSSUploadTaskCompletionBlock)completionBlock {
    [self uploadTask:task progress:nil completion:completionBlock];
}


#pragma mark - 批量上传

/**
 批量上传，并汇总出「按字节加权」的整体进度。

 与逐个调用单任务接口的区别：
 - 进度按 `fileSize` 加权汇总，而不是按任务个数平均，大小文件混杂时进度条不会跳；
 - 会把每个任务的进度/完成回调包一层，统计成功 URL 与失败任务列表；
 - 全部任务结束后统一在主线程回调一次 `completionBlock(successURLs, failedTasks)`。

 内部闭包使用 `__block` 变量累加计数，依赖引擎自身的串行管理队列保证
 回调不会并发进入，因此未额外加锁（仅对 successURLs 的写入做了 @synchronized）。

 @param tasks 待上传任务数组；为空时立即回调空结果
 @param progressBlock 汇总进度回调（总进度、已完成数、总数、已传字节、总字节），可为 nil
 @param completionBlock 全部结束回调（成功 URL 数组、失败任务数组），可为 nil
 */
- (void)uploadTasks:(NSArray<AliyunOSSUploadTask *> *)tasks
           progress:(AliyunOSSBatchProgressBlock)progressBlock
         completion:(AliyunOSSBatchCompletionBlock)completionBlock {
    if (!tasks || tasks.count == 0) {
        if (completionBlock) {
            completionBlock(@[], @[]);
        }
        return;
    }

    __block NSUInteger totalCount = tasks.count;
    __block NSUInteger completedCount = 0;
    __block NSUInteger successCount = 0;
    __block NSMutableArray<NSString *> *successURLs = [NSMutableArray arrayWithCapacity:totalCount];
    __block NSMutableArray<AliyunOSSUploadTask *> *failedTasks = [NSMutableArray array];
    __block NSMutableDictionary<NSString *, NSNumber *> *taskProgressDict = [NSMutableDictionary dictionaryWithCapacity:totalCount];
    __block NSMutableDictionary<NSString *, NSNumber *> *taskSizeDict = [NSMutableDictionary dictionaryWithCapacity:totalCount];

    // 初始化每个任务的进度
    for (AliyunOSSUploadTask *task in tasks) {
        taskProgressDict[task.taskIdentifier] = @(0);
        taskSizeDict[task.taskIdentifier] = @(task.fileSize);
    }

    for (AliyunOSSUploadTask *task in tasks) {
        // 保存原始的 taskCompletionBlock
        AliyunOSSUploadTaskCompletionBlock originalCompletion = task.taskCompletionBlock;
        __weak AliyunOSSUploadTask *weakTask = task;

        task.taskProgressBlock = ^(float p, int64_t bytesSent, int64_t totalBytes) {
            __strong AliyunOSSUploadTask *strongTask = weakTask;
            if (!strongTask) return;
            // 延迟编码的 UIImage 任务在编码完成后才确定 fileSize，这里同步回批量进度表。
            if (strongTask.fileSize > 0) {
                taskSizeDict[strongTask.taskIdentifier] = @(strongTask.fileSize);
            }
            taskProgressDict[strongTask.taskIdentifier] = @(p);

            // 计算总进度
            __block int64_t totalSent = 0;
            __block int64_t totalExpected = 0;
            [taskProgressDict enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSNumber *progress, BOOL *stop) {
                int64_t size = [taskSizeDict[key] longLongValue];
                totalSent += (int64_t)(progress.floatValue * size);
                totalExpected += size;
            }];

            float totalProgress = totalExpected > 0 ? (float)totalSent / totalExpected : 0;
            if (progressBlock) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    progressBlock(totalProgress, completedCount, totalCount, totalSent, totalExpected);
                });
            }
        };

        task.taskCompletionBlock = ^(NSString *objectKey, NSString *fileURL, NSError *error) {
            __strong AliyunOSSUploadTask *strongTask = weakTask;
            completedCount++;

            if (error) {
                if (strongTask) {
                    [failedTasks addObject:strongTask];
                }
            } else {
                @synchronized (successURLs) {
                    if (fileURL) {
                        [successURLs addObject:fileURL];
                    }
                }
                successCount++;
            }

            // 调用原始回调
            if (originalCompletion) {
                originalCompletion(objectKey, fileURL, error);
            }

            // 任务完成时将该任务进度置为 1.0，重新汇总真实字节数后更新批量进度
            // 避免传入硬编码的 (0, 0) 导致调用方看到 uploadedBytes/totalBytes 为 0
            if (progressBlock && strongTask) {
                if (strongTask.fileSize > 0) {
                    taskSizeDict[strongTask.taskIdentifier] = @(strongTask.fileSize);
                }
                taskProgressDict[strongTask.taskIdentifier] = @(1.0f);
                __block int64_t totalSent = 0;
                __block int64_t totalExpected = 0;
                [taskProgressDict enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSNumber *progress, BOOL *stop) {
                    int64_t size = [taskSizeDict[key] longLongValue];
                    totalSent += (int64_t)(progress.floatValue * size);
                    totalExpected += size;
                }];
                float totalProgress = totalExpected > 0 ? (float)totalSent / totalExpected : (float)completedCount / totalCount;
                dispatch_async(dispatch_get_main_queue(), ^{
                    progressBlock(totalProgress, completedCount, totalCount, totalSent, totalExpected);
                });
            }

            // 全部完成
            if (completedCount == totalCount && completionBlock) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    completionBlock([successURLs copy], [failedTasks copy]);
                });
            }
        };

        [self _enqueueTask:task];
    }
}


#pragma mark - 任务入队

/**
 任务入队（内部）。

 在管理队列上串行执行，先做去重：
 - 若开启去重且命中缓存，直接把任务置为已完成、复用已有 objectKey 回调，
   不占用并发槽位（这是「同一张图重复添加」能被瞬间处理掉的原因）；
 - 未命中则放入等待队列并立即尝试取出执行。

 @param task 待入队的任务
 */
- (void)_enqueueTask:(AliyunOSSUploadTask *)task {
    dispatch_async(self.managementQueue, ^{
        // 去重检查（key 里带了名称标记与目标目录，见 _deduplicationKeyForTask:）
        if (self.deduplicationEnabled) {
            NSString *duplicateKey = [self cachedObjectKeyForTask:task];
            if (duplicateKey.length > 0) {
                AliyunOSSLog(@"[OSS Engine] 去重命中: %@ -> %@", task.objectKey, duplicateKey);
                // 去重命中时，直接标记完成，使用已存在的 objectKey
                task.fileURL = [self _fileURLForObjectKey:duplicateKey];
                task.state = AliyunOSSUploadTaskStateCompleted;
                task.progress = 1.0;
                if (task.taskCompletionBlock) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        task.taskCompletionBlock(duplicateKey, task.fileURL, nil);
                    });
                }
                return;
            }
        }

        [self.waitingQueue addObject:task];
        task.state = AliyunOSSUploadTaskStateWaiting;
        [self _dequeueAndExecute];
    });
}

/**
 从等待队列取任务并分发到工作队列（内部，在管理队列上执行）。

 用 `DISPATCH_TIME_NOW` 非阻塞地抢并发槽位：
 抢到就把任务移入 activeTasks、置为上传中并丢到工作队列；
 抢不到说明已达并发上限，直接跳出循环，等某个任务结束后再被唤起
 （结束时会重新调用本方法补位）。
 已取消的任务会被跳过并立即归还槽位。
 */
- (void)_dequeueAndExecute {
    dispatch_async(self.managementQueue, ^{
        while (self.waitingQueue.count > 0) {
            long result = dispatch_semaphore_wait(self.concurrencySemaphore, DISPATCH_TIME_NOW);
            if (result != 0) {
                // 没有可用的并发槽位
                break;
            }

            AliyunOSSUploadTask *task = [self.waitingQueue firstObject];
            [self.waitingQueue removeObjectAtIndex:0];

            if (task.state == AliyunOSSUploadTaskStateCancelled) {
                dispatch_semaphore_signal(self.concurrencySemaphore);
                continue;
            }

            [self.activeTasks setObject:task forKey:task.taskIdentifier];
            task.state = AliyunOSSUploadTaskStateUploading;

            dispatch_async(self.uploadQueue, ^{
                [self _executeTask:task];
            });
        }
    });
}


#pragma mark - 执行上传

/**
 真正执行一个任务的分发点（内部，运行在工作队列）。

 三条分支：
 - PHAsset：先导出为本地文件/数据，再回到上传流程；
 - 大文件 + 有本地 URL：走分片上传；
 - 其余（UIImage 的 Data、小文件）：走简单上传。

 @param task 待执行任务
 */
- (void)_executeTask:(AliyunOSSUploadTask *)task {
    // 延迟处理的 UIImage：在后台队列嵌入可选水印后再编码 JPEG
    if (task.sourceImage && !task.uploadData) {
        UIImage *sourceImage = task.sourceImage;
        task.sourceImage = nil;
        UIImage *processedImage = AliyunOSSApplyWatermarkForTask(sourceImage, task, NULL);
        NSData *imageData = UIImageJPEGRepresentation(processedImage, 1.0);
        if (!imageData) {
            [self _failTask:task withError:[NSError errorWithDomain:@"AliyunOSS"
                                                               code:-5
                                                           userInfo:@{NSLocalizedDescriptionKey: @"图片编码失败"}]];
            return;
        }
        task.uploadData = imageData;
        task.fileSize = (int64_t)imageData.length;
        task.isMultipartUpload = (task.fileSize >= self.multipartUploadThreshold);
    }

    // PHAsset 需要先导出为文件/数据，再上传
    if (task.phAsset) {
        [self _exportPHAssetForTask:task];
        return;
    }

    if (task.isMultipartUpload && task.uploadFileURL) {
        [self _multipartUploadTask:task];
    } else {
        [self _simpleUploadTask:task];
    }
}


#pragma mark - PHAsset 导出

/// 导出 PHAsset 为文件或数据，然后继续走上传流程
- (void)_exportPHAssetForTask:(AliyunOSSUploadTask *)task {
    @autoreleasepool {
        PHAsset *asset = task.phAsset;
        if (!asset) {
            [self _failTask:task withError:[NSError errorWithDomain:@"AliyunOSS" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"PHAsset 为空"}]];
            return;
        }

        if (task.fileType == AliyunOSSFileTypeImage) {
            [self _exportImageFromAsset:asset task:task];
        } else if (task.fileType == AliyunOSSFileTypeVideo) {
            [self _exportVideoFromAsset:asset task:task];
        } else {
            [self _failTask:task withError:[NSError errorWithDomain:@"AliyunOSS" code:-2 userInfo:@{NSLocalizedDescriptionKey: @"PHAsset 不支持的文件类型"}]];
        }
    }
}

/// 导出 PHAsset 图片 → 优先复用原始 JPEG 文件，其它格式重编码为 JPEG
/// @param asset 相册资源
/// @param task 对应的上传任务，导出结果（文件 URL 或 NSData）会写回该任务
/// @note `phAssetImageMaxPixelSize > 0` 时按最大边长缩放后压缩；否则请求原图。
///       导出完成后清空 `phAsset` 并重新派发 `_executeTask:`，避免重复走导出分支。
- (void)_exportImageFromAsset:(PHAsset *)asset task:(AliyunOSSUploadTask *)task {
    PHImageManager *manager = [PHImageManager defaultManager];
    PHImageRequestOptions *options = [[PHImageRequestOptions alloc] init];
    options.version = PHImageRequestOptionsVersionOriginal;
    options.deliveryMode = PHImageRequestOptionsDeliveryModeOpportunistic;
    options.networkAccessAllowed = YES;
    options.synchronous = YES;
    options.resizeMode = PHImageRequestOptionsResizeModeFast;

    // 设置了最大边长就按最大边长缩放，否则请求原图
    CGFloat maxSize = self.phAssetImageMaxPixelSize;
    CGSize targetSize = PHImageManagerMaximumSize;
    PHImageContentMode contentMode = PHImageContentModeDefault;
    if (maxSize > 0) {
        CGFloat scale = [UIScreen mainScreen].scale;
        targetSize = CGSizeMake(maxSize * scale, maxSize * scale);
        contentMode = PHImageContentModeAspectFit;
        options.resizeMode = PHImageRequestOptionsResizeModeExact;
    }

    __weak typeof(self) weakSelf = self;
    [manager requestImageForAsset:asset
                       targetSize:targetSize
                      contentMode:contentMode
                          options:options
                    resultHandler:^(UIImage * _Nullable result, NSDictionary * _Nullable info) {
        [weakSelf _finishImageExportWithResult:result info:info task:task];
    }];
}

/// 收口 PHAsset 图片导出结果（写回任务并继续派发上传）
///
/// - 原始文件本身就是 JPEG 且未启用水印：直接上传原文件，不做二次编码，避免损失画质；
/// - 启用水印或其它格式（HEIC / PNG 等）：嵌入水印后重新编码为 JPEG。
///
/// 旧实现不区分格式，原文件是 HEIC 也照样上传，而 objectKey 固定以 `.jpg` 结尾，
/// 于是出现「内容是 HEIC、后缀是 jpg」的错配，部分浏览器与服务端无法解码。
///
/// @param result 解码后的图片，nil 表示导出失败
/// @param info 请求回调携带的信息字典，`PHImageFileURLKey` 为原始文件路径
/// @param task 对应的上传任务，导出结果写回该任务
- (void)_finishImageExportWithResult:(UIImage *)result info:(NSDictionary *)info task:(AliyunOSSUploadTask *)task {
    if (!result) {
        [self _failTask:task withError:[NSError errorWithDomain:@"AliyunOSS" code:-3 userInfo:@{NSLocalizedDescriptionKey: @"PHAsset 图片导出失败"}]];
        return;
    }

    NSURL *filePath = info[@"PHImageFileURLKey"];
    NSString *ext = filePath.pathExtension.lowercaseString;
    BOOL isJPEGOriginal = ([ext isEqualToString:@"jpg"] || [ext isEqualToString:@"jpeg"]);
    BOOL hasWatermarkHandler = [AliyunOSSConfiguration sharedConfiguration].imageWatermarkHandler != nil;

    __weak typeof(self) weakSelf = self;

    // 水印未生效（处理器跳过/失败/超大图保护）时返回原图且不修改任务名称，JPEG 原图仍可直接复用原文件。
    UIImage *imageToEncode = result;
    BOOL watermarkApplied = NO;
    if (hasWatermarkHandler) {
        UIImage *watermarked = AliyunOSSApplyWatermarkForTask(result, task, &watermarkApplied);
        if (watermarked) {
            imageToEncode = watermarked;
        }
    }

    if (filePath && isJPEGOriginal && !watermarkApplied) {
        task.uploadFileURL = filePath;
        task.phAsset = nil;  // 清除避免循环
        NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:filePath.path error:nil];
        if (attrs) {
            task.fileSize = [attrs fileSize];
        }
        task.isMultipartUpload = (task.fileSize >= self.multipartUploadThreshold);
        dispatch_async(self.uploadQueue, ^{
            [weakSelf _executeTask:task];
        });
        return;
    }
    CGFloat quality = self.phAssetImageCompressionQuality;
    NSData *imageData = UIImageJPEGRepresentation(imageToEncode, quality);
    BOOL pngFallback = NO;
    if (!imageData) {
        imageData = UIImagePNGRepresentation(imageToEncode);
        pngFallback = (imageData != nil);
    }
    if (!imageData) {
        [self _failTask:task withError:[NSError errorWithDomain:@"AliyunOSS" code:-4 userInfo:@{NSLocalizedDescriptionKey: @"PHAsset 图片编码失败"}]];
        return;
    }
    if (pngFallback) {
        // JPEG 编码失败退回 PNG 时同步改后缀，保持「内容与后缀一致」
        task.objectKey = [[task.objectKey stringByDeletingPathExtension] stringByAppendingPathExtension:@"png"];
    }

    task.uploadData = imageData;
    task.fileSize = (int64_t)imageData.length;
    task.isMultipartUpload = (task.fileSize >= self.multipartUploadThreshold);
    task.phAsset = nil;
    dispatch_async(self.uploadQueue, ^{
        [weakSelf _executeTask:task];
    });
}

/// 导出 PHAsset 视频 → 导出为临时文件，走文件上传
/// @param asset 相册视频资源
/// @param task 对应的上传任务
/// @note 使用最高质量预设导出 MP4，临时文件写在 NSTemporaryDirectory()
///       （命名带上 taskIdentifier，避免并发导出互相覆盖）。
///       导出成功后不删除临时文件，交由系统清理临时目录。
- (void)_exportVideoFromAsset:(PHAsset *)asset task:(AliyunOSSUploadTask *)task {
    PHVideoRequestOptions *options = [[PHVideoRequestOptions alloc] init];
    options.version = PHVideoRequestOptionsVersionOriginal;
    options.deliveryMode = PHVideoRequestOptionsDeliveryModeHighQualityFormat;
    options.networkAccessAllowed = YES;

    // 临时文件扩展名固定为 mp4：下面的导出类型固定是 AVFileTypeMPEG4，
    // 若沿用原始扩展名（可能是 .mov），会出现「内容 mp4、后缀 mov」的错配。
    NSString *ext = @"mp4";
    NSString *tempPath = [NSTemporaryDirectory() stringByAppendingPathComponent:
                          [NSString stringWithFormat:@"oss_upload_%@.%@", task.taskIdentifier, ext]];

    [[PHImageManager defaultManager] requestExportSessionForVideo:asset options:options exportPreset:AVAssetExportPresetHighestQuality resultHandler:^(AVAssetExportSession * _Nullable exportSession, NSDictionary * _Nullable info) {
        if (!exportSession) {
            [self _failTask:task withError:[NSError errorWithDomain:@"AliyunOSS"
                                                              code:-5
                                                          userInfo:@{NSLocalizedDescriptionKey: @"PHAsset 视频导出会话创建失败"}]];
            return;
        }

        exportSession.outputURL = [NSURL fileURLWithPath:tempPath];
        exportSession.outputFileType = AVFileTypeMPEG4;

        [exportSession exportAsynchronouslyWithCompletionHandler:^{
            if (exportSession.status == AVAssetExportSessionStatusCompleted) {
                NSURL *fileURL = [NSURL fileURLWithPath:tempPath];
                task.uploadFileURL = fileURL;
                task.phAsset = nil;

                NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:tempPath error:nil];
                if (attrs) {
                    task.fileSize = [attrs fileSize];
                }
                task.isMultipartUpload = (task.fileSize >= self.multipartUploadThreshold);

                dispatch_async(self.uploadQueue, ^{
                    [self _executeTask:task];
                });
            } else {
                NSString *desc = exportSession.error.localizedDescription ?: @"未知错误";
                [self _failTask:task withError:[NSError errorWithDomain:@"AliyunOSS" code:-6 userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"PHAsset 视频导出失败: %@", desc]}]];
            }
        }];
    }];
}

/**
 PHAsset 导出失败（或导出前的参数校验失败）统一处理。

 在管理队列上置失败状态、释放并发槽位，再把错误回调到主线程，
 最后触发一次补位，让等待队列里的下一个任务顶上。
 @param task 失败的任务
 @param error 失败原因
 */
- (void)_failTask:(AliyunOSSUploadTask *)task withError:(NSError *)error {
    dispatch_async(self.managementQueue, ^{
        // 已取消的任务不再走失败流程：槽位与完成回调都已由 cancelTask: 处理过
        if (task.state == AliyunOSSUploadTaskStateCancelled) {
            return;
        }
        task.error = error;
        task.state = AliyunOSSUploadTaskStateFailed;
        [self.activeTasks removeObjectForKey:task.taskIdentifier];
        dispatch_semaphore_signal(self.concurrencySemaphore);

        if (task.taskCompletionBlock) {
            dispatch_async(dispatch_get_main_queue(), ^{
                task.taskCompletionBlock(task.objectKey, nil, error);
            });
        }
        [self _dequeueAndExecute];
    });
}


#pragma mark - 简单上传（putObject）

/**
 简单上传（单次 PUT），用于小文件或只有 NSData 的任务。

 **为什么 NSData 也要先落盘**：OSS SDK 用 NSData 时会走
 `dataTaskWithRequest:`（内部 setHTTPBody:），此时 NSURLSession 的
 `didSendBodyData` 回调里 `totalBytesExpectedToSend` 恒为 -1，
 进度会一直停在 0，进度条不动。改成写入临时文件、走
 `uploadTaskWithRequest:fromFile:` 后进度才正常。
 进度回调里对 -1 再用 `task.fileSize` 兜一次底，双保险。

 其它细节：
 - 对象统一打标签 `never_expires=true`（与桶的生命周期策略匹配）；
 - 进度到 100% 时顺手写去重缓存，后续同样的图可以直接复用 objectKey。

 @param task 待上传任务
 */
- (void)_simpleUploadTask:(AliyunOSSUploadTask *)task {
    @autoreleasepool {
        // OSS SDK 使用 NSData 时内部走 dataTaskWithRequest:（setHTTPBody:），
        // NSURLSessionDataTask 的 didSendBodyData 回调 totalBytesExpectedToSend 恒为 -1，
        // 导致进度永远是 0。解决方法：将 NSData 写入临时文件，走 uploadTaskWithRequest:fromFile: 路径。
        NSURL *tempFileURL = nil;
        if (task.uploadData && !task.uploadFileURL) {
            NSString *ext = task.objectKey.pathExtension.length > 0 ? task.objectKey.pathExtension : @"tmp";
            NSString *tempPath = [NSTemporaryDirectory() stringByAppendingPathComponent:
                                  [NSString stringWithFormat:@"oss_put_%@.%@", task.taskIdentifier, ext]];
            tempFileURL = [NSURL fileURLWithPath:tempPath];
            NSError *writeError = nil;
            if (![task.uploadData writeToURL:tempFileURL options:NSDataWritingAtomic error:&writeError]) {
                [self _failTask:task withError:writeError ?: [NSError errorWithDomain:@"AliyunOSS" code:-20 userInfo:@{NSLocalizedDescriptionKey: @"简单上传临时文件写入失败"}]];
                return;
            }
        }

        OSSPutObjectRequest *put = [OSSPutObjectRequest new];
        put.bucketName = [AliyunOSSConfiguration sharedConfiguration].privateBucketName ?: @"";
        put.objectKey = task.objectKey;

        if (tempFileURL) {
            put.uploadingFileURL = tempFileURL;
        } else if (task.uploadFileURL) {
            put.uploadingFileURL = task.uploadFileURL;
        } else {
            // 兜底：uploadingData（小文件或无法写入临时文件时）
            put.uploadingData = task.uploadData;
        }

        // 对象标签
        NSDictionary *tagging = @{@"never_expires": @"true"};
        put.objectMeta = @{@"x-oss-tagging": [OSSUtil populateQueryStringFromParameter:tagging]};

        // 进度回调
        // totalBytesExpectedToSend 在 uploadTaskWithRequest:fromFile: 路径下正常；
        // 若 SDK 返回 -1（NSURLSessionTransferSizeUnknown），用 task.fileSize 兜底。
        __weak typeof(self) weakSelf = self;
        put.uploadProgress = ^(int64_t bytesSent, int64_t totalByteSent, int64_t totalBytesExpectedToSend) {
            int64_t realTotal = (totalBytesExpectedToSend > 0) ? totalBytesExpectedToSend : task.fileSize;
            float p = realTotal > 0 ? (float)totalByteSent / realTotal : 0;
            task.progress = p;

            // 去重缓存不在这里写：字节数到 100% 不等于请求成功（可能随后返回 5xx/超时），
            // 由 _handleTaskCompletion: 的成功分支统一写入。

            if (task.taskProgressBlock) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    task.taskProgressBlock(p, totalByteSent, realTotal);
                });
            }
        };

        OSSTask *putTask = [self.ossClient putObject:put];

        [putTask continueWithBlock:^id(OSSTask *t) {
            // 清理临时文件
            if (tempFileURL) {
                [[NSFileManager defaultManager] removeItemAtURL:tempFileURL error:nil];
            }
            [weakSelf _handleTaskCompletion:task ossTask:t];
            return nil;
        }];
    }
}


#pragma mark - 分片上传（multipartUpload）

/**
 分片上传，用于超过 `multipartUploadThreshold`（默认 5MB）的文件。

 分片上传的 SDK 接口只接受文件路径，因此只有 NSData 的任务会先原子写入
 临时文件再上传；结束后（成功或失败）都会删除该临时文件。
 与简单上传相比：进度更能反映真实网速、断点续传由 SDK 内部处理、
 单请求超时影响面更小。

 @param task 待上传任务，`partSize` 决定单个分片大小
 */
- (void)_multipartUploadTask:(AliyunOSSUploadTask *)task {
    @autoreleasepool {
        // 分片上传仅支持文件路径；如果是 NSData，先写入临时文件
        NSURL *uploadFileURL = task.uploadFileURL;
        NSURL *tempFileURL = nil;

        if (!uploadFileURL && task.uploadData) {
            NSString *tempPath = [NSTemporaryDirectory() stringByAppendingPathComponent:
                                  [NSString stringWithFormat:@"oss_multipart_%@.tmp", task.taskIdentifier]];
            tempFileURL = [NSURL fileURLWithPath:tempPath];
            NSError *writeError = nil;
            if (![task.uploadData writeToURL:tempFileURL options:NSDataWritingAtomic error:&writeError]) {
                [self _failTask:task withError:writeError ?: [NSError errorWithDomain:@"AliyunOSS" code:-10 userInfo:@{NSLocalizedDescriptionKey: @"分片上传临时文件写入失败"}]];
                return;
            }
            uploadFileURL = tempFileURL;
        }

        if (!uploadFileURL) {
            [self _failTask:task withError:[NSError errorWithDomain:@"AliyunOSS" code:-11 userInfo:@{NSLocalizedDescriptionKey: @"分片上传无有效文件路径"}]];
            return;
        }

        OSSMultipartUploadRequest *multipartRequest = [OSSMultipartUploadRequest new];
        multipartRequest.bucketName = [AliyunOSSConfiguration sharedConfiguration].privateBucketName ?: @"";
        multipartRequest.objectKey = task.objectKey;
        multipartRequest.partSize = task.partSize;
        multipartRequest.uploadingFileURL = uploadFileURL;

        // 进度回调（分片上传通过文件 URL 上传，totalBytesExpectedToSend 正常，但仍以 task.fileSize 兜底）
        __weak typeof(self) weakSelf = self;
        multipartRequest.uploadProgress = ^(int64_t bytesSent, int64_t totalByteSent, int64_t totalBytesExpectedToSend) {
            int64_t realTotal = (totalBytesExpectedToSend > 0) ? totalBytesExpectedToSend : task.fileSize;
            float p = realTotal > 0 ? (float)totalByteSent / realTotal : 0;
            task.progress = p;

            // 去重缓存同样只在请求成功后写入（见 _handleTaskCompletion:）。

            if (task.taskProgressBlock) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    task.taskProgressBlock(p, totalByteSent, realTotal);
                });
            }
        };

        OSSTask *uploadTask = [self.ossClient multipartUpload:multipartRequest];

        [uploadTask continueWithBlock:^id(OSSTask *t) {
            // 清理临时文件
            if (tempFileURL) {
                [[NSFileManager defaultManager] removeItemAtURL:tempFileURL error:nil];
            }
            [weakSelf _handleTaskCompletion:task ossTask:t];
            return nil;
        }];
    }
}


#pragma mark - 上传完成处理

/**
 上传结束后的统一收口（成功 / 重试 / 最终失败都在这里）。

 在管理队列上串行执行，依次完成：
 1. 成功：记录 fileURL、置完成态、写入 completedTasks；
 2. 失败且还有重试额度：计数 +1、放回等待队列重新排队（注意会先释放并发槽位）；
 3. 失败且已耗尽重试：置失败态、记录 error；
 4. 归还并发槽位 → 主线程回调 → 触发补位调度。

 @param task 上传任务
 @param ossTask OSS SDK 返回的任务结果，`error` 为 nil 表示成功
 */
- (void)_handleTaskCompletion:(AliyunOSSUploadTask *)task ossTask:(OSSTask *)ossTask {
    dispatch_async(self.managementQueue, ^{
        // 已取消的任务：并发槽位与完成回调都已在 cancelTask: 里处理过，
        // 这里拿到的是「取消之后才返回」的网络结果，直接丢弃，避免重复计数/双回调。
        if (task.state == AliyunOSSUploadTaskStateCancelled) {
            AliyunOSSLog(@"[OSS Engine] 丢弃已取消任务的上传结果: %@", task.objectKey);
            return;
        }

        NSString *fileURL = [self _fileURLForObjectKey:task.objectKey];

        if (!ossTask.error) {
            // 上传成功
            task.fileURL = fileURL;
            task.state = AliyunOSSUploadTaskStateCompleted;
            task.progress = 1.0;
            [self.completedTasks setObject:task forKey:task.taskIdentifier];

            // 去重缓存只在确认成功后写入，失败/取消不会留下脏缓存
            if (self.deduplicationEnabled) {
                [self _cacheDeduplicationForTask:task];
            }

            AliyunOSSLog(@"[OSS Engine] 上传成功: %@", fileURL);
        } else {
            // 上传失败，判断是否需要重试
            if (task.retryCount < self.maxRetryCount) {
                [task incrementRetryCount];
                AliyunOSSLog(@"[OSS Engine] 上传失败，第 %lu 次重试: %@", (unsigned long)task.retryCount, task.objectKey);
                // 移除 active，重新入队
                [self.activeTasks removeObjectForKey:task.taskIdentifier];
                task.state = AliyunOSSUploadTaskStateWaiting;
                [self.waitingQueue addObject:task];
                dispatch_semaphore_signal(self.concurrencySemaphore);
                [self _dequeueAndExecute];
                return;
            } else {
                task.error = ossTask.error;
                task.state = AliyunOSSUploadTaskStateFailed;
                AliyunOSSLog(@"[OSS Engine] 上传失败（已耗尽重试）: %@", ossTask.error);
            }
        }

        // 从 active 中移除
        [self.activeTasks removeObjectForKey:task.taskIdentifier];
        dispatch_semaphore_signal(self.concurrencySemaphore);

        // 完成回调
        if (task.taskCompletionBlock) {
            dispatch_async(dispatch_get_main_queue(), ^{
                task.taskCompletionBlock(task.objectKey, task.fileURL, task.error);
            });
        }

        // 继续调度
        [self _dequeueAndExecute];
    });
}


#pragma mark - 任务控制

/**
 暂停任务。

 @param task 目标任务
 @warning 目前只把状态标记为 Paused，**不会真正中断已发出的网络请求**
          （OSS SDK 不支持暂停单个 putObject）。要让暂停真正生效，
          需要等当前请求结束或改为取消后重传。
 */
- (void)pauseTask:(AliyunOSSUploadTask *)task {
    dispatch_async(self.managementQueue, ^{
        if (task.state == AliyunOSSUploadTaskStateUploading) {
            task.state = AliyunOSSUploadTaskStatePaused;
            // 注意：OSS SDK 不支持暂停单个 putObject 请求
            // 分片上传可以通过取消当前分片实现暂停
            AliyunOSSLog(@"[OSS Engine] 任务已标记暂停: %@", task.objectKey);
        }
    });
}

/**
 恢复被暂停的任务：置回等待态、重新入队并尝试立即调度。
 @param task 目标任务，仅当当前状态为 Paused 时才生效
 */
- (void)resumeTask:(AliyunOSSUploadTask *)task {
    dispatch_async(self.managementQueue, ^{
        if (task.state == AliyunOSSUploadTaskStatePaused) {
            task.state = AliyunOSSUploadTaskStateWaiting;
            [self.waitingQueue addObject:task];
            [self _dequeueAndExecute];
            AliyunOSSLog(@"[OSS Engine] 任务已恢复: %@", task.objectKey);
        }
    });
}

/**
 取消单个任务：置为取消态、从等待/活跃队列移除、归还槽位并补位调度。

 @param task 目标任务
 @note 取消会**回调一次完成块**（error 为「上传已取消」），否则批量上传的
       「已完成数 == 总数」条件永远不成立，界面会卡在「上传中」。
       已结束的任务（完成/失败/已取消）重复调用不会再回调。
       真实网络请求同样会继续到自然结束（SDK 层面无法中断），只是结果被丢弃。
 */
- (void)cancelTask:(AliyunOSSUploadTask *)task {
    if (!task) return;
    dispatch_async(self.managementQueue, ^{
        if (task.state == AliyunOSSUploadTaskStateCompleted
            || task.state == AliyunOSSUploadTaskStateFailed
            || task.state == AliyunOSSUploadTaskStateCancelled) {
            return;
        }

        BOOL wasActive = (self.activeTasks[task.taskIdentifier] != nil);
        BOOL wasWaiting = [self.waitingQueue containsObject:task];

        task.state = AliyunOSSUploadTaskStateCancelled;
        [self.waitingQueue removeObject:task];
        [self.activeTasks removeObjectForKey:task.taskIdentifier];

        // 只有真正占着并发槽位的任务才归还：等待中的任务从未取到槽位，
        // 无条件 signal 会让信号量越还越多，实际并发超过 maxConcurrentCount。
        if (wasActive) {
            dispatch_semaphore_signal(self.concurrencySemaphore);
        }

        if (wasActive || wasWaiting) {
            NSError *error = [NSError errorWithDomain:@"AliyunOSS"
                                                 code:-30
                                             userInfo:@{NSLocalizedDescriptionKey: @"上传已取消"}];
            task.error = error;
            if (task.taskCompletionBlock) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    task.taskCompletionBlock(task.objectKey, nil, error);
                });
            }
        }

        [self _dequeueAndExecute];
        AliyunOSSLog(@"[OSS Engine] 任务已取消: %@", task.objectKey);
    });
}

/**
 取消全部任务（页面退出或切换批次时调用）。

 清空等待队列与活跃表、全部标记为取消态，并**重建信号量**把并发计数复位。
 @note 重建信号量会丢弃正在等待释放的槽位计数，因此本方法只适合「整批放弃」
       的场景；若只想停掉部分任务请用 cancelTask:。
 */
- (void)cancelAllTasks {
    dispatch_async(self.managementQueue, ^{
        for (AliyunOSSUploadTask *task in self.waitingQueue) {
            task.state = AliyunOSSUploadTaskStateCancelled;
        }
        [self.waitingQueue removeAllObjects];

        for (NSString *key in self.activeTasks) {
            AliyunOSSUploadTask *task = self.activeTasks[key];
            task.state = AliyunOSSUploadTaskStateCancelled;
        }
        [self.activeTasks removeAllObjects];

        // 重置信号量
        self.concurrencySemaphore = dispatch_semaphore_create((long)self.maxConcurrentCount);
        AliyunOSSLog(@"[OSS Engine] 所有任务已取消");
    });
}

/**
 当前正在上传的任务数量。
 @return 活跃任务数
 @note 用 dispatch_sync 读管理队列，保证读到的是某一时刻的一致快照
       （不会跨线程读到正在被修改的字典）。
 */
- (NSUInteger)activeTaskCount {
    __block NSUInteger count = 0;
    dispatch_sync(self.managementQueue, ^{
        count = self.activeTasks.count;
    });
    return count;
}

/**
 正在排队等待空闲并发槽位的任务数量。
 @return 等待任务数
 @note 同样在管理队列上同步取值，适合用来判断「是否还有积压」。
 */
- (NSUInteger)waitingTaskCount {
    __block NSUInteger count = 0;
    dispatch_sync(self.managementQueue, ^{
        count = self.waitingQueue.count;
    });
    return count;
}


#pragma mark - 文件去重

/**
 生成去重缓存 key。

 组成：`类型|内容标识|名称标记|目标目录`
 - 内容标识：NSData 用 SHA256（大文件不做路径近似）；本地文件用绝对路径
   （对大文件做全量哈希的开销与上传本身相当，同路径视为同一文件是这里的近似策略）；
 - 名称标记：`-ANN` 与 `-RAW` 必须分开，否则标注图和原图会互相复用地址，标记直接失效；
 - 目标目录：同内容传到不同目录要各自上传，否则文件会出现在错的目录下。

 @param task 上传任务
 @return 缓存 key；任务既没有数据也没有文件路径时返回 nil
 */
- (NSString *)_deduplicationKeyForTask:(AliyunOSSUploadTask *)task {
    if (!task) return nil;

    NSString *flag = task.nameFlag ?: @"";
    NSString *folder = [task.objectKey stringByDeletingLastPathComponent] ?: @"";

    if (task.uploadData) {
        NSString *hash = [self _sha256HashFromData:task.uploadData];
        if (hash.length == 0) return nil;
        return [NSString stringWithFormat:@"data|%@|%@|%@", hash, flag, folder];
    }
    if (task.uploadFileURL) {
        NSString *path = task.uploadFileURL.path;
        if (path.length == 0) return nil;
        return [NSString stringWithFormat:@"path|%@|%@|%@", path, flag, folder];
    }
    return nil;
}

/**
 查询任务是否命中已上传缓存。

 @param task 待查询任务
 @return 命中时返回已上传的 objectKey，未命中或任务没有可识别内容时返回 nil
 */
- (NSString *)cachedObjectKeyForTask:(AliyunOSSUploadTask *)task {
    NSString *key = [self _deduplicationKeyForTask:task];
    if (key.length == 0) return nil;
    return self.deduplicationCache[key];
}

/**
 清空去重缓存（管理队列上异步执行）。

 适用于「同一文件需要重新上传到不同路径」的场景；
 日常使用不需要主动清理。
 */
- (void)clearDeduplicationCache {
    dispatch_async(self.managementQueue, ^{
        [self.deduplicationCache removeAllObjects];
    });
}

/**
 上传成功后写入去重缓存：按 `_deduplicationKeyForTask:` 的规则记，
 值统一为本次上传的 objectKey，供后续 `cachedObjectKeyForTask:` 命中复用。

 @param task 已完成的任务
 @note 只在**请求确认成功**后写入（`_handleTaskCompletion:` 的成功分支）。
       旧实现挂在进度回调「字节数达到 100%」时写，请求最后失败也会留下脏缓存，
       后续同样的图会拿到一个并不存在的地址。
 */
- (void)_cacheDeduplicationForTask:(AliyunOSSUploadTask *)task {
    NSString *key = [self _deduplicationKeyForTask:task];
    if (key.length == 0 || task.objectKey.length == 0) return;
    self.deduplicationCache[key] = task.objectKey;
}


#pragma mark - 进度查询

/**
 单个任务的当前进度。
 @param task 目标任务
 @return 0~1 的进度值，task 为 nil 时返回 0
 */
- (float)progressForTask:(AliyunOSSUploadTask *)task {
    if (!task) return 0;
    return task.progress;
}

/**
 一组任务的整体进度，按文件大小加权（不是按任务数平均）。

 @param tasks 任务数组
 @return 0~1 的整体进度；数组为空或总大小为 0 时返回 0
 @note 与 `uploadTasks:` 内部维护的汇总进度算法一致，可用于轮询刷新。
 */
- (float)totalProgressForTasks:(NSArray<AliyunOSSUploadTask *> *)tasks {
    if (!tasks || tasks.count == 0) return 0;

    __block int64_t totalSent = 0;
    __block int64_t totalExpected = 0;

    for (AliyunOSSUploadTask *task in tasks) {
        totalSent += (int64_t)(task.progress * task.fileSize);
        totalExpected += task.fileSize;
    }

    return totalExpected > 0 ? (float)totalSent / totalExpected : 0;
}


#pragma mark - 工具方法

/// 由 objectKey 拼出对外可访问的 URL（bucket 公网域名 + objectKey）
/// @param objectKey OSS 存储路径（含目录与带标记的文件名）
/// @return 完整 URL 字符串
- (NSString *)_fileURLForObjectKey:(NSString *)objectKey {
    NSString *baseURL = [AliyunOSSConfiguration sharedConfiguration].publicBucketBaseURL ?: @"";
    return [NSString stringWithFormat:@"%@/%@", baseURL, objectKey];
}

/// 计算数据的 SHA256 十六进制摘要，用作去重缓存的 key
/// @param data 文件数据
/// @return 64 位小写十六进制字符串
/// @note 方法名与实现均为 SHA256（历史注释里有 "MD5" 字样，以下方实现为准）；
///       相比 MD5，SHA256 在 64 位设备上同样由 CommonCrypto 硬件加速，开销接近。
- (NSString *)_sha256HashFromData:(NSData *)data {
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_CTX ctx;
    CC_SHA256_Init(&ctx);
    CC_SHA256_Update(&ctx, data.bytes, (CC_LONG)data.length);
    CC_SHA256_Final(digest, &ctx);
    NSMutableString *output = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH*2];
    for(int i=0;i<CC_SHA256_DIGEST_LENGTH;i++){
        [output appendFormat:@"%02x", digest[i]];
    }
    return output;
}

//
///// 计算数据 MD5
//- (NSString *)_md5HashFromData:(NSData *)data {
//    if (!data) return nil;
//    unsigned char digest[CC_MD5_DIGEST_LENGTH];
//    CC_MD5(data.bytes, (CC_LONG)data.length, digest);
//    NSMutableString *output = [NSMutableString stringWithCapacity:CC_MD5_DIGEST_LENGTH * 2];
//    for (int i = 0; i < CC_MD5_DIGEST_LENGTH; i++) {
//        [output appendFormat:@"%02x", digest[i]];
//    }
//    return [output copy];
//}

@end
