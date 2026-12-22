// Mac 上离线排出整个开屏（墙 + 字）：page 输出目录；素材和字体放在可执行文件旁边。状态栏那截不留空，和真机差一点
#import <UIKit/UIKit.h>
#import <Metal/Metal.h>
#import <objc/runtime.h>
#import "XRXHomeController.h"
#import "XRXPrefs.h"
#import "XRXWallLight.h"
@interface XRXWallLight (Tool)
- (id<MTLCommandBuffer>)drawTo:(id<MTLTexture>)target present:(id<MTLDrawable>)drawable;
@end
// 偏好用假的：首页每次都会重读，不能只塞测试值
static NSDictionary *gFake;
void XRXPrefsReload(void) {}
BOOL XRXPrefBool(NSString *key, BOOL fallback) { return fallback; }
NSString *XRXPrefString(NSString *key) { return gFake[key]; }
BOOL XRXPrefHere(double *lat, double *lon) { if (!gFake) return NO; *lat = 31.23; *lon = 121.47; return YES; }

int main(int argc, char **argv) {
    @autoreleasepool {
        NSArray *cases = @[ @"clear 9:30", @"partlycloudy 17:00 after=2", @"clear 22:46", @"cloudy 12:00", @"-" ];
        for (int i = 0; i < 5; i++) {
            // 假地点：上海
            gFake = i < 4 ? @{ kXRXHereName: i == 3 ? @"Shanghai" : @"上海", kXRXHereTimeZone: @"Asia/Shanghai" } : nil;
            XRXHomeController *h = [XRXHomeController new];
            h.pretend = cases[i];
            h.view.frame = CGRectMake(0, 0, 430, 932);
            h.additionalSafeAreaInsets = UIEdgeInsetsMake(59, 0, 34, 0);
            [h performSelector:@selector(lookOutside)];
            [h.view setNeedsLayout];
            [h.view layoutIfNeeded];
            XRXWallLight *v = (XRXWallLight *)h.view.subviews[0];
            id<MTLDevice> dev = ((CAMetalLayer *)v.layer).device;
            MTLTextureDescriptor *m = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:860 height:1864 mipmapped:NO];
            m.usage = MTLTextureUsageRenderTarget; m.storageMode = MTLStorageModeShared;
            id<MTLTexture> out = [dev newTextureWithDescriptor:m];
            [[v drawTo:out present:nil] waitUntilCompleted];
            NSMutableData *px = [NSMutableData dataWithLength:860 * 1864 * 4];
            [out getBytes:px.mutableBytes bytesPerRow:860 * 4 fromRegion:MTLRegionMake2D(0, 0, 860, 1864) mipmapLevel:0];
            CGColorSpaceRef sp = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
            CGContextRef c = CGBitmapContextCreate(px.mutableBytes, 860, 1864, 8, 860 * 4, sp, (CGBitmapInfo)kCGBitmapByteOrder32Little | kCGImageAlphaNoneSkipFirst);
            CGContextTranslateCTM(c, 0, 1864); CGContextScaleCTM(c, 2, -2);
            for (UIView *s in [h.view.subviews subarrayWithRange:NSMakeRange(1, h.view.subviews.count - 1)]) {
                CGContextSaveGState(c); CGContextTranslateCTM(c, s.frame.origin.x, s.frame.origin.y); [s.layer renderInContext:c]; CGContextRestoreGState(c);
                if (i == 1) printf("%s %s\n", class_getName(s.class), NSStringFromCGRect(s.frame).UTF8String);
            }
            [UIImagePNGRepresentation([UIImage imageWithCGImage:CGBitmapContextCreateImage(c)]) writeToFile:[NSString stringWithFormat:@"%s/p%d.png", argv[1], i] atomically:YES];
        }
        // 开屏两秒后自己离开，不留下任何东西
        gFake = nil;
        UIViewController *stage = [UIViewController new], *under = [UIViewController new];
        [stage addChildViewController:under]; [stage.view addSubview:under.view];
        XRXHomeController *cover = [XRXHomeController new];
        [cover coverController:stage]; [cover viewDidAppear:NO];
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.7]];
        printf("1.7 秒：还盖着=%d\n", cover.view.superview == stage.view && !cover.leaving);
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.2]];
        printf("2.9 秒：已离开=%d 只剩底下=%d\n", !cover.view.superview, stage.childViewControllers.count == 1 && stage.view.subviews.count == 1);
        printf("font %s\n", [UIFont fontWithName:@"XiChuangSerif" size:12].fontName.UTF8String ?: "没有");
    }
}
