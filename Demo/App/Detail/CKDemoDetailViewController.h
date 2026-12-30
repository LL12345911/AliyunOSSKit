//
//  CKDemoDetailViewController.h
//  CarolKitDemo
//
//  组件示例详情页：展示说明 + 代码片段 + 「试一下」运行区。
//

#import <UIKit/UIKit.h>
#import "CKDemoItem.h"

NS_ASSUME_NONNULL_BEGIN

@interface CKDemoDetailViewController : UIViewController

- (instancetype)initWithItem:(CKDemoItem *)item NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithNibName:(nullable NSString *)nibNameOrNil
                         bundle:(nullable NSBundle *)nibBundleOrNil NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
- (instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
