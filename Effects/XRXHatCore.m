#import "XRXHatCore.h"
#import <objc/runtime.h>
#import "XRXIconLightCore.h"

static const void *const kXRXHatKey = &kXRXHatKey;
// 帽子的大小：下面的坐标以图标边长的 1% 为单位，再乘这个数
static const double kHatScale = 0.60;
static const double kCanvas = 0.62;    // 图的边长 ÷ 图标边长，装得下转到任何角度的帽子
static const double kPlainRadius = 0.225;   // 普通图标的圆角 ÷ 边长

// 过点的圆滑闭合曲线（Catmull-Rom 换成贝塞尔）
static UIBezierPath *XRXSmooth(const CGPoint *p, int n) {
    UIBezierPath *path = [UIBezierPath bezierPath];
    [path moveToPoint:p[0]];
    for (int i = 0; i < n; i++) {
        CGPoint a = p[(i + n - 1) % n], b = p[i], c = p[(i + 1) % n], d = p[(i + 2) % n];
        [path addCurveToPoint:c controlPoint1:CGPointMake(b.x + (c.x - a.x) / 6, b.y + (c.y - a.y) / 6)
                controlPoint2:CGPointMake(c.x - (d.x - b.x) / 6, c.y - (d.y - b.y) / 6)];
    }
    [path closePath];
    return path;
}

static UIColor *XRXRed(int r, int g, int b, double a) { return [UIColor colorWithRed:r / 255. green:g / 255. blue:b / 255. alpha:a]; }

static void XRXBall(CGFloat x, CGFloat y, CGFloat r, UIColor *color) {
    [color setFill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(x - r, y - r, r * 2, r * 2)] fill];
}

// 帽檐：一条圆头的带子，中间朝图标鼓一点，顺着圆角
static void XRXBrim(CGFloat down, CGFloat width, UIColor *color) {
    UIBezierPath *path = [UIBezierPath bezierPath];
    [path moveToPoint:CGPointMake(-14.6, down)];
    [path addQuadCurveToPoint:CGPointMake(14.6, down) controlPoint:CGPointMake(0, down + 2.7)];
    path.lineWidth = width;
    path.lineCapStyle = kCGLineCapRound;
    [color setStroke];
    [path stroke];
}

static void XRXDrawHat(CGContextRef c) {
    static const CGPoint body[] = { { -13.5, 2 }, { -12.6, -9 }, { -13.6, -19 }, { -17.6, -26 }, { -23, -27 }, { -28, -23.6 }, { -31.2, -22.4 },
        { -31.8, -26.4 }, { -27.6, -33 }, { -19.5, -37.4 }, { -10, -36 }, { -.5, -28.5 }, { 8, -15.5 }, { 13.5, 2 } };
    static const CGPoint tail[] = { { -12.9, -12 }, { -13.6, -19 }, { -17.6, -26 }, { -23, -27 }, { -28, -23.6 }, { -31.2, -22.4 },
        { -31.8, -26.4 }, { -27.6, -33 }, { -23.5, -35.6 }, { -19, -32 }, { -15, -25 } };
    static const CGPoint shine[] = { { -3, -29 }, { 3.5, -21 }, { 9, -9 }, { 6.4, -8 }, { .5, -19 }, { -6, -27 } };
    UIBezierPath *shape = XRXSmooth(body, sizeof body / sizeof *body);
    CGContextSaveGState(c);
    [shape addClip];
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGGradientRef red = CGGradientCreateWithColors(space, (__bridge CFArrayRef)@[ (id)XRXRed(232, 62, 60, 1).CGColor, (id)XRXRed(200, 36, 43, 1).CGColor ], NULL);
    CGContextDrawLinearGradient(c, red, CGPointMake(0, -38), CGPointMake(0, 4), kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(red);
    CGColorSpaceRelease(space);
    [XRXRed(160, 24, 36, .92) setFill];
    [XRXSmooth(tail, sizeof tail / sizeof *tail) fill];     // 折过去的帽尖
    [XRXRed(255, 120, 108, .24) setFill];
    [XRXSmooth(shine, sizeof shine / sizeof *shine) fill];  // 受光的一侧
    XRXBrim(-2.4, 9, XRXRed(120, 14, 26, .30));             // 帽檐压出的一线暗
    CGContextRestoreGState(c);
    UIColor *shade = XRXRed(221, 214, 206, 1), *white = XRXRed(252, 249, 245, 1);
    XRXBrim(.7, 9.1, shade);
    XRXBrim(-.1, 8.9, white);
    XRXBall(-32.2, -20.6, 5.2, shade);
    XRXBall(-31.9, -21.2, 4.85, white);
}

UIImage *XRXHatImage(double side, double angle) {
    static NSMutableDictionary<NSString *, UIImage *> *cache;
    if (!cache) cache = [NSMutableDictionary dictionary];
    NSString *key = [NSString stringWithFormat:@"%.1f %.0f", side, angle];
    if (cache[key]) return cache[key];
    double box = ceil(side * kCanvas);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.opaque = NO;
    UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(box, box) format:format] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGContextRef c = ctx.CGContext;
        CGContextSetShadowWithColor(c, CGSizeMake(0, 1), 2, [UIColor colorWithWhite:0 alpha:.32].CGColor);
        CGContextBeginTransparencyLayer(c, NULL);   // 整顶帽子只落一层影子
        CGContextTranslateCTM(c, box / 2, box / 2);
        CGContextRotateCTM(c, -angle * M_PI / 180);
        CGContextScaleCTM(c, side / 100 * kHatScale, side / 100 * kHatScale);
        XRXDrawHat(c);
        CGContextEndTransparencyLayer(c);
    }];
    cache[key] = image;
    return image;
}

void XRXHatRemove(id owner) {
    CALayer *hat = objc_getAssociatedObject(owner, kXRXHatKey);
    if (!hat) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [hat removeFromSuperlayer];
    [CATransaction commit];
    objc_setAssociatedObject(owner, kXRXHatKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

BOOL XRXHatAttached(id owner) { return objc_getAssociatedObject(owner, kXRXHatKey) != nil; }

void XRXHatApply(id owner, UIView *image, XRXHatPose pose) {
    CGSize size = image.bounds.size;
    if (size.width < 20 || size.height < 20) { XRXHatRemove(owner); return; }
    // 小组件比图标大、圆角也大：帽子还是图标上那么大，往里挪到它自己的圆角上
    double side = MIN(MIN(size.width, size.height), 64), extra = 0;
    if (MAX(size.width, size.height) > 100) {
        double radius = image.layer.cornerRadius;
        for (UIView *v = image; radius < 1 && v.subviews.count; ) { v = v.subviews.firstObject; radius = v.layer.cornerRadius; }
        extra = (1 - M_SQRT1_2) * ((radius < 1 ? 24 : radius) - side * kPlainRadius);
    }
    CALayer *hat = objc_getAssociatedObject(owner, kXRXHatKey);
    if (!hat) {
        hat = [CALayer layer];
        hat.name = @"xrxHat";
        objc_setAssociatedObject(owner, kXRXHatKey, hat, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIImage *picture = XRXHatImage(side, pose.angle);
    double box = picture.size.width;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    XRXIconPlaceAboveContent(hat, image);
    hat.zPosition += 1;   // 西窗自己的活图标、积雪和亮边都挂在同一高度，帽子要在它们上面
    CGRect frame = CGRectMake(pose.x * side + extra - box / 2, pose.y * side + extra - box / 2, box, box);
    if (!CGRectEqualToRect(hat.frame, frame)) hat.frame = frame;
    if (hat.contents != (__bridge id)picture.CGImage) { hat.contentsScale = picture.scale; hat.contents = (__bridge id)picture.CGImage; }
    [CATransaction commit];
}
