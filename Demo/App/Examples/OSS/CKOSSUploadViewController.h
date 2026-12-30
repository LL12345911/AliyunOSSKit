//
//  CKOSSUploadViewController.h
//  AliyunOSSKitDemo
//
//  阿里云 OSS 上传完整演示：
//  1. 宿主注入凭证（AccessKey / Endpoint / Bucket / 公网域名，存于 UserDefaults）
//  2. 选择多张图片（PHPicker）与多个文件（DocumentPicker）
//  3. 调用 AliyunOSSManager.uploadV2 上传，实时显示进度
//  4. 展示上传后的可访问地址（publicBucketBaseURL + objectKey），支持一键复制
//

#import <UIKit/UIKit.h>

@interface CKOSSUploadViewController : UIViewController

@end
