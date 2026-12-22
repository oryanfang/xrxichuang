#import "XRXShake.h"

static const double kGravityFollow = 0.08;  // 25Hz 下约半秒跟上重力方向
static const double kFloor = 0.4;           // 低于这个力不看，× peakNeeded / XRX_SHAKE_PEAK
static const double kGap = 0.4;             // 隔这么久没动静就算停了
static const double kOffAxis = 0.7;         // 走路主要是上下和前后的颠，打个折

double XRXShakeFeed(XRXShakeDetector *d, double x, double y, double z, double now, double *direction) {
    double v[3] = { x, y, z }, a[3];
    if (!d->hasGravity) {
        for (int i = 0; i < 3; i++) d->gravity[i] = v[i];
        d->hasGravity = YES;
    }
    double mag = 0;
    for (int i = 0; i < 3; i++) {
        d->gravity[i] += (v[i] - d->gravity[i]) * kGravityFollow;
        a[i] = (v[i] - d->gravity[i]) * (i == 0 ? 1 : kOffAxis);
        mag += a[i] * a[i];
    }
    mag = sqrt(mag);
    double need = d->peakNeeded > 0 ? d->peakNeeded : XRX_SHAKE_PEAK;
    if (d->turns && now - d->lastAt > kGap) {
        d->turns = 0;
        d->strongest = 0;
        d->swing = 0;
    }
    if (mag < kFloor * need / XRX_SHAKE_PEAK) return 0;
    double dot = a[0] * d->last[0] + a[1] * d->last[1] + a[2] * d->last[2];
    BOOL turned = d->turns == 0 || dot < 0;
    d->lastAt = now;
    d->strongest = MAX(d->strongest, mag);
    if (!turned) {
        d->swing = MAX(d->swing, mag);
        return 0;
    }
    double force = MAX(d->swing, mag);
    d->swing = mag;
    d->turns++;
    for (int i = 0; i < 3; i++) d->last[i] = a[i];
    if (d->turns < XRX_SHAKE_TURNS || d->strongest < need) return 0;
    // iOS 报的值和松着的东西受的惯性同向（平放时重力报 z = -1，也是它往下压的方向）
    if (direction) *direction = a[0] / mag;
    return force;
}
