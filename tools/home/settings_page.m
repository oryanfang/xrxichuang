// Mac 上离线排出整张设置页（不滚动，画全长）：settings_page 输出目录；素材和字体放在可执行文件旁边
#import <UIKit/UIKit.h>
#import <Metal/Metal.h>
#import "XRXLang.h"
#import "XRXShutter.h"
#import "XRXBestSlider.h"
#import "XRXAbout.h"
#import "XRXPrefs.h"
#import "XRXPreviewController.h"
#import "XRXSettingsController.h"
#import "XRXWallLight.h"
@implementation XRXPreviewController
@end
@interface XRXWallLight (Tool)
- (id<MTLCommandBuffer>)drawTo:(id<MTLTexture>)target present:(id<MTLDrawable>)drawable;
@end
static NSMutableDictionary *gFake;
void XRXPrefsReload(void) {}
BOOL XRXPrefBool(NSString *key, BOOL fallback) { return gFake[key] ? [gFake[key] boolValue] : fallback; }
double XRXPrefDouble(NSString *key, double fallback) { return gFake[key] ? [gFake[key] doubleValue] : fallback; }
NSString *XRXPrefString(NSString *key) { return gFake[key] ?: ([key isEqualToString:kXRXLanguage] ? @(getenv("XLANG") ?: "zh") : nil); }
BOOL XRXPrefHere(double *lat, double *lon) { if (!gFake[kXRXHereName]) return NO; *lat = 31.23; *lon = 121.47; return YES; }
void XRXWritePref(NSString *key, id value, BOOL notify) { gFake[key] = value; }
void XRXPostPrefsChanged(void) {}

static CGImageRef XRXWallImage(XRXWallLight *v) {
    id<MTLDevice> dev = ((CAMetalLayer *)v.layer).device;
    MTLTextureDescriptor *m = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:860 height:1864 mipmapped:NO];
    m.usage = MTLTextureUsageRenderTarget; m.storageMode = MTLStorageModeShared;
    id<MTLTexture> out = [dev newTextureWithDescriptor:m];
    [[v drawTo:out present:nil] waitUntilCompleted];
    static uint8_t px[860 * 1864 * 4];
    [out getBytes:px bytesPerRow:860 * 4 fromRegion:MTLRegionMake2D(0, 0, 860, 1864) mipmapLevel:0];
    CGContextRef c = CGBitmapContextCreate(px, 860, 1864, 8, 860 * 4, CGColorSpaceCreateWithName(kCGColorSpaceSRGB), (CGBitmapInfo)kCGBitmapByteOrder32Little | kCGImageAlphaNoneSkipFirst);
    return CGBitmapContextCreateImage(c);
}
static void XRXTap(UIControl *c) {
    id target = c.allTargets.anyObject;
    for (NSString *a in [c actionsForTarget:target forControlEvent:UIControlEventTouchUpInside]) {
        void (*send)(id, SEL, id) = (void *)[target methodForSelector:NSSelectorFromString(a)];
        send(target, NSSelectorFromString(a), c);
    }
}
// Mac 上开关的圆点不进 renderInContext，照样补画一个
static void XRXDrawKnobs(UIView *v, UIView *root, CGContextRef c) {
    if (v.hidden || v.alpha < .05) return;
    if ([v isKindOfClass:UISwitch.class]) {
        CGRect r = [v convertRect:v.bounds toView:root];
        double d = r.size.height - 4, x = [(UISwitch *)v isOn] ? CGRectGetMaxX(r) - d - 2 : r.origin.x + 2;
        CGContextSaveGState(c); CGContextSetShadowWithColor(c, CGSizeMake(0, 1), 3, [UIColor colorWithWhite:0 alpha:.22].CGColor);
        CGContextSetRGBFillColor(c, 1, .985, .95, 1); CGContextFillEllipseInRect(c, CGRectMake(x, CGRectGetMidY(r) - d / 2, d, d)); CGContextRestoreGState(c);
        return;
    }
    for (UIView *s in v.subviews) XRXDrawKnobs(s, root, c);
}
int main(int argc, char **argv) {
    @autoreleasepool {
        // 窗板的胶片：推上时每 0.08 秒一格（和系统的临界阻尼弹簧同一条曲线）
        XRXShutter *shut = [[XRXShutter alloc] initWithFrame:CGRectMake(0, 0, 165, 118)];
        UIImage *under = [UIImage imageNamed:@"pane-3.jpg"];
        UIImage *film = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(8 * 172, 118)] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            for (int f = 0; f < 8; f++) {
                double q = f * .08 * 10; shut.closed = f == 7 ? 1 : 1 - (1 + q) * exp(-q); [shut layoutIfNeeded];
                CGContextSaveGState(ctx.CGContext); CGContextTranslateCTM(ctx.CGContext, f * 172, 0); CGContextClipToRect(ctx.CGContext, shut.bounds);
                [under drawInRect:shut.bounds]; [shut.layer renderInContext:ctx.CGContext]; CGContextRestoreGState(ctx.CGContext);
            }
        }];
        [UIImagePNGRepresentation(film) writeToFile:[NSString stringWithFormat:@"%s/film.png", argv[1]] atomically:YES];
        XRXBestSlider *dim = [[XRXBestSlider alloc] initWithMin:XRX_DIM_MIN max:XRX_DIM_MAX best:XRX_DIM_DEFAULT track:nil ink:UIColor.blackColor label:@""];
        printf("吸附：.32→%.2f .335→%.2f .365→%.2f .38→%.2f .104→%.2f\n", [dim settle:.32], [dim settle:.335], [dim settle:.365], [dim settle:.38], [dim settle:.104]);
        gFake = [@{ kXRXHereName: @"上海", kXRXRain: @NO, kXRXLightning: @NO, kXRXShadowStrength: @1.3 } mutableCopy];
        NSString *info = XRXProblemInfo();
        printf("问题信息含城市：%s\n", [info containsString:@"上海"] ? "是" : "否");
        XRXResetSettings();
        printf("恢复后只剩：%s；0.1.0>0.0.1 %d，v0.0.1>0.0.1 %d，0.0.10>0.0.9 %d\n", [gFake.allKeys componentsJoinedByString:@" "].UTF8String, XRXVersionNewer(@"0.1.0", @"0.0.1"), XRXVersionNewer(@"v0.0.1", @"0.0.1"), XRXVersionNewer(@"0.0.10", @"0.0.9"));
        NSArray *looks = @[ @"clear 9:30", @"clear 16:35", @"clear 22:46" ];
        NSArray *prefs = @[ @{ kXRXFog: @NO }, @{ kXRXFog: @NO, kXRXRain: @NO, kXRXDropRate: @120, kXRXDimStrength: @.52, kXRXFixedTime: @YES, kXRXFixedTimeAt: @1766400000 }, @{ kXRXFog: @NO } ];
        for (int i = 0; i < 3; i++) {
            gFake = [prefs[i] mutableCopy];
            if (i < 3) { gFake[kXRXHereName] = XRXEnglish() ? @"Shanghai" : @"上海"; gFake[kXRXHereTimeZone] = @"Asia/Shanghai"; }
            XRXSettingsController *s = [XRXSettingsController new];
            s.pretend = looks[i];
            s.view.frame = CGRectMake(0, 0, 430, 932);
            [s viewWillAppear:NO];
            UIScrollView *scroll = (UIScrollView *)s.view.subviews[1];
            [s.view setNeedsLayout]; [s.view layoutIfNeeded]; [scroll layoutIfNeeded];
            CGFloat h = scroll.contentSize.height + 59;
            scroll.frame = CGRectMake(0, 0, 430, h);
            [scroll setNeedsLayout]; [scroll layoutIfNeeded];
            printf("%d 内容高 %.0f\n", i, h);
            if (i == 0) {   // 挨个点一遍：每格拉上再拉开，每个开关拨一下
                NSMutableArray<UIView *> *todo = [NSMutableArray arrayWithObject:scroll];
                NSMutableArray<UIControl *> *panes = [NSMutableArray array], *toggles = [NSMutableArray array];
                while (todo.count) {
                    UIView *v = todo.lastObject; [todo removeLastObject]; [todo addObjectsFromArray:v.subviews];
                    if ([v isKindOfClass:NSClassFromString(@"XRXPane")]) [panes addObject:(UIControl *)v];
                    if ([v isKindOfClass:UISwitch.class]) [toggles addObject:(UIControl *)v];
                }
                NSDictionary *before = [gFake copy];
                int good = 0;
                for (UIControl *p in panes) {
                    NSString *was = p.accessibilityValue;
                    XRXTap(p); BOOL flipped = ![p.accessibilityValue isEqualToString:was];
                    XRXTap(p); good += flipped && [p.accessibilityValue isEqualToString:was];
                }
                printf("六格：%d/%lu 能开能关\n", good, (unsigned long)panes.count);
                NSUInteger n = gFake.count;
                for (UISwitch *t in toggles) { t.on = !t.on; [t sendActionsForControlEvents:UIControlEventValueChanged]; }
                printf("开关 %lu 个，写入 %s\n", (unsigned long)toggles.count, [[gFake.allKeys sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "].UTF8String);
                (void)n;
                gFake = [before mutableCopy]; [s viewWillAppear:NO];
                // 和真机一样走完整的布局：动画跑完，再从最外层排
                [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.8]];
                [s.view setNeedsLayout]; [s.view layoutIfNeeded]; [scroll layoutIfNeeded];
                UIView *page = scroll.subviews.firstObject;
                printf("重摆后页宽 %.0f，第一行宽 %.0f\n", page.frame.size.width, ((UIStackView *)page).arrangedSubviews[1].frame.size.width);
            }
            UIView *paper = s.view.subviews[0];
            XRXWallLight *wall = nil;
            for (UIView *v in paper.subviews) if ([v isKindOfClass:XRXWallLight.class]) wall = (XRXWallLight *)v;
            CGFloat alpha = wall.alpha; wall.hidden = YES;
            UIImage *img = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(430, h)] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
                CGContextRef c = ctx.CGContext;
                CGContextSaveGState(c); CGContextScaleCTM(c, 1, h / 932); [paper.layer renderInContext:c]; CGContextRestoreGState(c);
                UIImage *w = [UIImage imageWithCGImage:XRXWallImage(wall)];
                for (int y = 0; y < 932; y += 4) {   // 对应真机上墙的渐隐
                    double t = 1 - fmax(0, fmin(1, (y / 932. - .45) / .5));
                    CGContextSaveGState(c); CGContextClipToRect(c, CGRectMake(0, y, 430, 4)); [w drawInRect:CGRectMake(0, 0, 430, 932) blendMode:kCGBlendModeNormal alpha:alpha * t]; CGContextRestoreGState(c);
                }
                CGContextTranslateCTM(c, 0, 59);
                if (!getenv("BARE")) { [scroll.layer renderInContext:c]; XRXDrawKnobs(scroll, scroll, c); }   // BARE=1 只要墙，排版试稿时垫在下面
            }];
            [UIImagePNGRepresentation(img) writeToFile:[NSString stringWithFormat:@"%s/s%d.png", argv[1], i] atomically:YES];
        }
    }
}
