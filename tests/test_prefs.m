#import "XRXTest.h"
#import "XRXPrefs.h"

void test_prefs(void) {
    XRXPrefsSetValuesForTesting(@{});
    XRXExpect(XRXPrefBool(kXRXEnabled, YES), "没设过总开关时默认开");
    double lat = 0, lon = 0;
    XRXExpect(!XRXPrefHere(&lat, &lon), "没选过城市");

    XRXPrefsSetValuesForTesting(@{kXRXEnabled: @NO, kXRXHereLat: @51.51, kXRXHereLon: @(-0.13)});
    XRXExpect(!XRXPrefBool(kXRXEnabled, YES), "关掉总开关");
    XRXExpect(XRXPrefHere(&lat, &lon) && lat == 51.51 && lon == -0.13, "读到坐标");

    XRXPrefsSetValuesForTesting(@{kXRXHereLat: @0, kXRXHereLon: @0});
    XRXExpect(!XRXPrefHere(&lat, &lon), "0,0 当成没选");
    XRXPrefsSetValuesForTesting(@{kXRXHereLat: @"abc", kXRXHereLon: @200});
    XRXExpect(!XRXPrefHere(&lat, &lon), "坏值当成没选");
    XRXPrefsSetValuesForTesting(@{kXRXHereLat: @31.2});
    XRXExpect(!XRXPrefHere(&lat, &lon), "只有纬度");
}
