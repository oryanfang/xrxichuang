// Mac 上离线排出预览页，并替手指点一遍：preview_page 输出目录。墙上的光、毛玻璃和雨雪离线画不出来，只看排版、光影和控件
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "XRXPrefs.h"
#import "XRXPreviewController.h"
#import "XRXPreviewPanel.h"
static NSMutableDictionary *gFake;
static double gLat = 31.23, gLon = 121.47;
void XRXPrefsReload(void) {}
BOOL XRXPrefBool(NSString *key, BOOL fallback) { return gFake[key] ? [gFake[key] boolValue] : fallback; }
double XRXPrefDouble(NSString *key, double fallback) { return gFake[key] ? [gFake[key] doubleValue] : fallback; }
NSString *XRXPrefString(NSString *key) { return gFake[key] ?: ([key isEqualToString:kXRXLanguage] ? @(getenv("XLANG") ?: "zh") : nil); }
BOOL XRXPrefHere(double *lat, double *lon) { *lat = gLat; *lon = gLon; return YES; }
void XRXWritePref(NSString *key, id value, BOOL notify) { gFake[key] = value; }
void XRXPostPrefsChanged(void) {}
@interface XRXPreviewController (Tool)
@property (nonatomic, readonly) XRXPreviewPanel *panel;
@property (nonatomic, readonly) int selected;
@property (nonatomic, readonly) BOOL darkIcons;
@property (nonatomic, readonly) UIView *frameView;
@property (nonatomic) BOOL comparing;
@end
static CGRect XRXBounds(id self, SEL _cmd) { return CGRectMake(0, 0, 430, 932); }
static UIEdgeInsets XRXSafe(id self, SEL _cmd) { return UIEdgeInsetsMake(59, 0, 34, 0); }   // 15 Pro Max
static UIView *XRXFind(UIView *v, NSString *title) {
    if ([v isKindOfClass:UIButton.class] && ([[(UIButton *)v titleForState:UIControlStateNormal] isEqualToString:title] || [v.accessibilityLabel isEqualToString:title])) return v;
    for (UIView *s in v.subviews) { UIView *f = XRXFind(s, title); if (f) return f; }
    return nil;
}
static void XRXPress(UIControl *c) {
    id target = c.allTargets.anyObject;
    for (NSString *a in [c actionsForTarget:target forControlEvent:UIControlEventTouchUpInside]) ((void (*)(id, SEL, id))[target methodForSelector:NSSelectorFromString(a)])(target, NSSelectorFromString(a), c);
}
int main(int argc, char **argv) {
    @autoreleasepool {
        method_setImplementation(class_getInstanceMethod(UIScreen.class, @selector(bounds)), (IMP)XRXBounds);
        method_setImplementation(class_getInstanceMethod(UIView.class, @selector(safeAreaInsets)), (IMP)XRXSafe);
        struct { XRXCondition c; int minutes; BOOL night; const char *zone; double lat, lon; } shots[] = {
            { XRXConditionClear, 900, NO, "Asia/Shanghai", 31.23, 121.47 }, { XRXConditionClear, 1340, NO, "Asia/Shanghai", 31.23, 121.47 },
            { XRXConditionCloudy, 900, YES, "Europe/London", 51.51, -0.13 }, { XRXConditionHeavySnow, 700, NO, "Europe/Oslo", 67.28, 14.40 } };
        for (int i = 0; i < 4; i++) {
            gFake = [@{ kXRXHereTimeZone: @(shots[i].zone) } mutableCopy]; gLat = shots[i].lat; gLon = shots[i].lon;
            XRXPreviewController *p = [XRXPreviewController new];
            p.initialCondition = shots[i].c; p.initialMinutes = shots[i].minutes; p.night = shots[i].night;
            p.view.frame = CGRectMake(0, 0, 430, 932);
            [p.view setNeedsLayout]; [p.view layoutIfNeeded]; [p.panel setNeedsLayout]; [p.panel layoutIfNeeded]; [p.panel.day layoutIfNeeded];
            void (*light)(id, SEL, XRXCondition, BOOL) = (void *)[p methodForSelector:NSSelectorFromString(@"applyLight:animated:")];
            light(p, NSSelectorFromString(@"applyLight:animated:"), shots[i].c, NO);
            [p.panel.layer removeAllAnimations];
            UIImage *img = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(430, 932)] imageWithActions:^(UIGraphicsImageRendererContext *ctx) { [p.view.layer renderInContext:ctx.CGContext]; }];
            [UIImagePNGRepresentation(img) writeToFile:[NSString stringWithFormat:@"%s/v%d.png", argv[1], i] atomically:YES];
            if (i) continue;
            printf("安全区上 %.0f，小窗 %.0f×%.0f，顶 %.0f 底 %.0f\n", p.view.safeAreaInsets.top, p.frameView.frame.size.width, p.frameView.frame.size.height, p.frameView.frame.origin.y, CGRectGetMaxY(p.frameView.frame));
            NSDictionary *tree = @{ @"晴": @[], @"云": @[ @"多云", @"阴" ], @"雨": @[ @"小雨", @"中雨", @"大雨" ], @"雨后": @[ @"小雨后", @"中雨后", @"大雨后" ], @"雪": @[ @"小雪", @"中雪", @"大雪" ], @"雾": @[] };
            NSMutableIndexSet *seen = [NSMutableIndexSet indexSet];
            int shown = 0, kept = 0;
            for (NSString *kind in @[ @"雾", @"雪", @"雨后", @"雨", @"云", @"晴" ]) {
                XRXPress((UIControl *)XRXFind(p.panel, kind)); [seen addIndex:p.selected];
                for (NSString *level in tree[kind]) {
                    UIView *b = XRXFind(p.panel, level); shown += b.alpha > .5;
                    XRXPress((UIControl *)b); [seen addIndex:p.selected];
                }
            }
            XRXPress((UIControl *)XRXFind(p.panel, @"雨")); kept = p.selected == 5;
            XRXPress((UIControl *)XRXFind(p.panel.header, @"深色")); BOOL dark = p.darkIcons;
            XRXPress((UIControl *)XRXFind(p.panel.header, @"原版"));
            printf("选到 %lu/13 种，细项露出 %d/11，切回雨还是大雨 %d；深色 %d→%d\n", (unsigned long)seen.count, shown, kept, dark, p.darkIcons);
            __weak XRXPreviewController *gone = p; (void)gone;
        }
    }
}
