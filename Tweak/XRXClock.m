#import "XRXClock.h"
#import "XRXDebug.h"
#import "XRXPrefs.h"

// App 里「指定时间」开着时停在选的那一刻（调试版有 fake-time 文件时让给文件）
static BOOL XRXClockFixed(double *at) {
    if (!XRXPrefBool(kXRXFixedTime, NO)) return NO;
    double v = XRXPrefDouble(kXRXFixedTimeAt, NAN);
    if (isnan(v) || v <= 0) return NO;
    *at = v;
    return YES;
}

#if XRX_DEBUG
#define XRX_FAKE_TIME_FILE     @"/var/mobile/Library/Caches/com.xyrith.xrxichuang.fake-time"
#define XRX_FAKE_LOCATION_FILE @"/var/mobile/Library/Caches/com.xyrith.xrxichuang.fake-location"

static BOOL gFakeTime;
static double gRealAtRead;    // 读到假时间那一刻的真实时间
static double gVirtualAtRead; // 那一刻对应的假时间
static double gSpeed = 1;
static BOOL gFakeLocation;
static double gLat, gLon;

static NSString *XRXReadFile(NSString *path) {
    NSString *s = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    s = [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return s.length ? s : nil;
}

static double XRXParseISO(NSString *s) {
    static NSISO8601DateFormatter *fmt;
    if (!fmt) fmt = [NSISO8601DateFormatter new];
    NSDate *d = [fmt dateFromString:s];
    return d ? d.timeIntervalSince1970 : NAN;
}

void XRXClockReload(void) {
    double now = NSDate.date.timeIntervalSince1970;
    gFakeTime = NO;
    gSpeed = 1;
    NSString *timeSpec = XRXReadFile(XRX_FAKE_TIME_FILE);
    if (timeSpec) {
        double start = NAN, speed = 1;
        for (NSString *token in [timeSpec componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]) {
            if ([token hasPrefix:@"speed="]) speed = [token substringFromIndex:6].doubleValue;
            else if ([token hasPrefix:@"start="]) start = XRXParseISO([token substringFromIndex:6]);
            else if (token.length) start = XRXParseISO(token);
        }
        gFakeTime = YES;
        gRealAtRead = now;
        gVirtualAtRead = isnan(start) ? now : start;
        gSpeed = speed < 0 ? 0 : speed;
    }

    gFakeLocation = NO;
    NSArray<NSString *> *parts = [XRXReadFile(XRX_FAKE_LOCATION_FILE) componentsSeparatedByString:@","];
    if (parts.count == 2) {
        double lat = parts[0].doubleValue, lon = parts[1].doubleValue;
        if (fabs(lat) <= 90 && fabs(lon) <= 180) {
            gFakeLocation = YES;
            gLat = lat;
            gLon = lon;
        }
    }
    XRXDebugLog(@"[Clock] fakeTime=%d start=%@ speed=%.1f fakeLocation=%d",
                gFakeTime, gFakeTime ? [NSDate dateWithTimeIntervalSince1970:gVirtualAtRead] : nil, gSpeed, gFakeLocation);
}

// 调试版：fake-time 文件在时以它为准（截图工具，盖过 App 的「指定时间」）；文件平时改名成 .off 停用
double XRXClockNow(void) {
    double fixed;
    if (!gFakeTime && XRXClockFixed(&fixed)) return fixed;
    double now = NSDate.date.timeIntervalSince1970;
    return gFakeTime ? gVirtualAtRead + (now - gRealAtRead) * gSpeed : now;
}

double XRXClockSpeed(void) {
    double fixed;
    if (!gFakeTime && XRXClockFixed(&fixed)) return 1;
    return gFakeTime ? gSpeed : 1;
}

// App 里选的「我这里」优先；没选过才用调试版的假地点
// 调试版有假地点就用假地点，盖过 App 里选的城市：调效果时要能算准太阳、月亮在哪，不受手机上的选择影响
BOOL XRXClockLocation(double *latitude, double *longitude) {
    if (gFakeLocation) {
        *latitude = gLat;
        *longitude = gLon;
        return YES;
    }
    return XRXPrefHere(latitude, longitude);
}

#else

void XRXClockReload(void) {}
double XRXClockNow(void) {
    double fixed;
    return XRXClockFixed(&fixed) ? fixed : NSDate.date.timeIntervalSince1970;
}
double XRXClockSpeed(void) { return 1; }
BOOL XRXClockLocation(double *latitude, double *longitude) { return XRXPrefHere(latitude, longitude); }

#endif
