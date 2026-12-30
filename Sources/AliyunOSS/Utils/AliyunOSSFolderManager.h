//
//  AliyunOSSFolderManager.h
//  EngineeringCool
//
//  Created by Mars on 2025/8/12.
//  Copyright © 2025 Mars. All rights reserved.
//
//
//  优化说明：
//  1. 新增 OSSFolderBuilder 统一路径构建器，数据驱动，告别重复代码
//  2. 保留全部旧 C 函数签名，零改动兼容外部调用方
//  3. 新增代码支持中文注释，无需改动已有英文注释

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN


#pragma mark - ========== 路径构建器（推荐使用） ==========

/// OSS 业务模块
typedef NS_ENUM(NSInteger, OSSFolderModule) {
    OSSFolderModuleDoctor = 0,  // 道路医生 → RoadDoctor
    OSSFolderModuleMaster = 1,  // 路长     → RoadMaster
    OSSFolderModuleCarol      = 3,  // 井盖     → Carol
};

/// 路径日期粒度
typedef NS_ENUM(NSInteger, OSSFolderDateGranularity) {
    OSSFolderDateNone  = 0,  // 不追加日期
    OSSFolderDateYear  = 1,  // 追加年份 yyyy
    OSSFolderDateMonth = 2,  // 追加年月 yyyy/MM
    OSSFolderDateDay   = 3,  // 追加年月 yyyy/MM/dd
};

/// OSS 文件夹路径构建器
/// 使用方式：
///   [OSSFolderBuilder folderForKey:@"BridgeTunnelQuestions"]                          → 通过 key 直接取
///   [[OSSFolderBuilder builderWithModule:OSSFolderModuleDoctor] ...]               → 类方法 + 链式
///   [[OSSFolderBuilder alloc] initWithModule:OSSFolderModuleDoctor] ...]           → 实例方法 + 链式
@interface OSSFolderBuilder : NSObject

#pragma mark - 链式构建
/// 类方法创建构建器：指定业务模块
/// @param module 模块枚举
/// @return 可继续链式调用的 builder
+ (instancetype)builderWithModule:(OSSFolderModule)module;

/// 便捷初始化：指定业务模块
/// @param module 模块枚举，如 OSSFolderModuleDoctor / OSSFolderModuleMaster
- (instancetype)initWithModule:(OSSFolderModule)module;

/// 链式构建：指定业务模块前缀
/// @param module 模块枚举，如 OSSFolderModuleDoctor / OSSFolderModuleMaster
- (instancetype)module:(OSSFolderModule)module;

/// 链式构建：是否在模块后追加组织代码（如 [UserSessionManager companyCode]）
- (instancetype)useCode:(BOOL)useCode;

/// 链式构建：指定业务子路径
/// @param path 子路径，如 @"BridgeTunnel/QuestionImages"，支持多级（用 / 分隔）
- (instancetype)path:(NSString *)path;

/// 链式构建：是否追加末级子路径（如 "Surrounding"、"Question"）
- (instancetype)subPath:(NSString * _Nullable)subPath;

/// 链式构建：设置日期粒度
- (instancetype)dateGranularity:(OSSFolderDateGranularity)granularity;

/// 构建最终路径
- (NSString *)build;


#pragma mark - 便捷类方法

/// 一次性构建：指定模块并生成完整路径（最简调用）
/// @param module 模块枚举
/// @param useCode 是否追加组织代码
/// @param path    业务子路径，如 @"BridgeTunnel/QuestionImages"
/// @param dateGranularity 日期粒度
/// @param subPath 一次性构建：带末级子路径（如 "Surrounding"、"Question"）
/// @return 完整的 OSS objectKey 路径
+ (NSString *)folderWithModule:(OSSFolderModule)module
                       useCode:(BOOL)useCode
                          path:(NSString *)path
                      subPath:(NSString * _Nullable)subPath
              dateGranularity:(OSSFolderDateGranularity)dateGranularity;



#pragma mark - 注册表查询
/// 便捷方法：通过预注册的 key 获取路径（如 "BridgeTunnelQuestions"、"Flood" 等）
/// @param key  预定义的文件夹 key
/// @return     完整的 OSS objectKey 路径
+ (NSString *)folderForKey:(NSString *)key;


@end


#pragma mark - 道路医生
/**
 厦门桥梁地道【发现问题】图片地址
 @Discussion 文件地址 --  `RoadDoctor/BridgeTunnel/QuestionImages/021QPGLS/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable BridgeTunnelQuestionsFolder(void);

/**
 厦门桥梁地道【现场图片】图片地址
 @Discussion 文件地址 --  `RoadDoctor/BridgeTunnel/SenseImages/021QPGLS/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable BridgeTunnelSenseFolder(void);

/**
 道路医生【桥梁巡查 ---  桥面图片】图片地址
 @Discussion 文件地址 --  `RoadDoctor/Bridge/021QPGLS/QiaoMian/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorBridgeQiaoMianFolder(void);

/**
 道路医生【桥梁巡查 ---   桥侧图片】图片地址
 @Discussion 文件地址 --  `RoadDoctor/Bridge/021QPGLS/QiaoCe/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorBridgeQiaoCeFolder(void);

/**
 道路医生【桥梁巡查 ---   桥孔图片】图片地址
 @Discussion 文件地址 --  `RoadDoctor/Bridge/021QPGLS/QiaoKong/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorBridgeQiaoKongFolder(void);

/**
 道路医生【桥梁巡查 ---   桥梁问题图片】图片地址
 @Discussion 文件地址 --  `RoadDoctor/Bridge/021QPGLS/question/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorBridgeQuestionFolder(void);

/**
 道路医生【桥梁巡查 ---   桥梁问题处置图片】图片地址
 @Discussion 文件地址 --  `RoadDoctor/Bridge/021QPGLS/DealWith/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorBridgeQuestionDealWithFolder(void);


/**
 道路医生【行政许可 ---  上报】图片地址
 @Discussion 文件地址 --  `RoadDoctor/AdministrativeLicence/Report/021QPGLS/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorLicenceReportFolder(void);

/**
 道路医生【行政许可 ---  处置】图片地址
 @Discussion 文件地址 --  `RoadDoctor/AdministrativeLicence/Finished/021QPGLS/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorLicenceFinishedFolder(void);

/**
 道路医生【路政执法 ---  上报】图片地址
 @Discussion 文件地址 --  `RoadDoctor/ChiefOrders/021QPGLS/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorChiefOrdersFolder(void);

/**
 道路医生【路政执法 ---  处置】图片地址
 @Discussion 文件地址 --  `RoadDoctor/ChiefOrdersDisposals/021QPGLS/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorChiefOrdersDisposalsFolder(void);

/**
 道路医生【评分 ---  上报】图片地址
 @Discussion 文件地址 --  `RoadDoctor/ScoreReports/021QPGLS/2021/_road_Name`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorScoreReportsFolder(void);

/**
 道路医生【防汛防台 ---  图片】图片地址
 @Discussion 文件地址 --  `RoadDoctor/Flood/021QPGLS/2021`  caroltech/RoadDoctor/Flood old
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorFloodFolder(void);

/**
 道路医生【防汛防台 ---  处置图片】图片地址
 @Discussion 文件地址 --  `RoadDoctor/FloodDisposals/021QPGLS/2021`  RoadDoctor/DiseaseDisposals old
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorFloodDisposalsFolder(void);

/**
 道路医生【精品示范路 ---  处置图片】图片地址
 @Discussion 文件地址 --  `RoadDoctor/HighQualityRoad/021QPGLS/2021/_roadName`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorHighQualityRoadFolder(void);

/**
 道路医生【掘路修复 ---  处置图片】图片地址
 @Discussion 文件地址 --  `RoadDoctor/DiggingRepairs/021QPGLS/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorDiggingRepairsFolder(void);

/**
 道路医生【候车亭问题  --  上报-图片】图片地址
 
 @Discussion 文件地址 --  `RoadDoctor/ShelterReports/021QPGLS/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorShelterReportsFolder(void);

/**
 道路医生【候车厅（候车亭） ---  正面图片】图片地址
 
 @Discussion 文件地址 --  `RoadDoctor/ShelterInfo/021QPGLS/2021/Surrounding`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorShelterInfoSurroundingFolder(void);

/**
 道路医生【候车厅（候车亭） ---  问题图片】图片地址
 
 @Discussion 文件地址 --  `RoadDoctor/ShelterInfo/021QPGLS/2021/Question`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorShelterInfoQuestionFolder(void);

/**
 道路医生【桥下空间  --  上报图片】图片地址
 
 @Discussion 文件地址 --  `RoadDoctor/SUnderbridgeSpacePatrol/021QPGLS/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorUnderbridgeSpacePatrolFolder(void);

/**
 道路医生【桥下空间  --  绑定图片】图片地址
 
 @Discussion 文件地址 --  `RoadDoctor/UnderbridgeSpaceBinding/021QPGLS/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorUnderbridgeSpaceBindingFolder(void);

/**
 道路医生【桥下空间  --  处置图片】图片地址
 
 @Discussion 文件地址 --  `RoadDoctor/SUnderbridgeSpacePatrol/Disposal/021QPGLS/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorUnderbridgeSpaceDisposalFolder(void);

/**
 道路医生【项目监管 ---  绑定图片】图片地址
 
 @Discussion 文件地址 --  `RoadDoctor/ProjectSupervision/021QPGLS/2021/BindPic`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorProjectSupervisionBindPicFolder(void);

/**
 道路医生【项目监管 ---  问题图片】图片地址
 
 @Discussion 文件地址 --  `RoadDoctor/HighQualityRoad/021QPGLS/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorProjectSupervisionQuestionFolder(void);

/**
 道路医生【井盖巡查 ---  井盖近景图片】图片地址
 
 @Discussion 文件地址 --  `Carol/manholeCover/closeShot/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable ManholeCoverCloseShotFolder(void);

/**
 道路医生【井盖巡查 ---  井盖远景图片】图片地址
 
 @Discussion 文件地址 --  `Carol/manholeCover/distantView/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable ManholeCoverDistantViewFolder(void);

/**
 道路医生【设施复核 ---  图片】图片地址
 
 @Discussion 文件地址 --  `RoadDoctor/FacilityReview/021QPGLS/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorFacilityReviewFolder(void);

/**
 道路医生【养护管理 ---  病害上报】图片地址
 
 @Discussion 文件地址 --  `RoadDoctor/DiseaseReports/021QPGLS/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorDiseaseReportsFolder(void);

/**
 道路医生【养护管理 ---  处置图片】图片地址
 
 @Discussion 文件地址 --  `RoadDoctor/DiseaseDisposals/021QPGLS/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorDiseaseDisposalsFolder(void);

/**
 道路医生【工地管理 ---  打卡图片】图片地址
 
 @Discussion 文件地址 --  `RoadDoctor/ConstructionSite/ClockIn/021QPGLS/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorConstructionSiteClockInFolder(void);

/**
 道路医生【工地管理 ---  违章上报图片】图片地址
 
 @Discussion 文件地址 --  `RoadDoctor/ConstructionSite/ReportPic/021QPGLS/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorConstructionSiteReportPicFolder(void);

/**
 道路医生【工地管理 ---  处置图片】图片地址
 
 @Discussion 文件地址 --  `RoadDoctor/ConstructionSite/FinishedPic/021QPGLS/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorConstructionSiteFinishedPicFolder(void);

/**
 道路医生【项目档案 ---  文件】图片地址
 
 @Discussion 文件地址 --  `RoadDoctor/FileManager`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadDoctorFileManagerFolder(void);



/**
 道路医生【应急仓库 ---  巡查】图片地址
 
 @Discussion 文件地址 --  `RoadDoctor/EmergencyWarehouse/021QPGLS/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable EmergencyWarehouseReportsFolder(void);

/**
 道路医生【排水清淤 ---  厦门海沧】图片地址
 
 @Discussion 文件地址 --  `RoadDoctor/021QPGLS/Dredging/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable DredgingFolder(void);




#pragma mark - 路长
/**
 路长政务【图片、视频、文件】图片地址
 
 @Discussion 文件地址 --  `RoadMaster/Disposal/021QPGLS/2021/12`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadMasterDisposalImageFolder(void);

/**
 路长发布政务【图片、视频、文件】图片地址
 
 @Discussion 文件地址 --  `RoadMaster/PublishingTasks/021QPGLS/2021/12`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadMasterPublishingTasksFolder(void);

/**
 路长处置养护结果【图片】图片地址
 
 @Discussion 文件地址 --  `RoadMaster/DiseaseReports/021QPGLS/2021`
 */
FOUNDATION_EXPORT NSString* _Nullable RoadMasterDiseaseReportsFolder(void);




//#ifdef __cplusplus
//}
//#endif




NS_ASSUME_NONNULL_END
