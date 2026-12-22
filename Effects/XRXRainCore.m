// 雨的画法：桌面（SpringBoard，Tweak/XRXRain.x）和 App 的预览（虚拟桌面）共用这一份。
// 这里只管「在一个 home 视图里怎么画雨」；挂在哪、窗台在哪、现在看不看得见，由宿主告诉我们：
//   XRXRainCoreSetHost：画在哪个视图里、图标层是哪个（雨插在图标层下面）
//   XRXRainCoreSetSillProvider：窗台（中雨水花砸在上面）在哪
//   XRXRainCoreSetVisibleProvider：看不见时计时器空转，不发雨滴、不算大雨窗户
// 状态都是这个文件里的全局变量：一个进程里只有一处在下雨（SpringBoard 里是桌面，App 里是预览）。
//
// 雨丝：下雨时隔着窗看外面的雨——对焦在窗边（图标）上，窗外的雨丝是虚的。
//
// 挂法：挂在 SBHomeScreenView 里、图标（SBIconContentView）的下面，壁纸的上面：图标和文字干干净净，
// 雨只在图标空隙里若隐若现。固定不动，翻页时不跟着走。暖光层、夜晚暗色层都在它上面，夜里雨跟着暗。
// （盖在图标前面会像贴在屏幕上的特效。）
//
// 画法：CAEmitterLayer，粒子运动由 render server 算，SpringBoard 这边只在天况、可见性变化时改参数，平时 CPU 近 0。
// 三层粒子做景深：远处的短、细、略虚、多；近处的长、宽、很虚、少、落得快。虚焦是预先画进贴图的（高斯模糊过的竖线），
// 不用实时模糊滤镜。粒子不会自己转向运动方向，所以发射器里一律竖直往下发，再把整层转一个小角度做出斜雨，
// 层要放大到转过之后仍盖满屏幕。
//
// 雨天的光：真实的雨天先让人觉得「下雨了」的是光——天发灰、发冷，不是雨丝。所以下雨时另挂一层很淡的冷灰
// （gVeilLayer，图标上面、暖光 9999 / 暗色 10000 下面），雨丝只是点缀。三件事：
//   1. 压暗用近黑的冷色（不是中灰）：黑色半透明层 = 乘一个系数，暗部不会被抬起来，不像「降低对比度」；
//   2. 上浅下深的渐变：阴天的光从窗上方的天空来，屋里越往下越暗；
//   3. 图标降一点饱和度（SBIconContentView 层挂 colorSaturate 滤镜）：阴雨天颜色发闷。
// （整片中灰半透明层看着像降低对比度，不真实。）
// 不能用 compositingFilter 混合模式：壁纸在另一个窗口，混不到，multiplyBlendMode 会把壁纸整个盖掉。
// 已知：打开 / 回桌面时缩放的图标在 SBMainSwitcherWindow 里，这层盖不到（同夜晚暗色层的老问题），先不管。
//
// 什么时候停：看不见（熄屏、锁屏、在 App 里）时整层撤掉，粒子不再算；
// 多任务界面用桌面快照当背景时（SBIconContentView 藏起，见 XRXNight.x）也撤掉，免得快照里一份、实时一份。
// 再出现时新建发射器、把 beginTime 往前拨一个粒子寿命，屏幕上一出来就是满的，不会从顶上重新开始下。


#import "XRXRainCore.h"
#import "XRXFlash.h"
#import "XRXStorm.h"
#import <objc/runtime.h>
#import "XRXDebug.h"
#import "XRXLayerUtil.h"

// 一档雨的样子，按中间那层定，远、近两层按景深从它推出来。
// rate = 每秒新生的雨丝数，speed = 下落速度（pt/秒），length = 雨丝长度（pt），alpha = 颜色不透明度
// （贴图本身越虚峰值越低，实际看到的更淡），angle = 偏离竖直的角度（度，正 = 往右下斜），
// width = 雨丝本身的粗细（pt），blur = 虚焦程度（高斯 σ，pt），jitter = 速度的随机幅度（比例）
//
// 三档按「感觉」设计，不是同一种雨越来越多：
//   小雨：淅淅沥沥、日常、轻，稀稀的细丝，留心才看得到。
//   中雨：最讨人厌（打伞、溅鞋），急、乱、斜：比小雨密、快，斜着被风吹，速度参差（jitter 大），
//         三层远近交错（大雨嫌这个乱，中雨要的正是这点乱）。不糊窗外。
//   大雨：夏天在屋里看窗外大雨的「安心」。密到连成一幕、看不清一根根；节奏匀（jitter 小），
//         几乎竖直（没风），每根很淡，靠数量堆出白茫茫的一片。
typedef struct {
    double rate, speed, length, alpha, angle, width, blur, jitter;
    int layers;   // 3 = 远中近三层景深；1 = 只有中间一层（大雨：三层速度不同，交错起来显得乱）
    double outside;  // 窗外（壁纸）糊多少：高斯半径 pt，0 = 不糊
    double gust;     // 阵风：一阵风来时额外再斜多少度（同时雨变密），0 = 没有阵风
    double splash;   // 阵风时打在玻璃上的小水点，每秒几颗（风最大时），0 = 没有
    double sill;     // 雨砸在窗台（Dock 上沿）溅起的水花，每秒几次，0 = 没有
} XRXRainLook;

static const XRXRainLook kLightRain = { 8, 630, 70, 0.14, 5, 0.53, 0.13, 0.12, 3, 0, 0, 0, 0 };
// 雷雨（水气窗）：眼睛看到的不是一根根雨，是窗外整个糊掉了。
// 壁纸（窗外）用 CABackdropLayer 实时高斯模糊（同 Dock / 文件夹背后的做法，不叠颜色，不会像改对比度），
// 图标（屋里窗边的东西）清清楚楚；雨丝只留稀稀几根当配角。
// 整片一样糊会显得脏，要的是「光晕」——景物只轻轻化开，
// 亮的地方（窗灯、天光）在湿玻璃上晕开发光：再叠一层 backdrop，只留亮部、大半径模糊、screen 叠上去。
// 这里能用 screen：它下面是第一层 backdrop（不透明的壁纸副本），混合拿得到像素。
// 中雨：雨不算大、略斜，
// 砸在窗台（Dock 上沿）上溅起一片小水花——对应「打伞也溅鞋」。
// （阵风和玻璃小水点的代码留着，gust / splash 填 0 就是不用。）
static const XRXRainLook kMidRain = { 22, 1100, 75, 0.18, 8, 0.55, 0.13, 0.07, 3, 0, 0, 0, 20 };
// 雷雨不下雨丝，雨都「打在窗上」——见下面「大雨：窗户」。
// 雨丝发射器还建（rate 0，当雨层还在的标记），旧的窗外轻糊 + 光晕不用（outside 0）。
// 这一行只给雷雨用；大雨用下面的 kHeavyRain。
static const XRXRainLook kThunderRain = { 0, 650, 150, 0.10, 1, 0.45, 0.13, 0.02, 1, 0, 0, 0, 0 };
// 大雨：不糊。雨丝细、淡、密，约小雨的三倍
// （同时约 120 根；小雨约 36 根、中雨约 20 滴）；发射器出雨丝，另有每秒 sill 滴专门落到 Dock 上溅水花；
// 屏幕底下一层很淡的水雾（见「大雨：底部水雾」）。窗户（「水气窗」）留着给雷雨。
static const XRXRainLook kHeavyRain = { 40, 1150, 85, 0.16, 10, 0.55, 0.13, 0.10, 3, 0, 0, 0, 25 };
#define kGlowRadius 16.0    // 光晕半径 pt
#define kGlowOpacity 0.85   // 光晕浓淡
#define kGlowGain 2.5       // 只留亮部：每通道 × gain − (gain − 1)，约 0.6 以上的亮部才留下
static double gGlowOverride = NAN, gGlowROverride = NAN;

typedef struct CAColorMatrix {   // 必须具名，匿名 struct 编码成 {?=…} 会被悄悄忽略
    float m11, m12, m13, m14, m15;
    float m21, m22, m23, m24, m25;
    float m31, m32, m33, m34, m35;
    float m41, m42, m43, m44, m45;
} CAColorMatrix;

// 三层景深：远 / 中 / 近。数量、长、宽、虚、速度、亮度各自乘的系数
typedef struct { double rate, length, width, blur, speed, alpha; } XRXRainDepth;
static const XRXRainDepth kDepths[] = {
    { 1.8,  0.6, 0.5,  0.5, 0.75, 0.9 },
    { 1.0,  1.0, 1.0,  1.0, 1.0,  1.0 },
    { 0.32, 1.6, 1.75, 2.0, 1.3,  0.9 },
};

// 调试版 fake-rain：「rate=1.5 speed=0.8 length=1.2 alpha=1.3 width=0.7 blur=1.5 veil=0.5 angle=8」，除 angle 外都是在默认值上再乘的倍数，
// angle 直接给角度；只写想改的几项。删掉文件回到默认
static double gMulRate = 1, gMulSpeed = 1, gMulLength = 1, gMulAlpha = 1, gMulWidth = 1, gMulBlur = 1, gAngleOverride = NAN;

static __weak UIView *gHomeView;
static __weak UIView *gIconContent;
static CAEmitterLayer *gRainLayer;
static CALayer *gRainClip;   // 有窗台时：雨层装在这个只到窗台线的容器里，雨落到窗台就停（没有窗台时为 nil）
static CALayer *gVeilLayer;
static CALayer *gOutsideLayer;      // 窗外糊：CABackdropLayer，插在雨丝和图标下面
static CALayer *gSplashLayer;       // 阵风打在玻璃上的小水点，在图标上面（玻璃在最前）
static CALayer *gSillLayer;         // 窗台水花：Dock 上沿溅起的小水珠，在图标上面

// 窗台：雨砸上去会溅开的「台子」，可能有好几块（home 坐标），由宿主告诉我们（XRXRainCoreSetSillProvider）。
static double gSillRadius;              // 这些块的圆角半径
static NSString *gSillKind = @"";       // 这次的窗台是什么，写日志用

static XRXRainSillProvider gSillProvider;
static BOOL (^gVisibleProvider)(void);
static BOOL gInstant;   // 这次建层不淡入

static BOOL XRXRainHostVisible(void) { return gVisibleProvider ? gVisibleProvider() : YES; }
static NSArray<NSValue *> *XRXRainHostSills(UIView *home) {
    if (!gSillProvider || !home) { gSillKind = @"没有窗台"; return @[]; }
    double radius = 0;
    NSString *kind = nil;
    NSArray<NSValue *> *rects = gSillProvider(home, &radius, &kind) ?: @[];
    gSillRadius = radius;
    gSillKind = kind ?: @"";
    return rects;
}

static BOOL XRXSillsEqual(NSArray<NSValue *> *a, NSArray<NSValue *> *b) {
    if (a.count != b.count) return NO;
    for (NSUInteger i = 0; i < a.count; i++) {
        CGRect x = a[i].CGRectValue, y = b[i].CGRectValue;
        if (fabs(x.origin.x - y.origin.x) > 1 || fabs(x.origin.y - y.origin.y) > 1 || fabs(x.size.width - y.size.width) > 1) return NO;
    }
    return YES;
}

// 窗台上表面在 x 处的 y：每块中间是平的，左右两头沿圆角往下弯；x 不在任何一块上返回 NAN
static double XRXSillTopAt(NSArray<NSValue *> *sills, double radius, double x) {
    for (NSValue *v in sills) {
        CGRect sill = v.CGRectValue;
        if (x < CGRectGetMinX(sill) || x > CGRectGetMaxX(sill)) continue;
        double dx = 0;
        if (x < CGRectGetMinX(sill) + radius) dx = CGRectGetMinX(sill) + radius - x;
        else if (x > CGRectGetMaxX(sill) - radius) dx = x - (CGRectGetMaxX(sill) - radius);
        return CGRectGetMinY(sill) + radius - sqrt(MAX(0.0, radius * radius - dx * dx));
    }
    return NAN;
}

// 遮罩：整屏挖掉每块窗台——雨丝落到窗台就停，溅起的水珠落回窗台就看不见
static CAShapeLayer *XRXSillMask(CGRect bounds, NSArray<NSValue *> *sills, double radius) {
    UIBezierPath *path = [UIBezierPath bezierPathWithRect:bounds];
    for (NSValue *v in sills) [path appendPath:[UIBezierPath bezierPathWithRoundedRect:v.CGRectValue cornerRadius:radius]];
    path.usesEvenOddFillRule = YES;
    CAShapeLayer *mask = [CAShapeLayer layer];
    mask.frame = bounds;
    mask.path = path.CGPath;
    mask.fillRule = kCAFillRuleEvenOdd;
    return mask;
}

static NSString *XRXSillsDesc(NSArray<NSValue *> *sills) {
    NSMutableArray *parts = [NSMutableArray array];
    for (NSValue *v in sills) { CGRect r = v.CGRectValue; [parts addObject:[NSString stringWithFormat:@"y=%.0f x=%.0f～%.0f", CGRectGetMinY(r), CGRectGetMinX(r), CGRectGetMaxX(r)]]; }
    return [NSString stringWithFormat:@"%@ %lu 块 圆角 %.0f：%@", gSillKind, (unsigned long)sills.count, gSillRadius, [parts componentsJoinedByString:@"，"]];
}

// 窗台水花的两种贴图：溅起的小水珠（圆点）、落点一道扁扁的水纹
static CGImageRef XRXSoftDotImage(size_t w, size_t h) {
    uint8_t *data = calloc(w * h, 4);
    for (size_t y = 0; y < h; y++) for (size_t x = 0; x < w; x++) {
        double dx = ((x + 0.5) / w * 2 - 1), dy = ((y + 0.5) / h * 2 - 1), d = sqrt(dx * dx + dy * dy);
        double a = d >= 1 ? 0 : pow(1 - d, 1.4);
        uint8_t v = (uint8_t)lround(a * 255);
        uint8_t *px = data + (y * w + x) * 4;
        px[0] = px[1] = px[2] = px[3] = v;
    }
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(data, w, h, 8, w * 4, space, kCGImageAlphaPremultipliedLast);
    CGImageRef image = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    CGColorSpaceRelease(space);
    free(data);
    return image;
}

// 阵风节奏：一个 23 秒的循环里两阵风，一大一小，间隔不齐；值是 0～1 的「风力」
#define XRX_GUST_PERIOD 23.0
static NSArray<NSNumber *> *XRXGustKeyTimes(void) {
    return @[ @0, @0.30, @0.36, @0.44, @0.58, @0.74, @0.79, @0.84, @0.95, @1 ];
}
static NSArray<NSNumber *> *XRXGustStrengths(void) {
    return @[ @0, @0,    @1,    @0.8,  @0.9,  @0,    @0,    @0.55, @0,    @0 ];
}

// 小水点贴图：玻璃上一颗很小的水点——中间透亮、边上一圈暗，和亮背景、暗背景上都看得出
static CGImageRef XRXSplashImage(void) {
    static CGImageRef image;
    if (image) return image;
    size_t n = 24;
    uint8_t *data = calloc(n * n, 4);
    for (size_t y = 0; y < n; y++) for (size_t x = 0; x < n; x++) {
        double dx = (x + 0.5) / n * 2 - 1, dy = (y + 0.5) / n * 2 - 1, d = sqrt(dx * dx + dy * dy);
        if (d >= 1) continue;
        double light = 0.55 * exp(-pow((dx + 0.25) / 0.35, 2) - pow((dy + 0.3) / 0.35, 2));  // 左上高光
        double rim = 0.45 * exp(-pow((d - 0.82) / 0.12, 2));                                    // 暗边
        double edge = MIN(1.0, (1 - d) * 6);                                                     // 边缘抗锯齿
        double a = MIN(1.0, light + rim) * edge;
        double v = (light + 0.0001) / (light + rim + 0.0001);   // 亮的成分白、暗边黑
        uint8_t *px = data + (y * n + x) * 4;
        px[3] = (uint8_t)lround(a * 255);
        px[0] = px[1] = px[2] = (uint8_t)lround(a * v * 255);    // premultiplied
    }
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(data, n, n, 8, n * 4, space, kCGImageAlphaPremultipliedLast);
    image = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    CGColorSpaceRelease(space);
    free(data);
    return image;
}
static double gOutsideOverride = NAN;  // 调试版 outside= 直接给半径
// 雨天的光：近黑的冷色，上端 / 下端不透明度 × 强度；强度小雨 1、大雨 1.3，调试版 fake-rain 的 veil= 再乘。
// 图标饱和度 = 1 − kVeilDesat × 强度，调试版 sat= 直接给（1 = 不变）
// 降饱和默认关（kVeilDesat 0），另有一种「窗下沿起雾」：
// 屏幕下面一截（Dock 一带）一层很淡的冷白雾，往上淡到没有。普通半透明层，不用混合模式。
static const CGFloat kVeilColor[3] = { 0.86, 0.90, 0.95 };
#define kVeilStart 0.55        // 从屏幕高度的这里开始有雾
#define kVeilBottomAlpha 0.16  // 最下沿的不透明度
#define kVeilDesat 0.0
static double gSatOverride = NAN;
static BOOL gSatApplied;
// 雨天整屏叠层（冷灰 / 压暗 / 起雾）都像「改对比度」，默认关；调试版 veil= 还能打开看
#define kVeilDefault 0.0
static double gMulVeil = kVeilDefault;  // 调试版 veil= 直接给强度（1 = 原设计）
static XRXCondition gShownCondition = XRXConditionUnknown;  // 现在这层按哪种雨建的

// 一根虚焦的雨丝贴图，按 3 倍像素画（cell.contentsScale = 3）。
// 横向：宽 width 的实心竖条做 σ = blur 的高斯模糊（解析式：两个 erf 相减），越虚越宽、峰值越低；
// 纵向：上端透明、往下按 t^1.6 变浓，下端在 blur 的距离里软软收掉，没有硬亮头。
// 粒子贴图只要一张普通 8 位 RGBA，直接写像素，不经过 UIKit
#define XRX_STREAK_SCALE 3.0
static CGImageRef XRXSoftStreakCreate(double width, double length, double blur) {
    double sigma = MAX(0.15, blur);
    double halfW = width / 2 + 3 * sigma;           // 横向留 3σ 的边
    double pad = 2 * sigma;                          // 下端留出收尾
    size_t pw = (size_t)ceil(halfW * 2 * XRX_STREAK_SCALE) | 1;   // 奇数，中间正好一列
    size_t ph = (size_t)ceil((length + pad) * XRX_STREAK_SCALE);
    pw = MIN(pw, (size_t)255); ph = MIN(MAX(ph, (size_t)8), (size_t)1024);
    uint8_t *data = calloc(pw * ph, 4);
    double s2 = sigma * M_SQRT2;
    for (size_t x = 0; x < pw; x++) {
        double u = ((double)x + 0.5) / XRX_STREAK_SCALE - halfW;   // 离中线的距离，pt
        double h = 0.5 * (erf((u + width / 2) / s2) - erf((u - width / 2) / s2));
        for (size_t y = 0; y < ph; y++) {
            double v = ((double)y + 0.5) / XRX_STREAK_SCALE;          // 从上往下，pt
            double t = MIN(1.0, v / length);
            double tail = v <= length ? 1.0 : exp(-0.5 * pow((v - length) / sigma, 2));
            double end = 1.0 - 0.35 * exp(-0.5 * pow((v - length) / sigma, 2));  // 头部略收，不是最亮的一点
            double a = h * pow(t, 1.6) * tail * end;
            uint8_t b = (uint8_t)lround(MIN(1.0, a) * 255);
            uint8_t *px = data + (y * pw + x) * 4;
            px[0] = px[1] = px[2] = px[3] = b;      // 白色，premultiplied
        }
    }
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(data, pw, ph, 8, pw * 4, space, kCGImageAlphaPremultipliedLast);
    CGImageRef image = CGBitmapContextCreateImage(ctx);   // 位图上下文按内存顺序第一行就是图片上端
    CGContextRelease(ctx);
    CGColorSpaceRelease(space);
    free(data);
    return image;
}

static XRXRainLook XRXLookFor(XRXCondition condition) {
    XRXRainLook look = condition == XRXConditionThunder ? kThunderRain
                     : condition == XRXConditionHeavyRain ? kHeavyRain
                     : condition == XRXConditionModerateRain ? kMidRain : kLightRain;
    look.rate *= gMulRate;
    look.speed *= gMulSpeed;
    look.length *= gMulLength;
    look.alpha = MIN(1.0, look.alpha * gMulAlpha);
    look.width *= gMulWidth;
    look.blur *= gMulBlur;
    if (!isnan(gAngleOverride)) look.angle = gAngleOverride;
    if (!isnan(gOutsideOverride)) look.outside = gOutsideOverride;
    return look;
}

// 一层粒子：按景深系数从 look 推出来
static CAEmitterCell *XRXRainCell(XRXRainLook look, XRXRainDepth depth, double travel) {
    CAEmitterCell *cell = [CAEmitterCell emitterCell];
    double length = look.length * depth.length;
    CGImageRef image = XRXSoftStreakCreate(look.width * depth.width, length, look.blur * depth.blur);
    cell.contents = (__bridge id)image;
    CGImageRelease(image);
    cell.contentsScale = XRX_STREAK_SCALE;
    double speed = look.speed * depth.speed;
    cell.velocity = speed;
    cell.velocityRange = speed * look.jitter;
    // 发射器层里竖直往下（+y）；斜雨靠转整个层。
    // emissionLongitude 在这里 π/2 是往右（+x）、π 才是往下（真机实测），不是数学上从 +x 起逆时针算
    cell.emissionLongitude = M_PI;
    cell.emissionRange = 0;
    cell.lifetime = travel / (speed * 0.88);  // 最慢的那根也要落出屏幕
    cell.birthRate = look.rate * depth.rate;
    cell.scale = 1;
    cell.scaleRange = 0.2;
    // 淡淡的冷白
    CGColorRef color = CGColorCreateSRGB(0.88, 0.92, 0.96, MIN(1.0, look.alpha * depth.alpha));
    cell.color = color;
    CGColorRelease(color);
    cell.alphaRange = look.alpha * 0.3;
    return cell;
}

@interface CAFilter : NSObject
+ (instancetype)filterWithType:(NSString *)type;
@property (copy) NSString *name;
@end

// 图标降饱和：只动我们自己挂的那个滤镜（名字 xrxRainSat），别人挂的保留
static void XRXSetIconSaturation(double amount) {
    UIView *content = gIconContent;
    if (!content) return;
    NSMutableArray *filters = [NSMutableArray array];
    for (id f in content.layer.filters ?: @[]) if (![[f valueForKey:@"name"] isEqual:@"xrxRainSat"]) [filters addObject:f];
    BOOL want = amount < 0.999;
    if (want) {
        CAFilter *filter = [objc_getClass("CAFilter") filterWithType:@"colorSaturate"];
        filter.name = @"xrxRainSat";
        [filter setValue:@(amount) forKey:@"inputAmount"];
        [filters addObject:filter];
    }
    if (!want && !gSatApplied) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    content.layer.filters = filters.count ? filters : nil;
    [CATransaction commit];
    gSatApplied = want;
    XRXDebugLog(@"[Rain] 图标饱和度 %.2f", want ? amount : 1.0);
}

#pragma mark - 大雨：窗户（上薄水气、下糊、手指擦、水痕）
// 方向：
//   雨是斜着打的，上面约 30% 不太沾水，只蒙一层薄水气；往下是被雨打花的糊；两者之间斜着过渡（右边沾得高）。
//   手指划过的地方擦掉一道；隔一阵有水滴溜下来划开一道细痕。擦过的地方下面被雨点一点点打花，上面水气慢慢重新蒙上。
//   不下雨丝（擦干净时看到背景在下雨很怪）；看得见的水珠以后做折射版再说。
// 做法：几层 CABackdropLayer（糊的程度不同）叠起来，每层一个遮罩。遮罩是一张很小的图（1/4 分辨率），
// 15 次/秒在 CPU 上算（水痕、雨点打花、水气回来；手指在动时每次触摸当场再画一次），只换 mask 的 contents，模糊本身交给 GPU。
// 调试版 fake-rain：mottle=1 过渡带斑驳（渐变位置被噪声推上推下），mottle=0 平滑渐变（v15）；heavyr= 下面糊的半径，mistr= 上面水气的半径。
#define XRX_WIN_CELL 4.0
#define XRX_WIN_HZ 15.0
static CALayer *gWindowLayer;
static CALayer *gWinMistMask, *gWinMidMask, *gWinHeavyMask, *gWinHazeMask;
static NSTimer *gWinTimer;
static float *gWinClear, *gWinField;   // clear：1 = 擦干净；field：这里该多糊（0 = 只有水气，1 = 全糊）
static uint8_t *gWinBuf[3];
static int gWinW, gWinH;
static double gWinT, gWinFieldT, gWinPtW, gWinPtH;
static double gWinMottle = 1, gWinHeavyR = 10, gWinMistR = 3;
// 水痕：隔一阵有一颗看不见的水滴顺着玻璃往下溜，在糊里划开一道清楚的细痕，之后被雨打花、慢慢糊回去。
// 走走停停、微微左右扭；只在糊的地方（30% 以下）起头。调试版 fake-rain 写 riv=秒（平均隔多久一道，0 = 不要）
#define XRX_RIVULETS 4
static struct { BOOL on; double bx, y, v, top, w, left, phase, hold; } gRiv[XRX_RIVULETS];
static double gNextRiv, gRivEvery = 4;

static double XRXWinRand(double a, double b) { return a + (b - a) * ((double)arc4random() / UINT32_MAX); }
static double XRXHash1(int i) { uint32_t x = (uint32_t)i * 374761393u + 668265263u; x = (x ^ (x >> 13)) * 1274126177u; return ((x ^ (x >> 16)) & 0xffffff) / 16777215.0; }
static double XRXNoise1(double x) { int i = (int)floor(x); double f = x - i, u = f * f * (3 - 2 * f); return XRXHash1(i) * (1 - u) + XRXHash1(i + 1) * u; }
static double XRXNoise2(double x, double y) { return XRXNoise1(x + XRXNoise1(y * 1.7) * 37.3 + y * 13.1); }
static double XRXClamp01(double v) { return v < 0 ? 0 : v > 1 ? 1 : v; }

// 这里该多糊：屏幕最上面 0% 开始，往下逐渐变糊，到 30% 就满了，30% 以下全是糊。
// 30% 那条终点线略斜（雨从左边斜着来，右边沾得高一点），只有很缓的起伏。
// 斑驳只在这段渐变里：用噪声把渐变的位置推上推下（不往糊的程度上加噪声，那样会顶成硬岛）。
// 屏幕最上沿收住；下沿放开一点：相接的地方偶尔有一缕淡的伸过 30%（最多三四十 pt，越往下越少），这样才自然。
static double XRXWinHeavyAt(double x, double y, double t) {
    double W = gWinPtW, H = gWinPtH;
    double yEnd = H * 0.3 - (x - W / 2) * 0.08 + (XRXNoise2(x * 0.004 + 5, t * 0.03) - 0.5) * 30;
    double push = 0;
    if (gWinMottle > 0.5) {
        double n = (XRXNoise2(x * 0.02 + 11, y * 0.015 + t * 0.03) - 0.5) * 2 * 0.75
                 + (XRXNoise2(x * 0.06 + 31, y * 0.045 + t * 0.05) - 0.5) * 2 * 0.25;
        double env = XRXClamp01(y / (H * 0.06)) * (y <= yEnd ? 1 : exp(-pow((y - yEnd) / 35, 2)));
        push = n * yEnd * 0.2 * env;   // 正 = 这里淡一点（渐变往下推），负 = 浓一点
    }
    double u = XRXClamp01((y - push) / yEnd);
    return u * u * (3 - 2 * u);
}

static void XRXWinStamp(double x, double y, double R, double feather) {
    int i0 = MAX(0, (int)floor((x - R - feather) / XRX_WIN_CELL)), i1 = MIN(gWinW - 1, (int)ceil((x + R + feather) / XRX_WIN_CELL));
    int j0 = MAX(0, (int)floor((y - R - feather) / XRX_WIN_CELL)), j1 = MIN(gWinH - 1, (int)ceil((y + R + feather) / XRX_WIN_CELL));
    for (int j = j0; j <= j1; j++) for (int i = i0; i <= i1; i++) {
        double dx = i * XRX_WIN_CELL - x, dy = j * XRX_WIN_CELL - y, d = sqrt(dx * dx + dy * dy);
        float v = XRXClamp01((R + feather - d) / (2 * feather));
        float *c = &gWinClear[j * gWinW + i];
        if (*c < v) *c = v;
    }
}

static CGImageRef XRXWinMaskImage(uint8_t *buf) {
    CGContextRef c = CGBitmapContextCreate(buf, gWinW, gWinH, 8, gWinW, NULL, (CGBitmapInfo)kCGImageAlphaOnly);
    CGImageRef img = CGBitmapContextCreateImage(c);
    CGContextRelease(c);
    return img;
}

static void XRXWinRender(void);
static void XRXWinTick(double dt) {
    gWinT += dt;
    double W = gWinPtW, H = gWinPtH;
    if (gWinT - gWinFieldT > 0.5) {
        gWinFieldT = gWinT;
        for (int j = 0; j < gWinH; j++) for (int i = 0; i < gWinW; i++) gWinField[j * gWinW + i] = XRXWinHeavyAt(i * XRX_WIN_CELL, j * XRX_WIN_CELL, gWinT);
    }
    // 水痕：起一道新的，再让走着的往下溜
    if (gRivEvery > 0 && gWinT > gNextRiv) {
        gNextRiv = gWinT + XRXWinRand(gRivEvery * 0.4, gRivEvery * 1.6);
        for (int k = 0; k < XRX_RIVULETS; k++) if (!gRiv[k].on) {
            gRiv[k].on = YES; gRiv[k].bx = XRXWinRand(16, W - 16); gRiv[k].y = XRXWinRand(H * 0.3, H * 0.72);
            gRiv[k].v = 0; gRiv[k].top = XRXWinRand(70, 170); gRiv[k].w = XRXWinRand(4, 8.5);
            gRiv[k].left = XRXWinRand(180, 600); gRiv[k].phase = XRXWinRand(0, 100); gRiv[k].hold = XRXWinRand(0.2, 0.6);
            break;
        }
    }
    for (int k = 0; k < XRX_RIVULETS; k++) if (gRiv[k].on) {
        __typeof__(gRiv[0]) *r = &gRiv[k];
        if (r->hold > 0) { r->hold -= dt; r->v *= 0.5; }
        else {
            r->v = MIN(r->top, r->v + 260 * dt);
            if (XRXWinRand(0, 1) < dt * 0.5) r->hold = XRXWinRand(0.15, 0.7);   // 碰到涩处歇一下
        }
        double x0 = r->bx + (XRXNoise1(r->y * 0.025 + r->phase) - 0.5) * 18;
        double dy = r->v * dt, y1 = r->y + dy;
        double x1 = r->bx + (XRXNoise1(y1 * 0.025 + r->phase) - 0.5) * 18;
        int n = MAX(1, (int)ceil(dy / 2));
        for (int i = 1; i <= n; i++) { double t = (double)i / n; XRXWinStamp(x0 + (x1 - x0) * t, r->y + dy * t, r->w / 2, 2); }
        XRXWinStamp(x1, y1, r->w * 0.75, 2);   // 水滴头那里擦得宽一点
        r->y = y1; r->left -= dy;
        if (r->left <= 0 || y1 > H + 10) r->on = NO;
    }
    // 雨点把擦干净的地方一颗颗打花（只打在该糊的地方，上面不沾雨点）
    int n = (int)lround(900 * dt);
    for (int k = 0; k < n; k++) {
        double x = XRXWinRand(-10, W + 10), y = XRXWinRand(-10, H + 10);
        int ci = (int)(x / XRX_WIN_CELL), cj = (int)(y / XRX_WIN_CELL);
        if (ci < 0 || cj < 0 || ci >= gWinW || cj >= gWinH) continue;
        if (XRXWinRand(0, 1) > gWinField[cj * gWinW + ci]) continue;
        double r = XRXWinRand(3, 11);
        int i0 = MAX(0, (int)floor((x - r) / XRX_WIN_CELL)), i1 = MIN(gWinW - 1, (int)ceil((x + r) / XRX_WIN_CELL));
        int j0 = MAX(0, (int)floor((y - r) / XRX_WIN_CELL)), j1 = MIN(gWinH - 1, (int)ceil((y + r) / XRX_WIN_CELL));
        for (int j = j0; j <= j1; j++) for (int i = i0; i <= i1; i++) {
            double dx = i * XRX_WIN_CELL - x, dy = j * XRX_WIN_CELL - y, d = sqrt(dx * dx + dy * dy);
            if (d < r) gWinClear[j * gWinW + i] *= (float)(1 - 0.55 * (1 - d / r));
        }
    }
    // 水气慢慢重新蒙上（上面没有雨点，靠这个回来）
    float keep = (float)(1 - dt * 0.1);
    for (int k = 0; k < gWinW * gWinH; k++) gWinClear[k] *= keep;
    XRXWinRender();
}

// 三张遮罩：水气 = 没擦掉的地方；半糊 / 糊 = 再乘这里该多糊。只换 mask 的 contents
static void XRXWinRender(void) {
    for (int k = 0; k < gWinW * gWinH; k++) {
        double keepA = 1 - gWinClear[k], v = gWinField[k];
        double mid = XRXClamp01(v * 2), heavy = XRXClamp01(v * 2 - 1);
        gWinBuf[0][k] = (uint8_t)lround(255 * keepA);
        gWinBuf[1][k] = (uint8_t)lround(255 * keepA * mid);
        gWinBuf[2][k] = (uint8_t)lround(255 * keepA * heavy);
    }
    CGImageRef a = XRXWinMaskImage(gWinBuf[0]), b = XRXWinMaskImage(gWinBuf[1]), c = XRXWinMaskImage(gWinBuf[2]);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    gWinMistMask.contents = (__bridge id)a;
    gWinHazeMask.contents = (__bridge id)a;
    gWinMidMask.contents = (__bridge id)b;
    gWinHeavyMask.contents = (__bridge id)c;
    [CATransaction commit];
    CGImageRelease(a); CGImageRelease(b); CGImageRelease(c);
}

static CALayer *XRXWinMaskLayer(CGRect b) {
    CALayer *m = [CALayer layer];
    m.frame = b;
    m.contentsGravity = kCAGravityResize;
    m.magnificationFilter = kCAFilterLinear;
    return m;
}

static CALayer *XRXWinBackdrop(Class backdropClass, CGRect b, double radius, double scale) {
    CALayer *l = [backdropClass layer];
    l.frame = b;
    CAFilter *blur = [objc_getClass("CAFilter") filterWithType:@"gaussianBlur"];
    [blur setValue:@(radius) forKey:@"inputRadius"];
    [blur setValue:@YES forKey:@"inputNormalizeEdges"];   // 屏幕边上不发暗
    l.filters = @[ blur ];
    if ([l respondsToSelector:NSSelectorFromString(@"setScale:")]) [l setValue:@(scale) forKey:@"scale"];   // 降采样省 GPU
    return l;
}

static CALayer *XRXBuildWindow(CGRect bounds) {
    Class backdropClass = objc_getClass("CABackdropLayer");
    if (!backdropClass) return nil;
    BOOL mottle = gWinMottle > 0.5;
    gWinPtW = bounds.size.width; gWinPtH = bounds.size.height;
    int w = (int)ceil(gWinPtW / XRX_WIN_CELL) + 1, h = (int)ceil(gWinPtH / XRX_WIN_CELL) + 1;
    if (w != gWinW || h != gWinH) {
        free(gWinClear); free(gWinField); for (int i = 0; i < 3; i++) free(gWinBuf[i]);
        gWinW = w; gWinH = h;
        gWinClear = calloc(w * h, sizeof(float)); gWinField = calloc(w * h, sizeof(float));
        for (int i = 0; i < 3; i++) gWinBuf[i] = calloc(w * h, 1);
    }
    memset(gWinClear, 0, w * h * sizeof(float));
    gWinT = XRXWinRand(0, 50); gWinFieldT = -1;
    memset(gRiv, 0, sizeof(gRiv)); gNextRiv = gWinT + 1;

    CALayer *win = [CALayer layer];
    win.frame = bounds;
    CALayer *mist = XRXWinBackdrop(backdropClass, bounds, gWinMistR, 0.5);
    gWinMistMask = XRXWinMaskLayer(bounds); mist.mask = gWinMistMask;
    [win addSublayer:mist];
    {   // 半糊：水气和糊之间垫一级，两种过渡都用
        CALayer *mid = XRXWinBackdrop(backdropClass, bounds, (gWinMistR + gWinHeavyR) / 2, 0.25);
        gWinMidMask = XRXWinMaskLayer(bounds); mid.mask = gWinMidMask;
        [win addSublayer:mid];
    }
    CALayer *heavy = XRXWinBackdrop(backdropClass, bounds, gWinHeavyR, 0.25);
    gWinHeavyMask = XRXWinMaskLayer(bounds); heavy.mask = gWinHeavyMask;
    [win addSublayer:heavy];
    // 水气发一点白：一层很淡的冷白，盖在所有糊上面，擦掉的地方一起挖掉（色调统一，不会一块块的）
    CALayer *haze = [CALayer layer];
    haze.frame = bounds;
    CGColorRef hc = CGColorCreateSRGB(0.88, 0.91, 0.95, 0.06);
    haze.backgroundColor = hc;
    CGColorRelease(hc);
    gWinHazeMask = XRXWinMaskLayer(bounds); haze.mask = gWinHazeMask;
    [win addSublayer:haze];
    XRXWinTick(0);

    [gWinTimer invalidate];
    gWinTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 / XRX_WIN_HZ repeats:YES block:^(NSTimer *t) {
        if (!gWindowLayer) { [t invalidate]; if (gWinTimer == t) gWinTimer = nil; return; }
        if (!XRXRainHostVisible()) return;
        XRXWinTick(1.0 / XRX_WIN_HZ);
    }];
    XRXDebugLog(@"[Rain] 大雨窗户：%@，水气 %.1f 糊 %.1f，遮罩 %d×%d", mottle ? @"斑驳过渡" : @"连续渐变", gWinMistR, gWinHeavyR, w, h);
    return win;
}

// 手指擦水气：手指在桌面上划过的地方水气被擦掉，之后被雨点打花、水气蒙回来。
// 只旁听触摸、不吃事件，所以翻页那一划也会擦（像手真的在玻璃上抹了一下）。
// 轻点不算：手指挪开 10 pt 以上才开始擦，从按下的地方擦起。
#define XRX_FINGER_R 24.0
#define XRX_FINGER_SLOP 6.0
static BOOL gFingerDown, gFingerWiping;
static CGPoint gFingerStart, gFingerLast;

static void XRXFingerStroke(CGPoint a, CGPoint b) {
    double d = hypot(b.x - a.x, b.y - a.y);
    int n = MAX(1, (int)ceil(d / (XRX_FINGER_R * 0.35)));
    for (int i = 1; i <= n; i++) {
        double t = (double)i / n;
        XRXWinStamp(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, XRX_FINGER_R, 5);
    }
}

void XRXRainCoreFingerWipe(CGPoint point, int phase) {
    if (!gWindowLayer || !gWinClear) { gFingerDown = NO; return; }
    if (phase == 0) {
        gFingerDown = YES; gFingerWiping = NO; gFingerStart = gFingerLast = point;
        return;
    }
    if (!gFingerDown) return;
    if (!gFingerWiping) {
        if (hypot(point.x - gFingerStart.x, point.y - gFingerStart.y) < XRX_FINGER_SLOP) {
            if (phase == 2) gFingerDown = NO;
            return;
        }
        gFingerWiping = YES;
        XRXWinStamp(gFingerStart.x, gFingerStart.y, XRX_FINGER_R, 5);
        XRXDebugLog(@"[Rain] 手指擦窗 从 %.0f,%.0f", gFingerStart.x, gFingerStart.y);
    }
    XRXFingerStroke(gFingerLast, point);
    gFingerLast = point;
    if (phase == 2) gFingerDown = NO;
    XRXWinRender();   // 手指一动就画上，不等 15 次/秒的计时器
}

#pragma mark - 雷雨：远处的天光
// 窗外压暗一点，偶尔云里亮一下，没有闪电的形状。
// 什么时候亮由时刻算出来（Shared/XRXStorm），看不看都在打，在桌面上发呆时碰上就看到。看不见时不计时；看着时只有一个等下一次的计时器。压暗和亮光都放在窗户容器里（糊的上面、图标下面），跟窗户一起来去。
// 亮法：两三下叠在一起，后面拖一段慢慢暗下去的余光。
// 每一下都有个起头的坡，最亮也是半透明，不做频闪。整条曲线算好交给 render server 播
static const double kStormDark = 0.22;
static const double kFlashDay = 0.62, kFlashNight = 0.34;   // 最亮时的不透明度
static const double kFlashSeconds = 2.8, kFlashRise = 0.06;
static NSTimer *gFlashTimer;
static double gFlashEvery;       // 调试版 flash= 固定间隔（秒），0 = 正式的随机间隔
static double gNight;

void XRXRainCoreSetNight(double night) { gNight = XRXClamp01(night); }

// 第 slot 次天光，已经亮了 elapsed 秒：从那里接着放
static void XRXFlash(CAGradientLayer *flash, int64_t slot, double elapsed) {
    double (^rnd)(int, double, double) = ^(int i, double a, double b) { return a + (b - a) * XRXStormRandom(slot, i); };
    BOOL big = rnd(1, 0, 1) < 0.5;
    double at[3] = { 0, rnd(2, 0.12, 0.2), rnd(3, 0.42, 0.65) };
    double amp[3] = { big ? 0.55 : 0.3, big ? 1 : 0.5, rnd(4, 0, 1) < 0.5 ? rnd(5, 0.25, 0.5) * (big ? 1 : 0.6) : 0 };
    NSMutableArray *values = [NSMutableArray array];
    int n = (int)(kFlashSeconds * 60);
    for (int i = 0; i <= n; i++) {
        double t = kFlashSeconds * i / n, f = 0;
        for (int k = 0; k < 3; k++) {
            double u = t - at[k];
            if (u < 0) continue;
            double rise = XRXClamp01(u / kFlashRise), v = MAX(0, u - kFlashRise);
            f = MAX(f, amp[k] * rise * MAX(exp(-v / 0.1), 0.32 * exp(-v / 0.7)));
        }
        double end = XRXClamp01((kFlashSeconds - t) / 0.4);
        [values addObject:@(f * end * (kFlashDay + (kFlashNight - kFlashDay) * gNight))];
    }
    // 每次在天上不同的地方亮，从那里往四周淡开
    double x = rnd(6, 0.1, 0.9), y = rnd(7, 0.02, 0.28), w = rnd(8, 0.9, 1.4), h = rnd(9, 0.55, 0.85);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    flash.startPoint = CGPointMake(x, y);
    flash.endPoint = CGPointMake(x + w, y + h);
    [CATransaction commit];
    CAKeyframeAnimation *anim = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    anim.values = values;
    anim.duration = kFlashSeconds;
    anim.beginTime = CACurrentMediaTime() - elapsed;
    [flash addAnimation:anim forKey:@"xrxFlash"];
    XRXDebugLog(@"[Rain] 天光 %@ 位置 %.0f%%,%.0f%% 夜 %.2f 从 %.2f 秒接着放", big ? @"近" : @"远", x * 100, y * 100, gNight, elapsed);
}

// 看一眼现在：正在亮就接着放，然后等下一次
static void XRXFollowStorm(CAGradientLayer *flash) {
    double now = NSDate.date.timeIntervalSince1970;
    int64_t slot = XRXStormLastFlash(now, gFlashEvery);
    double elapsed = now - XRXStormFlashTime(slot, gFlashEvery);
    if (elapsed < kFlashSeconds && XRXRainHostVisible() && XRXFlashAllowed()) XRXFlash(flash, slot, elapsed);
    [gFlashTimer invalidate];
    __weak CAGradientLayer *weak = flash;
    gFlashTimer = [NSTimer scheduledTimerWithTimeInterval:XRXStormFlashTime(slot + 1, gFlashEvery) - now + 0.01 repeats:NO block:^(NSTimer *t) {
        CAGradientLayer *layer = weak;
        if (layer && gWindowLayer && layer.superlayer == gWindowLayer) XRXFollowStorm(layer);
    }];
}

static void XRXAddStorm(CALayer *win) {
    CALayer *dark = [CALayer layer];
    dark.frame = win.bounds;
    CGColorRef c = CGColorCreateSRGB(0.04, 0.055, 0.095, kStormDark);
    dark.backgroundColor = c;
    CGColorRelease(c);
    [win addSublayer:dark];
    CAGradientLayer *flash = [CAGradientLayer layer];
    flash.type = kCAGradientLayerRadial;
    flash.frame = win.bounds;
    NSMutableArray *colors = [NSMutableArray array];
    const double alpha[] = { 1, 0.72, 0.38, 0.16 };   // 最外面也留一点：整片天都跟着亮
    for (int i = 0; i < 4; i++) {
        CGColorRef k = CGColorCreateSRGB(0.81, 0.85, 1.0, alpha[i]);
        [colors addObject:(__bridge_transfer id)k];
    }
    flash.colors = colors;
    flash.locations = @[ @0, @0.25, @0.6, @1 ];
    flash.opacity = 0;
    [win addSublayer:flash];
    XRXFollowStorm(flash);
}


#pragma mark - 大雨：底部水雾
// 大雨底部水雾：大雨砸地溅起的细水沫，
// 贴着屏幕底部浮一层很淡的白雾。三档的招牌：小雨雨丝、中雨溅射、大雨水雾。
// 两层软噪声图（建层时画一次，左右可接）各自无限平移，一层往右一层往左，速度不同；容器用竖直渐变遮罩只留底部。
// 雨砸到 Dock 上溅水花时，同一点冒一小团雾（XRXMistPuff），慢慢长大、往上飘、散掉；屏底再由发射器偶尔冒几团。
// 全是 Core Animation 自己播的动画，不逐帧算。
static const double kMistTop = 0.78, kMistFade = 0.80, kMistOpacity = 0.36;
static CALayer *gMistLayer;
static CGImageRef gMistPuffImage;

// 软噪声：一堆白色软圆点，左右各再画一份，横向可无缝平铺；图宽 2 × tile（平移一个 tile 正好接上）
static CGImageRef XRXMistTexture(double tileW, double h, double scale, int blobs) {
    size_t pw = (size_t)ceil(tileW * 2 * scale), ph = (size_t)ceil(h * scale);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, pw, ph, 8, pw * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGFloat comps[] = { 1, 1, 1, 1, 1, 1, 1, 0 };
    CGFloat locs[] = { 0, 1 };
    CGGradientRef g = CGGradientCreateWithColorComponents(space, comps, locs, 2);
    for (int i = 0; i < blobs; i++) {
        double x = XRXWinRand(0, tileW), y = XRXWinRand(h * 0.15, h), r = XRXWinRand(20, 60) * (0.6 + 0.6 * y / h);
        CGContextSetAlpha(c, XRXWinRand(0.12, 0.45));
        for (int k = 0; k < 3; k++) {
            CGPoint p = CGPointMake((x + k * tileW) * scale, (h - y) * scale);
            CGContextDrawRadialGradient(c, g, p, 0, p, r * scale, 0);
        }
    }
    CGGradientRelease(g);
    CGImageRef img = CGBitmapContextCreateImage(c);
    CGContextRelease(c);
    CGColorSpaceRelease(space);
    return img;
}

static CGImageRef XRXMistPuffCreate(void) {
    enum { S = 48 };
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, S, S, 8, S * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGFloat comps[] = { 1, 1, 1, 1, 1, 1, 1, 0 };
    CGFloat locs[] = { 0, 1 };
    CGGradientRef g = CGGradientCreateWithColorComponents(space, comps, locs, 2);
    CGContextDrawRadialGradient(c, g, CGPointMake(S / 2.0, S / 2.0), 0, CGPointMake(S / 2.0, S / 2.0), S / 2.0, 0);
    CGGradientRelease(g);
    CGImageRef img = CGBitmapContextCreateImage(c);
    CGContextRelease(c);
    CGColorSpaceRelease(space);
    return img;
}

// 一团雾：在 at 冒出来，1～1.8 秒里长大、往上飘一点、横着漂一点，先浓后散
static void XRXMistPuff(CGPoint at) {
    CALayer *box = gMistLayer;
    if (!box || !gMistPuffImage || XRXWinRand(0, 1) > 0.6) return;
    double r = XRXWinRand(8, 14), life = XRXWinRand(1.0, 1.8);
    CALayer *puff = [CALayer layer];
    puff.contents = (__bridge id)gMistPuffImage;
    puff.bounds = CGRectMake(0, 0, r * 2, r * 2);
    CGPoint end = CGPointMake(at.x + XRXWinRand(-8, 14) * life, at.y - 2 - 9 * life);
    puff.position = end;
    puff.opacity = 0;
    CABasicAnimation *move = [CABasicAnimation animationWithKeyPath:@"position"];
    move.fromValue = [NSValue valueWithCGPoint:CGPointMake(at.x, at.y - 2)];
    move.toValue = [NSValue valueWithCGPoint:end];
    CABasicAnimation *grow = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    grow.fromValue = @0.6; grow.toValue = @2.2;
    CAKeyframeAnimation *fade = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    fade.values = @[ @0, @0.7, @0.45, @0 ];
    fade.keyTimes = @[ @0, @0.3, @0.6, @1 ];
    CAAnimationGroup *g = [CAAnimationGroup animation];
    g.animations = @[ move, grow, fade ];
    g.duration = life;
    g.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [CATransaction setCompletionBlock:^{
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [puff removeFromSuperlayer];
        [CATransaction commit];
    }];
    [puff addAnimation:g forKey:@"xrxPuff"];
    [box addSublayer:puff];
    [CATransaction commit];
}

static void XRXRemoveMist(BOOL animated) {
    CALayer *root = gMistLayer;
    gMistLayer = nil;
    if (!root) return;
    if (!animated) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [root removeFromSuperlayer];
        [CATransaction commit];
        return;
    }
    [CATransaction begin];
    [CATransaction setAnimationDuration:XRX_WEATHER_FADE_SECONDS];
    [CATransaction setCompletionBlock:^{ [root removeFromSuperlayer]; }];
    root.opacity = 0;
    [CATransaction commit];
}

static void XRXBuildMist(UIView *home, BOOL animated) {
    XRXRemoveMist(NO);
    CGRect bounds = home.bounds;
    double w = bounds.size.width, h = bounds.size.height, top = h * kMistTop, mh = h - top + 20;
    if (!gMistPuffImage) gMistPuffImage = XRXMistPuffCreate();

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CALayer *root = [CALayer layer];
    root.frame = bounds;
    root.zPosition = 9995;   // 图标、水花上面（水汽在窗前），冷灰（9997）下面
    XRXNoHitTest(root);
    CAGradientLayer *mask = [CAGradientLayer layer];   // 只留底部：上面透明，往下渐渐全显
    mask.frame = bounds;
    mask.colors = @[ (__bridge id)UIColor.clearColor.CGColor, (__bridge id)[UIColor colorWithWhite:0 alpha:0.6].CGColor, (__bridge id)UIColor.blackColor.CGColor ];
    mask.locations = @[ @(kMistFade), @(kMistFade + (1 - kMistFade) * 0.45), @1 ];
    root.mask = mask;

    // 两层：{ 纹理宽倍数, 速度 pt/s（正 = 往右）, 不透明度 }
    const double layers[2][3] = { { 1.0, 10, 0.75 }, { 1.4, -6, 0.55 } };
    for (int i = 0; i < 2; i++) {
        double tileW = w * layers[i][0], speed = layers[i][1];
        CGImageRef tex = XRXMistTexture(tileW, mh, 1, 26);
        CALayer *l = [CALayer layer];
        l.contents = (__bridge id)tex;
        CGImageRelease(tex);
        l.anchorPoint = CGPointZero;
        l.bounds = CGRectMake(0, 0, tileW * 2, mh);
        l.opacity = layers[i][2];
        // 往右飘：从 -tile 平移到 0；往左：从 0 到 -tile。到头正好接上，无限重复
        double from = speed > 0 ? -tileW : 0, to = speed > 0 ? 0 : -tileW;
        l.position = CGPointMake(from, top);
        CABasicAnimation *drift = [CABasicAnimation animationWithKeyPath:@"position.x"];
        drift.fromValue = @(from); drift.toValue = @(to);
        drift.duration = tileW / fabs(speed);
        drift.repeatCount = HUGE_VALF;
        drift.timeOffset = XRXWinRand(0, drift.duration);
        CABasicAnimation *bob = [CABasicAnimation animationWithKeyPath:@"position.y"];   // 慢慢上下浮一点
        bob.fromValue = @(top - 3); bob.toValue = @(top + 3);
        bob.duration = 9 + 5 * i;
        bob.autoreverses = YES;
        bob.repeatCount = HUGE_VALF;
        bob.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [l addAnimation:drift forKey:@"xrxMistDrift"];
        [l addAnimation:bob forKey:@"xrxMistBob"];
        [root addSublayer:l];
    }

    // 屏底：雨砸地冒的小团雾，发射器偶尔冒（不对着具体哪滴雨）
    CAEmitterLayer *ground = [CAEmitterLayer layer];
    ground.frame = bounds;
    ground.emitterShape = kCAEmitterLayerLine;
    ground.emitterPosition = CGPointMake(w / 2, h - 6);
    ground.emitterSize = CGSizeMake(w, 0);
    CAEmitterCell *cell = [CAEmitterCell emitterCell];
    cell.contents = (__bridge id)gMistPuffImage;
    cell.birthRate = 3;
    cell.lifetime = 1.6;
    cell.lifetimeRange = 0.4;
    cell.velocity = 9;
    cell.velocityRange = 4;
    cell.emissionLongitude = 0;   // 往上（π 才是往下，见雨丝那里的坑）
    cell.emissionRange = 0.5;
    cell.scale = 0.4;
    cell.scaleSpeed = 0.6;
    cell.alphaSpeed = -0.3 / 1.6;
    CGColorRef white = CGColorCreateSRGB(1, 1, 1, 0.3);
    cell.color = white;
    CGColorRelease(white);
    ground.emitterCells = @[ cell ];
    [root addSublayer:ground];

    root.opacity = 0;
    [home.layer addSublayer:root];
    [CATransaction commit];
    gMistLayer = root;
    [CATransaction begin];
    [CATransaction setDisableActions:gInstant];
    [CATransaction setAnimationDuration:animated ? XRX_WEATHER_FADE_SECONDS : 0.6];
    root.opacity = kMistOpacity;
    [CATransaction commit];
    XRXDebugLog(@"[Rain] 底部水雾 从 y=%.0f，不透明度 %.2f", top, kMistOpacity);
}

static void XRXRemoveRain(BOOL animated) {
    [gFlashTimer invalidate];
    gFlashTimer = nil;
    XRXRemoveMist(animated);
    CAEmitterLayer *layer = gRainLayer;
    CALayer *clip = gRainClip;
    gRainClip = nil;
    CALayer *veil = gVeilLayer;
    CALayer *outside = gOutsideLayer;
    CALayer *splash = gSplashLayer;
    CALayer *sill = gSillLayer;
    CALayer *win = gWindowLayer;
    gWindowLayer = nil;
    [gWinTimer invalidate];
    gWinTimer = nil;
    gSplashLayer = nil;
    gSillLayer = nil;
    gRainLayer = nil;
    gVeilLayer = nil;
    gOutsideLayer = nil;
    gShownCondition = XRXConditionUnknown;
    XRXSetIconSaturation(1);
    if (!layer && !veil && !outside && !splash && !sill && !win) return;
    XRXDebugLog(@"[Rain] 撤雨层（%@）", animated ? @"慢慢淡出" : @"直接撤");
    if (!animated) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [layer removeFromSuperlayer];
        [clip removeFromSuperlayer];
        [veil removeFromSuperlayer];
        [outside removeFromSuperlayer];
        [splash removeFromSuperlayer];
        [sill removeFromSuperlayer];
        [win removeFromSuperlayer];
        [CATransaction commit];
        return;
    }
    // 雨停：不再生新雨丝，已经在落的落完，再淡掉；冷灰一起慢慢退
    layer.birthRate = 0;
    [CATransaction begin];
    [CATransaction setAnimationDuration:XRX_WEATHER_FADE_SECONDS];
    [CATransaction setCompletionBlock:^{ [layer removeFromSuperlayer]; [clip removeFromSuperlayer]; [veil removeFromSuperlayer]; [outside removeFromSuperlayer]; [splash removeFromSuperlayer]; [sill removeFromSuperlayer]; [win removeFromSuperlayer]; }];
    layer.opacity = 0;
    veil.opacity = 0;
    outside.opacity = 0;
    win.opacity = 0;
    splash.opacity = 0;
    if ([sill isKindOfClass:CAEmitterLayer.class]) ((CAEmitterLayer *)sill).birthRate = 0;
    [CATransaction commit];
    XRXDebugLog(@"[Rain] 雨停，淡出");
}

static void XRXStartDrops(XRXRainLook look, NSArray<NSValue *> *sills);   // 一滴一滴的雨，在下面
static BOOL gDropSillOnly;   // 大雨：XRXSpawnDrop 只发落到窗台上的（雨丝本身由发射器出）

static void XRXBuildRain(UIView *home, XRXCondition condition, BOOL animated) {
    XRXRemoveRain(NO);
    XRXRainLook look = XRXLookFor(condition);
    CGRect bounds = home.bounds;
    double w = bounds.size.width, h = bounds.size.height;
    double a = (fabs(look.angle) + look.gust) * M_PI / 180;   // 阵风时会转得更斜，层要按最斜的算
    // 转过 angle 之后还要盖满屏幕：外接矩形，再留出雨丝长度的余量
    double layerW = w * cos(a) + h * sin(a) + 20;
    double maxLength = look.length * kDepths[2].length + 6 * look.blur * kDepths[2].blur;
    double layerH = w * sin(a) + h * cos(a) + maxLength * 2;

    CAEmitterLayer *layer = [CAEmitterLayer layer];
    layer.zPosition = 0;
    layer.bounds = CGRectMake(0, 0, layerW, layerH);
    layer.position = CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds));
    // 正角度往右下斜：层逆时针转（屏幕坐标里负角），原本竖直向下的 +y 就偏向右下
    layer.affineTransform = CGAffineTransformMakeRotation(-look.angle * M_PI / 180);
    layer.emitterShape = kCAEmitterLayerLine;
    // 层比屏幕高出两根雨丝长，发射线贴着层顶，在屏幕外
    layer.emitterPosition = CGPointMake(layerW / 2, 2);
    layer.emitterSize = CGSizeMake(layerW, 0);
    layer.renderMode = kCAEmitterLayerUnordered;
    double travel = layerH + maxLength;
    NSMutableArray *cells = [NSMutableArray array];
    if (look.layers <= 1) [cells addObject:XRXRainCell(look, kDepths[1], travel)];
    else for (size_t i = 0; i < sizeof(kDepths) / sizeof(kDepths[0]); i++) [cells addObject:XRXRainCell(look, kDepths[i], travel)];
    layer.emitterCells = cells;
    // 往前拨：一出来屏幕上就已经下满了（按最慢那层算）
    layer.beginTime = CACurrentMediaTime() - travel / (look.speed * kDepths[0].speed * 0.85);

    // 阵风：整层再转一点、雨变密，交给 render server 循环播，SpringBoard 不用管
    if (look.gust > 0.1) {
        NSMutableArray *angles = [NSMutableArray array], *rates = [NSMutableArray array];
        for (NSNumber *g in XRXGustStrengths()) {
            [angles addObject:@(-(look.angle + look.gust * g.doubleValue) * M_PI / 180)];
            [rates addObject:@(1 + 1.6 * g.doubleValue)];
        }
        CAKeyframeAnimation *sway = [CAKeyframeAnimation animationWithKeyPath:@"transform.rotation.z"];
        sway.values = angles;
        CAKeyframeAnimation *pour = [CAKeyframeAnimation animationWithKeyPath:@"birthRate"];
        pour.values = rates;
        for (CAKeyframeAnimation *anim in @[ sway, pour ]) {
            anim.keyTimes = XRXGustKeyTimes();
            anim.duration = XRX_GUST_PERIOD;
            anim.repeatCount = HUGE_VALF;
            anim.calculationMode = kCAAnimationCubic;
            anim.removedOnCompletion = NO;
        }
        [layer addAnimation:sway forKey:@"xrxGustSway"];
        [layer addAnimation:pour forKey:@"xrxGustPour"];
    }
    layer.opacity = 0;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    // 插在图标下面：雨在窗外，图标在窗边
    UIView *content = gIconContent;
    // 有窗台水花时：雨丝只下到窗台线，砸上去就停（Dock 透明时这条线看不见，靠「雨在这里停、水花从这里起」
    // 让人感觉到有一道窗台；雨丝穿过去会很怪）
    CALayer *root = layer;
    NSArray<NSValue *> *sillRects = @[];
    if (look.sill > 0.1) {
        sillRects = XRXRainHostSills(home);
        CALayer *clip = [CALayer layer];
        clip.frame = bounds;
        clip.mask = XRXSillMask(bounds, sillRects, gSillRadius);   // 按窗台的圆角挖，圆角那里雨也落到弯下去的边上
        [clip addSublayer:layer];   // 容器原点和 home 一样在 (0,0)，雨层坐标不用改
        root = clip;
        gRainClip = clip;
    }
    XRXNoHitTest(root);
    if (content && content.superview == home) [home.layer insertSublayer:root below:content.layer];
    else [home.layer insertSublayer:root atIndex:0];

    // 窗外糊：CABackdropLayer 拍下它后面（壁纸窗口）的画面再模糊，放在雨层下面
    CALayer *outside = nil;
    Class backdropClass = objc_getClass("CABackdropLayer");
    if (look.outside > 0.05 && backdropClass) {
        // 一个容器装两层：底下轻轻化开的景物，上面亮部晕开的光
        outside = [CALayer layer];
        outside.frame = bounds;
        CALayer *base = [backdropClass layer];
        base.frame = outside.bounds;
        CAFilter *blur = [objc_getClass("CAFilter") filterWithType:@"gaussianBlur"];
        [blur setValue:@(look.outside) forKey:@"inputRadius"];
        [blur setValue:@YES forKey:@"inputNormalizeEdges"];   // 屏幕边上不发暗
        base.filters = @[ blur ];
        [outside addSublayer:base];

        double glowOpacity = isnan(gGlowOverride) ? kGlowOpacity : gGlowOverride;
        double glowRadius = isnan(gGlowROverride) ? kGlowRadius : gGlowROverride;
        if (glowOpacity > 0.01) {
            CALayer *glow = [backdropClass layer];
            glow.frame = outside.bounds;
            float g = kGlowGain, b = -(kGlowGain - 1);
            CAColorMatrix m = { g, 0, 0, 0, b,   0, g, 0, 0, b,   0, 0, g, 0, b,   0, 0, 0, 1, 0 };
            CAFilter *bright = [objc_getClass("CAFilter") filterWithType:@"colorMatrix"];
            [bright setValue:[NSValue valueWithBytes:&m objCType:@encode(CAColorMatrix)] forKey:@"inputColorMatrix"];
            CAFilter *spread = [objc_getClass("CAFilter") filterWithType:@"gaussianBlur"];
            [spread setValue:@(glowRadius) forKey:@"inputRadius"];
            [spread setValue:@YES forKey:@"inputNormalizeEdges"];
            glow.filters = @[ bright, spread ];
            glow.compositingFilter = @"screenBlendMode";
            glow.opacity = glowOpacity;
            if ([glow respondsToSelector:NSSelectorFromString(@"setScale:")]) [glow setValue:@0.25 forKey:@"scale"];  // 大半径，降采样省 GPU
            [outside addSublayer:glow];
        }
        outside.opacity = 0;
        XRXNoHitTest(outside);   // 整屏层不参与点击判断（XRXLayerUtil.h）
        [home.layer insertSublayer:outside below:root];
    }

    // 雷雨：水气窗（上薄水气、下糊、手指擦、水痕），也在雨层、图标下面。大雨不用窗户
    CALayer *win = nil;
    if (condition == XRXConditionThunder) {
        win = XRXBuildWindow(bounds);
        if (win) XRXAddStorm(win);
        win.opacity = 0;
        XRXNoHitTest(win);   // 整屏层不参与点击判断（XRXLayerUtil.h）
        if (win) [home.layer insertSublayer:win below:root];
    }

    // 阵风打在玻璃上的小水点：在图标上面，风来时一颗颗冒出来，慢慢淡掉、微微往下坠
    CAEmitterLayer *splash = nil;
    if (look.splash > 0.1 && look.gust > 0.1) {
        splash = [CAEmitterLayer layer];
        splash.zPosition = 9996;
        splash.frame = bounds;
        splash.emitterShape = kCAEmitterLayerRectangle;
        splash.emitterMode = kCAEmitterLayerSurface;
        splash.emitterPosition = CGPointMake(w / 2, h / 2);
        splash.emitterSize = CGSizeMake(w, h);
        CAEmitterCell *dot = [CAEmitterCell emitterCell];
        dot.contents = (__bridge id)XRXSplashImage();
        dot.contentsScale = 3;
        dot.birthRate = look.splash;
        dot.lifetime = 3.5;
        dot.lifetimeRange = 1.5;
        dot.velocity = 3;               // 慢慢往下坠一点
        dot.velocityRange = 2;
        dot.emissionLongitude = M_PI;   // 往下（π 是 +y，见上面的坑）
        dot.scale = 0.9;                // 24px / 3 = 8pt × 0.9 ≈ 7pt 宽
        dot.scaleRange = 0.45;
        dot.alphaSpeed = -1.0 / 3.5;
        CGColorRef white = CGColorCreateSRGB(1, 1, 1, 0.8);
        dot.color = white;
        CGColorRelease(white);
        splash.emitterCells = @[ dot ];
        // 只在风来时冒：layer.birthRate 跟着风力走，平时 0
        CAKeyframeAnimation *hit = [CAKeyframeAnimation animationWithKeyPath:@"birthRate"];
        NSMutableArray *v = [NSMutableArray array];
        for (NSNumber *g in XRXGustStrengths()) [v addObject:@(pow(g.doubleValue, 1.5))];
        hit.values = v;
        hit.keyTimes = XRXGustKeyTimes();
        hit.duration = XRX_GUST_PERIOD;
        hit.repeatCount = HUGE_VALF;
        hit.removedOnCompletion = NO;
        hit.beginTime = 0;
        splash.birthRate = 0;
        splash.beginTime = layer.beginTime;   // 和雨层同一条时间线，风和水点对得上
        [splash addAnimation:hit forKey:@"xrxGustHit"];
        splash.opacity = 0;
        XRXNoHitTest(splash);   // 整屏层不参与点击判断（XRXLayerUtil.h）
        [home.layer addSublayer:splash];
    }

    // 窗台水花（中雨）：「哪滴雨砸到窗台，就在哪里溅」。粒子发射器拿不到每滴雨落在哪，
    // 所以中雨的雨丝不用发射器，改成一滴一滴自己发（XRXSpawnDrop）：每滴是一个小层、交给 render server 落下来，
    // 落到窗台那一刻在同一个位置溅起几颗水珠。只在生成和落地时用一点 CPU（每秒二十来次），不逐帧算。
    // 用发射器沿窗台随机溅的话，水花和雨丝对不上。
    CALayer *sill = nil;
    if (look.sill > 0.1) {
        sill = [CALayer layer];
        sill.zPosition = 9996;
        sill.frame = bounds;
        sill.mask = XRXSillMask(bounds, sillRects, gSillRadius);   // 落回窗台的水珠就看不见了
        XRXNoHitTest(sill);   // 整屏层不参与点击判断（XRXLayerUtil.h）
        [home.layer addSublayer:sill];
        // 中雨的雨丝全由 XRXSpawnDrop 发，发射器不出雨；大雨雨丝照样用发射器，XRXSpawnDrop 只发落到 Dock 上溅的那些
        if (condition != XRXConditionHeavyRain) layer.birthRate = 0;
        XRXDebugLog(@"[Rain] 一滴一滴的雨 每秒 %.0f 滴%@，窗台 %@", condition == XRXConditionHeavyRain ? look.sill : look.rate,
                    condition == XRXConditionHeavyRain ? @"（只落 Dock）" : @"", XRXSillsDesc(sillRects));
    }

    // 雨天冷灰，盖在图标上面
    double veilK = MAX(0.0, MIN(2.5, (condition == XRXConditionHeavyRain || condition == XRXConditionThunder ? 1.3 : 1.0) * gMulVeil));
    CAGradientLayer *veil = [CAGradientLayer layer];
    veil.zPosition = 9997;
    veil.frame = bounds;
    // 起雾：上面透明，越往下越浓，中途按二次曲线慢慢起来，不出现一条明显的边
    double mistA = MIN(0.6, kVeilBottomAlpha * veilK);
    CGColorRef c0 = CGColorCreateSRGB(kVeilColor[0], kVeilColor[1], kVeilColor[2], 0);
    CGColorRef c1 = CGColorCreateSRGB(kVeilColor[0], kVeilColor[1], kVeilColor[2], mistA * 0.25);
    CGColorRef c2 = CGColorCreateSRGB(kVeilColor[0], kVeilColor[1], kVeilColor[2], mistA);
    veil.colors = @[ (__bridge id)c0, (__bridge id)c1, (__bridge id)c2 ];
    veil.locations = @[ @0, @0.5, @1 ];
    veil.startPoint = CGPointMake(0.5, kVeilStart);
    veil.endPoint = CGPointMake(0.5, 1);
    CGColorRelease(c0);
    CGColorRelease(c1);
    CGColorRelease(c2);
    XRXSetIconSaturation(isnan(gSatOverride) ? MAX(0.3, 1 - kVeilDesat * veilK) : gSatOverride);
    veil.opacity = 0;
    XRXNoHitTest(veil);   // 整屏层不参与点击判断（XRXLayerUtil.h）
    if (veilK > 0) [home.layer addSublayer:veil];
    [CATransaction commit];
    [CATransaction begin];
    [CATransaction setDisableActions:gInstant];
    [CATransaction setAnimationDuration:animated ? XRX_WEATHER_FADE_SECONDS : 0.6];
    layer.opacity = 1;
    veil.opacity = 1;
    outside.opacity = 1;
    win.opacity = 1;
    splash.opacity = 1;
    [CATransaction commit];

    gRainLayer = layer;
    gVeilLayer = veil;
    gOutsideLayer = outside;
    gWindowLayer = win;
    gSplashLayer = splash;
    gSillLayer = sill;
    gDropSillOnly = condition == XRXConditionHeavyRain;
    if (sill) XRXStartDrops(look, sillRects);
    if (condition == XRXConditionHeavyRain) XRXBuildMist(home, animated);
    gShownCondition = condition;
    XRXDebugLog(@"[Rain] 建雨层 %@ rate=%.0f speed=%.0f len=%.0f alpha=%.2f width=%.2f blur=%.2f angle=%.1f 层 %.0f×%.0f 在图标下=%d",
                XRXConditionName(condition), look.rate, look.speed, look.length, look.alpha, look.width, look.blur, look.angle,
                layerW, layerH, (int)(content && content.superview == home));
    XRXDebugLog(@"[Rain] 冷灰 强度 %.2f，窗外糊 %.1f%@", veilK, look.outside, outside ? @"" : @"（没建）");
}

// animated：天况真的变了（开始下 / 雨停 / 小雨 ⇄ 大雨）时慢慢过渡；其余（重新可见、挪层）直接到位
#pragma mark - 一滴一滴的雨（中雨）

static XRXRainLook gDropLook;      // 建层时记下当时的样子
static NSArray<NSValue *> *gDropSills;   // 窗台各块在 home 里的位置
static CGImageRef gDropImage;      // 雨丝贴图（建层时按长宽生成）
static CGImageRef gBeadImage;      // 水珠贴图

static double XRXRand(double a, double b) { return a + (b - a) * ((double)arc4random() / UINT32_MAX); }

// 一颗溅起的水珠：抛物线 = 二次贝塞尔（控制点在两条切线的交点），时间线性，就是匀速 x + 重力 y
static void XRXAddBead(CALayer *box, CGPoint at, double vx, double vy, double size, double alpha) {
    const double g = 800;
    double T = 2 * vy / g;                        // 落回窗台线的时间
    CALayer *bead = [CALayer layer];
    bead.contents = (__bridge id)gBeadImage;
    bead.bounds = CGRectMake(0, 0, size, size);
    bead.position = CGPointMake(at.x + vx * T, at.y);
    bead.opacity = 0;
    UIBezierPath *path = [UIBezierPath bezierPath];
    [path moveToPoint:at];
    [path addQuadCurveToPoint:CGPointMake(at.x + vx * T, at.y) controlPoint:CGPointMake(at.x + vx * T / 2, at.y - vy * T / 2)];
    CAKeyframeAnimation *fly = [CAKeyframeAnimation animationWithKeyPath:@"position"];
    fly.path = path.CGPath;
    fly.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
    CAKeyframeAnimation *fade = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    fade.values = @[ @(alpha), @(alpha), @0 ];
    fade.keyTimes = @[ @0, @0.6, @1 ];
    CAAnimationGroup *group = [CAAnimationGroup animation];
    group.animations = @[ fly, fade ];
    group.duration = T;
    [bead addAnimation:group forKey:@"xrxBead"];
    [box addSublayer:bead];
}

// 一次「砸」——皇冠式溅开：5～7 颗水珠沿一个扇面（离竖直 ±70°）
// 均匀往四周炸开；落点一圈小水冠一闪就收；再一道扁水纹往两边散开。
static void XRXSplashAt(CGPoint at) {
    CALayer *box = gSillLayer;
    if (!box || !gBeadImage) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CALayer *group = [CALayer layer];   // 这一次溅的东西装一起，到时间一起拿掉
    group.frame = box.bounds;
    [box addSublayer:group];

    int n = 5 + (int)arc4random_uniform(3);
    for (int i = 0; i < n; i++) {
        double a = (-70 + 140 * (i + XRXRand(-0.3, 0.3)) / (n - 1)) * M_PI / 180;
        double v = XRXRand(70, 120);
        XRXAddBead(group, at, sin(a) * v, cos(a) * v, XRXRand(1.4, 2.4), XRXRand(0.5, 0.8));
    }

    // 水冠：左右两道往外翘的小弧，从落点长出来、放大、淡掉
    CAShapeLayer *crown = [CAShapeLayer layer];
    crown.frame = CGRectMake(at.x - 10, at.y - 10, 20, 10);
    UIBezierPath *cp = [UIBezierPath bezierPath];
    [cp moveToPoint:CGPointMake(8, 10)];  [cp addQuadCurveToPoint:CGPointMake(3, 3) controlPoint:CGPointMake(7, 6)];
    [cp moveToPoint:CGPointMake(12, 10)]; [cp addQuadCurveToPoint:CGPointMake(17, 3) controlPoint:CGPointMake(13, 6)];
    crown.path = cp.CGPath;
    crown.fillColor = nil;
    CGColorRef crownColor = CGColorCreateSRGB(0.9, 0.94, 0.98, 1);
    crown.strokeColor = crownColor;
    CGColorRelease(crownColor);
    crown.lineWidth = 0.7;
    crown.lineCap = kCALineCapRound;
    crown.anchorPoint = CGPointMake(0.5, 1);
    crown.position = at;
    crown.opacity = 0;
    CABasicAnimation *grow = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    grow.fromValue = @0.35; grow.toValue = @1.25;
    CABasicAnimation *crownFade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    crownFade.fromValue = @0.55; crownFade.toValue = @0;
    CAAnimationGroup *cg = [CAAnimationGroup animation];
    cg.animations = @[ grow, crownFade ];
    cg.duration = 0.18;
    cg.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [crown addAnimation:cg forKey:@"xrxCrown"];
    [group addSublayer:crown];

    CALayer *ring = [CALayer layer];
    ring.contents = (__bridge id)gBeadImage;
    ring.bounds = CGRectMake(0, 0, 12, 1.6);
    ring.position = CGPointMake(at.x, at.y - 0.8);
    ring.opacity = 0;
    CABasicAnimation *spread = [CABasicAnimation animationWithKeyPath:@"transform.scale.x"];
    spread.fromValue = @0.25; spread.toValue = @1.0;
    CABasicAnimation *ringFade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    ringFade.fromValue = @0.4; ringFade.toValue = @0;
    CAAnimationGroup *rg = [CAAnimationGroup animation];
    rg.animations = @[ spread, ringFade ];
    rg.duration = 0.4;
    [ring addAnimation:rg forKey:@"xrxRing"];
    [group addSublayer:ring];
    [CATransaction commit];
    // 最长的水珠约 0.3 秒落回，留点余量再整组拿掉
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [group removeFromSuperlayer];
        [CATransaction commit];
    });
}

// 发一滴雨：从屏幕上方（或者 prewarm 时从半空）斜着落到窗台线，落地那一刻在同一个 x 溅
static void XRXSpawnDrop(BOOL prewarm) {
    CALayer *clip = gRainClip;
    if (!clip || !gDropImage) return;
    XRXRainLook look = gDropLook;
    double angle = (look.angle + XRXRand(-1, 1)) * M_PI / 180;
    double speed = look.speed * XRXRand(1 - look.jitter, 1 + look.jitter);
    double length = look.length * XRXRand(0.85, 1.15);
    double w = clip.bounds.size.width, h = clip.bounds.size.height;
    double endX = XRXRand(-20, w + 20);
    if (gDropSillOnly) {   // 大雨：挑一块窗台，落在它上面
        if (!gDropSills.count) return;
        CGRect s = gDropSills[arc4random_uniform((uint32_t)gDropSills.count)].CGRectValue;
        endX = XRXRand(CGRectGetMinX(s) + 4, CGRectGetMaxX(s) - 4);
    }
    // 落到窗台上表面（圆角处是弯下去的那条边），上下再有几 pt 的偏差，不排成一条线；
    // 窗台外面（左右两边）一直落到屏幕底，不溅
    double top = XRXSillTopAt(gDropSills, gSillRadius, endX);
    BOOL onSill = !isnan(top);
    double sillY = onSill ? top - XRXRand(-1.5, 6) : h + length;
    double startY = prewarm ? XRXRand(-length, sillY - 10) : -length - XRXRand(0, 40);
    double dist = (sillY - startY) / cos(angle);
    double startX = endX - tan(angle) * (sillY - startY);
    double T = dist / speed;

    CALayer *drop = [CALayer layer];
    drop.contents = (__bridge id)gDropImage;
    drop.contentsScale = XRX_STREAK_SCALE;
    drop.bounds = CGRectMake(0, 0, CGImageGetWidth(gDropImage) / XRX_STREAK_SCALE, length);
    drop.anchorPoint = CGPointMake(0.5, 1);   // 锚在雨丝的头（下端）
    drop.affineTransform = CGAffineTransformMakeRotation(-angle);
    drop.opacity = look.alpha * XRXRand(0.8, 1.2);
    CGPoint end = CGPointMake(endX, sillY + (onSill ? 3 : 0));   // 头稍微没进窗台一点，看着是砸进去（遮罩会盖掉）
    drop.position = end;
    CABasicAnimation *fall = [CABasicAnimation animationWithKeyPath:@"position"];
    fall.fromValue = [NSValue valueWithCGPoint:CGPointMake(startX, startY)];
    fall.toValue = [NSValue valueWithCGPoint:end];
    fall.duration = T;
    fall.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [CATransaction setCompletionBlock:^{
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [drop removeFromSuperlayer];
        [CATransaction commit];
        // 落到窗台范围里才溅（Dock 左右两边外面没有窗台）
        if (gRainClip && onSill) { XRXSplashAt(CGPointMake(endX, sillY)); if (gDropSillOnly) XRXMistPuff(CGPointMake(endX, sillY)); }
    }];
    [drop addAnimation:fall forKey:@"xrxFall"];
    [clip addSublayer:drop];
    [CATransaction commit];
}

static NSTimer *gDropTimer;
static void XRXStartDrops(XRXRainLook look, NSArray<NSValue *> *sills) {
    [gDropTimer invalidate];
    gDropTimer = nil;
    gDropLook = look;
    if (gDropSillOnly) gDropLook.rate = look.sill;
    gDropSills = sills;
    if (gDropImage) CGImageRelease(gDropImage);
    gDropImage = XRXSoftStreakCreate(look.width, look.length, look.blur);
    if (!gBeadImage) gBeadImage = XRXSoftDotImage(8, 8);
    // 一出来就是满的：先在半空撒一屏
    int prewarm = (int)lround(gDropLook.rate * (gHomeView.bounds.size.height * 0.85 / look.speed));
    for (int i = 0; i < prewarm; i++) XRXSpawnDrop(YES);
    // 每 50ms 按泊松近似发几滴；只在雨层还在时跑
    gDropTimer = [NSTimer scheduledTimerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *t) {
        if (!gRainClip || !gSillLayer) { [t invalidate]; if (gDropTimer == t) gDropTimer = nil; return; }
        if (!XRXRainHostVisible()) return;
        // 每半秒看一眼窗台变没变：Dock 藏起 / 露出、翻页后最下面一排图标换了位置
        static int refresh;
        if (++refresh % 10 == 0 && gHomeView) {
            NSArray<NSValue *> *now = XRXRainHostSills(gHomeView);
            if (!XRXSillsEqual(now, gDropSills)) {
                gDropSills = now;
                CGRect b = gHomeView.bounds;
                [CATransaction begin];
                [CATransaction setDisableActions:YES];
                gRainClip.mask = XRXSillMask(b, now, gSillRadius);
                gSillLayer.mask = XRXSillMask(b, now, gSillRadius);
                [CATransaction commit];
                XRXDebugLog(@"[Rain] 窗台换了：%@", XRXSillsDesc(now));
            }
        }
        double expect = gDropLook.rate * 0.05;
        int n = (int)expect + (XRXRand(0, 1) < expect - (int)expect);
        for (int i = 0; i < n; i++) XRXSpawnDrop(NO);
    }];
}

#pragma mark - 对外

void XRXRainCoreSetHost(UIView *home, UIView *iconContent) {
    gHomeView = home;
    gIconContent = iconContent;
}

void XRXRainCoreSetSillProvider(XRXRainSillProvider provider) { gSillProvider = [provider copy]; }
void XRXRainCoreSetVisibleProvider(BOOL (^visible)(void)) { gVisibleProvider = [visible copy]; }

void XRXRainCoreShow(XRXCondition condition, BOOL animated) {
    UIView *home = gHomeView;
    if (!home || !XRXConditionIsRain(condition)) {
        if (gRainLayer) XRXRemoveRain(animated);
        return;
    }
    if (gRainLayer && gShownCondition == condition && (gRainClip ?: gRainLayer).superlayer == home.layer) return;
    // 小雨 ⇄ 大雨：旧的一层慢慢停、新的一层慢慢起，交叉过渡
    if (gRainLayer && animated) XRXRemoveRain(YES);
    XRXBuildRain(home, condition, animated);
}

void XRXRainCoreShowInstantly(XRXCondition condition) {
    gInstant = YES;
    XRXRainCoreShow(condition, NO);
    gInstant = NO;
}

void XRXRainCoreRemove(BOOL animated) {
    if (gRainLayer) XRXRemoveRain(animated);
}

BOOL XRXRainCoreIsShowing(void) { return gRainLayer != nil; }

XRXCondition XRXRainCoreShownCondition(void) { return gShownCondition; }

BOOL XRXRainCoreNeedsRelayout(void) {
    UIView *home = gHomeView;
    if (!home || !gRainLayer) return NO;
    return !CGPointEqualToPoint(gRainLayer.position, CGPointMake(CGRectGetMidX(home.bounds), CGRectGetMidY(home.bounds)));
}

void XRXRainCoreRebuild(void) {
    if (gRainLayer && gHomeView) XRXBuildRain(gHomeView, gShownCondition, NO);
}

#if XRX_DEBUG
BOOL XRXRainCoreApplyTuning(NSString *text) {
    double flash = 0;   // flash=秒：雷雨天光固定隔多久一次，下一次起生效，不用重建
    double riv = 4;     // riv=秒：大雨窗户的水痕平均隔多久一道，0 = 不要，当场生效
    double rate = 1, speed = 1, length = 1, alpha = 1, width = 1, blur = 1, veil = kVeilDefault, angle = NAN, sat = NAN, outside = NAN, glow = NAN, glowr = NAN, mottle = 1, heavyr = 10, mistr = 3;
    for (NSString *part in [text componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]) {
        NSArray *kv = [part componentsSeparatedByString:@"="];
        if (kv.count != 2) continue;
        double v = [kv[1] doubleValue];
        if ([kv[0] isEqualToString:@"flash"]) flash = MAX(4.0, v);
        else if ([kv[0] isEqualToString:@"riv"]) riv = MAX(0.0, v);
        else if ([kv[0] isEqualToString:@"rate"]) rate = MAX(0.0, v);
        else if ([kv[0] isEqualToString:@"speed"]) speed = MAX(0.1, v);
        else if ([kv[0] isEqualToString:@"length"]) length = MAX(0.1, v);
        else if ([kv[0] isEqualToString:@"alpha"]) alpha = MAX(0.0, v);
        else if ([kv[0] isEqualToString:@"width"]) width = MAX(0.1, v);
        else if ([kv[0] isEqualToString:@"blur"]) blur = MAX(0.1, v);
        else if ([kv[0] isEqualToString:@"veil"]) veil = MAX(0.0, v);
        else if ([kv[0] isEqualToString:@"sat"]) sat = MAX(0.0, MIN(1.5, v));
        else if ([kv[0] isEqualToString:@"outside"]) outside = MAX(0.0, MIN(40.0, v));
        else if ([kv[0] isEqualToString:@"glow"]) glow = MAX(0.0, MIN(1.0, v));
        else if ([kv[0] isEqualToString:@"glowr"]) glowr = MAX(0.0, MIN(60.0, v));
        else if ([kv[0] isEqualToString:@"angle"]) angle = MAX(-30.0, MIN(30.0, v));
        else if ([kv[0] isEqualToString:@"mottle"]) mottle = v > 0.5 ? 1 : 0;
        else if ([kv[0] isEqualToString:@"heavyr"]) heavyr = MAX(0.5, MIN(40.0, v));
        else if ([kv[0] isEqualToString:@"mistr"]) mistr = MAX(0.0, MIN(20.0, v));
    }
    gFlashEvery = flash;
    gRivEvery = riv;
    BOOL sameAngle = (isnan(angle) && isnan(gAngleOverride)) || angle == gAngleOverride;
    if (rate == gMulRate && speed == gMulSpeed && length == gMulLength && alpha == gMulAlpha && width == gMulWidth && blur == gMulBlur && veil == gMulVeil && sameAngle && ((isnan(sat) && isnan(gSatOverride)) || sat == gSatOverride) &&
        ((isnan(outside) && isnan(gOutsideOverride)) || outside == gOutsideOverride) &&
        ((isnan(glow) && isnan(gGlowOverride)) || glow == gGlowOverride) &&
        ((isnan(glowr) && isnan(gGlowROverride)) || glowr == gGlowROverride) &&
        mottle == gWinMottle && heavyr == gWinHeavyR && mistr == gWinMistR) return NO;
    gWinMottle = mottle; gWinHeavyR = heavyr; gWinMistR = mistr;
    gMulRate = rate; gMulSpeed = speed; gMulLength = length; gMulAlpha = alpha; gMulWidth = width; gMulBlur = blur; gMulVeil = veil; gAngleOverride = angle; gSatOverride = sat; gOutsideOverride = outside; gGlowOverride = glow; gGlowROverride = glowr;
    XRXDebugLog(@"[Rain] fake-rain rate×%.2f speed×%.2f length×%.2f alpha×%.2f width×%.2f blur×%.2f veil×%.2f angle=%.1f", rate, speed, length, alpha, width, blur, veil, angle);
    return YES;
}
#endif

