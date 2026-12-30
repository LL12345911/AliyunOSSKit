//
//  AliyunOSSConfiguration.h
//  AliyunOSSKit
//
//  AliyunOSS 子模块配置：AccessKey、Endpoint、Bucket、外网域名、STS 地址
//  以及宿主账号信息（组织编码 / 用户 ID / 公司 ID）全部由宿主注入，
//  组件源码内不内置任何密钥、域名与环境地址。
//

#import <Foundation/Foundation.h>

@class UIImage;

NS_ASSUME_NONNULL_BEGIN

/// 图片水印处理器：输入原图与上传上下文，返回带水印图片。
/// 返回 nil 或抛出异常时使用原图上传。仅在宿主注册了处理器时生效。
typedef UIImage * _Nullable (^AliyunOSSImageWatermarkHandler)(UIImage *image,
                                                              NSDictionary<NSString *, id> *metadata);

/**
 阿里云 OSS 接入配置（全局单例）。

 ## 使用约定
 - 宿主须在首次调用 `OSSProviderManager` / `AliyunOSSManager` 之前完成配置
   （推荐在 `application:didFinishLaunchingWithOptions:` /
   `loadingModules:` 初始化 OSS 之前统一设置）。
 - 未配置 `accessKeyId` / `secretKeyId` / `endpoint` 时不会创建 OSSClient，
   上传任务会因缺少客户端而失败；因此生产环境必须注入。
 - 配置为进程级单例，运行期修改即时生效（`OSSProviderManager` 重新初始化后使用新值）。

 ## 线程
 配置属性本身不做加锁，仅在启动阶段写入；运行期读取可在任意线程进行。
 */
@interface AliyunOSSConfiguration : NSObject

/// 全局配置单例
+ (instancetype)sharedConfiguration;

/// 请使用 sharedConfiguration
- (instancetype)init NS_UNAVAILABLE;

#pragma mark - 服务端配置（生产必须注入）

/// 阿里云 AccessKey ID
@property (nonatomic, copy, nullable) NSString *accessKeyId;

/// 阿里云 AccessKey Secret
@property (nonatomic, copy, nullable) NSString *secretKeyId;

/// OSS Endpoint，如 `https://oss-cn-hangzhou.aliyuncs.com`
@property (nonatomic, copy, nullable) NSString *endpoint;

/// 上传目标 Bucket 名称（私有读写桶）
@property (nonatomic, copy, nullable) NSString *privateBucketName;

/// 外网访问前缀（公有读桶域名，不含末尾 `/`），用于把 objectKey 拼成访问 URL
@property (nonatomic, copy, nullable) NSString *publicBucketBaseURL;

/// STS 临时凭证接口地址（可选）
/// 为空时 STS 流程直接返回 nil 并回退到固定 AccessKey 方案
@property (nonatomic, copy, nullable) NSString *stsTokenURL;

#pragma mark - 宿主账号信息注入（可选，用于路径与文件名）

/// 当前组织编码提供者：用于 `OSSFolderBuilder` 的 `useCode:YES` 目录前缀
/// 未设置或返回 nil 时，路径中不追加组织编码段
@property (nonatomic, copy, nullable) NSString * _Nullable (^companyCodeProvider)(void);

/// 当前用户 ID 提供者：拼进图片文件名 `-C公司(U用户)`
@property (nonatomic, copy, nullable) NSString * _Nullable (^userIdProvider)(void);

/// 当前公司 ID 提供者：拼进图片文件名 `-C公司(U用户)`
@property (nonatomic, copy, nullable) NSString * _Nullable (^companyIdProvider)(void);

/// 宿主 App 版本号（CFBundleShortVersionString），用于拼设备文件名前缀
/// 由宿主从自身 Info.plist 读取后注入，组件不直接访问宿主 Bundle
@property (nonatomic, copy, nullable) NSString *appVersion;

/// 宿主 App 构建号（CFBundleVersion），用于拼设备文件名前缀
@property (nonatomic, copy, nullable) NSString *appBuildNumber;

/// 可选：上传图片水印处理器。为 nil 时不加水印，保持原有上传流程。
/// 由宿主按需注册（例如宿主接入了 QcoreScanKit/Watermark 时注册盲水印实现）。
/// 处理器在后台队列调用，可能阻塞数秒；失败应返回 nil。
@property (nonatomic, copy, nullable) AliyunOSSImageWatermarkHandler imageWatermarkHandler;

/// 可选：附加到水印元数据的业务字段（公司名、用户名等）。
/// 每次图片水印处理时调用，返回的字典会与配置中的账号字段合并后传给 imageWatermarkHandler。
///
/// 支持字段（全部可选，值为 nil / NSNull / 空字符串 / 空数组 / 空字典时不会写入水印）：
///  - companyCode / companyId / companyName：公司编码、公司 ID、公司名称
///  - userId / userName / realName：用户 ID、登录名、姓名
///  - appVersion / appBuildNumber：App 版本号、构建号
///  - objectKey / nameFlag：上传对象完整路径、名称标记（由上传链路自动补齐，provider 返回会被覆盖）
///  - remark / extra：备注、附加业务信息（建议保持简短，图片容量有限）
///  - 其他自定义业务字段：支持字符串、数字、布尔、数组、字典等 JSON 兼容类型
///
/// 由组件自动生成的字段（provider 无需返回）：
///  - schema / version / truncated：元数据版本与截断标记，宿主返回值不会覆盖
///  - app / uploadTime / traceId：App 标识、上传时间（当前时区 ISO8601）、链路 ID
///  - device{model,system,version} / locale / timeZone：设备与语言时区信息
///  - image{width,height,scale}：图片像素尺寸与缩放倍数
///
/// 合并优先级：配置中的 companyCode / companyId / userId / appVersion / appBuildNumber /
/// objectKey / nameFlag 会覆盖 provider 返回的同名字段；空值字段在合并前自动剔除；folder 与 objectKey 重复，不写入水印。
@property (nonatomic, copy, nullable) NSDictionary<NSString *, id> * _Nullable (^imageWatermarkMetadataProvider)(void);

/// 可选：图片水印嵌入成功后上报/保存完整元数据（含 traceId、uploadTime、账号字段、objectKey 等）。
/// 水印处理器嵌入成功后调用 `AliyunOSSNotifyImageWatermarkRecord` 触发；回调异步派发到独立的后台串行队列，
/// 不阻塞水印嵌入串行队列，请勿同步阻塞（可按 traceId 异步上报服务端索引）。
@property (nonatomic, copy, nullable) void (^imageWatermarkRecordHandler)(NSDictionary<NSString *, id> *metadata);

/// 是否已具备创建 OSSClient 的最小配置（accessKeyId / secretKeyId / endpoint 均非空）
@property (nonatomic, readonly, getter=isClientConfigured) BOOL clientConfigured;

@end

/// 对图片应用可选水印处理器；未注册处理器或处理失败时原样返回。
/// @param image 原始图片
/// @param objectKey 目标 OSS objectKey（可为 nil）
/// @param nameFlag 名称标记（如 -ANN / -RAW，可为 nil）
/// @return 带水印图片；跳过或失败时返回原图
FOUNDATION_EXPORT UIImage * _Nullable AliyunOSSApplyImageWatermark(UIImage * _Nullable image,
                                                                   NSString * _Nullable objectKey,
                                                                   NSString * _Nullable nameFlag);

/// 对图片应用可选水印处理器，并返回是否真正嵌入成功。
/// @param image 原始图片
/// @param objectKey 目标 OSS objectKey（可为 nil）
/// @param nameFlag 名称标记（如 -ANN / -RAW，可为 nil）
/// @param watermarkApplied 输出：YES 表示处理器返回了有效且不同于原图的水印图片；未注册处理器、入参为空或失败时为 NO（可为 NULL）
/// @return 带水印图片；跳过或失败时返回原图
/// @note 传入的 objectKey / nameFlag 会写入水印元数据，调用方应传入最终上传使用的名称
///       （例如已追加 `-WM` 的 objectKey），成功后才会提交改名。
FOUNDATION_EXPORT UIImage * _Nullable AliyunOSSApplyImageWatermarkWithResult(UIImage * _Nullable image,
                                                                             NSString * _Nullable objectKey,
                                                                             NSString * _Nullable nameFlag,
                                                                             BOOL * _Nullable watermarkApplied);

/// 通知宿主记录一次已成功嵌入水印的完整元数据；未注册 recordHandler 或发生异常时静默忽略。
/// @param metadata 完整水印元数据（建议包含 traceId、uploadTime 等追溯字段）。
FOUNDATION_EXPORT void AliyunOSSNotifyImageWatermarkRecord(NSDictionary<NSString *, id> * _Nullable metadata);

NS_ASSUME_NONNULL_END
