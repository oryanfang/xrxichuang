#import "XRXTest.h"
#import "XRXFlash.h"
#import "XRXPrefs.h"

void test_flash(void) {
    XRXPrefsSetValuesForTesting(@{ kXRXLightning: @NO });
    XRXExpect(!XRXFlashAllowed(), "关了就不能亮");
    XRXPrefsSetValuesForTesting(@{});
    XRXExpect(XRXFlashAllowed() == !XRXSystemDimsFlashing(), "没动过开关时，只看系统设置");
}
