// 图标的光影：每个图标底下一叠淡影 + 迎光一侧一道细亮边。桌面（Tweak/XRXShadows.x）和 App 的预览页共用。
// 这里只管「给一个图标图片视图挂上 / 摆好 / 更新这几层」；画成什么样（XRXShadowStack）由调用方算好传进来。
//
// 影子和亮边都是纯 CALayer（不参与 hitTest、不挡触摸），都挂进图标图片自己的层里：
// - 影子垫在最底下（index 0），遮罩把图标本身那块挖空，影子只露在图标外面
//   （子层画在图片层自己的 contents 之上，不挖空的话影子会盖在图标上，不透明的图标也一样；0.0.1-209 试过只给半透明图标挖空，整屏图标被压暗）
// - 亮边在图片内容之上、子视图（角标等）之下（XRXIconPlaceAboveContent）
// 图片视图不能裁边（clipsToBounds），不然影子露不出来。
#import "XRXIconLightCore.h"
#import <objc/runtime.h>
#import "XRXDebug.h"

static const double kXRXCornerRatio = 0.225;
// 亮边宽度（× 图标边长）。颜色晴天偏暖（阳光打在边上），多云偏冷（隔着薄云发白），见 XRXRimColor
static const double kXRXRimWidth = 0.025;
static const void *kXRXShadowLayerKey = &kXRXShadowLayerKey;
static const void *kXRXRimLayerKey = &kXRXRimLayerKey;

static void XRXHide(CALayer *layer, BOOL animated) {
    if (!layer || layer.hidden) return;
    [CATransaction begin];
    [CATransaction setDisableActions:!animated];
    layer.hidden = YES;
    [CATransaction commit];
}

// 影子容器：三层影子共用一个遮罩，把图标本身那块挖空，影子只留在图标外面
// （文件夹、带透明度的图标底下不能透出影子，不然整块被染色）
static CALayer *XRXShadowContainer(id owner) {
    CALayer *container = objc_getAssociatedObject(owner, kXRXShadowLayerKey);
    if (container) return container;
    container = [CALayer layer];
    container.hidden = YES;
    for (int i = 0; i < XRX_SHADOW_LAYERS; i++) {
        CALayer *layer = [CALayer layer];
        layer.shadowColor = UIColor.blackColor.CGColor;
        [container addSublayer:layer];
    }
    objc_setAssociatedObject(owner, kXRXShadowLayerKey, container, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return container;
}

// 亮边：一张沿图标圆角画好的细环小图（XRXRimImage），按光的方向缓存。
// 不用渐变 + 细环遮罩：遮罩每个图标都要离屏渲染一次，一屏几十个图标很费
static CALayer *XRXRimLayer(id owner) {
    CALayer *rim = objc_getAssociatedObject(owner, kXRXRimLayerKey);
    if (rim) return rim;
    rim = [CALayer layer];
    rim.name = @"xrxRim";
    rim.contentsScale = UIScreen.mainScreen.scale;
    rim.hidden = YES;
    rim.opacity = 0;
    objc_setAssociatedObject(owner, kXRXRimLayerKey, rim, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return rim;
}

#if XRX_DEBUG
// 调试版：fake-rim 写「r g b [宽度倍数] [亮度倍数] [集中程度]」挑亮边用：颜色换掉晴天那一头，
// 后三个可省（省了就是正式值）；没有文件就全是正式值
#define XRX_FAKE_RIM_FILE @"/var/mobile/Library/Caches/com.xyrith.xrxichuang.fake-rim"
static double gFakeRim[3] = { -1, -1, -1 };
static double gFakeRimWidth = 1, gFakeRimAlpha = 1, gFakeRimSharp = -1;
BOOL XRXIconLightReloadFakeRim(void) {
    NSString *text = [NSString stringWithContentsOfFile:XRX_FAKE_RIM_FILE encoding:NSUTF8StringEncoding error:nil];
    NSArray *parts = [[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsSeparatedByString:@" "];
    double v[6] = { -1, -1, -1, 1, 1, -1 };
    if (parts.count >= 3) for (NSUInteger i = 0; i < MIN(parts.count, (NSUInteger)6); i++) v[i] = [parts[i] doubleValue];
    for (int i = 0; i < 3; i++) if (v[i] >= 0) v[i] = MIN(1.0, v[i]);
    BOOL changed = v[0] != gFakeRim[0] || v[1] != gFakeRim[1] || v[2] != gFakeRim[2] ||
                   v[3] != gFakeRimWidth || v[4] != gFakeRimAlpha || v[5] != gFakeRimSharp;
    memcpy(gFakeRim, v, sizeof gFakeRim);
    gFakeRimWidth = MAX(0.2, v[3]);
    gFakeRimAlpha = MAX(0.0, v[4]);
    gFakeRimSharp = v[5];
    if (changed) XRXDebugLog(@"[Shadow] 假亮边 %.2f %.2f %.2f 宽×%.2f 亮×%.2f 集中%.2f", v[0], v[1], v[2], v[3], v[4], v[5]);
    return changed;
}
#endif

// 亮边颜色：晴天阳光是暖白，多云隔着云发冷白，月光偏淡蓝
static void XRXRimColor(double warmth, double rgb[3]) {
    double w = MAX(-1.0, MIN(1.0, warmth));
    double warm[3] = { 1.0, 0.92, 0.64 };  // 对着真机挑的晴天暖色：线很细，要比看着「该有的」更黄一点才分得出冷暖
#if XRX_DEBUG
    if (gFakeRim[0] >= 0) memcpy(warm, gFakeRim, sizeof warm);
#endif
    if (w >= 0) {  // 冷白 (0.93, 0.95, 1.0) → 晴天那一头
        rgb[0] = 0.93 + (warm[0] - 0.93) * w; rgb[1] = 0.95 + (warm[1] - 0.95) * w; rgb[2] = 1.0 + (warm[2] - 1.0) * w;
    } else {       // 冷白 → 月光蓝 (0.72, 0.84, 1.0)
        double m = -w;
        rgb[0] = 0.93 - 0.21 * m; rgb[1] = 0.95 - 0.11 * m; rgb[2] = 1.0;
    }
}

// 画一张亮边小图：先把圆角细环画成覆盖率，再给每个像素乘上 XRXRimLight（这一点的朝外方向 · 指向光的方向）。
// 朝外方向由圆角矩形本身算：直边上是固定的上下左右，圆角上从圆心指出去，所以直边整条一样亮、圆角平滑过渡。
// (lx, ly) 是屏幕坐标（y 向下）里指向光的单位向量
static CGImageRef XRXCreateRimImage(CGSize pt, CGFloat scale, double width, double radius,
                                    double lx, double ly, double sharpness, const double rgb[3]) {
    size_t w = (size_t)ceil(pt.width * scale), h = (size_t)ceil(pt.height * scale);
    if (w == 0 || h == 0) return NULL;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, w * 4, space,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!ctx) return NULL;
    CGContextScaleCTM(ctx, scale, scale);
    CGRect bounds = CGRectMake(0, 0, pt.width, pt.height);
    CGPathRef ring = CGPathCreateWithRoundedRect(CGRectInset(bounds, width / 2, width / 2),
                                                 MAX(0, radius - width / 2), MAX(0, radius - width / 2), NULL);
    CGContextAddPath(ctx, ring);
    CGPathRelease(ring);
    CGContextSetLineWidth(ctx, width);
    CGContextSetRGBStrokeColor(ctx, 1, 1, 1, 1);
    CGContextStrokePath(ctx);

    uint8_t *px = CGBitmapContextGetData(ctx);
    size_t stride = CGBitmapContextGetBytesPerRow(ctx);
    double hx = pt.width / 2, hy = pt.height / 2, r = MIN(radius, MIN(hx, hy));
    for (size_t row = 0; row < h; row++) {
        // 位图内存的第 0 行是图的最上面一行，正好对上屏幕坐标的 y 向下
        double y = (row + 0.5) / scale - hy;
        for (size_t col = 0; col < w; col++) {
            uint8_t *p = px + row * stride + col * 4;
            if (p[3] == 0) continue;
            double x = (col + 0.5) / scale - hx;
            double qx = fabs(x) - (hx - r), qy = fabs(y) - (hy - r);
            double nx, ny;
            if (qx > 0 && qy > 0) {  // 圆角
                double len = hypot(qx, qy);
                nx = copysign(qx / len, x); ny = copysign(qy / len, y);
            } else if (qx > qy) {    // 左右直边
                nx = copysign(1, x); ny = 0;
            } else {                 // 上下直边
                nx = 0; ny = copysign(1, y);
            }
            double a = p[3] / 255.0 * XRXRimLight(nx, ny, lx, ly, sharpness);
            p[0] = (uint8_t)lround(rgb[0] * a * 255);
            p[1] = (uint8_t)lround(rgb[1] * a * 255);
            p[2] = (uint8_t)lround(rgb[2] * a * 255);
            p[3] = (uint8_t)lround(a * 255);
        }
    }
    CGImageRef image = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return image;
}

// 光的方向按 5° 分档缓存：一屏图标大小都一样，同一时刻只用到一张，太阳慢慢走也只是隔几分钟换一张
static id XRXRimImage(XRXShadowStack stack, CGSize pt, double width, double radius) {
    static NSCache *cache;
    if (!cache) { cache = [NSCache new]; cache.countLimit = 48; }
    CGFloat scale = UIScreen.mainScreen.scale;
    double sharp = stack.rimSharpness > 0 ? stack.rimSharpness : XRX_SUN_RIM_SHARPNESS;
#if XRX_DEBUG
    if (gFakeRimSharp > 0) sharp = gFakeRimSharp;
#endif
    long bucket = lround(atan2(stack.rimY, stack.rimX) * 180 / M_PI / 5) % 72;
    if (bucket < 0) bucket += 72;
    double angle = bucket * 5 * M_PI / 180;
    double rgb[3];
    XRXRimColor(stack.rimWarmth, rgb);
    NSString *key = [NSString stringWithFormat:@"%.1fx%.1f w%ld r%.1f a%ld s%.2f c%d,%d,%d",
                     pt.width, pt.height, lround(width * scale * 4), radius, bucket, sharp,
                     (int)lround(rgb[0] * 255), (int)lround(rgb[1] * 255), (int)lround(rgb[2] * 255)];
    id image = [cache objectForKey:key];
    if (image) return image;
    CGImageRef cg = XRXCreateRimImage(pt, scale, width, radius, cos(angle), sin(angle), sharp, rgb);
    if (!cg) return nil;
    image = (__bridge_transfer id)cg;
    [cache setObject:image forKey:key];
    return image;
}

static void XRXLayoutLayers(CALayer *container, CALayer *rim, CGRect frame, double size) {
    container.frame = frame;
    CGRect bounds = (CGRect){CGPointZero, frame.size};  // frame 就是图片的 bounds
    rim.frame = bounds;
    CGPathRef shape = [UIBezierPath bezierPathWithRoundedRect:bounds cornerRadius:size * kXRXCornerRatio].CGPath;
    for (CALayer *layer in container.sublayers) {
        layer.frame = bounds;
        layer.shadowPath = shape;
    }
}

// 挖空图标的遮罩。遮罩会连影子一起裁，所以外框放大一个图标边长，够装下最长的偏移加模糊。
// 挖空区比图标小 0.5 pt，让图标抗锯齿的边缘底下仍有影子，不露细缝
static CALayer *XRXCutoutMask(CGRect bounds, double size) {
    UIBezierPath *mask = [UIBezierPath bezierPathWithRect:CGRectInset(bounds, -size, -size)];
    [mask appendPath:[UIBezierPath bezierPathWithRoundedRect:CGRectInset(bounds, 0.5, 0.5)
                                                cornerRadius:size * kXRXCornerRatio - 0.5]];
    CAShapeLayer *maskLayer = [CAShapeLayer layer];
    maskLayer.fillRule = kCAFillRuleEvenOdd;
    maskLayer.path = mask.CGPath;
    return maskLayer;
}



// 亮边宽度跟着日光 / 月光变（stack.rimWidth），最细一个物理像素
static double XRXRimWidthFor(XRXShadowStack stack, double size) {
    double width = size * kXRXRimWidth * (stack.rimWidth > 0 ? stack.rimWidth : XRX_SUN_RIM_WIDTH);
#if XRX_DEBUG
    width *= gFakeRimWidth;
#endif
    return MAX(1.0 / UIScreen.mainScreen.scale, width);
}

// 亮边放在图片自己的内容之上、所有子视图（角标、下载进度这类）之下。
// 文件夹图标的图片没有自己的 contents：毛玻璃底（MTMaterialView）和小图标网格（UIView）平时都藏着，
// 真正显示的是排在它们后面、没有视图的一层拍平的图（CALayer，有 contents）——这一层才是「图片内容」。
// 所以亮边要放在最上面那层内容（无视图且有 contents 的层，或毛玻璃）之上；没有这种层（普通图标）时
// 放在第一个子视图之下。那层拍平图的 zPosition 是 100（角标 200），亮边要跟它一样高才排得上去
void XRXIconPlaceAboveContent(CALayer *rim, UIView *image) {
    static Class materialClass;
    if (!materialClass) materialClass = objc_getClass("MTMaterialView");
    NSArray<CALayer *> *sublayers = image.layer.sublayers;
    CALayer *topContent = nil;
    for (CALayer *layer in sublayers) {
        if (layer == rim || [layer.name hasPrefix:@"xrx"]) continue;   // 自己挂的不算图标内容
        BOOL viewLayer = [layer.delegate isKindOfClass:UIView.class];
        if ((!viewLayer && layer.contents) || (materialClass && [layer.delegate isKindOfClass:materialClass])) topContent = layer;
    }
    CALayer *firstSubview = nil;
    NSUInteger start = topContent ? [sublayers indexOfObject:topContent] + 1 : 0;
    for (NSUInteger i = start; i < sublayers.count; i++) {
        CALayer *layer = sublayers[i];
        if (layer != rim && [layer.delegate isKindOfClass:UIView.class]) { firstSubview = layer; break; }
    }
    NSUInteger rimIndex = rim.superlayer == image.layer ? [sublayers indexOfObject:rim] : NSNotFound;
    NSUInteger contentIndex = topContent ? [sublayers indexOfObject:topContent] : NSNotFound;
    BOOL aboveContent = !topContent || (rimIndex != NSNotFound && rimIndex > contentIndex);
    if (firstSubview) {
        NSUInteger subIndex = [sublayers indexOfObject:firstSubview];
        if (rimIndex == NSNotFound || rimIndex > subIndex || !aboveContent) [image.layer insertSublayer:rim below:firstSubview];
    } else if (topContent) {
        if (!aboveContent) [image.layer insertSublayer:rim above:topContent];
    } else if (rim.superlayer != image.layer) {
        [image.layer addSublayer:rim];
    }
    // 兄弟层的 zPosition 比顺序优先：内容层抬高了的话，亮边跟它一样高，同高时按顺序排在它上面
    CGFloat z = topContent ? topContent.zPosition : 0;
    if (rim.zPosition != z) rim.zPosition = z;
}

BOOL XRXIconLightAttached(id owner) {
    return objc_getAssociatedObject(owner, kXRXShadowLayerKey) != nil;
}

void XRXIconLightHide(id owner, BOOL animated) {
    XRXHide(objc_getAssociatedObject(owner, kXRXShadowLayerKey), animated);
    XRXHide(objc_getAssociatedObject(owner, kXRXRimLayerKey), animated);
}

void XRXIconLightApply(id owner, UIView *image, XRXShadowStack stack, double opacityScale, BOOL animated, double duration) {
    CALayer *container = XRXShadowContainer(owner);
    CALayer *rim = XRXRimLayer(owner);
    if (container.superlayer != image.layer || image.layer.sublayers.firstObject != container)
        [image.layer insertSublayer:container atIndex:0];
    XRXIconPlaceAboveContent(rim, image);

    CGRect frame = (CGRect){CGPointZero, image.bounds.size};
    double size = MIN(frame.size.width, frame.size.height);

    [CATransaction begin];
    [CATransaction setDisableActions:!animated];
    if (animated) [CATransaction setAnimationDuration:duration];
    [CATransaction setAnimationTimingFunction:[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear]];
    if (!CGRectEqualToRect(container.frame, frame) || !container.mask) {
        // 换大小不做动画
        [CATransaction setDisableActions:YES];
        XRXLayoutLayers(container, rim, frame, size);
        container.mask = XRXCutoutMask((CGRect){CGPointZero, frame.size}, size);
        [CATransaction setDisableActions:!animated];
    }
    NSArray<CALayer *> *layers = container.sublayers;
    for (int i = 0; i < XRX_SHADOW_LAYERS && i < (int)layers.count; i++) {
        XRXShadowLayerSpec spec = stack.layers[i];
        layers[i].shadowOffset = CGSizeMake(spec.dx * size, spec.dy * size);
        layers[i].shadowRadius = spec.radius * size;
        layers[i].shadowOpacity = MIN(1.0, spec.opacity * opacityScale);
    }
    // 亮边亮在哪一段由小图本身决定（朗伯余弦），这里只管整体亮度
    id rimImage = XRXRimImage(stack, frame.size, XRXRimWidthFor(stack, size), size * kXRXCornerRatio);
    if (rim.contents != rimImage) rim.contents = rimImage;
    double rimAlpha = stack.rimOpacity * opacityScale;
#if XRX_DEBUG
    rimAlpha *= gFakeRimAlpha;
#endif
    rim.opacity = MIN(1.0, rimAlpha);
    container.hidden = NO;
    rim.hidden = NO;
    [CATransaction commit];
}
