// 雨后水珠：大多挂着不动、动得慢、会干完
#import "XRXTest.h"
#import "XRXDropSim.h"

void XRXTestDropSim(void) {
    for (int tier = 1; tier <= 3; tier++) {
        static XRXSim s;
        XRXSimReset(&s, XRXSimTier(tier), 430, 932, 11);
        XRXSimRainOut(&s, 20, nil);
        XRXExpect(s.time == 0 && s.n > 60);   // 开场就挂满，从刚停开始算
        double moving = 0, fastest = 0;
        for (int i = 0; i < 7200; i++) {      // 头两分钟
            XRXSimStep(&s, nil);
            for (int k = 0; k < s.n; k++) {
                double v = s.drops[k].momentum * s.o.speed * 60;
                if (v > 1) moving++;
                if (v > fastest) fastest = v;
            }
        }
        XRXExpect(moving / 7200 > 0.3 && moving / 7200 < 6);   // 总有一两颗在动，但不是满屏在动
        XRXExpect(fastest < 80);                               // 一秒走不到屏幕的十分之一
        while (s.time < s.o.duration) XRXSimStep(&s, nil);
        XRXExpect(s.n == 0);
    }
}
