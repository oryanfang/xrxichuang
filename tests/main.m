#import "XRXTest.h"

int gXRXFailures = 0;

int main(void) {
    @autoreleasepool {
        test_sunmoon();
        test_shadow();
        test_prefs();
        test_saved_locations();
        test_weather();
        test_shake();
        test_storm();
        test_after_rain();
        XRXTestDropSim();
        test_now();
        test_flash();
        test_lang();
        test_live_icon();
        test_christmas();
    }
    if (gXRXFailures) fprintf(stderr, "\n%d 项失败\n", gXRXFailures);
    else printf("全部通过\n");
    return gXRXFailures ? 1 : 0;
}
