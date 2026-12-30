//
//  AliyunOSSInternal.h
//  AliyunOSSKit
//
//  组件库内部使用的日志宏：只在 DEBUG 下输出，不依赖宿主工程的 PrefixHeader。
//  仅供 AliyunOSSKit 内部实现使用，不属于公开头文件。
//

#ifndef AliyunOSSInternal_h
#define AliyunOSSInternal_h

#ifdef DEBUG
#define AliyunOSSLog(fmt, ...) NSLog((@"[AliyunOSSKit] " fmt), ##__VA_ARGS__)
#else
#define AliyunOSSLog(fmt, ...) do {} while (0)
#endif

#endif /* AliyunOSSInternal_h */
