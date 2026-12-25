#import "XRXTest.h"
#import "XRXChristmas.h"
#import "XRXPrefs.h"

void test_christmas(void) {
    NSTimeZone *utc = [NSTimeZone timeZoneWithName:@"UTC"], *shanghai = [NSTimeZone timeZoneWithName:@"Asia/Shanghai"];
    double eve = 1798070400;   // 2026-12-24 00:00 UTC
    XRXExpect(XRXChristmasDay(eve - 1, utc) == 0, "23 日还没开始");
    XRXExpect(XRXChristmasDay(eve, utc) == 24 && XRXChristmasDay(eve + 86400, utc) == 25 && XRXChristmasDay(eve + 2 * 86400, utc) == 26, "三天");
    XRXExpect(XRXChristmasDay(eve + 3 * 86400, utc) == 0, "27 日收起");
    XRXExpect(XRXChristmasDay(eve + 17 * 3600, shanghai) == 25, "按手机的时区换日子");
    XRXExpect(XRXChristmasDay(eve + 365 * 86400, utc) == 24 && XRXChristmasDay(eve - 30 * 86400, utc) == 0, "每年都有，别的月份没有");
    XRXExpect(XRXHatPoseForDay(24).angle < XRXHatPoseForDay(25).angle && XRXHatPoseForDay(25).angle < XRXHatPoseForDay(26).angle, "一天比一天歪");
    double newYear = eve + 8 * 86400;   // 2027-01-01 00:00 UTC
    XRXExpect(!XRXNewYearDay(newYear - 86401, utc) && XRXNewYearDay(newYear - 86400, utc) && XRXNewYearDay(newYear + 86399, utc) && !XRXNewYearDay(newYear + 86400, utc), "12 月 31 日和 1 月 1 日");
    XRXExpect(XRXFirstMorning(newYear + 8.2 * 3600, 0) && !XRXFirstMorning(newYear + 13 * 3600, 0), "只有上午，傍晚没有");
    XRXExpect(!XRXFirstMorning(newYear - 16 * 3600, 0) && !XRXFirstMorning(newYear + 32 * 3600, 0), "前后两天的早上没有");
    XRXExpect(XRXFirstMorning(newYear - 1 * 3600, 121.47) && !XRXFirstMorning(newYear + 23 * 3600, 121.47), "上海 7 点，UTC 还是 12 月 31 日");
    XRXExpect(XRXFirstMorning(newYear + 15 * 3600, -118.2) && !XRXFirstMorning(newYear - 9 * 3600, -118.2), "洛杉矶 7 点");
    XRXPrefsSetValuesForTesting(@{ kXRXHolidays: @NO });
    XRXExpect(!XRXNewYearToday(), "关了就没有");
    XRXExpect(XRXChristmasToday() == 0, "关了就没有");
    XRXPrefsSetValuesForTesting(@{});
}
