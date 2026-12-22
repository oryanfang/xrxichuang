// 量耗电用的小工具：按间隔读电池的电流、电压、剩余容量，打印成一行一条。只读，到时间自己退出，不进安装包。
// 编译和用法见 tools/battery_log.sh
#import <Foundation/Foundation.h>
#import <dlfcn.h>

int main(int argc, char **argv) {
    @autoreleasepool {
        double seconds = argc > 1 ? atof(argv[1]) : 10, step = argc > 2 ? atof(argv[2]) : 1;
        seconds = MAX(1, MIN(seconds, 3 * 3600));
        step = MAX(0.2, step);
        void *io = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW);
        CFMutableDictionaryRef (*matching)(const char *) = dlsym(io, "IOServiceMatching");
        uint32_t (*find)(uint32_t, CFDictionaryRef) = dlsym(io, "IOServiceGetMatchingService");
        int (*props)(uint32_t, CFMutableDictionaryRef *, CFAllocatorRef, uint32_t) = dlsym(io, "IORegistryEntryCreateCFProperties");
        uint32_t battery = matching && find ? find(0, matching("AppleSmartBattery")) : 0;
        if (!battery || !props) { fprintf(stderr, "找不到 AppleSmartBattery\n"); return 1; }
        printf("time,instant_mA,avg_mA,mV,raw_mAh,temp_C,external,update\n");
        double start = NSDate.date.timeIntervalSince1970;
        for (double now = start; now - start <= seconds; now = NSDate.date.timeIntervalSince1970) {
            @autoreleasepool {
                CFMutableDictionaryRef d = NULL;
                if (props(battery, &d, NULL, 0) == 0 && d) {
                    NSDictionary *p = (__bridge_transfer NSDictionary *)d;
                    printf("%.1f,%lld,%lld,%d,%d,%.1f,%d,%lld\n", now, [p[@"InstantAmperage"] longLongValue], [p[@"Amperage"] longLongValue],
                           [p[@"Voltage"] intValue], [p[@"AppleRawCurrentCapacity"] intValue], [p[@"Temperature"] doubleValue] / 100,
                           [p[@"ExternalConnected"] boolValue], [p[@"UpdateTime"] longLongValue]);
                    fflush(stdout);
                }
            }
            [NSThread sleepForTimeInterval:step];
        }
    }
    return 0;
}
