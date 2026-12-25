#import "XRXCities.h"
#import "XRXLang.h"
#import <objc/runtime.h>
#import "XRXPrefs.h"

// 「天气」App 现在的收藏存在它数据容器的 Documents/com.apple.weather.coherence-data。
// 旧接口 loadSavedCities 读到的是老列表，不用。
@interface NSObject (XRXAppLS)
+ (id)applicationProxyForIdentifier:(NSString *)identifier;
- (NSURL *)dataContainerURL;
@end

static NSString *const kXRXWeatherBundleID = @"com.apple.weather";
static NSString *const kXRXCoherenceFile = @"Documents/com.apple.weather.coherence-data";

// 先问 LaunchServices；问不到就扫数据容器的 metadata 认 bundle id
static NSURL *XRXWeatherContainer(void) {
    Class proxyClass = objc_getClass("LSApplicationProxy");
    if ([proxyClass respondsToSelector:@selector(applicationProxyForIdentifier:)]) {
        id proxy = [proxyClass applicationProxyForIdentifier:kXRXWeatherBundleID];
        NSURL *url = [proxy respondsToSelector:@selector(dataContainerURL)] ? [proxy dataContainerURL] : nil;
        if (url && [NSFileManager.defaultManager fileExistsAtPath:[url URLByAppendingPathComponent:kXRXCoherenceFile].path]) return url;
    }
    NSString *root = @"/var/mobile/Containers/Data/Application";
    for (NSString *uuid in [NSFileManager.defaultManager contentsOfDirectoryAtPath:root error:nil]) {
        NSString *dir = [root stringByAppendingPathComponent:uuid];
        NSDictionary *meta = [NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:@".com.apple.mobile_container_manager.metadata.plist"]];
        if ([meta[@"MCMMetadataIdentifier"] isEqual:kXRXWeatherBundleID]) return [NSURL fileURLWithPath:dir isDirectory:YES];
    }
    return nil;
}

// 读不到时 error 里写原因，列表下方显示给用户
NSArray<XRXSavedLocation *> *XRXLoadSavedCities(NSString **error) {
    NSURL *container = XRXWeatherContainer();
    if (!container) {
        *error = XRXT(@"找不到“天气”App。请先从 App Store 装回“天气”并添加城市。");
        return @[];
    }
    NSURL *file = [container URLByAppendingPathComponent:kXRXCoherenceFile];
    if (![NSFileManager.defaultManager fileExistsAtPath:file.path]) return @[];  // 从没收藏过城市时没有这个文件
    NSError *readError = nil;
    NSData *data = [NSData dataWithContentsOfURL:file options:0 error:&readError];
    if (!data) {
        // 文件在却读不出来：多半是沙盒没放开，把原因显示出来方便排查
        *error = [NSString stringWithFormat:XRXT(@"读不到“天气”App 的收藏（%@ %ld）。"), readError.domain, (long)readError.code];
        return @[];
    }
    NSArray<XRXSavedLocation *> *cities = XRXParseSavedLocations(data);
    // 收藏为空时文件也在，只是里面没有城市；有城市记录却一个都没读出来，才是格式变了
    if (!cities.count && XRXHasLocationRecord(data)) *error = [NSString stringWithFormat:XRXT(@"“天气”App 的收藏格式认不出来（%lu 字节）。"), (unsigned long)data.length];
    return cities;
}
