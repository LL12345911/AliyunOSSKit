#import <Foundation/Foundation.h>

@interface MACAddressGenerator : NSObject

#pragma mark - MAC 地址生成（基于 UUID，永不重复）
/// 根据 UUID 生成唯一合法 MAC 地址
+ (NSString *)uniqueMACAddressFromUUID;
/// 自定义 UUID 生成唯一 MAC 地址（可传入设备自身 UUID）
+ (NSString *)uniqueMACAddressWithCustomUUID:(NSUUID *)uuid;
/// 生成唯一 MAC（可配置 OUI）
+ (NSString *)generateMACWithOUI:(NSString *)ouiPrefix uuid:(NSUUID *)uuid;


#pragma mark - NanoID 生成（短小、文件名安全、全球唯一）
+ (NSString *)nanoID;
+ (NSString *)nanoIDWithLength:(NSUInteger)length;



@end
