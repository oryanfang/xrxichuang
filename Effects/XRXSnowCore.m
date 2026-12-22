// 雪：飘着的雪 + 图标头顶的积雪 + 抖下来的细雪。桌面（Tweak/XRXRain.x、XRXSnow.x）和 App 预览页共用。
//
// 飘着的雪在图标后面，交给 CAEmitterLayer（render server 自己算，不占 SpringBoard 的 CPU）。
// 落到图标那里就被图标挡住，看着就像停在了图标头顶，所以积雪不用跟每一片雪对上，只按时间变厚。
// 积雪是一张按厚度画好的小图，几种形状轮着用，同一档厚度全桌面共用一份。
#import "XRXSnowCore.h"
#import <objc/runtime.h>
#import "XRXDebug.h"
#import "XRXIconLightCore.h"
#import "XRXLayerUtil.h"

#define XRX_SNOW_SCALE 3.0

#pragma mark - 贴图

// 一团软的白。core：中间多大一块是实的（0～1）。这个大小上看不出六角形，画出来反而像图标
static CGImageRef XRXCreateFlake(double radius, double core) CF_RETURNS_RETAINED;
static CGImageRef XRXCreateFlake(double radius, double core) {
    size_t n = (size_t)ceil(radius * 2 * XRX_SNOW_SCALE);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(NULL, n, n, 8, n * 4, space, kCGImageAlphaPremultipliedLast);
    CGFloat parts[] = { 0.965, 0.976, 1, 1,   0.965, 0.976, 1, 0.85,   0.965, 0.976, 1, 0 };
    CGFloat stops[] = { 0, core, 1 };
    CGGradientRef g = CGGradientCreateWithColorComponents(space, parts, stops, 3);
    CGPoint c = CGPointMake(n / 2.0, n / 2.0);
    CGContextDrawRadialGradient(ctx, g, c, 0, c, n / 2.0, 0);
    CGImageRef image = CGBitmapContextCreateImage(ctx);
    CGGradientRelease(g);
    CGContextRelease(ctx);
    CGColorSpaceRelease(space);
    return image;
}

#pragma mark - 飘着的雪

// 一层景深：count 屏幕上大约几片，r 半径（pt），v 落速（pt/秒），a 浓淡，sway 左右飘的速度，core 见上
typedef struct { double count, r0, r1, v0, v1, a0, a1, sway, core; } XRXSnowDepth;
#define XRX_SNOW_DEPTHS 3
// 远、中、近。近处的大而虚
static const XRXSnowDepth kLightSnow[XRX_SNOW_DEPTHS] = {
    { 90, 0.8, 1.5, 16, 26, 0.30, 0.55, 3, 0.45 }, { 38, 1.8, 3.0, 28, 42, 0.50, 0.80, 6, 0.45 }, { 9, 6, 11, 48, 66, 0.14, 0.26, 10, 0.15 } };
static const XRXSnowDepth kSnow[XRX_SNOW_DEPTHS] = {
    { 100, 0.8, 1.5, 20, 32, 0.30, 0.55, 4, 0.45 }, { 70, 1.7, 2.9, 36, 54, 0.55, 0.90, 7, 0.45 }, { 7, 6, 10, 60, 80, 0.14, 0.24, 12, 0.15 } };
static const XRXSnowDepth kHeavySnow[XRX_SNOW_DEPTHS] = {
    { 170, 0.8, 1.6, 26, 42, 0.30, 0.55, 6, 0.45 }, { 130, 1.7, 3.1, 46, 70, 0.55, 0.90, 10, 0.45 }, { 12, 6, 11, 78, 104, 0.14, 0.24, 16, 0.15 } };

static const double kSnowMarginX = 120, kSnowMarginY = 30;

static CAEmitterLayer *gSnowLayer;
static XRXCondition gSnowCondition = XRXConditionUnknown;

static void XRXRemoveSnow(double fade) {
    CAEmitterLayer *layer = gSnowLayer;
    gSnowLayer = nil;
    gSnowCondition = XRXConditionUnknown;
    if (!layer) return;
    XRXDebugLog(@"[Snow] 撤飘雪 %.1f 秒", fade);
    [CATransaction begin];
    if (fade <= 0) {
        [CATransaction setDisableActions:YES];
        [layer removeFromSuperlayer];
    } else {
        [CATransaction setAnimationDuration:fade];
        [CATransaction setCompletionBlock:^{ [layer removeFromSuperlayer]; }];
        layer.opacity = 0;
    }
    [CATransaction commit];
}

BOOL XRXSnowCoreIsShowing(void) { return gSnowLayer != nil; }

void XRXSnowCoreShow(UIView *home, UIView *iconContent, XRXCondition condition, double fade) {
    if (!home || !XRXConditionIsSnow(condition)) {
        XRXRemoveSnow(fade);
        return;
    }
    CGRect bounds = home.bounds;
    CGRect frame = CGRectInset(bounds, -kSnowMarginX, -kSnowMarginY);
    if (gSnowLayer && gSnowCondition == condition && gSnowLayer.superlayer == home.layer && CGSizeEqualToSize(gSnowLayer.bounds.size, frame.size)) return;
    XRXRemoveSnow(fade);

    const XRXSnowDepth *depths = condition == XRXConditionLightSnow ? kLightSnow : condition == XRXConditionHeavySnow ? kHeavySnow : kSnow;
    CAEmitterLayer *layer = [CAEmitterLayer layer];
    layer.bounds = (CGRect){ CGPointZero, frame.size };
    layer.position = CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds));
    layer.emitterShape = kCAEmitterLayerLine;
    layer.emitterPosition = CGPointMake(frame.size.width / 2, 2);
    layer.emitterSize = CGSizeMake(frame.size.width, 0);
    layer.renderMode = kCAEmitterLayerUnordered;
    layer.seed = arc4random();

    double travel = frame.size.height + 10, longest = 0;
    NSMutableArray *cells = [NSMutableArray array];
    for (int i = 0; i < XRX_SNOW_DEPTHS; i++) {
        XRXSnowDepth d = depths[i];
        double r = (d.r0 + d.r1) / 2, v = (d.v0 + d.v1) / 2, a = (d.a0 + d.a1) / 2, life = travel / d.v0;
        longest = MAX(longest, life);
        id image = (__bridge_transfer id)XRXCreateFlake(d.r1, d.core);
        // 粒子不会自己左右飘：一半先往左、慢慢拐向右，另一半反过来，路线都是弯的，不会像一张图在往下滚
        for (int side = -1; side <= 1; side += 2) {
            CAEmitterCell *cell = [CAEmitterCell emitterCell];
            cell.contents = image;
            cell.contentsScale = XRX_SNOW_SCALE;
            cell.scale = r / d.r1;
            cell.scaleRange = (d.r1 - d.r0) / 2 / d.r1;
            cell.velocity = v;
            cell.velocityRange = (d.v1 - d.v0) / 2;
            cell.emissionLongitude = M_PI + side * atan(d.sway / v);   // π 是往下（真机实测，见 XRXRainCore.m）
            cell.emissionRange = 0.12;
            cell.xAcceleration = side * 2 * d.sway / (travel / v);
            cell.lifetime = life;
            cell.birthRate = d.count * frame.size.width / bounds.size.width * v / travel / 2;
            CGColorRef color = [UIColor colorWithWhite:1 alpha:a].CGColor;
            cell.color = color;
            cell.alphaRange = (d.a1 - d.a0) / 2;
            [cells addObject:cell];
        }
    }
    layer.emitterCells = cells;
    layer.beginTime = CACurrentMediaTime() - longest;   // 一出来就已经下满了

    // 一点风：整片很慢地左右荡
    CABasicAnimation *wind = [CABasicAnimation animationWithKeyPath:@"position.x"];
    wind.fromValue = @(layer.position.x - 14);
    wind.toValue = @(layer.position.x + 14);
    wind.duration = 9;
    wind.autoreverses = YES;
    wind.repeatCount = HUGE_VALF;
    wind.beginTime = 0;
    wind.timeOffset = 4.5;
    wind.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    wind.removedOnCompletion = NO;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    XRXNoHitTest(layer);
    if (iconContent && iconContent.superview == home) [home.layer insertSublayer:layer below:iconContent.layer];
    else [home.layer insertSublayer:layer atIndex:0];
    [layer addAnimation:wind forKey:@"xrxWind"];
    [CATransaction commit];
    if (fade > 0) {
        CABasicAnimation *in = [CABasicAnimation animationWithKeyPath:@"opacity"];
        in.fromValue = @0;
        in.toValue = @1;
        in.duration = fade;
        // 层自己的时间被往前拨过，动画要按它的时间算起点
        in.beginTime = [layer convertTime:CACurrentMediaTime() fromLayer:nil];
        in.fillMode = kCAFillModeBackwards;
        [layer addAnimation:in forKey:@"xrxFadeIn"];
    }
    gSnowLayer = layer;
    gSnowCondition = condition;
    XRXDebugLog(@"[Snow] 建飘雪 %@ 淡入 %.1f 层 %.0f×%.0f 往前拨 %.0f 秒", XRXConditionName(condition), fade, frame.size.width, frame.size.height, longest);
}

#pragma mark - 积雪

static const void *kXRXSnowCapKey = &kXRXSnowCapKey;
#define XRX_CAP_VARIANTS 8
#define XRX_CAP_WEARS 4
#define XRX_CAP_STEP 0.25      // 厚度分档（pt）
static const double kCapTop = 14, kCapBottom = 12;   // 小图在图标上沿之上、之下各留多少

static double XRXCapRadius(CGSize size) {
    double side = MIN(size.width, size.height);
    return side < 90 ? side * 0.225 : 22;   // 小组件的圆角不跟着边长变大
}

// 图标上沿（带圆角）在 x 处低下去多少
static double XRXCapDrop(double x, double w, double r) {
    double e = MIN(x, w - x);
    return e >= r ? 0 : r - sqrt(MAX(0, r * r - (r - e) * (r - e)));
}

// 越靠圆角越陡，雪越挂不住
static double XRXCapHold(double x, double w, double r) {
    double k = MAX(0, MIN(1, (MIN(x, w - x) - 2) / (r + 1)));
    return k * k * (3 - 2 * k);
}

static UIImage *XRXCapImage(CGSize size, double thickness, NSUInteger seed) {
    int variant = (int)(seed % XRX_CAP_VARIANTS), wear = (int)(seed / XRX_CAP_VARIANTS % XRX_CAP_WEARS);
    static NSCache *cache;
    if (!cache) { cache = [NSCache new]; cache.countLimit = 96; }
    NSString *key = [NSString stringWithFormat:@"%.1fx%.1f t%.2f v%d w%d", size.width, size.height, thickness, variant, wear];
    UIImage *image = [cache objectForKey:key];
    if (image) return image;
    double w = size.width, r = XRXCapRadius(size), p = variant * 2.399 + wear * 1.3, q = variant * 1.713 + 1 + wear * 2.1;
    double scaled = thickness * (0.86 + 0.28 * fmod(variant * 0.618, 1));   // 每种形状厚薄不太一样
    UIBezierPath *path = [UIBezierPath bezierPath];
    for (double x = 2; x <= w - 2; x += 1) {
        double h = scaled * XRXCapHold(x, w, r) * (1 + 0.20 * sin(x * 0.11 + p) + 0.11 * sin(x * 0.27 + q));
        CGPoint pt = CGPointMake(x, kCapTop + XRXCapDrop(x, w, r) - MIN(h, kCapTop - 2));
        x == 2 ? [path moveToPoint:pt] : [path addLineToPoint:pt];
    }
    for (double x = w - 2; x >= 2; x -= 1) {   // 下沿：往图标上垂一点，参差不齐
        double h = scaled * XRXCapHold(x, w, r), sag = 0.5 + 0.3 * sin(x * 0.19 + q) + 0.2 * sin(x * 0.41 + p);
        [path addLineToPoint:CGPointMake(x, kCapTop + XRXCapDrop(x, w, r) + MIN(3.2, h * 0.45) * sag + 0.3)];
    }
    [path closePath];
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(w, kCapTop + kCapBottom)];
    image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *rc) {
        CGContextRef ctx = rc.CGContext;
        // 雪压在图标上的一点暗，才有厚度
        CGContextSaveGState(ctx);
        CGContextSetShadowWithColor(ctx, CGSizeMake(0, 1.2), 3, [UIColor colorWithRed:0.04 green:0.06 blue:0.13 alpha:0.45].CGColor);
        [[UIColor colorWithRed:0.90 green:0.93 blue:0.97 alpha:1] setFill];
        [path fill];
        CGContextRestoreGState(ctx);
        [path addClip];
        NSArray *colors = @[ (__bridge id)[UIColor colorWithRed:0.97 green:0.98 blue:1.00 alpha:1].CGColor,
                             (__bridge id)[UIColor colorWithRed:0.90 green:0.93 blue:0.97 alpha:1].CGColor,
                             (__bridge id)[UIColor colorWithRed:0.74 green:0.79 blue:0.89 alpha:1].CGColor ];
        CGFloat stops[] = { 0, 0.6, 1 };
        CGGradientRef g = CGGradientCreateWithColors(NULL, (__bridge CFArrayRef)colors, stops);
        CGContextDrawLinearGradient(ctx, g, CGPointMake(0, kCapTop - 8), CGPointMake(0, kCapTop + 5),
                                    kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
        CGGradientRelease(g);
    }];
    [cache setObject:image forKey:key];
    return image;
}

BOOL XRXSnowCapAttached(id owner) {
    CALayer *cap = objc_getAssociatedObject(owner, kXRXSnowCapKey);
    return cap && !cap.hidden;
}

void XRXSnowCapHide(id owner, BOOL animated) {
    CALayer *cap = objc_getAssociatedObject(owner, kXRXSnowCapKey);
    if (!cap || cap.hidden) return;
    [CATransaction begin];
    [CATransaction setDisableActions:!animated];
    if (animated) [CATransaction setAnimationDuration:XRX_WEATHER_FADE_SECONDS];
    cap.hidden = YES;
    [CATransaction commit];
}

void XRXSnowCapApply(id owner, UIView *image, double thickness, NSUInteger seed, BOOL animated) {
    thickness = round(MIN(thickness, XRX_SNOW_MAX) / XRX_CAP_STEP) * XRX_CAP_STEP;
    CGSize size = image.bounds.size;
    if (thickness < 0.5 || size.width < 20) {
        XRXSnowCapHide(owner, animated);
        return;
    }
    CALayer *cap = objc_getAssociatedObject(owner, kXRXSnowCapKey);
    if (!cap) {
        cap = [CALayer layer];
        cap.name = @"xrxSnowCap";
        cap.contentsScale = UIScreen.mainScreen.scale;
        objc_setAssociatedObject(owner, kXRXSnowCapKey, cap, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    XRXIconPlaceAboveContent(cap, image);
    CGRect frame = CGRectMake(0, -kCapTop, size.width, kCapTop + kCapBottom);
    if (!CGRectEqualToRect(cap.frame, frame)) cap.frame = frame;
    id contents = (__bridge id)XRXCapImage(size, thickness, seed).CGImage;
    if (cap.contents != contents) cap.contents = contents;
    cap.hidden = NO;
    [CATransaction commit];
}

#pragma mark - 抖下来的雪

static double XRXSnowRand(double a, double b) { return a + (b - a) * ((double)arc4random() / UINT32_MAX); }

static CAEmitterCell *XRXShedCell(id image, double scale, double scaleRange, double alpha, double life) {
    CAEmitterCell *cell = [CAEmitterCell emitterCell];
    cell.contents = image;
    cell.contentsScale = XRX_SNOW_SCALE;
    cell.scale = scale;
    cell.scaleRange = scaleRange;
    cell.color = [UIColor colorWithWhite:1 alpha:alpha].CGColor;
    cell.alphaRange = alpha * 0.3;
    cell.alphaSpeed = -alpha / life * 0.9;
    cell.lifetime = life;
    cell.lifetimeRange = life * 0.3;
    return cell;
}

// 细雪从雪面松开往下落，没有往上喷的。每晃一下只从随机的一段上掉，几下连起来就有多有少、有先有后
void XRXSnowCapShed(id owner, UIView *home, UIView *image, double to, NSUInteger seed, double force, double direction) {
    CALayer *cap = objc_getAssociatedObject(owner, kXRXSnowCapKey);
    if (!cap || cap.hidden || !home || !image.window) return;
    CGRect rect = [image convertRect:image.bounds toView:home];
    BOOL onScreen = CGRectIntersectsRect(rect, home.bounds);   // 别的页上的图标直接变薄，不用洒
    if (onScreen) {
        CATransition *fade = [CATransition animation];   // 从此刻画着的样子淡过去，连着晃也不跳
        fade.type = kCATransitionFade;
        fade.duration = XRX_SNOW_SHED_SECONDS;
        [cap addAnimation:fade forKey:@"xrxShed"];
    }
    XRXSnowCapApply(owner, image, to, seed, NO);
    if (!onScreen || XRXSnowRand(0, 1) > 0.5 + 0.5 * force) return;   // 晃得轻时，不是每个图标都掉

    static id fineImage, lumpImage, mistImage;
    if (!fineImage) {
        fineImage = (__bridge_transfer id)XRXCreateFlake(1.1, 0.4);
        lumpImage = (__bridge_transfer id)XRXCreateFlake(2.4, 0.55);
        mistImage = (__bridge_transfer id)XRXCreateFlake(10, 0.1);
    }
    double part = XRXSnowRand(0.25, 0.7), w = rect.size.width * 0.84, wide = rect.size.width / 64;
    double cx = CGRectGetMidX(rect) + XRXSnowRand(-0.5, 0.5) * w * (1 - part);
    double amount = (0.35 + 0.65 * force) * XRXSnowRand(0.6, 1.3) * wide, burst = XRXSnowRand(0.14, 0.26);
    double side = direction * (14 + 40 * force);   // 甩出去的横向速度

    CAEmitterCell *fine = XRXShedCell(fineImage, 0.62, 0.32, 0.75, 1.3);
    fine.birthRate = 42 * amount / burst;
    fine.velocity = hypot(24, side);
    fine.velocityRange = 18;
    fine.yAcceleration = 46;
    fine.xAcceleration = -side * 0.6;   // 粉很轻，横着的劲很快就没了

    CAEmitterCell *lump = XRXShedCell(lumpImage, 0.62, 0.35, 0.9, 0.9);   // 几颗成团的，掉得快
    lump.birthRate = 5 * amount * force / burst;
    lump.velocity = hypot(20, side * 0.7);
    lump.velocityRange = 10;
    lump.yAcceleration = 260;

    CAEmitterCell *mist = XRXShedCell(mistImage, 0.7, 0.3, 0.09, 1.5);    // 看不清的雪雾，把细粒连起来
    mist.birthRate = 3.5 * amount / burst;
    mist.velocity = hypot(12, side * 0.6);
    mist.velocityRange = 8;
    mist.yAcceleration = 14;
    mist.scaleSpeed = 0.15;

    // π 是往下、π/2 是往右（真机实测，见 XRXRainCore.m）
    fine.emissionLongitude = M_PI - atan2(side, 24);
    lump.emissionLongitude = M_PI - atan2(side * 0.7, 20);
    mist.emissionLongitude = M_PI - atan2(side * 0.6, 12);
    fine.emissionRange = 0.6;
    lump.emissionRange = 0.4;
    mist.emissionRange = 0.6;

    CAEmitterLayer *layer = [CAEmitterLayer layer];
    layer.zPosition = 9995;   // 图标之上、夜里的暗色层之下
    layer.frame = home.bounds;
    layer.emitterShape = kCAEmitterLayerLine;
    layer.emitterPosition = CGPointMake(cx, CGRectGetMinY(rect) - to * 0.3);
    layer.emitterSize = CGSizeMake(w * part, 0);
    layer.emitterCells = @[ fine, lump, mist ];
    layer.seed = arc4random();
    layer.beginTime = CACurrentMediaTime();
    XRXNoHitTest(layer);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [home.layer addSublayer:layer];
    [CATransaction commit];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(burst * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        layer.birthRate = 0;
        [CATransaction commit];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [layer removeFromSuperlayer]; });
}
