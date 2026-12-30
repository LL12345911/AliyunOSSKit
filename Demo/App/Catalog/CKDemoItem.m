//
//  CKDemoItem.m
//  AliyunOSSKitDemo
//

#import "CKDemoItem.h"

@implementation CKDemoItem

+ (instancetype)itemWithTitle:(NSString *)title
                      subspec:(NSString *)subspec
                      summary:(NSString *)summary
                         code:(NSString *)code
                     runnable:(BOOL)runnable
                     runBlock:(CKDemoRunBlock)runBlock {
    CKDemoItem *item = [CKDemoItem new];
    item.title = title;
    item.subspec = subspec;
    item.summary = summary;
    item.code = code;
    item.runnable = runnable;
    item.runBlock = runBlock;
    return item;
}

@end

@implementation CKDemoSection

+ (instancetype)sectionWithTitle:(NSString *)title items:(NSArray<CKDemoItem *> *)items {
    CKDemoSection *section = [CKDemoSection new];
    section.title = title;
    section.items = items;
    return section;
}

@end
