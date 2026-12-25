// Mac 上看活图标：用插件里同一套代码画出一天里的样子。用法见 live_icon.sh
#import <UIKit/UIKit.h>
#import "XRXLiveIcon.h"
int main(int argc, char **argv) { @autoreleasepool {
    double lat = 31.23, lon = 121.47, day = 1797868800;   // 2026-12-22 北京时间 0 点，上海
    struct { double h; XRXCondition c; } q[] = { {7.5, XRXConditionClear}, {9.5, XRXConditionClear}, {12, XRXConditionClear}, {14.5, XRXConditionClear}, {16.3, XRXConditionClear},
        {12, XRXConditionPartlyCloudy}, {12, XRXConditionCloudy}, {12, XRXConditionModerateRain}, {23, XRXConditionClear}, {17.4, XRXConditionClear} };
    double start = CACurrentMediaTime();
    for (int i = 0; i < 10; i++) {
        double t = day + q[i].h * 3600; XRXSkyPosition s = XRXSunPosition(t, lat, lon), m = XRXMoonPosition(t, lat, lon);
        XRXSky sky = { XRXShadowForLight(s, lat, 3), s.altitude, XRXShadowForLight(m, lat, 3), m.altitude, XRXMoonIlluminatedFraction(t) };
        id picture = XRXLiveIconImage(XRXLiveIconLookFor(sky, 3, XRXDiffuseForCondition(q[i].c), q[i].c), argc > 2, 192);
        [UIImagePNGRepresentation([UIImage imageWithCGImage:(__bridge CGImageRef)picture]) writeToFile:[NSString stringWithFormat:@"%s/live-%d.png", argv[1], i] atomically:YES];
    }
    printf("十张共 %.0f ms（含存盘）\n", (CACurrentMediaTime() - start) * 1000);
} return 0; }
