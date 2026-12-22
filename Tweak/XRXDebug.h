// 调试日志：只在调试版（XRX_DEBUG=1）写文件，正式版为空操作。
// 手机上的路径：/var/mobile/Library/Caches/com.xyrith.xrxichuang.log（roothide 下 SSH 查看要加 /rootfs 前缀）
#pragma once
#import <Foundation/Foundation.h>

#define XRX_DEBUG_FILE @"/var/mobile/Library/Caches/com.xyrith.xrxichuang.log"

#if XRX_DEBUG
void XRXDebugLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
#else
// 参数照样参与编译检查，但永远不执行，编译器会整段删掉
#define XRXDebugLog(...) do { if (0) NSLog(__VA_ARGS__); } while (0)
#endif

// 排查用：调试版读这个文件，里面列出的模块（rain night shadows sched，
// 空格隔开）在 SpringBoard 启动时不启用，用来一块一块排除。正式版永远返回 NO
#define XRX_OFF_MODULES_FILE @"/var/mobile/Library/Caches/com.xyrith.xrxichuang.off-modules"
#if XRX_DEBUG
BOOL XRXModuleOff(NSString *name);
#else
#define XRXModuleOff(name) NO
#endif

#if XRX_DEBUG || XRX_PROBE
// 写到任意文件（调试版 / 探针版用，正式版没有）
void XRXAppendLine(NSString *path, NSString *line);
#endif
