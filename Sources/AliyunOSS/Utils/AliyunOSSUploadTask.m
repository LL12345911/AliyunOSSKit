//
//  AliyunOSSUploadTask.m
//  EngineeringCool
//
//  Created by Mars on 2026/4/24.
//  Copyright © 2026 Mars. All rights reserved.
//

#import "AliyunOSSUploadTask.h"
#import "AliyunOSSFileRequest.h"
#import "MACAddressGenerator.h"
#import <Photos/Photos.h>
#import <UIKit/UIKit.h>

/// 分片上传阈值：5MB
static const int64_t kMultipartUploadThreshold = 5 * 1024 * 1024;
/// 默认分片大小：1MB
static const NSUInteger kDefaultPartSize = 1 * 1024 * 1024;


@interface AliyunOSSUploadTask ()

/// 内部可写的 taskIdentifier
@property (nonatomic, copy, readwrite) NSString *taskIdentifier;

/// 内部可写的重试次数
@property (nonatomic, assign, readwrite) NSUInteger retryCount;

@end


@implementation AliyunOSSUploadTask

#pragma mark - 公共初始化

/// 统一的内部初始化方法，设置所有通用默认值
/// @param objectKey OSS 存储路径
/// @param fileType 文件类型
- (instancetype)initWithObjectKey:(NSString *)objectKey fileType:(AliyunOSSFileType)fileType {
    self = [super init];
    if (!self) return nil;
    
    _taskIdentifier = [MACAddressGenerator nanoID];
    _objectKey = [objectKey copy];
    _fileType = fileType;
    _state = AliyunOSSUploadTaskStateWaiting;
    _progress = 0;
    _partSize = kDefaultPartSize;
    _hybridGroupIndex = -1;
    _retryCount = 0;
    
    return self;
}

#pragma mark - 创建方法

/// 通过 NSData 创建上传任务（图片等）
/// @param data 文件数据
/// @param objectKey OSS 存储路径
/// @param fileType 文件类型
+ (instancetype)taskWithData:(NSData *)data objectKey:(NSString *)objectKey fileType:(AliyunOSSFileType)fileType {
    return [self taskWithData:data objectKey:objectKey fileType:fileType nameFlag:nil];
}

/// 通过 NSData 创建上传任务，并在文件名末尾追加名称标记
/// @param data 文件数据
/// @param objectKey OSS 存储路径（不带标记）
/// @param fileType 文件类型
/// @param nameFlag 名称标记，nil 表示不标记
+ (instancetype)taskWithData:(NSData *)data
                   objectKey:(NSString *)objectKey
                    fileType:(AliyunOSSFileType)fileType
                    nameFlag:(NSString *)nameFlag {
    NSParameterAssert(data != nil);
    NSParameterAssert(objectKey.length > 0);
    
    NSString *keyWithFlag = AliyunOSSObjectKeyByAppendingNameFlag(objectKey, nameFlag);
    AliyunOSSUploadTask *task = [[self alloc] initWithObjectKey:keyWithFlag fileType:fileType];
    task.nameFlag = AliyunOSSSanitizedNameFlag(nameFlag);
    task.uploadData = data;
    task.fileSize = (int64_t)data.length;
    task.isMultipartUpload = (data.length >= kMultipartUploadThreshold);
    return task;
}


/// 通过 UIImage 创建延迟编码的上传任务（Engine 在后台队列处理水印并编码 JPEG）
/// @param image 原始图片
/// @param objectKey OSS 存储路径（不带标记）
/// @param fileType 文件类型
/// @param nameFlag 名称标记，nil 表示不标记
/// @return 上传任务
+ (instancetype)taskWithImage:(UIImage *)image
                    objectKey:(NSString *)objectKey
                     fileType:(AliyunOSSFileType)fileType
                     nameFlag:(NSString * _Nullable)nameFlag {
    NSParameterAssert(image != nil);
    NSParameterAssert(objectKey.length > 0);

    NSString *keyWithFlag = AliyunOSSObjectKeyByAppendingNameFlag(objectKey, nameFlag);
    AliyunOSSUploadTask *task = [[self alloc] initWithObjectKey:keyWithFlag fileType:fileType];
    task.nameFlag = AliyunOSSSanitizedNameFlag(nameFlag);
    task.sourceImage = image;
    return task;
}

/// 通过文件 URL 创建上传任务（文件、视频等）
/// @param fileURL 本地文件 URL
/// @param objectKey OSS 存储路径
/// @param fileType 文件类型
+ (instancetype)taskWithFileURL:(NSURL *)fileURL objectKey:(NSString *)objectKey fileType:(AliyunOSSFileType)fileType {
    return [self taskWithFileURL:fileURL objectKey:objectKey fileType:fileType nameFlag:nil];
}

/// 通过文件 URL 创建上传任务，并在文件名末尾追加名称标记
/// @param fileURL 本地文件 URL
/// @param objectKey OSS 存储路径（不带标记）
/// @param fileType 文件类型
/// @param nameFlag 名称标记，nil 表示不标记
+ (instancetype)taskWithFileURL:(NSURL *)fileURL
                      objectKey:(NSString *)objectKey
                       fileType:(AliyunOSSFileType)fileType
                       nameFlag:(NSString *)nameFlag {
    NSParameterAssert(fileURL != nil);
    NSParameterAssert(objectKey.length > 0);
    
    NSString *keyWithFlag = AliyunOSSObjectKeyByAppendingNameFlag(objectKey, nameFlag);
    AliyunOSSUploadTask *task = [[self alloc] initWithObjectKey:keyWithFlag fileType:fileType];
    task.nameFlag = AliyunOSSSanitizedNameFlag(nameFlag);
    task.uploadFileURL = fileURL;
    
    // 获取文件大小
    NSError *attrError = nil;
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:fileURL.path error:&attrError];
    if (!attrError && attrs) {
        task.fileSize = [attrs fileSize];
    } else {
        // 获取失败时保持默认值 0，后续 Engine 导出后会更新
        NSLog(@"[AliyunOSSUploadTask] 获取文件大小失败: %@, error: %@", fileURL.path, attrError.localizedDescription);
    }
    task.isMultipartUpload = (task.fileSize >= kMultipartUploadThreshold);
    
    return task;
}


/// 通过 PHAsset 创建上传任务（相册图片/视频）
/// @param asset PHAsset 资源
/// @param objectKey OSS 存储路径
/// @param fileType 文件类型（AliyunOSSFileTypeImage 或 AliyunOSSFileTypeVideo）
+ (instancetype)taskWithPHAsset:(PHAsset *)asset objectKey:(NSString *)objectKey fileType:(AliyunOSSFileType)fileType {
    return [self taskWithPHAsset:asset objectKey:objectKey fileType:fileType nameFlag:nil];
}

/// 通过 PHAsset 创建上传任务，并在文件名末尾追加名称标记
/// @param asset PHAsset 资源
/// @param objectKey OSS 存储路径（不带标记）
/// @param fileType 文件类型
/// @param nameFlag 名称标记，nil 表示不标记
+ (instancetype)taskWithPHAsset:(PHAsset *)asset
                      objectKey:(NSString *)objectKey
                       fileType:(AliyunOSSFileType)fileType
                       nameFlag:(NSString *)nameFlag {
    NSParameterAssert(asset != nil);
    NSParameterAssert(objectKey.length > 0);
    
    NSString *keyWithFlag = AliyunOSSObjectKeyByAppendingNameFlag(objectKey, nameFlag);
    AliyunOSSUploadTask *task = [[self alloc] initWithObjectKey:keyWithFlag fileType:fileType];
    task.nameFlag = AliyunOSSSanitizedNameFlag(nameFlag);
    task.phAsset = asset;
    
    // 尝试获取文件大小（PHAsset 没有直接的 fileSize 公开属性，通过 PHImageManager 安全获取；
    // 若获取失败，导出后 Engine 会更新 fileSize）
    task.fileSize = [self _fileSizeForPHAsset:asset];
    task.isMultipartUpload = (task.fileSize >= kMultipartUploadThreshold);
    
    return task;
    
}

#pragma mark - PHAsset 文件大小获取（安全方式）

/// 通过公开 API 安全获取 PHAsset 的文件大小
/// 避免使用 valueForKey:@"fileSize" 等私有 API，防止审核风险
/// @param asset PHAsset 资源
/// @return 文件大小（字节），获取失败返回 0
+ (int64_t)_fileSizeForPHAsset:(PHAsset *)asset {
    __block int64_t fileSize = 0;
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    
    if (asset.mediaType == PHAssetMediaTypeVideo) {
        // 视频资源：通过 AVURLAsset 获取文件大小
        PHVideoRequestOptions *options = [[PHVideoRequestOptions alloc] init];
        options.version = PHVideoRequestOptionsVersionOriginal;
        
        [[PHImageManager defaultManager] requestAVAssetForVideo:asset options:options resultHandler:^(AVAsset * _Nullable avAsset, AVAudioMix * _Nullable audioMix, NSDictionary * _Nullable info) {
            if ([avAsset isKindOfClass:[AVURLAsset class]]) {
                AVURLAsset *urlAsset = (AVURLAsset *)avAsset;
                NSNumber *sizeValue = nil;
                [urlAsset.URL getResourceValue:&sizeValue forKey:NSURLFileSizeKey error:nil];
                fileSize = sizeValue.longLongValue;
            }
            dispatch_semaphore_signal(semaphore);
        }];
    } else {
        // 图片资源：请求原始数据获取大小
        PHImageRequestOptions *options = [[PHImageRequestOptions alloc] init];
        options.synchronous = YES;
        options.deliveryMode = PHImageRequestOptionsDeliveryModeHighQualityFormat;
        options.resizeMode = PHImageRequestOptionsResizeModeNone;
        
        if (@available(iOS 13.0, *)) {
            [[PHImageManager defaultManager] requestImageDataAndOrientationForAsset:asset options:options resultHandler:^(NSData * _Nullable imageData, NSString * _Nullable dataUTI, CGImagePropertyOrientation orientation, NSDictionary * _Nullable info) {
                fileSize = (int64_t)imageData.length;
                dispatch_semaphore_signal(semaphore);
            }];
        } else {
            // 兼容 iOS12 及更低版本，使用旧API
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
            [[PHImageManager defaultManager] requestImageDataForAsset:asset options:options resultHandler:^(NSData * _Nullable imageData, NSString * _Nullable dataUTI, UIImageOrientation orientation, NSDictionary * _Nullable info) {
                fileSize = (int64_t)imageData.length;
                dispatch_semaphore_signal(semaphore);
            }];
#pragma clang diagnostic pop
        }
    }
    
    dispatch_semaphore_wait(semaphore, DISPATCH_TIME_FOREVER);
    return fileSize;
}


#pragma mark - 状态更新

/**
 累加重试次数（由 UploadEngine 在任务失败重试时调用）。
 达到上限后引擎不再重试，直接把错误抛给业务回调。
 */
- (void)incrementRetryCount {
    _retryCount++;
}

/**
 重置重试次数（任务被手动 resume 或重新入队时调用），使其重新获得完整的重试额度。
 */
- (void)resetRetryCount {
    _retryCount = 0;
}


#pragma mark - NSCopying

/// 实现深拷贝，用于任务重试等场景
/// 复制时生成新的 taskIdentifier，重置状态和进度
- (id)copyWithZone:(NSZone *)zone {
    AliyunOSSUploadTask *copy = [[self.class allocWithZone:zone] init];
    
    // 新任务需要新的唯一标识
    copy.taskIdentifier = [MACAddressGenerator nanoID];
    
    // 复制基础属性
    copy.objectKey = [self.objectKey copy];
    copy.nameFlag = [self.nameFlag copy];
    copy.fileType = self.fileType;
    copy.fileSize = self.fileSize;
    copy.partSize = self.partSize;
    copy.hybridGroupIndex = self.hybridGroupIndex;
    copy.isMultipartUpload = self.isMultipartUpload;
    
    // 重置状态和进度（新任务从头开始）
    copy.state = AliyunOSSUploadTaskStateWaiting;
    copy.progress = 0;
    copy.retryCount = 0;
    
    // 深拷贝数据源
    copy.uploadData = [self.uploadData copy];
    copy.sourceImage = self.sourceImage;
    copy.uploadFileURL = [self.uploadFileURL copy];
    copy.phAsset = self.phAsset;  // PHAsset 是线程安全的不可变引用
    
    return copy;
}


#pragma mark - NSObject

/**
 调试描述，打印任务标识、objectKey（含名称标记）、状态、进度、是否分片与文件大小。
 @return 单行描述字符串
 */
- (NSString *)description {
    return [NSString stringWithFormat:@"<AliyunOSSUploadTask: %p, id=%@, key=%@, state=%ld, progress=%.2f, multipart=%@, size=%lld>",
            self, _taskIdentifier, _objectKey, (long)_state, _progress, _isMultipartUpload ? @"YES" : @"NO", _fileSize];
}

/**
 以 taskIdentifier 判等（同一 objectKey 也可能被判为不同任务，例如重试生成的新任务）。
 @param object 待比较对象
 @return 标识相同时返回 YES
 */
- (BOOL)isEqual:(id)object {
    if (self == object) return YES;
    if (![object isKindOfClass:[AliyunOSSUploadTask class]]) return NO;
    return [self.taskIdentifier isEqualToString:((AliyunOSSUploadTask *)object).taskIdentifier];
}

/**
 与 isEqual: 保持一致：以 taskIdentifier 的哈希作为自身哈希，保证放入 NSSet/字典键时行为正确。
 @return 哈希值
 */
- (NSUInteger)hash {
    return [self.taskIdentifier hash];
}

@end
