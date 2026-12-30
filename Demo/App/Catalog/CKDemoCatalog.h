//
//  CKDemoCatalog.h
//  AliyunOSSKitDemo
//
//  组件示例清单：按 subspec 分组，全部用数组 + 配置驱动组织。
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "CKDemoItem.h"

NS_ASSUME_NONNULL_BEGIN

/// 弹一个结果提示（供各分组的 runBlock 复用）
FOUNDATION_EXPORT void CKDemoShowResult(UIViewController *hostVC, NSString *title, NSString *result);

/// 获取当前活跃窗口（兼容多 Scene，避免使用已废弃的 keyWindow）
FOUNDATION_EXPORT UIWindow * _Nullable CKDemoActiveWindow(UIViewController * _Nullable hostVC);

@class CKDemoCategory;

@interface CKDemoCatalog : NSObject

/// 全部分组（AliyunOSS 上传示例）
+ (NSArray<CKDemoSection *> *)allSections;

/// 一级分类（首页展示大类，二级分类页展示各分组下的具体示例）
+ (NSArray<CKDemoCategory *> *)categories;

@end

/// 首页一级分类模型
@interface CKDemoCategory : NSObject

/// 分类标识：core / uikit / web / tools / oss / photogrid
@property (nonatomic, copy) NSString *key;
/// 一级分类名称
@property (nonatomic, copy) NSString *title;
/// 一级分类说明
@property (nonatomic, copy) NSString *subtitle;
/// 该分类下的示例分组
@property (nonatomic, copy) NSArray<CKDemoSection *> *sections;

/// 分组数量与示例数量
@property (nonatomic, readonly) NSInteger sectionCount;
@property (nonatomic, readonly) NSInteger itemCount;

+ (instancetype)categoryWithKey:(NSString *)key
                          title:(NSString *)title
                       subtitle:(NSString *)subtitle
                       sections:(NSArray<CKDemoSection *> *)sections;

@end

#pragma mark - 分组（分类实现）

@interface CKDemoCatalog (OSS)
+ (CKDemoSection *)ossSection;
@end

NS_ASSUME_NONNULL_END
