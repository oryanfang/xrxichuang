#import "XRXDebug.h"

#if XRX_DEBUG || XRX_PROBE
static dispatch_queue_t XRXLogQueue(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("com.xyrith.xrxichuang.log", DISPATCH_QUEUE_SERIAL); });
    return q;
}

// 串行队列里追加，避免多线程同时写把行打乱，也不卡主线程
void XRXAppendLine(NSString *path, NSString *line) {
    NSData *data = [[line stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding];
    dispatch_async(XRXLogQueue(), ^{
        NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:path];
        if (!h) {
            [data writeToFile:path atomically:NO];
            return;
        }
        [h seekToEndOfFile];
        [h writeData:data];
        [h closeFile];
    });
}
#endif

#if XRX_DEBUG
// 加载时不清空，超过 256 KB 才挪成 .1 留一份，respring 前发生了什么还能查。
// 优先级 101：比 Logos 的 %ctor 先跑，分隔线在各模块的启动日志之前
__attribute__((constructor(101))) static void XRXDebugTrimAtLoad(void) {
    if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
    NSDictionary *attrs = [NSFileManager.defaultManager attributesOfItemAtPath:XRX_DEBUG_FILE error:nil];
    if (attrs.fileSize > 256 * 1024) {
        NSString *old = [XRX_DEBUG_FILE stringByAppendingString:@".1"];
        [NSFileManager.defaultManager removeItemAtPath:old error:nil];
        [NSFileManager.defaultManager moveItemAtPath:XRX_DEBUG_FILE toPath:old error:nil];
    }
    XRXDebugLog(@"==== SpringBoard load ====");
}

void XRXDebugLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *msg = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    static NSDateFormatter *fmt;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ fmt = [NSDateFormatter new]; fmt.dateFormat = @"HH:mm:ss.SSS"; });
    NSString *time;
    @synchronized (fmt) { time = [fmt stringFromDate:[NSDate date]]; }
    // App 也写同一个文件（预览里的效果代码），加个前缀分得开
    static NSString *tag;
    static dispatch_once_t tagOnce;
    dispatch_once(&tagOnce, ^{ tag = [NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"] ? @"" : @"[App] "; });
    XRXAppendLine(XRX_DEBUG_FILE, [NSString stringWithFormat:@"%@ %@%@", time, tag, msg]);
}
#endif

#if XRX_DEBUG
BOOL XRXModuleOff(NSString *name) {
    NSString *text = [NSString stringWithContentsOfFile:XRX_OFF_MODULES_FILE encoding:NSUTF8StringEncoding error:nil];
    NSArray *words = [text componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    BOOL off = [words containsObject:name];
    if (off) XRXDebugLog(@"[Debug] 模块 %@ 按 off-modules 不启用", name);
    return off;
}
#endif
