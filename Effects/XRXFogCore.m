// 雾：从上往下压，越高越看不见，底下和 Dock 留清楚。桌面（Tweak/XRXRain.x）和 App 预览页共用。
//
// 雾不是盖一层白：越高的东西边缘越软、光散得越开，雾本身很匀，几乎没有纹路（画成一缕缕的会像烟）。
// 图标后面：壁纸糊掉（CABackdropLayer），再盖一层由浓到无的白。
// 图标前面：把「窗外 + 图标」的模糊版半透明地叠回去，清楚的和糊的叠在一起，字还认得出，边上有一圈散开的光；再加一层薄白。
// 两层白里各有一张大片浓淡的小图在慢慢移，左右能接上，上下的浓淡直接画在图里。
// 整片雾慢慢起落，约两分钟一个来回。起落和流动都按钟点算相位：撤掉再建，雾还在它该在的地方。
// 动画全部交给 render server，限在 30 帧以内。
#import "XRXFogCore.h"
#import <objc/runtime.h>
#import "XRXDebug.h"
#import "XRXLayerUtil.h"

@interface CAFilter : NSObject
+ (instancetype)filterWithType:(NSString *)type;
@end

static const double kFogBack = 0.74, kFogFront = 0.20;   // 白的那层，最高处的不透明度
static const double kFogBackBlur = 14, kFogFrontBlur = 4.5;
static const double kFogGlow = 0.45;                     // 图标前面的模糊版叠多少：再多，最上面一排的名字就读不出了
static const double kFogTide = 120;                      // 起落一个来回（秒）
static const double kFogTravel = 0.30;                   // 起落的幅度，占屏高
static const double kFogCell = 4;                        // 小图一个像素多大（pt）；雾没有细节，放大就行
#define XRX_FOG_NIGHT_STEPS 5                            // 夜色分几档，换档时重画

// 浓淡沿高度的变化（雾压到最低时，0 = 屏幕顶，1 = 屏幕底）。底端都是 0：雾升上去时，下沿不会露出一条边
typedef struct { double at, value; } XRXFogStop;
#define XRX_FOG_STOPS 5
static const XRXFogStop kBackBase[XRX_FOG_STOPS]   = { { 0, 1 },    { 0.37, 0.89 }, { 0.74, 0.57 }, { 0.92, 0.2 },  { 1, 0 } };
static const XRXFogStop kBackBank[XRX_FOG_STOPS]   = { { 0, 0.5 },  { 0.52, 1 },    { 0.78, 0.85 }, { 0.92, 0.4 },  { 1, 0 } };
static const XRXFogStop kFrontShape[XRX_FOG_STOPS] = { { 0, 1 },    { 0.37, 0.85 }, { 0.74, 0.45 }, { 0.93, 0.08 }, { 1, 0 } };
static const XRXFogStop kBlurShape[XRX_FOG_STOPS]  = { { 0, 1 },    { 0.60, 0.97 }, { 0.78, 0.85 }, { 0.93, 0.4 },  { 1, 0 } };

static double XRXFogShape(const XRXFogStop *s, double y) {
    for (int i = 1; i < XRX_FOG_STOPS; i++) {
        if (y > s[i].at) continue;
        double t = (y - s[i - 1].at) / (s[i].at - s[i - 1].at);
        return s[i - 1].value + (s[i].value - s[i - 1].value) * MAX(0, t);
    }
    return 0;
}

#pragma mark - 雾团

// 大片的浓淡：两层低频噪声，没有细纹。x、y 以 1 为周期，左右能接上
#define XRX_FOG_LATTICE 64
typedef struct { float v[XRX_FOG_LATTICE][XRX_FOG_LATTICE]; } XRXFogLattice;

static void XRXFogFill(XRXFogLattice *l, uint32_t seed) {
    for (int j = 0; j < XRX_FOG_LATTICE; j++) for (int i = 0; i < XRX_FOG_LATTICE; i++) {
        seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5;
        l->v[j][i] = (float)(seed >> 8) / 16777216.0f;
    }
}

// period 不超过 XRX_FOG_LATTICE
static double XRXFogNoise(const XRXFogLattice *l, double x, double y, int period, int octaves) {
    double sum = 0, amp = 0.5, total = 0;
    for (int o = 0; o < octaves && period <= XRX_FOG_LATTICE; o++, amp *= 0.5, period *= 2) {
        double px = (x - floor(x)) * period, py = (y - floor(y)) * period;
        int i = (int)px, j = (int)py;
        double u = px - i, v = py - j;
        u = u * u * u * (u * (u * 6 - 15) + 10);
        v = v * v * v * (v * (v * 6 - 15) + 10);
        int i0 = i % period, i1 = (i + 1) % period, j0 = j % period, j1 = (j + 1) % period;
        double a = l->v[j0][i0] + (l->v[j0][i1] - l->v[j0][i0]) * u;
        double b = l->v[j1][i0] + (l->v[j1][i1] - l->v[j1][i0]) * u;
        sum += amp * (a + (b - a) * v);
        total += amp;
    }
    return sum / total;
}

// tw×th：多大重复一次（pt）。speed：往右流多快（pt/秒）
typedef struct { uint32_t seed; double tw, th, speed, alpha; } XRXFogBank;
static const XRXFogBank kBackDrift = { 101, 1500, 900, 5, 0.42 }, kFrontDrift = { 505, 1300, 800, 8, 0.24 };

static CGColorRef XRXFogCreateColor(double night, double alpha) CF_RETURNS_RETAINED;
static CGColorRef XRXFogCreateColor(double night, double alpha) {
    // 白天是浅灰，不是白：图标名字是白字，雾太白就读不出来了
    return CGColorCreateSRGB(0.72 + (0.48 - 0.72) * night, 0.75 + (0.52 - 0.75) * night, 0.80 + (0.60 - 0.80) * night, alpha);
}

// 图宽 = 一个周期 + 屏宽：一张图左移一个周期就接上了，中间没有拼缝
static CGImageRef XRXFogCreateBank(XRXFogBank bank, const XRXFogStop *shape, CGSize size, double night) CF_RETURNS_RETAINED;
static CGImageRef XRXFogCreateBank(XRXFogBank bank, const XRXFogStop *shape, CGSize size, double night) {
    size_t period = (size_t)round(bank.tw / kFogCell), w = period + (size_t)ceil(size.width / kFogCell) + 1, h = (size_t)ceil(size.height / kFogCell);
    XRXFogLattice *lattice = malloc(sizeof(XRXFogLattice));
    uint8_t *px = calloc(w * h, 4);
    CGImageRef image = NULL;
    if (lattice && px) {
        XRXFogFill(lattice, bank.seed * 2654435761u | 1);
        CGColorRef color = XRXFogCreateColor(night, 1);
        const CGFloat *c = CGColorGetComponents(color);
        uint32_t dither = 1;
        for (size_t j = 0; j < h; j++) {
            double fade = XRXFogShape(shape, (j + 0.5) / h) * bank.alpha, y = j * kFogCell / bank.th;
            uint8_t *row = px + j * w * 4;
            for (size_t i = 0; i < period; i++) {
                double t = (XRXFogNoise(lattice, (double)i / period, y, 3, 2) - 0.2) / 0.6;
                t = MAX(0, MIN(1, t));
                double a = t * t * (3 - 2 * t) * fade * 255;
                dither = dither * 1664525u + 1013904223u;   // 掺一点抖动，大片的淡色不出色带
                a = MAX(0, MIN(255, floor(a + (dither >> 8) / 16777216.0)));
                for (int k = 0; k < 3; k++) row[i * 4 + k] = (uint8_t)(c[k] * a + 0.5);
                row[i * 4 + 3] = (uint8_t)a;
            }
            for (size_t i = period; i < w; i++) memcpy(row + i * 4, row + (i - period) * 4, 4);
        }
        CGColorRelease(color);
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGContextRef ctx = CGBitmapContextCreate(px, w, h, 8, w * 4, space, kCGImageAlphaPremultipliedLast);
        image = ctx ? CGBitmapContextCreateImage(ctx) : NULL;
        CGContextRelease(ctx);
        CGColorSpaceRelease(space);
    }
    free(lattice); free(px);
    return image;
}

// 同样的尺寸和夜色只画一次：每次回桌面都会重建图层
static NSArray *XRXFogImages(CGSize size, int nightStep) {
    static NSArray *images;
    static CGSize cachedSize;
    static int cachedStep = -1;
    if (images && cachedStep == nightStep && CGSizeEqualToSize(cachedSize, size)) return images;
    double start = CACurrentMediaTime(), night = (double)nightStep / XRX_FOG_NIGHT_STEPS;
    NSMutableArray *list = [NSMutableArray array];
    for (int front = 0; front < 2; front++) {
        CGImageRef image = XRXFogCreateBank(front ? kFrontDrift : kBackDrift, front ? kFrontShape : kBackBank, size, night);
        if (!image) return nil;
        [list addObject:(__bridge_transfer id)image];
    }
    images = list;
    cachedSize = size;
    cachedStep = nightStep;
    XRXDebugLog(@"[Fog] 画雾团 %.0f×%.0f 夜 %.1f 用了 %.0f 毫秒", size.width, size.height, night, (CACurrentMediaTime() - start) * 1000);
    return images;
}

#pragma mark - 图层

static CALayer *gFogBack, *gFogFront;
static int gFogStep;

static void XRXFogLoop(CAAnimation *anim, double duration) {
    anim.duration = duration;
    anim.repeatCount = HUGE_VALF;
    anim.timeOffset = fmod(NSDate.date.timeIntervalSince1970, duration);
    anim.removedOnCompletion = NO;
    if (@available(iOS 15.0, *)) anim.preferredFrameRateRange = CAFrameRateRangeMake(10, 30, 30);
}

static CAGradientLayer *XRXFogGradient(CGRect bounds, const XRXFogStop *shape, double night, double alpha) {
    CAGradientLayer *g = [CAGradientLayer layer];
    g.frame = bounds;
    NSMutableArray *colors = [NSMutableArray array], *locations = [NSMutableArray array];
    for (int i = 0; i < XRX_FOG_STOPS; i++) {
        [colors addObject:(__bridge_transfer id)XRXFogCreateColor(night, shape[i].value * alpha)];
        [locations addObject:@(shape[i].at)];
    }
    g.colors = colors;
    g.locations = locations;
    return g;
}

// 外面一层不动、负责裁边，里面一层整个起落
static CALayer *XRXFogBuild(CGRect bounds, BOOL front, NSArray *images, double night) {
    CALayer *root = [CALayer layer], *tide = [CALayer layer];
    root.name = front ? @"xrxFogFront" : @"xrxFogBack";
    root.frame = bounds;
    root.masksToBounds = YES;
    tide.frame = root.bounds;
    [root addSublayer:tide];

    Class backdropClass = objc_getClass("CABackdropLayer");
    if (backdropClass) {
        CALayer *blurred = [backdropClass layer];
        blurred.frame = tide.bounds;
        CAFilter *blur = [objc_getClass("CAFilter") filterWithType:@"gaussianBlur"];
        [blur setValue:@(front ? kFogFrontBlur : kFogBackBlur) forKey:@"inputRadius"];
        [blur setValue:@YES forKey:@"inputNormalizeEdges"];
        blurred.filters = @[ blur ];
        if ([blurred respondsToSelector:NSSelectorFromString(@"setScale:")]) [blurred setValue:@(front ? 0.5 : 0.25) forKey:@"scale"];
        blurred.mask = XRXFogGradient(tide.bounds, front ? kFrontShape : kBlurShape, 0, front ? kFogGlow : 1);
        [tide addSublayer:blurred];
    }
    [tide addSublayer:XRXFogGradient(tide.bounds, front ? kFrontShape : kBackBase, night, front ? kFogFront : kFogBack)];

    XRXFogBank bank = front ? kFrontDrift : kBackDrift;
    CGImageRef image = (__bridge CGImageRef)images[front ? 1 : 0];
    CALayer *drift = [CALayer layer];
    double period = round(bank.tw / kFogCell) * kFogCell;
    drift.anchorPoint = CGPointZero;
    drift.bounds = CGRectMake(0, 0, CGImageGetWidth(image) * kFogCell, tide.bounds.size.height);
    drift.position = CGPointMake(-period, 0);
    drift.contents = (__bridge id)image;
    CABasicAnimation *flow = [CABasicAnimation animationWithKeyPath:@"position.x"];
    flow.fromValue = @(-period);
    flow.toValue = @0;
    XRXFogLoop(flow, period / bank.speed);
    [drift addAnimation:flow forKey:@"xrxFlow"];
    [tide addSublayer:drift];

    // 停在高处、低处的时间比走的时间长
    NSMutableArray *values = [NSMutableArray array];
    double travel = kFogTravel * bounds.size.height, mid = CGRectGetMidY(tide.frame);
    for (int i = 0; i <= 96; i++) {
        double s = sin(2 * M_PI * i / 96), low = 0.5 + 0.5 * copysign(pow(fabs(s), 0.8), s);
        [values addObject:@(mid - travel * (1 - low))];
    }
    CAKeyframeAnimation *rise = [CAKeyframeAnimation animationWithKeyPath:@"position.y"];
    rise.values = values;
    rise.calculationMode = kCAAnimationCubic;
    XRXFogLoop(rise, kFogTide);
    [tide addAnimation:rise forKey:@"xrxTide"];
    XRXNoHitTest(root);
    return root;
}

static void XRXFogRemove(double fade) {
    NSArray<CALayer *> *layers = gFogBack ? @[ gFogBack, gFogFront ] : nil;
    gFogBack = gFogFront = nil;
    if (!layers) return;
    XRXDebugLog(@"[Fog] 撤雾 %.1f 秒", fade);
    [CATransaction begin];
    if (fade <= 0) {
        [CATransaction setDisableActions:YES];
        for (CALayer *l in layers) [l removeFromSuperlayer];
    } else {
        [CATransaction setAnimationDuration:fade];
        [CATransaction setCompletionBlock:^{ for (CALayer *l in layers) [l removeFromSuperlayer]; }];
        for (CALayer *l in layers) l.opacity = 0;
    }
    [CATransaction commit];
}

void XRXFogCoreShow(UIView *home, UIView *iconContent, XRXCondition condition, double night, double fade) {
    if (!home || condition != XRXConditionFog) {
        XRXFogRemove(fade);
        return;
    }
    CGRect bounds = home.bounds;
    if (bounds.size.width < 10 || bounds.size.height < 10) return;
    int step = (int)round(MAX(0, MIN(1, night)) * XRX_FOG_NIGHT_STEPS);
    if (gFogBack && gFogStep == step && gFogBack.superlayer == home.layer && CGSizeEqualToSize(gFogBack.bounds.size, bounds.size)) return;
    NSArray *images = XRXFogImages(bounds.size, step);
    if (!images) return;
    XRXFogRemove(fade);

    double n = (double)step / XRX_FOG_NIGHT_STEPS;
    BOOL under = iconContent && iconContent.superview == home;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CALayer *back = XRXFogBuild(bounds, NO, images, n), *front = XRXFogBuild(bounds, YES, images, n);
    if (under) {
        [home.layer insertSublayer:back below:iconContent.layer];
        // 紧贴在图标层上面，不抬 zPosition：下划出来的搜索之类排在更后面的，不会被雾盖住
        [home.layer insertSublayer:front above:iconContent.layer];
    } else {
        [home.layer insertSublayer:back atIndex:0];
        [home.layer addSublayer:front];
    }
    if (fade > 0) {
        for (CALayer *l in @[ back, front ]) {
            CABasicAnimation *in = [CABasicAnimation animationWithKeyPath:@"opacity"];
            in.fromValue = @0;
            in.toValue = @1;
            in.duration = fade;
            [l addAnimation:in forKey:@"xrxFadeIn"];
        }
    }
    [CATransaction commit];
    gFogBack = back;
    gFogFront = front;
    gFogStep = step;
    XRXDebugLog(@"[Fog] 建雾 淡入 %.1f 夜 %.1f 起落 %.0f/%.0f 秒 图标层=%d", fade, n, fmod(NSDate.date.timeIntervalSince1970, kFogTide), kFogTide, under);
}
