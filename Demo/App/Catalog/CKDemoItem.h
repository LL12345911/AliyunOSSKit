//
//  CKDemoItem.h
//  AliyunOSSKitDemo
//
//  组件示例的数据模型：一条示例 = 标题 + 所属 subspec + 说明 + 代码片段 + 可运行的 block。
//  列表页按 subspec 分组展示，详情页展示说明与代码片段并提供「试一下」按钮。
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 「试一下」block：hostVC 用于 present 控制器，containerView 用于承载自定义视图。
typedef void (^CKDemoRunBlock)(UIViewController *hostVC, UIView *containerView);

@interface CKDemoItem : NSObject

/// 组件名，如 NSArray+Sort
@property (nonatomic, copy) NSString *title;
/// 所属 subspec，如 Core / Tools / PhotoGrid
@property (nonatomic, copy) NSString *subspec;
/// 一句话说明
@property (nonatomic, copy) NSString *summary;
/// 示例代码（详情页以等宽字体展示）
@property (nonatomic, copy) NSString *code;
/// 是否可运行（OSS 上传等需要真实密钥的示例设为 NO，仅展示代码）
@property (nonatomic, assign) BOOL runnable;
/// 运行逻辑；runnable 为 YES 时由详情页调用
@property (nonatomic, copy, nullable) CKDemoRunBlock runBlock;

+ (instancetype)itemWithTitle:(NSString *)title
                      subspec:(NSString *)subspec
                      summary:(NSString *)summary
                         code:(NSString *)code
                     runnable:(BOOL)runnable
                     runBlock:(nullable CKDemoRunBlock)runBlock;

@end

@interface CKDemoSection : NSObject

@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSArray<CKDemoItem *> *items;

+ (instancetype)sectionWithTitle:(NSString *)title items:(NSArray<CKDemoItem *> *)items;

@end

NS_ASSUME_NONNULL_END
