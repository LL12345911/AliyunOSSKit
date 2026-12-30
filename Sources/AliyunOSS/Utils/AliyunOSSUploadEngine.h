//
//  AliyunOSSUploadEngine.h
//  EngineeringCool
//
//  Created by Mars on 2026/4/24.
//  Copyright © 2026 Mars. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "AliyunOSSUploadTask.h"

@class PHAsset;

NS_ASSUME_NONNULL_BEGIN

#pragma mark - 批量上传回调
/// 批量上传进度回调
/// - progress: 总进度 0.0~1.0
/// - completedCount: 已完成文件数（含成功+失败）
/// - totalCount: 总文件数
/// - uploadedBytes: 已上传字节
/// - totalBytes: 总字节
typedef void (^AliyunOSSBatchProgressBlock)(float progress, NSUInteger completedCount, NSUInteger totalCount, int64_t uploadedBytes, int64_t totalBytes);

/// 批量上传结果回调
/// - successURLs: 成功的文件 URL 列表
/// - failedTasks: 失败的任务列表
typedef void (^AliyunOSSBatchCompletionBlock)(NSArray<NSString *> *successURLs, NSArray<AliyunOSSUploadTask *> *failedTasks);



#pragma mark - AliyunOSSUploadEngine

/// 阿里云 OSS 上传引擎
/// 支持：并发控制、分片上传、实时进度、文件去重、批量上传
@interface AliyunOSSUploadEngine : NSObject

- (instancetype)init NS_UNAVAILABLE;

/// 获取单例
+ (instancetype)sharedEngine;

/// 当前最大并发数（默认 5）
@property (nonatomic, assign) NSUInteger maxConcurrentCount;

/// 分片上传阈值（字节，默认 5MB，超过此大小自动分片）
@property (nonatomic, assign) int64_t multipartUploadThreshold;

/// 分片大小（字节，默认 1MB）
@property (nonatomic, assign) NSUInteger partSize;

/// 最大重试次数（默认 3）
@property (nonatomic, assign) NSUInteger maxRetryCount;

/// 是否启用文件去重（默认 YES）
@property (nonatomic, assign) BOOL deduplicationEnabled;

/// 单次上传超时时间（秒，默认 60）
@property (nonatomic, assign) NSTimeInterval uploadTimeout;

/// PHAsset 图片压缩质量（默认 1.0，范围 0.0~1.0）
@property (nonatomic, assign) CGFloat phAssetImageCompressionQuality;

/// PHAsset 图片最大边长（像素，0 表示不限制，默认 0）
/// 超过时等比缩放，适用于限制上传图片尺寸的场景
@property (nonatomic, assign) CGFloat phAssetImageMaxPixelSize;


#pragma mark - 单任务上传

/// 上传单个任务
/// @param task 上传任务
/// @param progressBlock 进度回调
/// @param completionBlock 完成回调
- (void)uploadTask:(AliyunOSSUploadTask *)task
          progress:(AliyunOSSUploadTaskProgressBlock _Nullable)progressBlock
        completion:(AliyunOSSUploadTaskCompletionBlock _Nullable)completionBlock;

/// 上传单个任务（简化版，无进度回调）
/// @param task 上传任务
/// @param completionBlock 完成回调
- (void)uploadTask:(AliyunOSSUploadTask *)task
        completion:(AliyunOSSUploadTaskCompletionBlock _Nullable)completionBlock;


#pragma mark - 批量上传

/// 批量上传任务
/// @param tasks 上传任务数组
/// @param progressBlock 批量进度回调（主线程）
/// @param completionBlock 全部完成回调（主线程）
- (void)uploadTasks:(NSArray<AliyunOSSUploadTask *> *)tasks
           progress:(AliyunOSSBatchProgressBlock _Nullable)progressBlock
         completion:(AliyunOSSBatchCompletionBlock _Nullable)completionBlock;


#pragma mark - 任务控制

/// 暂停指定任务
- (void)pauseTask:(AliyunOSSUploadTask *)task;

/// 恢复指定任务
- (void)resumeTask:(AliyunOSSUploadTask *)task;

/// 取消指定任务
- (void)cancelTask:(AliyunOSSUploadTask *)task;

/// 取消所有任务
- (void)cancelAllTasks;

/// 当前正在执行的任务数
@property (nonatomic, assign, readonly) NSUInteger activeTaskCount;

/// 当前等待中的任务数
@property (nonatomic, assign, readonly) NSUInteger waitingTaskCount;


#pragma mark - 文件去重

/**
 查询某个任务是否命中已上传缓存。

 去重键由「内容（SHA256）/ 本地路径 + 名称标记 + 目标目录」三部分组成：
 - 同内容但要求不同标记（`-ANN` / `-RAW`）视为不同文件，各自上传，不会拿到对方的 URL；
 - 同内容传到不同目录也视为不同文件，避免文件落到错的目录里。

 @param task 待查询任务（取其 uploadData / uploadFileURL / nameFlag / objectKey）
 @return 命中时返回已上传的 objectKey；未命中返回 nil
 @note 只是查缓存，不会写入，也不会改变任务状态。
 */
- (NSString * _Nullable)cachedObjectKeyForTask:(AliyunOSSUploadTask *)task;

/// 清除去重缓存
- (void)clearDeduplicationCache;


#pragma mark - 进度查询

/// 获取指定任务的当前进度
- (float)progressForTask:(AliyunOSSUploadTask *)task;

/// 获取批量任务的总进度
- (float)totalProgressForTasks:(NSArray<AliyunOSSUploadTask *> *)tasks;

@end

NS_ASSUME_NONNULL_END
