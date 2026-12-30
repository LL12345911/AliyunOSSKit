//
//  AliyunOSSFileRequest.h
//  EngineeringCool
//
//  Created by Mars on 2021/6/3.
//  Copyright © 2021 Mars. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@class PHAsset;

#pragma mark - 名称标记（Name Flag）

/**
 名称标记常量 —— 写在文件名末尾、扩展名之前，用于在 OSS 地址上直接看出「这张图的业务属性」。

 示例：
     RoadDoctor/DiseaseReports/2026/12/01/20261201131130000-iPhone17.2V7.1.6(2)-UUID-C17(U18)-ANN.jpg
                                                                      时间/设备/版本 ─┘  └ 用户 ┘ └标记┘

 内置 `-ANN`（含标注）、`-RAW`（原图）、`-WM`（已嵌入盲水印，成功嵌入后由上传链路自动追加）；
 除内置取值外，业务可自定义任意标记（如 @"-DONE"、@"-V2"、@"-HDR"），
 只允许 `-`、字母、数字、下划线，其他字符会被 AliyunOSSSanitizedNameFlag 过滤。
 */

/// 含标注（标注框已烘焙进图片）
FOUNDATION_EXPORT NSString * const AliyunOSSNameFlagAnnotated;

/// 不含标注（原图 / 未烘焙）
FOUNDATION_EXPORT NSString * const AliyunOSSNameFlagUnannotated;

/// 已嵌入盲水印
FOUNDATION_EXPORT NSString * const AliyunOSSNameFlagWatermark;

/**
 过滤名称标记中的非法字符，只保留 `-`、字母、数字、下划线。

 @param nameFlag 原始标记，可为 nil
 @return 可安全拼进 objectKey 的标记；入参为 nil 或空串时返回空串
 @note objectKey 中出现 `/` 会触发 OSS 的 `Object key invalid` 错误，
       空白字符会导致 URL 解析异常，因此统一在此处过滤，调用方无需自行处理。
 */
FOUNDATION_EXPORT NSString *AliyunOSSSanitizedNameFlag(NSString * _Nullable nameFlag);

/**
 把名称标记拼到任意 objectKey 的文件名末尾（扩展名之前）。

 @param objectKey 原始 objectKey，可为 nil
 @param nameFlag  名称标记，可为 nil
 @return 带标记的 objectKey；objectKey 为空或标记为空时原样返回
 @note 适用于「objectKey 由业务自己拼」的所有场景（单文件上传、单任务上传、自定义目录规则等）。
 与 AliyunOSSFileRequest 的各 *NameFlagArr 共用同一套过滤与拼接规则，因此命名格式始终一致：
 `dir/name-flag.jpg`；objectKey 没有扩展名时直接追加在末尾。
 */
FOUNDATION_EXPORT NSString *AliyunOSSObjectKeyByAppendingNameFlag(NSString * _Nullable objectKey, NSString * _Nullable nameFlag);

/**
 在名称标记末尾追加水印标记 `-WM`（已有则原样返回）。

 @param nameFlag 原始名称标记，可为 nil
 @return 追加水印标记后的名称标记，如 `-ANN` → `-ANN-WM`、nil → `-WM`
 */
FOUNDATION_EXPORT NSString *AliyunOSSNameFlagByAppendingWatermark(NSString * _Nullable nameFlag);

/**
 在 objectKey 的文件名末尾（扩展名之前）追加水印标记 `-WM`，已有则原样返回。

 @param objectKey 原始 objectKey，可为 nil
 @return 带水印标记的 objectKey；objectKey 为空时原样返回
 @note 例：`dir/a-ANN.jpg` → `dir/a-ANN-WM.jpg`；不会重复追加 `-WM`。
 */
FOUNDATION_EXPORT NSString *AliyunOSSObjectKeyByAppendingWatermarkNameFlag(NSString * _Nullable objectKey);

/**
 解析某个位置实际生效的名称标记。

 @param flagArr         逐项标记数组，可为 nil
 @param index           元素下标
 @param defaultNameFlag 兜底标记，可为 nil
 @return 逐项标记优先（`NSNull` / 空串视为未指定），其次兜底标记；都没有时返回 nil
 @note 这是「逐项标记 > 兜底标记 > 无标记」这条规则的唯一实现，
       `AliyunOSSFileRequest` 与上传实现都走它，避免多处规则漂移。
 */
FOUNDATION_EXPORT NSString * _Nullable AliyunOSSResolveNameFlag(NSArray * _Nullable flagArr,
                                                               NSUInteger index,
                                                               NSString * _Nullable defaultNameFlag);


#pragma mark - AliyunOSSFileRequest

/**
 阿里云上传配置对象（V2 上传引擎的入参）。

 ## 概述
 一个 request 描述三件事：
 - **传什么**：`imageArr`（UIImage / PHAsset）、`fileArr`（NSURL）、`videoArr`（NSURL）、`hybridArr`（混合分组，可同时包含以上三种）
 - **传到哪**：`imageFolder` / `fileFolder` / `videoFolder` / `hybridFolderArr`；为空时落到 bucket 根目录，建议始终使用 AliyunOSSFolderManager 提供的方法
 - **怎么传**：并发数、去重开关、分片开关、图片压缩质量

 ## 名称标记
 四类数组各有一份与之逐项对应的 `*NameFlagArr`，用于把业务属性写进文件名：

 ```objc
 AliyunOSSFileRequest *request = [[AliyunOSSFileRequest alloc] init];
 request.imageArr = @[annotatedImage, plainImage];
 request.imageFolder = RoadDoctorDiseaseReportsFolder();
 request.imageNameFlagArr = @[AliyunOSSNameFlagAnnotated, AliyunOSSNameFlagUnannotated];
 request.defaultNameFlag = AliyunOSSNameFlagUnannotated;   // 可选：未逐项指定的兜底

 [[AliyunOSSManager sharedManager] uploadV2:request progress:nil success:^(NSArray<NSString *> *images, NSArray<NSArray<NSString *> *> *hybrid, NSArray<NSString *> *files, NSArray<NSString *> *videos, NSArray<NSString *> *total) {
     // images[0] → ...-ANN.jpg   images[1] → ...-RAW.jpg
 } failure:^(NSArray<NSString *> *failedURLs, NSArray<NSError *> *errors, NSArray<NSString *> *partialSuccessURLs) {
 }];
 ```

 标记解析优先级：**逐项标记 > defaultNameFlag > 无标记（保持旧命名）**。

 ## 注意事项
 - 各 `*NameFlagArr` 数量不足时，多出来的文件按「无标记」处理，不会错位到别的文件上
 - 数组元素可以是 `NSNull`，表示「这一项不标记」，便于与业务数据一一对齐
 - `hybridNameFlagArr` 是「数组的数组」，内层与 `hybridArr` 的分组、顺序严格一致
 */
@interface AliyunOSSFileRequest : NSObject

#pragma mark 上传内容

/**
 混合分组数组，内层元素可以是 `UIImage` / `PHAsset` / `NSURL`。

 用于「同一批上传要落到多个目录、并按分组回调」的场景，
 结果通过 `uploadV2` 的 `hybridArr` 按同样分组返回。

 示例：`@[@[img1, img2], @[fileURL1]]`
 */
@property (nonatomic, copy, nullable) NSArray<NSArray *> *hybridArr;

/**
 混合分组的目录数组，与 `hybridArr` 逐组对应。

 示例：`@[@"RoadDoctor/PatrolImgs", @"RoadDoctor/PatrolFiles"]`
 数量不足时，多出来的组统一使用第一个目录。
 */
@property (nonatomic, copy, nullable) NSArray<NSString *> *hybridFolderArr;

/**
 混合分组的名称标记，与 `hybridArr` 逐组、逐项对应（「数组的数组」）。

 示例：
 ```
 hybridArr         = @[@[img1, img2], @[img3]]
 hybridNameFlagArr = @[@[@"-ANN", @"-RAW"], @[@"-RAW"]]
 ```
 元素可以是 `NSNull`（该项不标记）；数量不足按无标记处理。
 */
@property (nonatomic, copy, nullable) NSArray<NSArray *> *hybridNameFlagArr;

/**
 图片数组，元素可以是 `UIImage` 或 `PHAsset`。

 上传后通过 `uploadV2` 的 `imagesArr` 回调返回 URL。
 */
@property (nonatomic, copy, nullable) NSArray *imageArr;

/**
 图片目录，如 `RoadDoctor/PatrolImgs`。

 默认值为 `AppUpload/Images/yyyy/MM/dd`（由 init 生成）。
 */
@property (nonatomic, copy) NSString *imageFolder;

/**
 图片名称标记，与 `imageArr` 逐项对应。

 示例：`@[AliyunOSSNameFlagAnnotated, AliyunOSSNameFlagUnannotated]`
 元素可以是 `NSNull`；数量不足按无标记处理。
 */
@property (nonatomic, copy, nullable) NSArray<NSString *> *imageNameFlagArr;

/**
 文件数组，元素为 `NSURL`（本地文件 URL）。

 上传后通过 `uploadV2` 的 `filesArr` 回调返回 URL。
 @note 文件名沿用本地文件名（会做百分号解码），可用 `fileNameFlagArr` 追加标记。
 */
@property (nonatomic, copy, nullable) NSArray<NSURL *> *fileArr;

/**
 文件目录，默认 `AppUpload/Files/yyyy/MM/dd`（由 init 生成）。
 */
@property (nonatomic, copy) NSString *fileFolder;

/**
 文件名称标记，与 `fileArr` 逐项对应；元素可以是 `NSNull`。
 */
@property (nonatomic, copy, nullable) NSArray<NSString *> *fileNameFlagArr;

/**
 视频数组，元素为 `NSURL`（本地视频 URL）。

 上传后通过 `uploadV2` 的 `vediosArr` 回调返回 URL。
 */
@property (nonatomic, copy, nullable) NSArray<NSURL *> *videoArr;

/**
 视频目录，默认 `AppUpload/Vedio/yyyy/MM/dd`（由 init 生成）。
 */
@property (nonatomic, copy) NSString *videoFolder;

/**
 视频名称标记，与 `videoArr` 逐项对应；元素可以是 `NSNull`。
 */
@property (nonatomic, copy, nullable) NSArray<NSString *> *videoNameFlagArr;

/**
 兜底名称标记：所有「未逐项指定标记」的上传文件都会使用它。

 适用于整批文件属性一致的场景（如整批都是标注图，只写一个 `-ANN` 即可）。
 @note 逐项标记优先；本属性为 nil 时不打标记，保持旧命名。
 */
@property (nonatomic, copy, nullable) NSString *defaultNameFlag;


#pragma mark 上传参数（V2 引擎）

/// 最大并发数（默认 0，表示沿用引擎全局配置，默认 5）
@property (nonatomic, assign) NSUInteger maxConcurrentCount;

/// 是否启用文件去重（默认 YES，按文件内容 MD5 去重）
@property (nonatomic, assign) BOOL deduplicationEnabled;

/// 是否启用分片上传（默认 YES，超过引擎阈值自动分片）
@property (nonatomic, assign) BOOL multipartUploadEnabled;

/// 图片压缩质量（默认 0.9，范围 0.0 ~ 1.0）
@property (nonatomic, assign) CGFloat imageCompressionQuality;


#pragma mark 方法

/**
 取某个位置实际生效的名称标记。

 @param index   元素下标
 @param flagArr 该类数组对应的逐项标记数组，可为 nil
 @return 逐项标记优先，其次 `defaultNameFlag`，都没有时返回 nil
 @note 供上传实现内部复用；业务侧一般不需要直接调用，但自定义上传流程时可用它保持同一套规则。
 */
- (nullable NSString *)nameFlagForElementAtIndex:(NSUInteger)index flagArr:(nullable NSArray<NSString *> *)flagArr;

/**
 获取当前时间字符串。

 @param format 时间格式，如 `yyyyMMddHHmmssSSS`
 @return 按本地时区格式化的当前时间字符串
 */
- (NSString *)getCurrentTimes:(NSString *)format;

@end

NS_ASSUME_NONNULL_END
