#import "XRXDropCore.h"
#import <QuartzCore/CAMetalLayer.h>
#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import "XRXDebug.h"
#import "XRXPrefs.h"
#import "XRXLayerUtil.h"
#import "XRXDropRender.h"

#define XRXD(...) XRXDebugLog(@"[Drop] " __VA_ARGS__)

static const double kScale = 2;          // 画布每 pt 2 个像素，和 v10 一样；再高看不出，白费电
static const double kWipeRadius = 24;    // 和大雨窗户的擦法一致
static const double kWipeStart = 6;      // 手指挪开这么远才开始擦，轻点图标不擦

static const int kFine[3] = { 9000, 7000, 0 };   // 各档几颗细水珠
static const double kRainOut = 20;               // 开场前先下多少秒雨，铺出水痕

#if XRX_DEBUG
// 帧数显示：drops-hud 文件在就显示。写 swipe 会自己来回翻几次页（每次改内容跑一轮），量翻页时掉不掉帧
#define XRX_HUD_FILE @"/var/mobile/Library/Caches/com.xyrith.xrxichuang.drops-hud"
static void XRXHudDrew(BOOL drew, double cost);
#endif

@interface XRXDropTicker : NSObject
@end

static CAMetalLayer *gLayer, *gFog;   // 水珠在图标上面；水气（只有大雨后有）在图标下面
static BOOL gFogDirty;
static XRXDropRender *gRender;
static XRXSim gSim;
static CADisplayLink *gLink;
static XRXDropTicker *gTicker;
static __weak UIView *gHome, *gContent;
static double gFadeIn;   // 大于 0：等第一帧，画好后用这么多秒淡入
static int gTier;
static double gStartAt;
static double gStay = 1;   // 这一场按几倍时长在干；用户改了就重铺
static int gCatchToken;
static BOOL gCatching;
static BOOL gBlocked, gDirty, gScrolling;
static CFTimeInterval gLast, gHiddenAt, gOwed;
static int gSceneToken;
static NSMutableSet<NSNumber *> *gPages;   // 这次看桌面取过图标的页，翻回来不重取；离开过桌面就重取，取到之前先用旧的
static BOOL gWallFresh;   // 壁纸也一样
static double gGlow;      // 取壁纸时暖光有多亮
static int gFrames;
static CFTimeInterval gStatAt, gCost;

static UIView *XRXWallpaperView(UIView *home) {
    NSArray *windows = home.window.windowScene.windows;
    SEL all = NSSelectorFromString(@"allWindowsIncludingInternalWindows:onlyVisibleWindows:");
    if ([UIWindow respondsToSelector:all]) {
        NSArray *(*call)(id, SEL, BOOL, BOOL) = (void *)[UIWindow methodForSelector:all];
        windows = call(UIWindow.class, all, YES, NO);
    }
    for (UIWindow *w in windows) if (!w.hidden && [NSStringFromClass(w.class) containsString:@"Wallpaper"]) return w;
    for (UIView *v in home.subviews) if ([v isKindOfClass:UIImageView.class]) return v;   // App 预览：壁纸就是虚拟桌面最底下那张图
    return nil;
}

static UIScrollView *XRXPager(UIView *v, int depth) {
    if ([v isKindOfClass:UIScrollView.class] && ((UIScrollView *)v).pagingEnabled && v.bounds.size.width > 300) return (UIScrollView *)v;
    if (depth > 0) for (UIView *s in v.subviews) { UIScrollView *f = XRXPager(s, depth - 1); if (f) return f; }
    return nil;
}

static UIView *XRXFindClass(UIView *v, Class c, int depth) {
    if (!c || [v isKindOfClass:c]) return c ? v : nil;
    if (depth > 0) for (UIView *s in v.subviews) { UIView *f = XRXFindClass(s, c, depth - 1); if (f) return f; }
    return nil;
}

// 桌面翻到第几页，翻的过程中是小数
static double XRXPagePosition(BOOL *held) {
    static __weak UIScrollView *pager;
    if (!pager.window || ![pager isDescendantOfView:gHome]) pager = gHome ? XRXPager(gHome, 6) : nil;
    if (held) *held = pager.tracking;
    double w = pager.bounds.size.width;
    return w > 0 ? pager.contentOffset.x / w : 0;
}

// 翻页时不动的那一截（Dock、页码）从哪里开始
static double XRXFixedTop(void) {
    double top = gHome.bounds.size.height;
    for (NSString *name in @[ @"SBDockView", @"SBFolderScrollAccessoryView" ]) {
        UIView *v = XRXFindClass(gContent, NSClassFromString(name), 8);
        double y = v ? CGRectGetMinY([v convertRect:v.bounds toView:gHome]) : 0;
        if (y > gHome.bounds.size.height / 2) top = fmin(top, y);
    }
    return top;
}

// 垫在图标下面的暖光（XRXNight 的炉火）。它不在壁纸里，漏掉的话水珠映的颜色和背后对不上
static CALayer *XRXGlow(void) {
    for (CALayer *l in gHome.layer.sublayers)
        if (l != gLayer && l != gFog && l.contents && [[l.compositingFilter description] containsString:@"screen"]) return l;
    return nil;
}

// 折射用的快照：壁纸窗口和图标层分开取，水珠自己不在这两层里，不会映出自己。
// 图标一页一张，翻页时水珠里的图标才能跟着手走；停在两页之间时不取
static BOOL XRXTakeScene(void) {
    UIView *home = gHome, *content = gContent;
    UIView *wall = home ? XRXWallpaperView(home) : nil;
    double position = XRXPagePosition(NULL);
    NSInteger page = lround(position);
    if (!wall || !content.window || content.hidden || !gRender || fabs(position - page) > 0.002) return NO;
    // 进出 App 时图标层整个在缩放，这时取的图是歪的，下次回来会先露出来
    CGRect at = [content convertRect:content.bounds toView:home];
    if (fabs(at.size.width - home.bounds.size.width) > 1 || fabs(at.origin.x) > 1) return NO;
    BOOL needWall = !gWallFresh, needIcons = ![gPages containsObject:@(page)];
    if (!needWall && !needIcons) return YES;
    CFTimeInterval t = CACurrentMediaTime();
    // 按一半大小取：大水珠取景用不到更细的，细水珠小得看不出，时间从 20～45 毫秒降到 10 毫秒上下
    CGRect half = CGRectMake(0, 0, home.bounds.size.width / 2, home.bounds.size.height / 2);
    UIImage *(^draw)(UIView *, BOOL) = ^(UIView *view, BOOL opaque) {
        UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat];
        f.scale = 1;
        f.opaque = opaque;
        f.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
        return [[[UIGraphicsImageRenderer alloc] initWithSize:half.size format:f] imageWithActions:^(UIGraphicsImageRendererContext *c) {
            [view drawViewHierarchyInRect:half afterScreenUpdates:NO];
        }];
    };
    if (needWall) {
        UIImage *back = draw(wall, YES);
        if (!back.CGImage) return NO;
        UIImage *lit = back;
        CALayer *glow = XRXGlow();
        gGlow = glow.opacity;
        if (gGlow > 0) {
            UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat];
            f.scale = 1;
            f.opaque = YES;
            f.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
            CGRect at = CGRectApplyAffineTransform(glow.frame, CGAffineTransformMakeScale(0.5, 0.5));
            lit = [[[UIGraphicsImageRenderer alloc] initWithSize:half.size format:f] imageWithActions:^(UIGraphicsImageRendererContext *c) {
                [back drawInRect:half];
                [[UIImage imageWithCGImage:(__bridge CGImageRef)glow.contents] drawInRect:at blendMode:kCGBlendModeScreen alpha:gGlow];
            }];
        }
        [gRender setScene:lit.CGImage];
        if (gFog) { [gRender setWall:back.CGImage]; gFogDirty = YES; }
        gWallFresh = YES;
    }
    CFTimeInterval t1 = CACurrentMediaTime();
    if (needIcons) {
        UIImage *front = draw(content, NO);
        if (!front.CGImage) return NO;
        [gRender setIcons:front.CGImage page:page];
        gRender.fixedTop = XRXFixedTop();
        if (!gPages) gPages = [NSMutableSet set];
        [gPages addObject:@(page)];
    }
    gDirty = YES;
    XRXD(@"取快照：壁纸 %.0f 毫秒，第 %ld 页图标 %.0f 毫秒，%.0f 以下不跟着翻，暖光 %.2f", (t1 - t) * 1000, (long)page, (CACurrentMediaTime() - t1) * 1000, gRender.fixedTop, gGlow);
    return YES;
}

// 回到桌面、翻页停下后等动画落定再取；中间又动了就作废重来
static void XRXSceneSoon(double delay) {
    int token = ++gSceneToken;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (token == gSceneToken && !gScrolling && gLayer && !gLayer.hidden && !XRXTakeScene()) XRXSceneSoon(0.3);   // 还没落定，过会儿再来
    });
}

// 第一帧画好了再淡入：刚雨停 1.5 秒，从 App 回来 0.3 秒
static void XRXAppear(void) {
    if (gFadeIn <= 0) return;
    CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"opacity"];
    a.fromValue = @0;
    a.toValue = @1;
    a.duration = gFadeIn;
    gFadeIn = 0;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    gLayer.opacity = gFog.opacity = 1;
    [CATransaction commit];
    [gLayer addAnimation:a forKey:@"appear"];
    [gFog addAnimation:a forKey:@"appear"];
}

// 下划搜索露出来多少（0～1）。系统自己的进度，跟手
static double XRXSearchShown(void) {
    static __weak UIView *root;
    if (!root.window) root = XRXFindClass(gHome, objc_getClass("SBRootFolderView"), 8);
    SEL s = NSSelectorFromString(@"pullDownSearchVisibilityProgress");
    if (![root respondsToSelector:s]) return 0;
    return ((double (*)(id, SEL))objc_msgSend)(root, s);
}

// 用户在 App 里选的帧数：30 / 60 / 120
static int XRXDropFPS(void) {
    double fps = XRXPrefDouble(kXRXDropRate, 30);
#if XRX_DEBUG
    static double fake;   // fake-fps 文件压过设置
    static CFTimeInterval readAt;
    if (CACurrentMediaTime() - readAt > 1) {
        readAt = CACurrentMediaTime();
        fake = [[NSString stringWithContentsOfFile:@"/var/mobile/Library/Caches/com.xyrith.xrxichuang.fake-fps" encoding:NSUTF8StringEncoding error:nil] doubleValue];
    }
    if (fake > 0) fps = fake;
#endif
    return fps <= 30 ? 30 : fps >= 120 ? 120 : 60;
}

// 有水珠在动就稳定跑用户选的帧数；全停着，或者下划搜索时（停住不画，把 GPU 让给系统动画）只留 20。
// 翻页时至少 60，水珠里的图标才跟得上手。
// 试过按快慢在 30 / 60 之间切：来回跳看着一顿一顿的
static void XRXPace(BOOL moving, BOOL paging) {
    static int last;
    static __weak CADisplayLink *link;
    int fps = paging ? MAX(60, XRXDropFPS()) : moving ? XRXDropFPS() : 20;
    if (fps == last && link == gLink) return;
    last = fps;
    link = gLink;
    // 超过 60 要向系统报一个「高刷理由」才给，不报就一直停在 60；数值是 UIKit 自己滚动时用的那一类
    SEL reason = NSSelectorFromString(@"setHighFrameRateReason:");
    if ([gLink respondsToSelector:reason]) ((void (*)(id, SEL, uint32_t))objc_msgSend)(gLink, reason, fps > 60 ? 0x110001 : 0);
    else if (fps > 60) XRXD(@"没有 setHighFrameRateReason:，120 帧可能不给");
    gLink.preferredFrameRateRange = CAFrameRateRangeMake(fps > 60 ? 80 : fps, fps, fps);
}

// 画一帧：空画布在后台线程上等，等到了马上回主线程画掉。
// 直接在主线程上等的话，120 帧时量到过每秒占住主线程 992 毫秒，整个桌面都跟着发黏；
// 提前取一张囤着也不行，总共 3 张，囤掉一张 60 帧就只剩 40
static BOOL gFetching, gWanted;   // 只在主线程读写
static CFTimeInterval gDrawnAt;
static void XRXDraw(void) {
    static dispatch_queue_t queue;
    if (!queue) queue = dispatch_queue_create("com.xyrith.xrxichuang.drops.canvas", dispatch_queue_attr_make_with_qos_class(NULL, QOS_CLASS_USER_INTERACTIVE, 0));
    if (gFetching) { gWanted = YES; return; }
    gFetching = YES;
    gWanted = NO;
    CAMetalLayer *layer = gLayer;
    dispatch_async(queue, ^{
        id<CAMetalDrawable> d;
        @autoreleasepool { d = [layer nextDrawable]; }
        dispatch_async(dispatch_get_main_queue(), ^{
            gFetching = NO;
            if (!d || layer != gLayer || layer.hidden || gCatching) return;   // 等的时候换过档、拆掉、藏起来了
            CFTimeInterval begin = CACurrentMediaTime();
            if ([gRender renderSim:&gSim to:d.texture present:d]) {
                gDirty = NO;
                gDrawnAt = begin;
                gFrames++;
                XRXAppear();
                double cost = CACurrentMediaTime() - begin;
                gCost += cost;
#if XRX_DEBUG
                XRXHudDrew(YES, cost);
#endif
            }
            if (gWanted) XRXDraw();   // 等的时候又到点了一次
        });
    });
}

// 下划搜索时水珠跟着进度淡掉：里面映的还是桌面，留着会和搜索界面对不上，也挡字。收起时再淡回来
static void XRXSearchFade(double shown) {
    static double last;
    if (gFadeIn > 0) return;   // 第一帧还没画出来，本来就是透明的
    double want = 1 - fmin(1, fmax(0, shown) * 2.5);   // 露出四成就全没了
    if (fabs(want - last) < 0.01 && fabs(gLayer.opacity - want) < 0.01) return;
    last = want;
    [CATransaction begin];
    [CATransaction setAnimationDuration:want < gLayer.opacity ? 0.12 : 0.3];
    gLayer.opacity = want;
    [CATransaction commit];
}

static void XRXTick(CFTimeInterval now) {
    if (!gLayer || gLayer.hidden || gCatching) { gLast = now; return; }
    double search = XRXSearchShown();
    XRXSearchFade(search);
    if (search > 0.001) { gLast = now; XRXPace(NO, NO); return; }
    BOOL held;
    double position = XRXPagePosition(&held);
    static CFTimeInterval turnedAt;
    if (fabs(position - gRender.position) > 1e-4) { gRender.position = position; gDirty = YES; turnedAt = now; }
    else if (gScrolling && !held && now - turnedAt > 0.05) XRXTakeScene();   // 停稳就取，不等去抖；取过的页直接返回
    CFTimeInterval begin = CACurrentMediaTime();
    gOwed = fmin(gOwed + (gLast ? now - gLast : 0), 0.1);
    gLast = now;
    static BOOL active;   // 120 帧时不是每次都走一步，没走就沿用上一步的
    if (gOwed >= 1.0 / 60) active = NO;
    while (gOwed >= 1.0 / 60) {
        gOwed -= 1.0 / 60;
        if (XRXSimStep(&gSim, ^(double x, double y, double r) { [gRender eraseFineAt:CGPointMake(x, y) radius:r * 0.28]; })) active = YES;
    }
    gRender.ahead = gOwed * 60;
    static CFTimeInterval movedAt;
    if (active || gRender.fading) movedAt = now;
    XRXPace(now - movedAt < 1, gScrolling);   // 停下满 1 秒才降，免得来回切
    // 都停着时每 2 秒画一次就够看出变干
    if (gRender.hasScene && (gDirty || gRender.fading || active || now - gDrawnAt > 2)) XRXDraw();
    static CFTimeInterval fogAt;
    if (gFog && (gFogDirty || now - fogAt > 5)) {   // 水气退得很慢，5 秒画一次；擦的时候当场画
        fogAt = now;
        id<CAMetalDrawable> d = [gFog nextDrawable];
        if (d && [gRender renderFog:XRXSimDryness(&gSim) to:d.texture present:d]) gFogDirty = NO;
    }
    double cost = CACurrentMediaTime() - begin;
    gCost += cost;
#if XRX_DEBUG
    XRXHudDrew(NO, cost);
#endif
    if (now - gStatAt > 10) {
        if (gStatAt) XRXD(@"%d 颗，%.0f 帧/秒，主线程每秒 %.1f 毫秒", gSim.n, gFrames / (now - gStatAt), gCost * 1000 / (now - gStatAt));
        gStatAt = now;
        gFrames = 0;
        gCost = 0;
    }
}

@implementation XRXDropTicker
- (void)tick:(CADisplayLink *)link { XRXTick(link.timestamp); }
@end

static void XRXRun(BOOL on) {
    if (on == (gLink != nil)) return;
    if (!on) { [gLink invalidate]; gLink = nil; return; }
    if (!gTicker) gTicker = [XRXDropTicker new];
    gLast = gOwed = gStatAt = 0;
    gLink = [CADisplayLink displayLinkWithTarget:gTicker selector:@selector(tick:)];
    XRXPace(YES, NO);
    [gLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

static void XRXRemove(void) {
    XRXRun(NO);
    gCatchToken++;
    gCatching = NO;
    gSceneToken++;
    if (!gLayer) return;
    // 停在最后一帧淡掉（又下雨了、关了开关）；本来就藏着的直接拆
    for (CALayer *l in gFog ? @[ gLayer, gFog ] : @[ gLayer ]) {
        if (l.hidden) { [l removeFromSuperlayer]; continue; }
        [CATransaction begin];
        [CATransaction setAnimationDuration:0.6];
        [CATransaction setCompletionBlock:^{ [l removeFromSuperlayer]; }];
        l.opacity = 0;
        [CATransaction commit];
    }
    gLayer = gFog = nil;
    gRender = nil;
    gWallFresh = NO;
    gPages = nil;
    gTier = 0;
    XRXD(@"拆掉");
}

static void XRXHide(void) {
    if (!gLayer || gLayer.hidden) return;
    XRXRun(NO);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    gLayer.hidden = gFog.hidden = YES;
    [CATransaction commit];
    gHiddenAt = CACurrentMediaTime();
    gWallFresh = NO;
    gPages = nil;
}

// 没看着的那段时间照样落、滑、变干：在后台把它走完再接上，走完之前不画。一个半小时大约要算半秒
static void XRXCatchUp(double seconds) {
    long steps = (long)(fmin(seconds, gSim.o.duration) * 60);
    int token = ++gCatchToken;
    gCatching = NO;
    if (steps < 60) return;
    gCatching = YES;
    XRXSim *copy = malloc(sizeof *copy);
    *copy = gSim;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        CFTimeInterval t = CACurrentMediaTime();
        for (long i = 0; i < steps; i++) XRXSimStep(copy, nil);
        double ms = (CACurrentMediaTime() - t) * 1000;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (token == gCatchToken) {
                gSim = *copy;
                gCatching = NO;
                gDirty = gFogDirty = YES;
                XRXD(@"补算 %.0f 秒，用了 %.0f 毫秒，剩 %d 颗", steps / 60.0, ms, gSim.n);
            }
            free(copy);
        });
    });
}

static CAMetalLayer *XRXCanvas(CGRect frame) {
    CAMetalLayer *l = [CAMetalLayer layer];
    l.device = gRender.device;
    l.pixelFormat = MTLPixelFormatBGRA8Unorm;
    CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    l.colorspace = srgb;
    CGColorSpaceRelease(srgb);
    l.opaque = NO;
    l.frame = frame;
    l.contentsScale = kScale;
    l.drawableSize = CGSizeMake(round(frame.size.width * kScale), round(frame.size.height * kScale));
    XRXNoHitTest(l);
    return l;
}

static BOOL XRXShow(UIView *home, UIView *content, int tier) {
    if (gBlocked || !home.window || tier < 1 || tier > 3) return NO;
    double stay = XRXDropStay();
    if (gLayer && gHome == home && gTier == tier && gStay == stay && gLayer.superlayer == home.layer) {
        gContent = content;
        if (!gLayer.hidden) {
            if (gWallFresh && fabs(XRXGlow().opacity - gGlow) > 0.03) { gWallFresh = NO; XRXSceneSoon(1.2); }   // 暖光亮了或灭了，等它变完再取
            return YES;
        }
        XRXCatchUp(CACurrentMediaTime() - gHiddenAt);
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        gLayer.hidden = gFog.hidden = NO;
        gLayer.opacity = gFog.opacity = 0;
        gFadeIn = 0.3;
        [CATransaction commit];
        gDirty = YES;
        XRXRun(YES);
        XRXSceneSoon(0.6);
        return YES;
    }
    XRXRemove();
    CFTimeInterval t = CACurrentMediaTime();
    CGSize size = home.bounds.size;
    NSError *error = nil;
    gRender = [[XRXDropRender alloc] initWithSize:size scale:kScale shader:nil error:&error];
    if (!gRender) { XRXD(@"Metal 起不来：%@", error); gBlocked = YES; return NO; }
    XRXSimOptions options = XRXSimTier(tier);
    options.duration *= stay;
    gStay = stay;
    XRXSimReset(&gSim, options, size.width, size.height, arc4random());
    [gRender resetFine:kFine[tier - 1] seed:arc4random()];
    XRXSimRainOut(&gSim, kRainOut, ^(double x, double y, double r) { [gRender eraseFineAt:CGPointMake(x, y) radius:r * 0.28]; });
    XRXCatchUp(gStartAt);   // 半路开始：雨停了一阵才看桌面
    gLayer = XRXCanvas(home.bounds);
    gLayer.zPosition = 9994;
    [home.layer addSublayer:gLayer];
    if (tier == 3) {
        gFog = XRXCanvas(home.bounds);
        [home.layer insertSublayer:gFog below:content.layer];
    }
    gLayer.opacity = gFog.opacity = 0;
    gFadeIn = 1.5;
    gHome = home;
    gContent = content;
    gTier = tier;
    gScrolling = NO;
    XRXD(@"第 %d 档，准备 %.0f 毫秒", tier, (CACurrentMediaTime() - t) * 1000);
    XRXSceneSoon(0.6);
    XRXRun(YES);
    return YES;
}

static void XRXScrolling(BOOL on) {
    if (gScrolling == on) return;
    gScrolling = on;
    if (on) XRXPace(YES, YES); else XRXSceneSoon(0.05);
}

static void XRXStartAt(double elapsed) { gStartAt = fmax(0, elapsed); }

static BOOL XRXShowing(void) { return gLayer && !gLayer.hidden; }

static void XRXWipe(CGPoint p, int phase) {
    static CGPoint down, last;
    static BOOL wiping;
    if (!XRXShowing() || phase == 2) { wiping = NO; return; }
    if (phase == 0) { down = last = p; wiping = NO; return; }
    if (!wiping) {
        if (hypot(p.x - down.x, p.y - down.y) < kWipeStart) return;
        wiping = YES;
        last = down;
    }
    // 划得快时两次触摸点隔得远，中间补几个点
    int steps = MAX(1, (int)ceil(hypot(p.x - last.x, p.y - last.y) / 8));
    for (int i = 1; i <= steps; i++) {
        double x = last.x + (p.x - last.x) * i / steps, y = last.y + (p.y - last.y) * i / steps;
        XRXSimWipe(&gSim, x, y, kWipeRadius);
        [gRender eraseFineAt:CGPointMake(x, y) radius:kWipeRadius];
        if (gFog) [gRender wipeFogAt:CGPointMake(x, y) radius:kWipeRadius];
    }
    last = p;
    gDirty = gFogDirty = YES;
}

#if XRX_DEBUG
#pragma mark - 帧数显示

// 单独一个窗口浮在所有东西上面（进 App、锁屏也看得见），不接触摸。和水珠铺没铺着无关，有 drops-hud 文件就显示。
//   上屏：系统这一秒真正换了几帧画面，所有进程都算；画面不动时本来就会很低，不是卡
//   水珠：其中水珠画了几帧
//   卡：SpringBoard 主线程这一秒有几次该来没来（隔了 25 毫秒以上），最长一次多久
@interface XRXDropHud : NSObject
@end
static UIWindow *gHudWindow;
static CATextLayer *gHudLabel;
static CADisplayLink *gHudLink;
static NSString *gHudText;
static int gHudDrawn, gHudHitches;
static double gHudWorst, gHudCost;
static CFTimeInterval gHudAt, gHudLast;
static uint32_t gHudCounter;
static NSTimer *gHudTimer;

static uint32_t XRXScreenFrames(void) {
    static uint32_t (*get)(uint32_t);
    static dispatch_once_t once;
    dispatch_once(&once, ^{ get = dlsym(RTLD_DEFAULT, "CARenderServerGetFrameCounter"); });
    return get ? get(0) : 0;
}

static void XRXHudDrew(BOOL drew, double cost) {
    gHudDrawn += drew;
    gHudCost = fmax(gHudCost, cost);
}

// 量一个动作：跟着屏幕刷新采样，看动作那段时间里画面换了几帧、最长停了多久、主线程一次最多忙多久
static struct { BOOL on; double start, lastAt, longest, busyMax, busySum, woke; uint32_t first, last; } gRec;
static NSMutableArray<NSString *> *gRecLines;
static void XRXRecSample(double now) {
    if (!gRec.on) return;
    uint32_t c = XRXScreenFrames();
    if (c != gRec.last) { gRec.longest = fmax(gRec.longest, now - gRec.lastAt); gRec.last = c; gRec.lastAt = now; }
}
static void XRXRecord(NSString *name, double seconds, void (^action)(void)) {
    static CFRunLoopObserverRef observer;
    if (!observer) {
        observer = CFRunLoopObserverCreateWithHandler(NULL, kCFRunLoopAfterWaiting | kCFRunLoopBeforeWaiting, YES, LONG_MAX, ^(CFRunLoopObserverRef o, CFRunLoopActivity a) {
            double now = CACurrentMediaTime();
            if (a == kCFRunLoopAfterWaiting) gRec.woke = now;
            else if (gRec.woke > 0 && gRec.on) { gRec.busyMax = fmax(gRec.busyMax, now - gRec.woke); gRec.busySum += now - gRec.woke; }
        });
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, kCFRunLoopCommonModes);
    }
    double now = CACurrentMediaTime();
    gRec.on = YES;
    gRec.start = gRec.lastAt = now;
    gRec.longest = gRec.busyMax = gRec.busySum = 0;
    gRec.first = gRec.last = XRXScreenFrames();
    gRec.woke = now;
    action();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        double end = CACurrentMediaTime();
        XRXRecSample(end);
        gRec.on = NO;
        XRXD(@"量 %@ 帧率 %.0f 最长停 %.0fms 主线程最忙 %.0fms 共占 %.0f%%", name, (gRec.last - gRec.first) / (end - gRec.start), gRec.longest * 1000, gRec.busyMax * 1000, gRec.busySum / (end - gRec.start) * 100);
    });
}

static UIView *XRXHudHome(void) {
    if (gHome) return gHome;
    for (UIWindow *w in gHudWindow.windowScene.windows) { UIView *v = XRXFindClass(w, objc_getClass("SBHomeScreenView"), 6); if (v) return v; }
    return nil;
}

static void XRXHudSwipe(NSString *name) {
    UIScrollView *pager = XRXHudHome() ? XRXPager(XRXHudHome(), 6) : nil;
    if (!pager) { XRXD(@"没找到翻页"); return; }
    CGPoint from = pager.contentOffset, to = from;
    double w = pager.bounds.size.width;
    from.x = to.x = round(from.x / w) * w;
    to.x += from.x >= w ? -w : w;
    for (int i = 0; i < 4; i++)
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((0.5 + i * 1.3) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            XRXRecord([name stringByAppendingString:@" 翻页"], 0.3, ^{ [pager setContentOffset:i % 2 ? from : to animated:YES]; });
        });
}

static UIViewController *XRXRootFolder(UIView *v, int depth) {
    if ([v isKindOfClass:objc_getClass("SBRootFolderView")]) {
        UIResponder *r = v;
        while (r && ![r isKindOfClass:objc_getClass("SBRootFolderController")]) r = r.nextResponder;
        return (UIViewController *)r;
    }
    if (depth > 0) for (UIView *s in v.subviews) { UIViewController *c = XRXRootFolder(s, depth - 1); if (c) return c; }
    return nil;
}

static void XRXHudSearch(NSString *name) {
    UIViewController *root = XRXRootFolder(XRXHudHome(), 8);
    SEL show = NSSelectorFromString(@"presentSpotlightAnimated:completionHandler:"), hide = NSSelectorFromString(@"dismissSpotlightAnimated:completionHandler:");
    if (![root respondsToSelector:show] || ![root respondsToSelector:hide]) { XRXD(@"没找到打开搜索的入口"); return; }
    void (*call)(id, SEL, BOOL, id) = (void *)objc_msgSend;
    for (int i = 0; i < 4; i++)
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((0.5 + i * 1.8) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            XRXRecord([name stringByAppendingString:i % 2 ? @" 收搜索" : @" 开搜索"], 0.5, ^{ call(root, i % 2 ? hide : show, YES, nil); });
        });
}

// 排查掉帧：swipe 后面写 hide=名字，把主屏幕里图层名带这几个字的都藏起来再翻；hide=none 放回来
static void XRXHudHide(CALayer *l, NSString *name, int depth, int *count) {
    BOOL shadow = [name isEqualToString:@"shadow"] && l.mask && l.sublayers.count == 3 && l.sublayers[0].shadowPath;
    if (shadow || (l.name.length && [l.name containsString:name])) { l.opacity = 0; l.hidden = YES; (*count)++; }
    if (depth > 0) for (CALayer *s in l.sublayers.copy) XRXHudHide(s, name, depth - 1, count);
}

static void XRXHudOpen(void) {
    UIWindowScene *scene = gHome.window.windowScene;
    if (!scene) for (UIScene *s in UIApplication.sharedApplication.connectedScenes) if ([s isKindOfClass:UIWindowScene.class]) { scene = (UIWindowScene *)s; break; }
    if (!scene) return;
    double w = scene.screen.bounds.size.width, chip = 310;
    gHudWindow = [[UIWindow alloc] initWithWindowScene:scene];
    gHudWindow.frame = CGRectMake((w - chip) / 2, 56, chip, 20);
    gHudWindow.windowLevel = 100000;
    gHudWindow.userInteractionEnabled = NO;
    gHudWindow.backgroundColor = UIColor.clearColor;
    XRXNoHitTest(gHudWindow.layer);
    gHudLabel = [CATextLayer layer];
    gHudLabel.frame = gHudWindow.bounds;
    gHudLabel.contentsScale = scene.screen.scale;
    gHudLabel.fontSize = 13;
    gHudLabel.font = (__bridge CFTypeRef)[UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightSemibold];
    gHudLabel.alignmentMode = kCAAlignmentCenter;
    gHudLabel.backgroundColor = [UIColor colorWithWhite:0 alpha:0.6].CGColor;
    gHudLabel.cornerRadius = 10;
    XRXNoHitTest(gHudLabel);
    [gHudWindow.layer addSublayer:gHudLabel];
    gHudWindow.hidden = NO;
    XRXD(@"帧数窗口打开");
}

@implementation XRXDropHud
- (instancetype)init {
    if ((self = [super init])) [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(quit) name:@"XRXDropHudQuit" object:nil];
    return self;
}
- (void)close {
    gHudWindow.hidden = YES;
    gHudWindow = nil;
    gHudLabel = nil;
    [gHudLink invalidate];
    gHudLink = nil;
    gHudLast = 0;
}
- (void)quit { [gHudTimer invalidate]; gHudTimer = nil; [self close]; }   // 换了新引擎，旧的让位
- (void)frame:(CADisplayLink *)link {
    double now = link.timestamp, gap = now - gHudLast;
    if (gHudLast > 0 && gap < 1) {   // 熄屏那种长停顿不算
        gHudWorst = fmax(gHudWorst, gap);
        if (gap > 0.025) gHudHitches++;
    }
    XRXRecSample(now);
    gHudLast = now;
}
- (void)second {
    NSString *text = [[NSString stringWithContentsOfFile:XRX_HUD_FILE encoding:NSUTF8StringEncoding error:nil] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!text) { if (gHudWindow) [self close]; return; }
    if (!gHudWindow) {
        XRXHudOpen();
        if (!gHudWindow) return;
        gHudLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(frame:)];
        gHudLink.preferredFrameRateRange = CAFrameRateRangeMake(60, 120, 120);
        [gHudLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
        gHudCounter = XRXScreenFrames();
        gHudAt = CACurrentMediaTime();
    }
    double now = CACurrentMediaTime(), s = now - gHudAt;
    if (s > 0.5) {
        uint32_t frames = XRXScreenFrames();
        double screen = (frames - gHudCounter) / s;
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        gHudLabel.string = gHudHitches ? [NSString stringWithFormat:@"上屏 %.0f · 水珠 %.0f · 卡 %d（%.0fms）", screen, gHudDrawn / s, gHudHitches, gHudWorst * 1000]
                                       : [NSString stringWithFormat:@"上屏 %.0f · 水珠 %.0f · 不卡", screen, gHudDrawn / s];
        if ([text hasPrefix:@"on "]) gHudLabel.string = [NSString stringWithFormat:@"%@ · %@", [text substringFromIndex:3], gHudLabel.string];   // 「on 中雨」：前面带上名字
        gHudLabel.foregroundColor = (gHudHitches > 3 ? UIColor.systemRedColor : gHudHitches ? UIColor.systemYellowColor : UIColor.systemGreenColor).CGColor;
        [CATransaction commit];
        XRXD(@"帧 %@ 上屏 %.0f 水珠 %.0f 卡 %d 最长 %.0fms 水珠主线程最长 %.1fms%@%@", text, screen, gHudDrawn / s, gHudHitches, gHudWorst * 1000, gHudCost * 1000,
             gLayer && !gLayer.hidden ? @"" : @" 没铺水珠", gScrolling ? @" 翻页中" : @"");
        gHudCounter = frames;
        gHudAt = now;
        gHudDrawn = gHudHitches = 0;
        gHudWorst = gHudCost = 0;
    }
    if (([text hasPrefix:@"swipe"] || [text hasPrefix:@"search"]) && ![text isEqualToString:gHudText]) {
        for (NSString *w in [text componentsSeparatedByString:@" "]) if ([w hasPrefix:@"hide="]) {
            int count = 0;
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            XRXHudHide(XRXHudHome().layer, [w substringFromIndex:5], 40, &count);
            [CATransaction commit];
            XRXD(@"藏了 %d 层", count);
        }
        if ([text hasPrefix:@"swipe"]) XRXHudSwipe(text); else XRXHudSearch(text);
    }
    gHudText = text;
}
@end

static void XRXHudStart(void) {
    [NSNotificationCenter.defaultCenter postNotificationName:@"XRXDropHudQuit" object:nil];
    gHudTimer = [NSTimer scheduledTimerWithTimeInterval:1 target:[XRXDropHud new] selector:@selector(second) userInfo:nil repeats:YES];
}
#endif

const XRXDropEngine *XRXDropEngineGet(void) {
    static const XRXDropEngine engine = { XRXShow, XRXHide, XRXScrolling, XRXWipe, XRXRemove, XRXShowing, XRXStartAt };
#if XRX_DEBUG
    static dispatch_once_t once;
    if ([NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) dispatch_once(&once, ^{ dispatch_async(dispatch_get_main_queue(), ^{ XRXHudStart(); }); });
#endif
    return &engine;
}
