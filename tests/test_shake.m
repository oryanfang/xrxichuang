#import "XRXTest.h"
#import "XRXShake.h"

// 按 25Hz 喂 seconds 秒，motion 给出去掉重力后的加速度（g）；手机斜拿着。返回报了几下
static int run(double seconds, double phase, void (^motion)(double t, double a[3]), double *maxForce) {
    XRXShakeDetector d = { 0 };
    int hits = 0;
    if (maxForce) *maxForce = 0;
    for (int i = 0; i < seconds * 25; i++) {
        double t = i / 25.0, a[3] = { 0, 0, 0 }, dir = 0;
        motion(t + phase, a);
        double f = XRXShakeFeed(&d, a[0], a[1] - 0.8, a[2] - 0.6, 100 + t, &dir);
        if (f <= 0) continue;
        hits++;
        if (maxForce) *maxForce = MAX(*maxForce, f);
        XRXExpect(fabs(dir) <= 1.0001);
    }
    return hits;
}

void test_shake(void) {
    for (int p = 0; p < 10; p++) {
        double phase = p * 0.013, light, hard;
        int n = run(1.5, phase, ^(double t, double a[3]) { a[0] = 0.95 * sin(2 * M_PI * 3.5 * t); }, &light);
        XRXExpect(n >= 4, "轻轻左右晃 1.5 秒，报了 %d 下", n);
        n = run(1.5, phase, ^(double t, double a[3]) { a[0] = 2.6 * sin(2 * M_PI * 4.5 * t); }, &hard);
        XRXExpect(n >= 5 && hard > light * 1.5, "用力晃 %d 下 %.2f / %.2f", n, hard, light);
        n = run(20, phase, ^(double t, double a[3]) {
            a[1] = 0.45 * sin(2 * M_PI * 1.9 * t);
            a[2] = 0.25 * sin(2 * M_PI * 3.8 * t + 1);
            a[0] = 0.15 * sin(2 * M_PI * 0.95 * t);
        }, NULL);
        XRXExpect(n == 0, "走路报了 %d 下", n);
        // 拿起来：加速一下、刹住一下
        n = run(3, phase, ^(double t, double a[3]) { if (t > 1 && t < 1.5) a[2] = 1.1 * sin(2 * M_PI * 2 * (t - 1)); }, NULL);
        XRXExpect(n == 0, "拿起来报了 %d 下", n);
    }
    XRXExpect(run(5, 0, ^(double t, double a[3]) {}, NULL) == 0, "不动");
}
