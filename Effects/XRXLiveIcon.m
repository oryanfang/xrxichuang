#import "XRXLiveIcon.h"
#import <objc/runtime.h>

static const double kXRXCornerRatio = 0.225;  // 和亮边的圆角一致
static const void *kXRXLiveKey = &kXRXLiveKey;
static const void *kXRXHiddenKey = &kXRXHiddenKey;

// 系统文件夹图标的配方（SpringBoardHome 的 folderLight / folderDark.materialrecipe）：模糊 30、加饱和，再整体提亮。
// 提亮在这里换算成盖一层白：浅色约 27%，深色约 12.5%
static const double kXRXBlur = 30, kXRXSaturationLight = 1.8, kXRXSaturationDark = 1.6;
static const float kXRXVeilLight = .27f, kXRXVeilDark = .125f;

@interface CAFilter : NSObject
+ (instancetype)filterWithType:(NSString *)type;
@end

typedef struct { float r, g, b; } XRXRGB;

static XRXRGB XRXHex(unsigned hex) {
    return (XRXRGB){ ((hex >> 16) & 255) / 255.f, ((hex >> 8) & 255) / 255.f, (hex & 255) / 255.f };
}
static inline XRXRGB XRXLerp(XRXRGB a, XRXRGB b, float t) {
    return (XRXRGB){ a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t };
}
static inline float XRXSat(float v) { return v < 0 ? 0 : (v > 1 ? 1 : v); }
static inline float XRXSmooth(float v) { v = XRXSat(v); return v * v * (3 - 2 * v); }
// 把一层颜色（浓淡 a）盖到预乘的 dst 上
static inline void XRXOver(float dst[4], XRXRGB c, float a) {
    dst[0] = c.r * a + dst[0] * (1 - a); dst[1] = c.g * a + dst[1] * (1 - a);
    dst[2] = c.b * a + dst[2] * (1 - a); dst[3] = a + dst[3] * (1 - a);
}

static CGImageRef XRXDraw(XRXLiveIconLook k, BOOL dark, size_t n) CF_RETURNS_RETAINED {
    float low = k.low, moon = k.moon, night = k.night;
    XRXRGB sun = XRXLerp(XRXLerp(XRXHex(0xffedcf), XRXHex(0xffd397), low), XRXHex(0xb9caf2), moon);
    XRXRGB shadow = XRXHex(0x2b2433), veil = XRXLerp(XRXHex(0xffffff), XRXHex(0xcfdaea), k.wet);
    float veilAlpha = dark ? kXRXVeilDark : kXRXVeilLight;
    // 阴天、没月亮时也留一点分界，不然像没加载出来的空白图标。
    // 光只比旁边图标的亮边和影子重一点点：重了会像单独被什么挡住
    float amount = .25f + .75f * (float)k.contrast;
    float lit = (.32f + .10f * low) * (1 - .32f * fmaxf(night, moon)) * amount, dim = .15f * amount;
    float lx = k.lightX, ly = k.lightY, shift = .02f + .12f * (1 - low), blur = 1 + 1.2f * (float)k.haze;

    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, n, n, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!context) return NULL;
    uint8_t *data = CGBitmapContextGetData(context);
    size_t stride = CGBitmapContextGetBytesPerRow(context);
    uint32_t seed = 2463534242u;
    for (size_t j = 0; j < n; j++) for (size_t i = 0; i < n; i++) {
        float px = (i + .5f) / n - .5f, py = (j + .5f) / n - .5f;
        // e < 0 是晒着的一边。交界从一头到另一头由清楚变糊：离遮光的东西越远，影子的边越散
        float e = -(px * lx + py * ly) - shift;
        float w = (.04f + .16f * XRXSat(.5f - px * ly + py * lx)) * blur;
        float shade = XRXSmooth((e / w + 1) / 2);
        // 晒着的那片，越靠近光来的方向越亮一点
        float near = .85f + .30f * XRXSat(.5f + px * lx + py * ly);
        float c[4] = { veil.r * veilAlpha, veil.g * veilAlpha, veil.b * veilAlpha, veilAlpha };
        XRXOver(c, shadow, dim * shade);
        XRXOver(c, sun, XRXSat(lit * near * (1 - shade)));
        seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5;  // 抖一下最末一位，免得大片渐变出色带
        float grain = (seed & 0xffff) / 65535.f;
        uint8_t *p = data + j * stride + i * 4;
        int a = (int)(XRXSat(c[3]) * 255 + grain);
        p[3] = (uint8_t)MIN(a, 255);
        for (int m = 0; m < 3; m++) p[m] = (uint8_t)MIN((int)(XRXSat(c[m]) * 255 + grain), p[3]);   // 预乘：颜色不能超过透明度
    }
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}

CGImageRef XRXLiveIconImage(XRXLiveIconLook k, BOOL dark, size_t pixels) {
    static NSCache<NSString *, id> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 6; });
    // 光变到看得出来才重画
    NSString *key = [NSString stringWithFormat:@"%d %zu %.2f %.2f %.2f %.2f %.2f %.2f %.2f %.0f", dark, pixels,
                     k.lightX, k.lightY, k.contrast, k.low, k.moon, k.night, k.haze, k.wet];
    id image = [cache objectForKey:key];
    if (!image && pixels > 0 && pixels <= 1024) {
        image = CFBridgingRelease(XRXDraw(k, dark, pixels));
        if (image) [cache setObject:image forKey:key];
    }
    return (__bridge CGImageRef)image;
}

BOOL XRXLiveIconAttached(id owner) {
    return objc_getAssociatedObject(owner, kXRXLiveKey) != nil;
}

// 藏原图：图标图片的四角是透明的，让图层只取左上角那一小块，整张就看不见了。
// 不碰 contents（拖动时系统靠它是不是空来留空位）、也不碰透明度（会连角标和影子一起藏掉）
static void XRXSetHidden(id owner, CALayer *_Nullable layer) {
    CALayer *old = objc_getAssociatedObject(owner, kXRXHiddenKey);
    if (old && old != layer) old.contentsRect = CGRectMake(0, 0, 1, 1);
    if (layer) layer.contentsRect = CGRectMake(0, 0, .005, .005);
    if (old != layer) objc_setAssociatedObject(owner, kXRXHiddenKey, layer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void XRXLiveIconRemove(id owner) {
    CALayer *layer = objc_getAssociatedObject(owner, kXRXLiveKey);
    if (!layer) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    XRXSetHidden(owner, nil);
    [layer removeFromSuperlayer];
    [CATransaction commit];
    objc_setAssociatedObject(owner, kXRXLiveKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// 紧贴着图标图片：跳过垫在底下的影子和主题插件叠的图片层，压在其余东西下面
static void XRXPlace(CALayer *live, UIView *image) {
    NSArray<CALayer *> *sublayers = image.layer.sublayers;
    CALayer *under = nil;
    for (CALayer *layer in sublayers) {
        if (layer == live || [layer.delegate isKindOfClass:UIView.class]) continue;
        BOOL shadow = layer == sublayers.firstObject && [layer.name hasPrefix:@"xrx"];
        if (shadow || (![layer.name hasPrefix:@"xrx"] && layer.contents)) under = layer;
    }
    NSUInteger want = under ? [sublayers indexOfObject:under] + 1 : 0;
    if (live.superlayer == image.layer && [sublayers indexOfObject:live] == want) return;
    if (under) [image.layer insertSublayer:live above:under];
    else [image.layer insertSublayer:live atIndex:0];
}

static CALayer *XRXBuildLive(BOOL dark) {
    Class backdropClass = objc_getClass("CABackdropLayer"), filterClass = objc_getClass("CAFilter");
    if (!backdropClass || !filterClass) return nil;   // 没有毛玻璃就不换，留着原来的图标
    CALayer *live = [CALayer layer];
    live.name = @"xrx.liveicon";
    live.masksToBounds = YES;
    live.cornerCurve = kCACornerCurveContinuous;
    CALayer *glass = [backdropClass layer];
    CAFilter *saturate = [filterClass filterWithType:@"colorSaturate"], *blur = [filterClass filterWithType:@"gaussianBlur"];
    [saturate setValue:@(dark ? kXRXSaturationDark : kXRXSaturationLight) forKey:@"inputAmount"];
    [blur setValue:@(kXRXBlur) forKey:@"inputRadius"];
    [blur setValue:@YES forKey:@"inputNormalizeEdges"];
    glass.filters = @[ saturate, blur ];
    if ([glass respondsToSelector:NSSelectorFromString(@"setScale:")]) [glass setValue:@0.25 forKey:@"scale"];
    [live addSublayer:glass];
    [live addSublayer:[CALayer layer]];
    return live;
}

void XRXLiveIconApply(id owner, UIView *image, XRXLiveIconLook look, BOOL animated, double duration) {
    CGSize size = image.bounds.size;
    if (size.width < 1 || size.height < 1) return;
    CALayer *live = objc_getAssociatedObject(owner, kXRXLiveKey);
    BOOL fresh = !live;
    BOOL dark = image.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    if (fresh) {
        live = XRXBuildLive(dark);
        if (!live) return;
        objc_setAssociatedObject(owner, kXRXLiveKey, live, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    XRXPlace(live, image);
    CGRect frame = (CGRect){CGPointZero, size};
    if (!CGRectEqualToRect(live.frame, frame)) {
        live.frame = frame;
        live.cornerRadius = MIN(size.width, size.height) * kXRXCornerRatio;
        for (CALayer *part in live.sublayers) part.frame = live.bounds;
    }
    XRXSetHidden(owner, image.layer);
    [CATransaction setDisableActions:!animated || fresh];
    [CATransaction setAnimationDuration:duration];
    double scale = image.window.screen.scale > 0 ? image.window.screen.scale : UIScreen.mainScreen.scale;
    id picture = (__bridge id)XRXLiveIconImage(look, dark, (size_t)lround(MIN(256, size.width * scale)));
    CALayer *light = live.sublayers.lastObject;
    if (picture && light.contents != picture) light.contents = picture;
    [CATransaction commit];
}
