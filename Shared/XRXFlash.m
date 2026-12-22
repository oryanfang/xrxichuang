#import "XRXFlash.h"
#import <dlfcn.h>
#import "XRXPrefs.h"

BOOL XRXSystemDimsFlashing(void) {
    static bool (*enabled)(void);
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *lib = dlopen("/System/Library/Frameworks/MediaAccessibility.framework/MediaAccessibility", RTLD_LAZY);
        if (lib) enabled = (bool (*)(void))dlsym(lib, "MADimFlashingLightsEnabled");
    });
    return enabled ? enabled() : NO;
}

BOOL XRXFlashAllowed(void) { return XRXPrefBool(kXRXLightning, YES) && !XRXSystemDimsFlashing(); }
