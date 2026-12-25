#import "XRXChristmas.h"
#import "XRXPrefs.h"

// 几月几日，写成 1225 这样的数。写明公历：手机可能用着农历、佛历
static int XRXMonthDay(double now, NSTimeZone *zone) {
    NSCalendar *calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    calendar.timeZone = zone;
    NSDateComponents *c = [calendar components:NSCalendarUnitMonth | NSCalendarUnitDay fromDate:[NSDate dateWithTimeIntervalSince1970:now]];
    return (int)(c.month * 100 + c.day);
}

int XRXChristmasDay(double now, NSTimeZone *zone) {
    int day = XRXMonthDay(now, zone);
    return day >= 1224 && day <= 1226 ? day - 1200 : 0;
}

BOOL XRXNewYearDay(double now, NSTimeZone *zone) {
    int day = XRXMonthDay(now, zone);
    return day == 1231 || day == 101;
}

BOOL XRXFirstMorning(double now, double longitude) {
    double local = now + longitude / 15 * 3600;
    return XRXMonthDay(local, [NSTimeZone timeZoneForSecondsFromGMT:0]) == 101 && local - floor(local / 86400) * 86400 < 43200;
}

static BOOL XRXHolidaysOn(void) { return XRXPrefBool(kXRXEnabled, YES) && XRXPrefBool(kXRXHolidays, YES); }

// 调试版的假日期；没有返回 -1
static int XRXFakeDay(void) {
#if XRX_DEBUG
    NSString *fake = [NSString stringWithContentsOfFile:@"/var/mobile/Library/Caches/com.xyrith.xrxichuang.fake-christmas" encoding:NSUTF8StringEncoding error:nil];
    if (fake.length) return fake.intValue;
#endif
    return -1;
}

int XRXChristmasToday(void) {
    if (!XRXHolidaysOn()) return 0;
    int fake = XRXFakeDay();
    if (fake >= 0) return fake >= 24 && fake <= 26 ? fake : 0;
    return XRXChristmasDay(NSDate.date.timeIntervalSince1970, NSTimeZone.localTimeZone);
}

BOOL XRXNewYearToday(void) {
    if (!XRXHolidaysOn()) return NO;
    int fake = XRXFakeDay();
    if (fake >= 0) return fake == 31 || fake == 1;
    return XRXNewYearDay(NSDate.date.timeIntervalSince1970, NSTimeZone.localTimeZone);
}

XRXHatPose XRXHatPoseForDay(int day) {
    if (day == 24) return (XRXHatPose){ 14, .105, .048 };
    if (day == 26) return (XRXHatPose){ 62, .052, .150 };
    return (XRXHatPose){ 36, .087, .065 };
}
