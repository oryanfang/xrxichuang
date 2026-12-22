#import "XRXStorm.h"

double XRXStormRandom(int64_t slot, int index) {
    uint64_t x = (uint64_t)slot * 0x9E3779B97F4A7C15ull + (uint64_t)(index + 1) * 0xD1B54A32D192ED03ull;
    x = (x ^ (x >> 30)) * 0xBF58476D1CE4E5B9ull;
    x = (x ^ (x >> 27)) * 0x94D049BB133111EBull;
    x ^= x >> 31;
    return (double)(x >> 11) / 9007199254740992.0;
}

double XRXStormFlashTime(int64_t slot, double every) {
    if (every > 0) return slot * every;
    return slot * XRX_STORM_SLOT + XRXStormRandom(slot, 0) * XRX_STORM_JITTER;
}

int64_t XRXStormLastFlash(double now, double every) {
    int64_t slot = (int64_t)floor(now / (every > 0 ? every : XRX_STORM_SLOT));
    return XRXStormFlashTime(slot, every) <= now ? slot : slot - 1;
}
