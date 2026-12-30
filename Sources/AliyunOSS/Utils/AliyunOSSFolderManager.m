//
//  AliyunOSSFolderManager.m
//  EngineeringCool
//
//  Created by Mars on 2025/8/12.
//  Copyright © 2025 Mars. All rights reserved.
//
//  优化说明：
//  1. OSSFolderBuilder：数据驱动的路径构建器，统一路径拼接逻辑
//  2. 全部旧 C 函数改为调用 OSSFolderBuilder，零改动兼容
//  3. 日期格式化只保留一份（Folder 内部私有），消除之前 3 处重复

#import "AliyunOSSFolderManager.h"
#import "AliyunOSSConfiguration.h"


#pragma mark - ========== 日期格式化缓存（单例，线程安全） ==========

@interface OSSDateFormatterCache : NSObject
+ (instancetype)sharedCache;
- (NSString *)stringFromDate:(NSDate *)date format:(NSString *)format;
@end

@implementation OSSDateFormatterCache {
    NSCache<NSString *, NSDateFormatter *> *_cache;
    dispatch_semaphore_t _lock;
}

/**
 日期格式化器缓存单例。

 NSDateFormatter 的创建与 dateFormat 解析都相当昂贵，而拼接上传路径时节
 每张图都要取一次日期，所以这里按 format 缓存实例复用。

 @return 单例对象
 */
+ (instancetype)sharedCache {
    static OSSDateFormatterCache *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[self alloc] init];
    });
    return instance;
}

/**
 初始化缓存容器，最多保留 10 种格式（实际用到的格式数量远小于此）。
 @return 初始化后的实例
 */
- (instancetype)init {
    if (self = [super init]) {
        _cache = [[NSCache alloc] init];
        _cache.countLimit = 10;  // 最多缓存 10 种格式
        _lock = dispatch_semaphore_create(1);
    }
    return self;
}

/**
 取格式化后的日期字符串（线程安全）。

 固定 `en_US_POSIX` + ISO8601 + 本地时区，避免用户改日历/地区设置后
 把上传目录名写成非公历（如佛历 2569）导致归档错乱。

 @param date 待格式化的日期
 @param format 日期格式，如 `yyyy`、`MM`、`dd`
 @return 格式化结果
 @note 命中缓存时直接复用 formatter；未命中则创建并写入缓存。
       信号量只保护缓存读写，真正格式化在锁外执行，减少阻塞。
 */
- (NSString *)stringFromDate:(NSDate *)date format:(NSString *)format {
    dispatch_semaphore_wait(_lock, DISPATCH_TIME_FOREVER);
    NSDateFormatter *formatter = [_cache objectForKey:format];
    if (!formatter) {
        formatter = [[NSDateFormatter alloc] init];
        formatter.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.timeZone = [NSTimeZone localTimeZone];
        formatter.calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierISO8601];
        formatter.dateFormat = format;
        [_cache setObject:formatter forKey:format];
    }
    dispatch_semaphore_signal(_lock);
    return [formatter stringFromDate:date];
}

@end



#pragma mark - ========== OSSFolderBuilder 实现 ==========

@interface OSSFolderBuilder ()
@property (nonatomic, assign) OSSFolderModule module;
@property (nonatomic, assign) BOOL useCode;
@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy, nullable) NSString *subPath;
@property (nonatomic, assign) OSSFolderDateGranularity dateGranularity;
@end

@implementation OSSFolderBuilder

#pragma mark - 一次性构建（类方法）

/// 一次性构建路径（最简调用，内部转成 builder 链式调用）
/// @param module 模块枚举，决定路径首段（RoadDoctor / RoadMaster / Carol）
/// @param useCode 是否在模块名后追加组织代码
/// @param path 业务子路径，如 @"BridgeTunnel/QuestionImages"
/// @param subPath 末级子路径，如 @"Surrounding"、"Question"，可为 nil
/// @param dateGranularity 日期粒度（无 / 年 / 年月 / 年月日）
/// @return 完整的 OSS 目录路径（不含文件名）
+ (NSString *)folderWithModule:(OSSFolderModule)module
                       useCode:(BOOL)useCode
                          path:(NSString *)path
                      subPath:(NSString *)subPath
              dateGranularity:(OSSFolderDateGranularity)dateGranularity {
    //return [[[[[[[OSSFolderBuilder alloc] initWithModule:module] useCode:useCode] path:path] subPath:subPath] dateGranularity:dateGranularity] build];
    OSSFolderBuilder *builder = [[self alloc] initWithModule:module];
    builder.useCode = useCode;
    builder.path = path;
    builder.subPath = subPath;
    builder.dateGranularity = dateGranularity;
    return [builder build];
}

#pragma mark - 工厂方法

/**
 创建 builder（链式调用的起点）。

 @param module 模块枚举
 @return 尚未 build 的 builder 实例
 */
+ (instancetype)builderWithModule:(OSSFolderModule)module {
    return [[OSSFolderBuilder alloc] initWithModule:module];
}

#pragma mark - 初始化

/**
 指定模块初始化，其余参数取默认值（不追加组织代码、无日期段）。
 @param module 模块枚举
 @return 初始化后的 builder
 */
- (instancetype)initWithModule:(OSSFolderModule)module {
    if (self = [super init]) {
        _module = module;
        _useCode = NO;
        _dateGranularity = OSSFolderDateNone;
    }
    return self;
}

/**
 无参初始化，供「从注册表配置还原 builder」使用（module 稍后通过属性赋值）。
 @return 初始化后的 builder
 */
- (instancetype)init {
    if (self = [super init]) {
        _useCode = NO;
        _dateGranularity = OSSFolderDateNone;
    }
    return self;
}

#pragma mark - 链式配置（返回 self 以便连续调用）

/// 设置模块枚举
/// @param module 模块枚举，决定路径首段
/// @return self
- (instancetype)module:(OSSFolderModule)module {
    _module = module;
    return self;
}

/// 是否在模块名之后追加当前组织代码（[UserSessionManager companyCode]）
/// @param useCode YES 追加
/// @return self
- (instancetype)useCode:(BOOL)useCode {
    _useCode = useCode;
    return self;
}

/// 设置业务子路径，可含多级（如 @"BridgeTunnel/QuestionImages"）
/// @param path 业务子路径
/// @return self
- (instancetype)path:(NSString *)path {
    _path = [path copy];
    return self;
}

/// 设置末级子路径（如 @"Surrounding"），可为 nil
/// @param subPath 末级子路径
/// @return self
- (instancetype)subPath:(NSString *)subPath {
    _subPath = [subPath copy];
    return self;
}

/// 设置日期粒度
/// @param granularity 无 / 年 / 年月 / 年月日
/// @return self
- (instancetype)dateGranularity:(OSSFolderDateGranularity)granularity {
    _dateGranularity = granularity;
    return self;
}

/**
 按顺序拼出最终路径：模块名 / 组织代码 / 业务子路径 / 末级子路径 / 日期段。

 每一段为空时自动跳过，因此不会出现 `RoadDoctor//QuestionImages` 这种空目录。
 @return 以 `/` 分隔的目录路径（不含文件名），所有段都为空时返回空串
 */
- (NSString *)build {
    NSMutableArray<NSString *> *components = [NSMutableArray arrayWithCapacity:1];
    
    // 1. 模块名
    NSString *moduleName = [self _moduleName];
    if (moduleName.length > 0) {
        [components addObject:moduleName];
    }
    
    // 2. 组织代码
    if (_useCode) {
        AliyunOSSConfiguration *config = [AliyunOSSConfiguration sharedConfiguration];
        NSString *code = config.companyCodeProvider ? (config.companyCodeProvider() ?: @"") : @"";
        if (code.length > 0) {
            [components addObject:code];
        }
    }
    
    // 3. 业务子路径
    if (_path.length > 0) {
        [components addObject:_path];
    }
    
    // 4. 末级子路径（如 Surrounding、Question）
    if (_subPath.length > 0) {
        [components addObject:_subPath];
    }
    
    // 5. 日期
    [self _appendDateComponents:components];
    
    return [components componentsJoinedByString:@"/"];
}

#pragma mark - 枚举 → 模块名映射

/**
 模块枚举 → 路径首段的映射。

 @return 模块目录名；未知枚举返回 nil（此时 build 会跳过该段）
 @note 这里是唯一映射表，新增模块只需在此加一条 case，
       与下方 `_buildRegistry` 里的 `module` 字段配合使用。
 */
- (NSString *)_moduleName {
    switch (_module) {
        case OSSFolderModuleDoctor: return @"RoadDoctor";
        case OSSFolderModuleMaster: return @"RoadMaster";
        case OSSFolderModuleCarol:      return @"Carol";
        default: return nil;
    }
}


#pragma mark - 日期处理

/**
 按粒度追加日期段：年为 1 段（yyyy）、年月 2 段、年月日 3 段、None 不追加。

 拆成多级目录而非 `yyyyMMdd` 单段，是为了让 OSS 控制台能按目录层级展开浏览，
 同时单目录下的对象数量不至于过大。
 @param components 正在构建的路径段数组，本方法直接追加
 */
- (void)_appendDateComponents:(NSMutableArray<NSString *> *)components {
    NSDate *now = [NSDate date];
    OSSDateFormatterCache *cache = [OSSDateFormatterCache sharedCache];
    
    switch (_dateGranularity) {
        case OSSFolderDateYear:
            [components addObject:[cache stringFromDate:now format:@"yyyy"]];
            break;
        case OSSFolderDateMonth:
            [components addObject:[cache stringFromDate:now format:@"yyyy"]];
            [components addObject:[cache stringFromDate:now format:@"MM"]];
            break;
        case OSSFolderDateDay:
            [components addObject:[cache stringFromDate:now format:@"yyyy"]];
            [components addObject:[cache stringFromDate:now format:@"MM"]];
            [components addObject:[cache stringFromDate:now format:@"dd"]];
            break;
        case OSSFolderDateNone:
        default:
            break;
    }
}


#pragma mark - 路径注册表（key -> builder 配置）

/**
 按键取路径（外部 C 函数 RoadDoctorDiseaseReportsFolder() 等的统一入口）。

 注册表本身用 dispatch_once 构建一次并常驻内存，每次调用只做一次字典查找
 加一次 builder 拼装，开销可忽略。
 @param key 注册表键，如 @"DiseaseReports"、"BridgeTunnelQuestions"
 @return 拼好的目录路径；key 不存在时返回 nil（调用方需自行兜底，勿直接拼 URL）
 */
+ (NSString *)folderForKey:(NSString *)key {
    // 注册表：每条记录是一个字典，包含 OSSFolderBuilder 的全部参数
    // module / useCode / path / subPath / dateGranularity
    static NSDictionary<NSString *, NSDictionary *> *registry = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        registry = [self _buildRegistry];
    });

    NSDictionary *config = registry[key];
    if (!config) {
        return nil;
    }

    OSSFolderBuilder *builder = [[OSSFolderBuilder alloc] init];
    builder.module    = (OSSFolderModule)[config[@"module"] integerValue];
    builder.useCode   = [config[@"useCode"] boolValue];
    id pathValue = config[@"path"];
    id subPathValue = config[@"subPath"];
    builder.path      = [pathValue isKindOfClass:[NSString class]] ? pathValue : @"";
    builder.subPath   = [subPathValue isKindOfClass:[NSString class]] ? subPathValue : @"";
    builder.dateGranularity = (OSSFolderDateGranularity)[config[@"dateGranularity"] integerValue];
    return [builder build];
}

/**
 构建路径注册表（进程内只执行一次）。

 每条记录等价于一次 builder 配置：module / useCode / path / subPath / dateGranularity。
 用字典表而不是一堆 if-else，是为了让「键 → 目录」的对应关系一眼可查、增删不易出错；
 需要新增业务目录时，在下方加一行即可，无需改动任何拼接逻辑。

 @return key → 配置字典
 */
+ (NSDictionary<NSString *, NSDictionary *> *)_buildRegistry {
    // 数据结构与上面的旧函数一一对应，方便追溯
    return @{
        // ===== 道路医生 =====
        @"BridgeTunnelQuestions":  @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"BridgeTunnel/QuestionImages", @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"BridgeTunnelSense":      @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"BridgeTunnel/SenseImages",     @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"BridgeQiaoMian":         @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"Bridge/QiaoMian",            @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"BridgeQiaoCe":           @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"Bridge/QiaoCe",              @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"BridgeQiaoKong":         @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"Bridge/QiaoKong",            @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"BridgeQuestion":         @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"Bridge/question",           @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"BridgeDealWith":         @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"Bridge/DealWith",           @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"LicenceReport":          @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"AdministrativeLicence/Report",  @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"LicenceFinished":        @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"AdministrativeLicence/Finished", @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"ChiefOrders":            @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"ChiefOrders",               @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"ChiefOrdersDisposals":   @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"ChiefOrdersDisposals",      @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"ScoreReports":           @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"ScoreReports",              @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateNone)},
        @"Flood":                  @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"Flood",                     @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"FloodDisposals":         @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"FloodDisposals",            @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"HighQualityRoad":        @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"HighQualityRoad",           @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"DiggingRepairs":         @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"DiggingRepairs",            @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"ShelterReports":         @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"ShelterReports",            @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"ShelterInfoSurrounding": @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"ShelterInfo",               @"subPath": @"Surrounding",  @"dateGranularity": @(OSSFolderDateYear)},
        @"ShelterInfoQuestion":    @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"ShelterInfo",               @"subPath": @"Question",     @"dateGranularity": @(OSSFolderDateYear)},
        @"UnderbridgeSpacePatrol": @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"UnderbridgeSpacePatrol",    @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"UnderbridgeSpaceBinding":@{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"UnderbridgeSpaceBinding",   @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"UnderbridgeSpaceDisposal":@{@"module":@(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"UnderbridgeSpacePatrol/Disposal", @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"ProjectSupervisionBind": @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"ProjectSupervision",        @"subPath": @"BindPic",      @"dateGranularity": @(OSSFolderDateYear)},
        @"ProjectSupervisionQ":    @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"ProjectSupervision",        @"subPath": @"Question",     @"dateGranularity": @(OSSFolderDateYear)},
        @"ManholeCoverCloseShot":  @{@"module": @(OSSFolderModuleCarol),      @"useCode": @NO,  @"path": @"manholeCover/closeShot",    @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"ManholeCoverDistantView":@{@"module": @(OSSFolderModuleCarol),      @"useCode": @NO,  @"path": @"manholeCover/distantView",  @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"FacilityReview":         @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"FacilityReview",            @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"DiseaseReports":         @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"DiseaseReports",            @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"DiseaseDisposals":       @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"DiseaseDisposals",          @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"ConstructionSiteClockIn":@{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"ConstructionSite/ClockIn",  @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"ConstructionSiteReportPic":@{@"module":@(OSSFolderModuleDoctor),@"useCode": @YES, @"path": @"ConstructionSite/ReportPic",@"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"ConstructionSiteFinishedPic":@{@"module":@(OSSFolderModuleDoctor),@"useCode":@YES, @"path": @"ConstructionSite/FinishedPic",@"subPath":[NSNull null],@"dateGranularity":@(OSSFolderDateYear)},
        @"FileManager":            @{@"module": @(OSSFolderModuleDoctor), @"useCode": @NO,  @"path": @"FileManager",               @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateNone)},
        @"EmergencyWarehouse":     @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"EmergencyWarehouse",        @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},
        @"Dredging":               @{@"module": @(OSSFolderModuleDoctor), @"useCode": @YES, @"path": @"Dredging",                  @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},

        // ===== 路长 =====
        @"RoadMasterDisposal":     @{@"module": @(OSSFolderModuleMaster), @"useCode": @YES, @"path": @"Disposal",                  @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateMonth)},
        @"RoadMasterPublishingTasks":@{@"module":@(OSSFolderModuleMaster),@"useCode":@YES, @"path": @"PublishingTasks",            @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateMonth)},
        @"RoadMasterDiseaseReports":@{@"module":@(OSSFolderModuleMaster),@"useCode":@YES, @"path": @"DiseaseReports",             @"subPath": [NSNull null], @"dateGranularity": @(OSSFolderDateYear)},

    };
}

@end


#pragma mark - ========== 旧版 C 函数实现（兼容转发） ==========
// 每个函数体仅一行，全部委托给 OSSFolderBuilder

#pragma mark - 道路医生

/// 隧道问题图片 → RoadDoctor/{code}/BridgeTunnel/QuestionImages/{year}
NSString *BridgeTunnelQuestionsFolder(void) {
    return [OSSFolderBuilder folderForKey:@"BridgeTunnelQuestions"];
}

/// 隧道感知图片 → RoadDoctor/{code}/BridgeTunnel/SenseImages/{year}
NSString *BridgeTunnelSenseFolder(void) {
    return [OSSFolderBuilder folderForKey:@"BridgeTunnelSense"];
}

/// 桥梁桥面图片 → RoadDoctor/{code}/Bridge/QiaoMian/{year}
NSString *RoadDoctorBridgeQiaoMianFolder(void) {
    return [OSSFolderBuilder folderForKey:@"BridgeQiaoMian"];
}

/// 桥梁桥侧图片 → RoadDoctor/{code}/Bridge/QiaoCe/{year}
NSString *RoadDoctorBridgeQiaoCeFolder(void) {
    return [OSSFolderBuilder folderForKey:@"BridgeQiaoCe"];
}

/// 桥梁桥孔图片 → RoadDoctor/{code}/Bridge/QiaoKong/{year}
NSString *RoadDoctorBridgeQiaoKongFolder(void) {
    return [OSSFolderBuilder folderForKey:@"BridgeQiaoKong"];
}

/// 桥梁问题图片 → RoadDoctor/{code}/Bridge/question/{year}
NSString *RoadDoctorBridgeQuestionFolder(void) {
    return [OSSFolderBuilder folderForKey:@"BridgeQuestion"];
}

/// 桥梁问题处理图片 → RoadDoctor/{code}/Bridge/DealWith/{year}
NSString *RoadDoctorBridgeQuestionDealWithFolder(void) {
    return [OSSFolderBuilder folderForKey:@"BridgeDealWith"];
}

/// 行政许可报告 → RoadDoctor/{code}/AdministrativeLicence/Report/{year}
NSString *RoadDoctorLicenceReportFolder(void) {
    return [OSSFolderBuilder folderForKey:@"LicenceReport"];
}

/// 行政许可完成 → RoadDoctor/{code}/AdministrativeLicence/Finished/{year}
NSString *RoadDoctorLicenceFinishedFolder(void) {
    return [OSSFolderBuilder folderForKey:@"LicenceFinished"];
}

/// 总监令 → RoadDoctor/{code}/ChiefOrders/{year}
NSString *RoadDoctorChiefOrdersFolder(void) {
    return [OSSFolderBuilder folderForKey:@"ChiefOrders"];
}

/// 总监令处置 → RoadDoctor/{code}/ChiefOrdersDisposals/{year}
NSString *RoadDoctorChiefOrdersDisposalsFolder(void) {
    return [OSSFolderBuilder folderForKey:@"ChiefOrdersDisposals"];
}

/// 评分报告 → RoadDoctor/{code}/ScoreReports
NSString *RoadDoctorScoreReportsFolder(void) {
    return [OSSFolderBuilder folderForKey:@"ScoreReports"];
}

/// 防汛 → RoadDoctor/{code}/Flood/{year}
NSString *RoadDoctorFloodFolder(void) {
    return [OSSFolderBuilder folderForKey:@"Flood"];
}

/// 防汛处置 → RoadDoctor/{code}/FloodDisposals/{year}
NSString *RoadDoctorFloodDisposalsFolder(void) {
    return [OSSFolderBuilder folderForKey:@"FloodDisposals"];
}

/// 高品质道路 → RoadDoctor/{code}/HighQualityRoad/{year}
NSString *RoadDoctorHighQualityRoadFolder(void) {
    return [OSSFolderBuilder folderForKey:@"HighQualityRoad"];
}

/// 开挖修复 → RoadDoctor/{code}/DiggingRepairs/{year}
NSString *RoadDoctorDiggingRepairsFolder(void) {
    return [OSSFolderBuilder folderForKey:@"DiggingRepairs"];
}

/// 避险场所报告 → RoadDoctor/{code}/ShelterReports/{year}
NSString *RoadDoctorShelterReportsFolder(void) {
    return [OSSFolderBuilder folderForKey:@"ShelterReports"];
}

/// 避险场所-周边环境 → RoadDoctor/{code}/ShelterInfo/Surrounding/{year}
NSString *RoadDoctorShelterInfoSurroundingFolder(void) {
    return [OSSFolderBuilder folderForKey:@"ShelterInfoSurrounding"];
}

/// 避险场所-问题 → RoadDoctor/{code}/ShelterInfo/Question/{year}
NSString *RoadDoctorShelterInfoQuestionFolder(void) {
    return [OSSFolderBuilder folderForKey:@"ShelterInfoQuestion"];
}

/// 桥下空间巡查 → RoadDoctor/{code}/UnderbridgeSpacePatrol/{year}
NSString *RoadDoctorUnderbridgeSpacePatrolFolder(void) {
    return [OSSFolderBuilder folderForKey:@"UnderbridgeSpacePatrol"];
}

/// 桥下空间绑定 → RoadDoctor/{code}/UnderbridgeSpaceBinding/{year}
NSString *RoadDoctorUnderbridgeSpaceBindingFolder(void) {
    return [OSSFolderBuilder folderForKey:@"UnderbridgeSpaceBinding"];
}

/// 桥下空间处置 → RoadDoctor/{code}/UnderbridgeSpacePatrol/Disposal/{year}
NSString *RoadDoctorUnderbridgeSpaceDisposalFolder(void) {
    return [OSSFolderBuilder folderForKey:@"UnderbridgeSpaceDisposal"];
}

/// 项目监管-绑定图片 → RoadDoctor/{code}/ProjectSupervision/BindPic/{year}
NSString *RoadDoctorProjectSupervisionBindPicFolder(void) {
    return [OSSFolderBuilder folderForKey:@"ProjectSupervisionBind"];
}

/// 项目监管-问题图片 → RoadDoctor/{code}/ProjectSupervision/Question/{year}
NSString *RoadDoctorProjectSupervisionQuestionFolder(void) {
    return [OSSFolderBuilder folderForKey:@"ProjectSupervisionQ"];
}

/// 井盖近景 → Carol/manholeCover/closeShot/{year}
NSString *ManholeCoverCloseShotFolder(void) {
    return [OSSFolderBuilder folderForKey:@"ManholeCoverCloseShot"];
}

/// 井盖远景 → Carol/manholeCover/distantView/{year}
NSString *ManholeCoverDistantViewFolder(void) {
    return [OSSFolderBuilder folderForKey:@"ManholeCoverDistantView"];
}

/// 设施巡查 → RoadDoctor/{code}/FacilityReview/{year}
NSString *RoadDoctorFacilityReviewFolder(void) {
    return [OSSFolderBuilder folderForKey:@"FacilityReview"];
}

/// 病害报告 → RoadDoctor/{code}/DiseaseReports/{year}
NSString *RoadDoctorDiseaseReportsFolder(void) {
    return [OSSFolderBuilder folderForKey:@"DiseaseReports"];
}

/// 病害处置 → RoadDoctor/{code}/DiseaseDisposals/{year}
NSString *RoadDoctorDiseaseDisposalsFolder(void) {
    return [OSSFolderBuilder folderForKey:@"DiseaseDisposals"];
}

/// 施工现场签到 → RoadDoctor/{code}/ConstructionSite/ClockIn/{year}
NSString *RoadDoctorConstructionSiteClockInFolder(void) {
    return [OSSFolderBuilder folderForKey:@"ConstructionSiteClockIn"];
}

/// 施工现场报告图片 → RoadDoctor/{code}/ConstructionSite/ReportPic/{year}
NSString *RoadDoctorConstructionSiteReportPicFolder(void) {
    return [OSSFolderBuilder folderForKey:@"ConstructionSiteReportPic"];
}

/// 施工现场完工图片 → RoadDoctor/{code}/ConstructionSite/FinishedPic/{year}
NSString *RoadDoctorConstructionSiteFinishedPicFolder(void) {
    return [OSSFolderBuilder folderForKey:@"ConstructionSiteFinishedPic"];
}

/// 文件管理器 → RoadDoctor/FileManager
NSString *RoadDoctorFileManagerFolder(void) {
    return [OSSFolderBuilder folderForKey:@"FileManager"];
}

/// 应急仓库报告 → RoadDoctor/{code}/EmergencyWarehouse/{year}
NSString *EmergencyWarehouseReportsFolder(void) {
    return [OSSFolderBuilder folderForKey:@"EmergencyWarehouse"];
}

/// 清淤 → RoadDoctor/{code}/Dredging/{year}
NSString *DredgingFolder(void) {
    return [OSSFolderBuilder folderForKey:@"Dredging"];
}


#pragma mark - 路长

/// 路长处置图片 → RoadMaster/{code}/Disposal/{year}/{month}
NSString *RoadMasterDisposalImageFolder(void) {
    return [OSSFolderBuilder folderForKey:@"RoadMasterDisposal"];
}

/// 路长发布任务 → RoadMaster/{code}/PublishingTasks/{year}/{month}
NSString *RoadMasterPublishingTasksFolder(void) {
    return [OSSFolderBuilder folderForKey:@"RoadMasterPublishingTasks"];
}

/// 路长病害报告 → RoadMaster/{code}/DiseaseReports/{year}
NSString *RoadMasterDiseaseReportsFolder(void) {
    return [OSSFolderBuilder folderForKey:@"RoadMasterDiseaseReports"];
}

