//
//  AliyunOSSUploadTask.h
//  EngineeringCool
//
//  Created by Mars on 2026/4/24.
//  Copyright © 2026 Mars. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@class PHAsset;
@class UIImage;

#pragma mark - 上传任务状态

typedef NS_ENUM(NSInteger, AliyunOSSUploadTaskState) {
    AliyunOSSUploadTaskStateWaiting    = 0,  // 等待中
    AliyunOSSUploadTaskStateUploading  = 1,  // 上传中
    AliyunOSSUploadTaskStatePaused     = 2,  // 已暂停
    AliyunOSSUploadTaskStateCompleted  = 3,  // 已完成
    AliyunOSSUploadTaskStateFailed     = 4,  // 失败
    AliyunOSSUploadTaskStateCancelled  = 5,  // 已取消
};

#pragma mark - 文件类型

typedef NS_ENUM(NSInteger, AliyunOSSFileType) {
    AliyunOSSFileTypeImage  = 0,  // 图片
    AliyunOSSFileTypeVideo  = 1,  // 视频
    AliyunOSSFileTypeFile   = 2,  // 通用文件
};

#pragma mark - 任务回调
/**
 单个上传任务进度回调
 
 @param progress    上传进度，范围 0.0 ~ 1.0
 @param bytesSent   已发送的字节数
 @param totalBytes  文件总字节数
 */
typedef void (^AliyunOSSUploadTaskProgressBlock)(float progress, int64_t bytesSent, int64_t totalBytes);

/**
 单个上传任务完成回调
 
 @param objectKey 上传成功后的 OSS ObjectKey，失败时为 nil
 @param fileURL   上传成功后的外网访问 URL，失败时为 nil
 @param error     上传失败的错误信息，成功时为 nil
 */
typedef void (^AliyunOSSUploadTaskCompletionBlock)(NSString * _Nullable objectKey, NSString * _Nullable fileURL, NSError * _Nullable error);



#pragma mark - AliyunOSSUploadTask

/**
 单个文件的上传任务，封装上传所需的所有信息。

 ## 概述
 Task 是「一个文件的一次上传」的完整描述：数据源（`uploadData` / `uploadFileURL` / `phAsset` 三选一）、
 目标路径（`objectKey`）、类型（`fileType`）以及运行期状态（`state` / `progress` / `error`）。

 一般不需要手动创建，`AliyunOSSManager` 会根据 `AliyunOSSFileRequest` 自动生成；
 需要完全自控路径时可直接用下面的工厂方法建 Task，再交给 `AliyunOSSUploadEngine` 上传。

 ## 名称标记
 工厂方法的 `nameFlag:` 参数会把标记拼到 `objectKey` 的文件名末尾（扩展名之前），
 与 `AliyunOSSFileRequest` 的 `*NameFlagArr` 使用同一套规则，因此两条路径产出的命名格式一致：

 ```objc
 // 业务自己拼路径时，也能带上标记
 NSString *key = [NSString stringWithFormat:@"%@/%@.jpg", folder, name];
 AliyunOSSUploadTask *task = [AliyunOSSUploadTask taskWithData:data
                                                     objectKey:key
                                                      fileType:AliyunOSSFileTypeImage
                                                      nameFlag:AliyunOSSNameFlagAnnotated];
 // task.objectKey → folder/name-ANN.jpg
 ```

 标记会同时写入 `nameFlag` 属性，便于在回调/日志里回溯这张图为什么这样命名。
 */
@interface AliyunOSSUploadTask : NSObject<NSCopying>


/// 唯一标识符（用于去重和任务管理）
@property (nonatomic, copy, readonly) NSString *taskIdentifier;

/// 文件类型
@property (nonatomic, assign) AliyunOSSFileType fileType;

/// OSS 存储路径 (objectKey)
@property (nonatomic, copy) NSString *objectKey;

/// 名称标记（如 `-ANN` / `-RAW`），已体现在 objectKey 中；nil 表示无标记
/// @note 由工厂方法的 nameFlag: 参数写入，Engine 不解析它，仅用于日志与排查
@property (nonatomic, copy, nullable) NSString *nameFlag;

/// 文件外网访问 URL
@property (nonatomic, copy, nullable) NSString *fileURL;

/// 原始数据（UIImage 压缩后的 NSData）
@property (nonatomic, strong, nullable) NSData *uploadData;

/// 文件 URL（用于文件路径上传）
@property (nonatomic, strong, nullable) NSURL *uploadFileURL;

/// PHAsset（用于相册资源上传，Engine 内部负责导出为文件/数据）
@property (nonatomic, strong, nullable) PHAsset *phAsset;

/// 待处理的 UIImage（当宿主启用水印时，由 Engine 在后台队列嵌入水印并编码后写入 uploadData）
@property (nonatomic, strong, nullable) UIImage *sourceImage;

/// 文件大小（字节）
@property (nonatomic, assign) int64_t fileSize;

/// 当前状态
@property (nonatomic, assign) AliyunOSSUploadTaskState state;

/// 上传进度 0.0 ~ 1.0
@property (nonatomic, assign) float progress;

/// 是否使用分片上传（文件大小超过阈值时自动开启）
@property (nonatomic, assign) BOOL isMultipartUpload;

/// 分片大小（默认 1MB，仅分片上传有效）
@property (nonatomic, assign) NSUInteger partSize;

/// 所属混合分组索引（-1 表示不属于混合分组）
@property (nonatomic, assign) NSInteger hybridGroupIndex;

/// 重试次数
@property (nonatomic, assign, readonly) NSUInteger retryCount;

/// 错误信息
@property (nonatomic, strong, nullable) NSError *error;

/// 单任务进度回调
@property (nonatomic, copy, nullable) AliyunOSSUploadTaskProgressBlock taskProgressBlock;

/// 单任务完成回调
@property (nonatomic, copy, nullable) AliyunOSSUploadTaskCompletionBlock taskCompletionBlock;




#pragma mark - 创建方法

/**
 通过 NSData 创建上传任务（图片等）

 @param data 文件数据
 @param objectKey OSS 存储路径
 @param fileType 文件类型
 @return 上传任务
 */
+ (instancetype)taskWithData:(NSData *)data objectKey:(NSString *)objectKey fileType:(AliyunOSSFileType)fileType;

/**
 通过 NSData 创建上传任务，并在文件名末尾追加名称标记

 @param data 文件数据
 @param objectKey OSS 存储路径（不带标记）
 @param fileType 文件类型
 @param nameFlag 名称标记，如 `AliyunOSSNameFlagAnnotated`；nil 时等同于不带标记的版本
 @return 上传任务，其中 `objectKey` 已带上标记
 */
+ (instancetype)taskWithData:(NSData *)data
                   objectKey:(NSString *)objectKey
                    fileType:(AliyunOSSFileType)fileType
                    nameFlag:(NSString * _Nullable)nameFlag;

/// 通过 UIImage 创建延迟编码的上传任务（Engine 在后台队列处理水印并编码 JPEG）
/// @param image 原始图片
/// @param objectKey OSS 存储路径（不带标记）
/// @param fileType 文件类型
/// @param nameFlag 名称标记，nil 表示不标记
/// @return 上传任务
+ (instancetype)taskWithImage:(UIImage *)image
                    objectKey:(NSString *)objectKey
                     fileType:(AliyunOSSFileType)fileType
                     nameFlag:(NSString * _Nullable)nameFlag;

/**
 通过文件 URL 创建上传任务（文件、视频等）

 @param fileURL 本地文件 URL
 @param objectKey OSS 存储路径
 @param fileType 文件类型
 @return 上传任务
 */
+ (instancetype)taskWithFileURL:(NSURL *)fileURL objectKey:(NSString *)objectKey fileType:(AliyunOSSFileType)fileType;

/**
 通过文件 URL 创建上传任务，并在文件名末尾追加名称标记

 @param fileURL 本地文件 URL
 @param objectKey OSS 存储路径（不带标记）
 @param fileType 文件类型
 @param nameFlag 名称标记；nil 时等同于不带标记的版本
 @return 上传任务，其中 `objectKey` 已带上标记
 */
+ (instancetype)taskWithFileURL:(NSURL *)fileURL
                      objectKey:(NSString *)objectKey
                       fileType:(AliyunOSSFileType)fileType
                       nameFlag:(NSString * _Nullable)nameFlag;

/**
 通过 PHAsset 创建上传任务（相册图片/视频）

 @param asset PHAsset 资源
 @param objectKey OSS 存储路径
 @param fileType 文件类型（AliyunOSSFileTypeImage 或 AliyunOSSFileTypeVideo）
 @return 上传任务
 */
+ (instancetype)taskWithPHAsset:(PHAsset *)asset objectKey:(NSString *)objectKey fileType:(AliyunOSSFileType)fileType;

/**
 通过 PHAsset 创建上传任务，并在文件名末尾追加名称标记

 @param asset PHAsset 资源
 @param objectKey OSS 存储路径（不带标记）
 @param fileType 文件类型（AliyunOSSFileTypeImage 或 AliyunOSSFileTypeVideo）
 @param nameFlag 名称标记，如 `AliyunOSSNameFlagAnnotated`；nil 时等同于不带标记的版本
 @return 上传任务，其中 `objectKey` 已带上标记
 */
+ (instancetype)taskWithPHAsset:(PHAsset *)asset
                      objectKey:(NSString *)objectKey
                       fileType:(AliyunOSSFileType)fileType
                       nameFlag:(NSString * _Nullable)nameFlag;


#pragma mark - 状态更新（仅 Engine 内部调用）

/// 增加重试次数
- (void)incrementRetryCount;

/// 重置重试次数
- (void)resetRetryCount;

@end

NS_ASSUME_NONNULL_END
