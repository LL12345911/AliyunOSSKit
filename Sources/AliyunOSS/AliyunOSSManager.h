//
//  AliyunOSSManager.h
//  EngineeringCool
//
//  Created by Mars on 2021/3/8.
//  Copyright © 2021 Mars. All rights reserved.
//

/**
 # 阿里云 OSS 上传模块

 ## 分层
 ```
 业务页面
   └─ AliyunOSSManager        对外唯一入口：组织任务、汇总结果、兼容旧接口
        ├─ AliyunOSSFileRequest   上传配置：传什么 / 传到哪 / 怎么传（含逐项名称标记）
        ├─ AliyunOSSUploadTask    单个文件的上传任务（数据源 + objectKey + 状态）
        └─ AliyunOSSUploadEngine  上传引擎：并发控制、分片、去重、重试
             └─ OSSProviderManager  OSSClient 创建与鉴权
 AliyunOSSFolderManager 提供各业务目录常量（如 RoadDoctorDiseaseReportsFolder()）
 ```

 ## 典型用法（推荐 V2）
 ```objc
 AliyunOSSFileRequest *request = [[AliyunOSSFileRequest alloc] init];
 request.imageArr = @[annotatedImage, plainImage];
 request.imageFolder = RoadDoctorDiseaseReportsFolder();
 request.imageNameFlagArr = @[AliyunOSSNameFlagAnnotated, AliyunOSSNameFlagUnannotated];

 [[AliyunOSSManager sharedManager] uploadV2:request
     progress:^(float progress, NSUInteger completed, NSUInteger total, int64_t uploadedBytes, int64_t totalBytes) {}
     success:^(NSArray<NSString *> *images, NSArray<NSArray<NSString *> *> *hybrid, NSArray<NSString *> *files,
               NSArray<NSString *> *videos, NSArray<NSString *> *total) {
         // images[0] → ...-ANN.jpg   images[1] → ...-RAW.jpg
     }
     failure:^(NSArray<NSString *> *failedURLs, NSArray<NSError *> *errors, NSArray<NSString *> *partialSuccessURLs) {}];
 ```

 ## 名称标记（是否带标注等业务属性）
 文件名末尾可带一个标记，格式为 `dir/时间-设备版本-UUID-公司(用户)-标记.jpg`：

 | 标记 | 含义 | 常量 |
 |---|---|---|
 | `-ANN` | 含标注（标注框已烘焙） | `AliyunOSSNameFlagAnnotated` |
 | `-RAW` | 原图（未烘焙） | `AliyunOSSNameFlagUnannotated` |
 | `-WM` | 已嵌入盲水印（水印真正生效后自动追加，失败/跳过不添加） | `AliyunOSSNameFlagWatermark` |

 支持范围：`imageArr` / `fileArr` / `videoArr` / `hybridArr` 的逐项标记、
 `defaultNameFlag` 整批兜底、单任务上传（Task 工厂 `nameFlag:`）、
 以及任意自定义 objectKey（`AliyunOSSObjectKeyByAppendingNameFlag`）。
 图片上传链路在水印成功嵌入后会自动在文件名末尾追加 `-WM`
 （例如 `...-ANN.jpg` → `...-ANN-WM.jpg`），并随结果回调返回带标记的对象键与 URL。

 ## 并发与线程
 - 进度与完成回调都在主线程
 - 引擎默认最大并发 5，可通过 `uploadEngine` 或 request 的 `maxConcurrentCount` 调整
 */

#import <Foundation/Foundation.h>
#import "AliyunOSSFileRequest.h"
#import "AliyunOSSFolderManager.h"
#import "AliyunOSSUploadTask.h"
#import "AliyunOSSUploadEngine.h"



NS_ASSUME_NONNULL_BEGIN
@class PHAsset;

/// 旧版接口的进度回调（只有总进度与完成数）
/// @param progress 总进度 0.0 ~ 1.0
/// @param completedCount 已完成文件数（含成功 + 失败）
/// @param totalCount 总文件数
typedef void (^TotalProgressBlock)(float progress, NSUInteger completedCount, NSUInteger totalCount);


#pragma mark - AliyunOSSManager

/**
 阿里云 OSS 上传管理器（全局单例）。

 ## 职责
 - 把 `AliyunOSSFileRequest` 转换成若干 `AliyunOSSUploadTask`，交给 `AliyunOSSUploadEngine` 执行
 - 按「图片 / 混合分组 / 文件 / 视频」分类汇总上传结果，按入参顺序回调 URL
 - 兼容历史接口（`uploadOSSFileRequest:` 系列），新代码请统一使用 V2 接口

 ## 线程约定
 进度、成功、失败回调均在主线程；请求对象与任务对象在调用线程读取后即拷贝必要字段，
 因此调用后修改 request 不会影响已提交的上传。

 ## 名称标记
 参见文件头部说明；请求层的 `*NameFlagArr`、`defaultNameFlag` 与任务层的 `nameFlag:`
 使用同一套拼接规则（`AliyunOSSObjectKeyByAppendingNameFlag`），命名格式始终一致。
 */
@interface AliyunOSSManager : NSObject


/// 全局单例
+ (instancetype)sharedManager;

/// 请使用 sharedManager
- (instancetype)init NS_UNAVAILABLE;


#pragma mark - =====================================================
#pragma mark - V2 接口（推荐使用，全面基于 UploadEngine）
#pragma mark - =====================================================


#pragma mark 统一上传入口

/**
 上传文件到阿里云（V2 统一入口，推荐使用）。

 支持图片（UIImage / PHAsset）、文件（NSURL）、视频（NSURL）、混合分组四类内容，
 可同时出现在一个 request 中；内部使用 UploadEngine 实现并发控制、分片上传、
 实时进度、文件去重与自动重试。

 结果按入参分类返回，同类内部顺序与入参一致；失败的文件不会出现在成功列表中，
 若部分失败会先回调 success（成功部分）再回调 failure（失败部分）。

 @param request  上传配置对象，可为 nil（nil 时不发起上传，直接回调 failure 并给出"request 为空"错误）
 @param progress 批量进度回调，可为 nil（参数：总进度 / 已完成数 / 总数 / 已传字节 / 总字节）
 @param success  成功回调，可为 nil
                 - imagesArr：`imageArr` 的结果
                 - hybridArr：`hybridArr` 的分组结果（与入参分组一一对应）
                 - filesArr：`fileArr` 的结果
                 - vediosArr：`videoArr` 的结果
                 - totalFileArr：全部成功 URL（顺序为 混合 → 图片 → 文件 → 视频）
 @param failure  失败回调，可为 nil
                 - failedURLs：失败文件的外网 URL；尚未拿到 URL 时为 objectKey
                 - errors：与 failedURLs 一一对应的错误
                 - partialSuccessURLs：部分成功时的成功 URL 列表
 @note 所有文件都失败时只回调 failure；request 为空或没有任何内容时，success 立即回调空数组。
 */
- (void)uploadV2:(nullable AliyunOSSFileRequest *)request
         progress:(AliyunOSSBatchProgressBlock _Nullable)progress
          success:(void(^_Nullable)(NSArray<NSString *> *imagesArr,
                                    NSArray<NSArray<NSString *> *> *hybridArr,
                                    NSArray<NSString *> *filesArr,
                                    NSArray<NSString *> *vediosArr,
                                    NSArray<NSString *> *totalFileArr))success
          failure:(void(^_Nullable)(NSArray<NSString *> *failedURLs,
                                    NSArray<NSError *> *errors,
                                    NSArray<NSString *> *partialSuccessURLs))failure;

/**
 上传仅文件到阿里云（V2 入口，推荐用于纯文件场景）。

 只处理 `request.fileArr`，忽略图片 / 视频 / 混合分组；适用于金山交建等纯附件上传。

 @param request  上传配置对象（只用 fileArr / fileFolder / fileNameFlagArr）
 @param progress 批量进度回调，可为 nil
 @param success  成功回调，可为 nil；filesArr 与 totalFileArr 内容相同
 @param failure  失败回调，可为 nil
 @note fileArr 为空时 success 立即回调空数组。
 */
- (void)uploadOnlyFileV2:(AliyunOSSFileRequest *)request
                progress:(AliyunOSSBatchProgressBlock _Nullable)progress
                 success:(void(^_Nullable)(NSArray<NSString *> *filesArr, NSArray<NSString *> *totalFileArr))success
                 failure:(void(^_Nullable)(NSArray<NSString *> *failedURLs, NSArray<NSError *> *errors))failure;


#pragma mark 便捷上传：PHAsset / 文件路径

/**
 上传单个 PHAsset 图片。

 @param asset 相册图片资源
 @param objectKey OSS 存储路径（不带名称标记）
 @param progressBlock 进度回调，可为 nil
 @param completionBlock 完成回调，可为 nil（objectKey / fileURL / error）
 */
- (void)uploadPHAssetImage:(PHAsset *)asset
                 objectKey:(NSString *)objectKey
                  progress:(AliyunOSSUploadTaskProgressBlock _Nullable)progressBlock
                completion:(AliyunOSSUploadTaskCompletionBlock _Nullable)completionBlock;

/**
 上传单个 PHAsset 图片，并在文件名末尾追加名称标记。

 @param asset 相册图片资源
 @param objectKey OSS 存储路径（不带名称标记，标记由本方法拼接）
 @param nameFlag 名称标记，如 `AliyunOSSNameFlagAnnotated`；nil 等同于不带标记的版本
 @param progressBlock 进度回调，可为 nil
 @param completionBlock 完成回调，可为 nil
 */
- (void)uploadPHAssetImage:(PHAsset *)asset
                 objectKey:(NSString *)objectKey
                  nameFlag:(NSString * _Nullable)nameFlag
                  progress:(AliyunOSSUploadTaskProgressBlock _Nullable)progressBlock
                completion:(AliyunOSSUploadTaskCompletionBlock _Nullable)completionBlock;

/**
 上传单个 PHAsset 视频。

 @param asset 相册视频资源
 @param objectKey OSS 存储路径（不带名称标记）
 @param progressBlock 进度回调，可为 nil
 @param completionBlock 完成回调，可为 nil
 */
- (void)uploadPHAssetVideo:(PHAsset *)asset
                 objectKey:(NSString *)objectKey
                  progress:(AliyunOSSUploadTaskProgressBlock _Nullable)progressBlock
                completion:(AliyunOSSUploadTaskCompletionBlock _Nullable)completionBlock;

/**
 上传单个 PHAsset 视频，并在文件名末尾追加名称标记。

 @param asset 相册视频资源
 @param objectKey OSS 存储路径（不带名称标记）
 @param nameFlag 名称标记；nil 等同于不带标记的版本
 @param progressBlock 进度回调，可为 nil
 @param completionBlock 完成回调，可为 nil
 */
- (void)uploadPHAssetVideo:(PHAsset *)asset
                 objectKey:(NSString *)objectKey
                  nameFlag:(NSString * _Nullable)nameFlag
                  progress:(AliyunOSSUploadTaskProgressBlock _Nullable)progressBlock
                completion:(AliyunOSSUploadTaskCompletionBlock _Nullable)completionBlock;

/**
 上传本地文件路径。

 @param filePath 本地绝对路径
 @param objectKey OSS 存储路径（不带名称标记）
 @param fileType 文件类型
 @param progressBlock 进度回调，可为 nil
 @param completionBlock 完成回调，可为 nil
 */
- (void)uploadFilePath:(NSString *)filePath
             objectKey:(NSString *)objectKey
              fileType:(AliyunOSSFileType)fileType
              progress:(AliyunOSSUploadTaskProgressBlock _Nullable)progressBlock
            completion:(AliyunOSSUploadTaskCompletionBlock _Nullable)completionBlock;

/**
 上传本地文件路径，并在文件名末尾追加名称标记。

 @param filePath 本地绝对路径
 @param objectKey OSS 存储路径（不带名称标记）
 @param fileType 文件类型
 @param nameFlag 名称标记；nil 等同于不带标记的版本
 @param progressBlock 进度回调，可为 nil
 @param completionBlock 完成回调，可为 nil
 */
- (void)uploadFilePath:(NSString *)filePath
             objectKey:(NSString *)objectKey
              fileType:(AliyunOSSFileType)fileType
              nameFlag:(NSString * _Nullable)nameFlag
              progress:(AliyunOSSUploadTaskProgressBlock _Nullable)progressBlock
            completion:(AliyunOSSUploadTaskCompletionBlock _Nullable)completionBlock;

/**
 批量上传 PHAsset（图片 / 视频自动识别）。

 @param assets PHAsset 数组
 @param folder OSS 目录（建议使用 AliyunOSSFolderManager 提供的方法）
 @param progressBlock 批量进度回调，可为 nil
 @param completionBlock 全部完成回调，可为 nil
 */
- (void)uploadPHAssets:(NSArray<PHAsset *> *)assets
                folder:(NSString *)folder
              progress:(AliyunOSSBatchProgressBlock _Nullable)progressBlock
            completion:(AliyunOSSBatchCompletionBlock _Nullable)completionBlock;

/**
 批量上传 PHAsset（图片 / 视频自动识别），并支持逐项名称标记。

 @param assets PHAsset 数组
 @param folder OSS 目录
 @param nameFlagArr 与 assets 逐项对应的名称标记，可为 nil；元素可为 `NSNull`
 @param defaultNameFlag 未逐项指定时的兜底标记，可为 nil
 @param progressBlock 批量进度回调，可为 nil
 @param completionBlock 全部完成回调，可为 nil
 @note 图片按 `时间-设备版本-UUID.jpg` 命名，视频按 `时间-设备版本-UUID.ext` 命名，标记插在扩展名之前。
 */
- (void)uploadPHAssets:(NSArray<PHAsset *> *)assets
                folder:(NSString *)folder
           nameFlagArr:(NSArray<NSString *> * _Nullable)nameFlagArr
       defaultNameFlag:(NSString * _Nullable)defaultNameFlag
              progress:(AliyunOSSBatchProgressBlock _Nullable)progressBlock
            completion:(AliyunOSSBatchCompletionBlock _Nullable)completionBlock;


#pragma mark 单任务 / 批量任务上传

/**
 上传单个任务。

 @param task 上传任务（可用 `AliyunOSSUploadTask` 的工厂方法自行创建，支持 `nameFlag:`）
 @param progressBlock 进度回调，可为 nil
 @param completionBlock 完成回调，可为 nil
 */
- (void)uploadTask:(AliyunOSSUploadTask *)task
          progress:(AliyunOSSUploadTaskProgressBlock _Nullable)progressBlock
        completion:(AliyunOSSUploadTaskCompletionBlock _Nullable)completionBlock;

/**
 批量上传任务。

 @param tasks 上传任务数组
 @param progressBlock 批量进度回调，可为 nil
 @param completionBlock 全部完成回调，可为 nil
 */
- (void)uploadTasks:(NSArray<AliyunOSSUploadTask *> *)tasks
           progress:(AliyunOSSBatchProgressBlock _Nullable)progressBlock
         completion:(AliyunOSSBatchCompletionBlock _Nullable)completionBlock;


#pragma mark - =====================================================
#pragma mark - 旧版接口（已弃用，请迁移到 V2 接口）
#pragma mark - =====================================================

/**
 上传文件到阿里云（旧版，带进度条回调）。

 @param request 上传配置对象
 @param progressBarBlock 进度回调，可为 nil
 @param successBlock 成功回调（imagesArr / hybridArr / filesArr / vediosArr / totalFileArr）
 @param error 错误回调
 @warning 已弃用，请使用 uploadV2:progress:success:failure:；旧实现为信号量串行上传，
          并发、重试、分片能力均弱于 V2，且不保证回调顺序。
 */
- (void)uploadOSSFileRequest:(AliyunOSSFileRequest *)request
                    progressBar:(TotalProgressBlock _Nullable)progressBarBlock
                     success:(void(^)(NSArray *imagesArr, NSArray *hybridArr, NSArray *filesArr, NSArray *vediosArr, NSArray *totalFileArr))successBlock
                       error:(void(^)(NSError *error))error;

/**
 上传文件到阿里云（旧版，仅开始/结束通知）。

 @param request 上传配置对象
 @param progressBlock 开始上传时的通知回调，可为 nil
 @param successBlock 成功回调（imagesArr / hybridArr / filesArr / vediosArr / totalFileArr）
 @param error 错误回调
 @warning 已弃用，请使用 uploadV2:progress:success:failure:
 */
- (void)uploadOSSFileRequest:(AliyunOSSFileRequest *)request
                    progress:(void(^_Nullable)(void))progressBlock
                     success:(void(^)(NSArray *imagesArr, NSArray *hybridArr, NSArray *filesArr, NSArray *vediosArr, NSArray *totalFileArr))successBlock
                       error:(void(^)(NSError *error))error;


#pragma mark 上传文件到阿里云 金山交建（通用）

/**
 上传纯文件到阿里云（旧版，带进度条回调）。

 @param request 上传配置对象
 @param progressBarBlock 进度回调，可为 nil
 @param successBlock 成功回调（filesArr / totalFileArr）
 @param error 错误回调
 @warning 已弃用，请使用 uploadOnlyFileV2:progress:success:failure:
 */
- (void)uploadOSSOnlyFileRequest:(AliyunOSSFileRequest *)request
                     progressBar:(TotalProgressBlock _Nullable)progressBarBlock
                         success:(void(^)(NSArray *filesArr, NSArray *totalFileArr))successBlock
                           error:(void(^)(NSError *error))error;

/**
 上传纯文件到阿里云（旧版，仅开始/结束通知）。

 @param request 上传配置对象
 @param progressBlock 开始上传时的通知回调，可为 nil
 @param successBlock 成功回调（filesArr / totalFileArr）
 @param error 错误回调
 @warning 已弃用，请使用 uploadOnlyFileV2:progress:success:failure:
 */
- (void)uploadOSSOnlyFileRequest:(AliyunOSSFileRequest *)request
                        progress:(void(^_Nullable)(void))progressBlock
                         success:(void(^)(NSArray *filesArr, NSArray *totalFileArr))successBlock
                           error:(void(^)(NSError *error))error;

/**
 上传文件到阿里云（旧版 V2 兼容层）。

 @param request 上传配置对象
 @param progressBlock 批量进度回调，可为 nil
 @param successBlock 成功回调（imagesArr / hybridArr / filesArr / vediosArr / totalFileArr）
 @param error 错误回调
 @warning 已弃用，请使用 uploadV2:progress:success:failure:
 */
- (void)uploadOSSFileRequestV2:(AliyunOSSFileRequest *)request
                      progress:(AliyunOSSBatchProgressBlock _Nullable)progressBlock
                       success:(void(^)(NSArray *imagesArr, NSArray *hybridArr, NSArray *filesArr, NSArray *vediosArr, NSArray *totalFileArr))successBlock
                         error:(void(^)(NSError *error))error __attribute__((deprecated("使用 uploadV2:progress:success:failure: 替代")));


#pragma mark - 上传引擎配置

/// 上传引擎（可直接配置并发数、分片大小等参数）
@property (nonatomic, strong, readonly) AliyunOSSUploadEngine *uploadEngine;

/// 便捷配置：最大并发数（透传给 uploadEngine.maxConcurrentCount）
@property (nonatomic, assign) NSUInteger maxConcurrentCount;

/// 便捷配置：分片上传阈值（字节，透传给 uploadEngine.multipartUploadThreshold）
@property (nonatomic, assign) int64_t multipartUploadThreshold;

/// 便捷配置：是否启用文件去重（透传给 uploadEngine.deduplicationEnabled）
@property (nonatomic, assign) BOOL deduplicationEnabled;

/// 取消所有上传任务（已完成的回调仍会收到 cancel 错误）
- (void)cancelAllUploads;


@end

NS_ASSUME_NONNULL_END
