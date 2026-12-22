#import "XRXTest.h"
#import "XRXStorm.h"

void test_storm(void) {
    double t0 = 1796832000, lo = 1e9, hi = 0;
    int64_t first = XRXStormLastFlash(t0, 0);
    for (int64_t s = first; s < first + 2000; s++) {
        double gap = XRXStormFlashTime(s + 1, 0) - XRXStormFlashTime(s, 0);
        lo = MIN(lo, gap);
        hi = MAX(hi, gap);
        double r = XRXStormRandom(s, 3);
        XRXExpect(r >= 0 && r < 1);
    }
    XRXExpect(lo >= 40 && hi <= 90 && hi - lo > 35, "间隔 %.1f～%.1f", lo, hi);
    // 不管什么时候看，都夹在上一次和下一次之间
    for (int i = 0; i < 5000; i++) {
        double now = t0 + i * 1.7;
        int64_t s = XRXStormLastFlash(now, 0);
        XRXExpect(XRXStormFlashTime(s, 0) <= now && XRXStormFlashTime(s + 1, 0) > now, "%d", i);
    }
    XRXExpect(XRXStormFlashTime(XRXStormLastFlash(105, 10), 10) == 100, "固定间隔");
}
