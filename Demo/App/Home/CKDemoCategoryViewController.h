//
//  CKDemoCategoryViewController.h
//  CarolKitDemo
//
//  二级分类页：展示某个大类下的具体组件示例，点击进入详情页。
//

#import <UIKit/UIKit.h>
#import "CKDemoCatalog.h"

NS_ASSUME_NONNULL_BEGIN

@interface CKDemoCategoryViewController : UITableViewController

- (instancetype)initWithCategory:(CKDemoCategory *)category;

@end

NS_ASSUME_NONNULL_END