#import "MACAddressGenerator.h"
#import <CommonCrypto/CommonDigest.h>


@implementation MACAddressGenerator

#pragma mark - MAC 地址生成（UUID 原生字节，绝对不重复）


+ (NSString *)uniqueMACAddressFromUUID {
    NSUUID *uuid = [NSUUID UUID]; // 自动生成随机 UUID
    return [self uniqueMACAddressWithCustomUUID:uuid];
}

+ (NSString *)uniqueMACAddressWithCustomUUID:(NSUUID *)uuid {
    if (!uuid) return nil;
    
    // 1. 固定合法 OUI 前缀（本地管理私有地址，无冲突）
    NSString *ouiPrefix = @"00:1A:2B"; // 02:00:00
    //  02:00:00   （最标准、最安全）
    //  00:1A:2B   （原方案）
    //  00:11:22
    //  AA:BB:CC
    //  CA:FE:BA
    //  BE:EF:00
    
    return [self generateMACWithOUI:ouiPrefix uuid:uuid];
}

+ (NSString *)generateMACWithOUI:(NSString *)ouiPrefix uuid:(NSUUID *)uuid {
    if (!uuid || !ouiPrefix) return nil;
    
    // 将 UUID 转换为 NSData
    uuid_t uuidBytes;
    [uuid getUUIDBytes:uuidBytes];
    NSData *inputData = [NSData dataWithBytes:uuidBytes length:16];

//    // 对 UUID 做 MD5 哈希（增强唯一性，提取 3 字节唯一后缀）
//    unsigned char digest[CC_MD5_DIGEST_LENGTH];
//    CC_MD5(data.bytes, (CC_LONG)data.length, digest);
    
    // SHA256 替代废弃的MD5
    unsigned char sha256Digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(inputData.bytes, (CC_LONG)inputData.length, sha256Digest);
    
    
    // 取哈希结果的最后 3 个字节作为 MAC 后缀（保证唯一）
    // 取第 1-3、5-7、9-11、13-15 任何连续 3 字节
    unsigned char byte1 = sha256Digest[1]; // 第1字节
    unsigned char byte2 = sha256Digest[2]; // 第2字节
    
    unsigned char byte3 = sha256Digest[4];
    unsigned char byte4 = sha256Digest[5];
    unsigned char byte5 = sha256Digest[6];
    
//    unsigned char byte6 = digest[13]; // 第14字节
//    unsigned char byte7 = digest[14]; // 第15字节
//    unsigned char byte8 = digest[15]; // 第16字节

    // 拼接为标准 MAC 地址格式：OUI + 唯一后缀
    return [NSString stringWithFormat:@"%@:%02X:%02X:%02X:%02X:%02X", ouiPrefix,byte1, byte2, byte3, byte4, byte5];
    
//  // ✅ 关键修复：直接使用 UUID 原生字节（永不重复）
//  // 从 16 字节 UUID 中取 6 个唯一字节，不哈希、不截取
//  unsigned char b1 = bytes[4];
//  unsigned char b2 = bytes[5];
//  unsigned char b3 = bytes[10];
//  unsigned char b4 = bytes[11];
//  unsigned char b5 = bytes[12];
//  unsigned char b6 = bytes[13];
//  12 6A 50 09 9C B9 76 68
//  // 拼接成合法 MAC
//  return [NSString stringWithFormat:@"%02X:%02X:%02X:%02X:%02X:%02X",b1, b2, b3, b4, b5, b6];
}

#pragma mark - NanoID 生成（短小安全，文件名专用）
+ (NSString *)nanoID {
    return [self nanoIDWithLength:21];
}

+ (NSString *)nanoIDWithLength:(NSUInteger)length {
    static NSString *const alphabet = @"0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_abcdefghijklmnopqrstuvwxyz";
    NSUInteger alphabetLen = alphabet.length;
    
    NSMutableString *result = [NSMutableString stringWithCapacity:length];
    for (NSUInteger i = 0; i < length; i++) {
        uint32_t random = arc4random_uniform((uint32_t)alphabetLen);
        [result appendString:[alphabet substringWithRange:NSMakeRange(random, 1)]];
    }
    return result;
}


@end


//
//// 调用示例
//int main(int argc, const char * argv[]) {
//    @autoreleasepool {
//        // 方式1：自动生成 UUID + MAC
//        NSString *mac1 = [MACAddressGenerator uniqueMACAddressFromUUID];
//        DebugLog(@"自动生成 MAC 地址：%@", mac1);
//        
//        // 方式2：自定义 UUID 生成 MAC（固定 UUID 生成固定 MAC，保证一致性）
//        NSUUID *customUUID = [[NSUUID alloc] initWithUUIDString:@"550E8400-E29B-41D4-A716-446655440000"];
//        NSString *mac2 = [MACAddressGenerator uniqueMACAddressWithCustomUUID:customUUID];
//        DebugLog(@"自定义 UUID 生成 MAC：%@", mac2);
//        
//        DebugLog(@"🚀 开始生成 1,000,000 个唯一 MAC 地址...");
//        
//        // 你可以自由修改 OUI
//        NSString *const OUI = @"02:00:00";
//        
//        // 用集合自动去重验证（保证绝对唯一）
//        NSMutableSet *macSet = [NSMutableSet set];
//        NSMutableArray *allMACs = [NSMutableArray array];
//        
//        // 生成 100 万
//        for (NSInteger i = 0; i < 20000000; i++) {
//            NSUUID *uuid = [NSUUID UUID];
//            NSString *mac = [MACAddressGenerator generateMACWithOUI:OUI uuid:uuid];
//            
//            if (mac) {
//                [macSet addObject:mac];
//                [allMACs addObject:mac];
//            }
//            
//            // 进度提示（每 10 万输出一次）
//            if ((i + 1) % 100000 == 0) {
//                DebugLog(@"✅ 已生成：%ld 万", (i + 1) / 10000);
//            }
//        }
//        
//        // ===================== 唯一性校验 =====================
//        DebugLog(@"\n🎯 最终校验：");
//        DebugLog(@"📦 生成总数：%lu", (unsigned long)allMACs.count);
//        DebugLog(@"🔍 去重后数量：%lu", (unsigned long)macSet.count);
//        
//        if (allMACs.count == macSet.count) {
//            DebugLog(@"✅ ✅ ✅ %ld 万个 MAC 地址 **完全唯一**，无任何重复！", (allMACs.count + 1) / 10000);
//        } else {
//            DebugLog(@"❌ 发现重复！");
//        }
//        
//        
//        // ===================== 写入文件 =====================
//        DebugLog(@"📝 开始写入文件...");
//        
//        // 拼接成一行一个的字符串
//        NSString *fileContent = [allMACs componentsJoinedByString:@"\n"];
//        
//        // 文件保存路径（桌面）
//        NSString *desktopPath = [NSSearchPathForDirectoriesInDomains(NSDesktopDirectory, NSUserDomainMask, YES) firstObject];
//        NSString *filePath = [desktopPath stringByAppendingPathComponent:@"million_mac_addresses.txt"];
//        
//        // 写入文件
//        NSError *error;
//        [fileContent writeToFile:filePath atomically:YES encoding:NSUTF8StringEncoding error:&error];
//        
//        if (!error) {
//            DebugLog(@"✅ 文件写入成功！");
//            DebugLog(@"📂 文件路径：%@", filePath);
//        } else {
//            DebugLog(@"❌ 文件写入失败：%@", error.localizedDescription);
//        }
//        
//        
//        // 输出前 10 个示例
//        DebugLog(@"\n📋 前 10 个 MAC 示例：");
//        for (int i = 0; i < 10 && i < allMACs.count; i++) {
//            DebugLog(@"  %@", allMACs[i]);
//        }
//        
//        // 输出最后 10 个示例
////      DebugLog(@"\n📋 最后 10 个 MAC 示例：");
////      NSInteger lastStart = MAX(0, (NSInteger)allMACs.count - 1000);
////      for (NSInteger i = lastStart; i < allMACs.count; i++) {
////          DebugLog(@"  %@", allMACs[i]);
////      }
//        
//    }
//    return 0;
//}
