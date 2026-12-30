//
//  CKDemoCells.h
//  AliyunOSSKitDemo
//
//  首页分类 Cell 与示例条目 Cell。
//

#import <UIKit/UIKit.h>
#import "CKDemoCatalog.h"

NS_ASSUME_NONNULL_BEGIN

/// 首页一级分类卡片
@interface CKDemoCategoryCell : UITableViewCell
- (void)configureWithCategory:(CKDemoCategory *)category;
@end

/// 二级分类页中的具体示例条目
@interface CKDemoItemCell : UITableViewCell
- (void)configureWithItem:(CKDemoItem *)item;
@end

NS_ASSUME_NONNULL_END