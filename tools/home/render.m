// Mac 上离线画首页的墙，不用手机：render 输出目录（Mac Catalyst 命令行）
#import <UIKit/UIKit.h>
#import <Metal/Metal.h>
#import "XRXWallLight.h"
@interface XRXWallLight (Tool)
- (id<MTLCommandBuffer>)drawTo:(id<MTLTexture>)target present:(id<MTLDrawable>)drawable;
@end
int main(int argc, char **argv) {
    @autoreleasepool {
        double d = M_PI / 180;
        struct { double sa, sz, ma, mz, f, dir, haze; int after; BOOL rain; } t[] = {
            { 24 * d, -50 * d, 0, 0, 0, 1, 0 }, { 6 * d, 60 * d, 0, 0, 0, .6, .5, 2 }, { -40 * d, 90 * d, 45 * d, 30 * d, .96, 1, 0 },
            { 42 * d, 5 * d, 0, 0, 0, 0, 0 }, { 35 * d, 40 * d, 0, 0, 0, 0, 0, 0, YES }, { 20 * d, 50 * d, 0, 0, 0, 0, 0, 2 },
            { -40 * d, 90 * d, -20 * d, 0, .5, 1, 0 }, { -3 * d, 62 * d, 0, 0, 0, 1, 0 } };
        XRXWallLight *v = [[XRXWallLight alloc] initWithFrame:CGRectMake(0, 0, 430, 932)];
        id<MTLDevice> dev = ((CAMetalLayer *)v.layer).device;
        for (int i = 0; i < 8; i++) {
            v.look = XRXWallLookFor(t[i].sa, t[i].sz, t[i].ma, t[i].mz, t[i].f, t[i].dir, t[i].haze, t[i].after, t[i].rain, YES);
            MTLTextureDescriptor *m = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:860 height:1864 mipmapped:NO];
            m.usage = MTLTextureUsageRenderTarget; m.storageMode = MTLStorageModeShared;
            id<MTLTexture> out = [dev newTextureWithDescriptor:m];
            [[v drawTo:out present:nil] waitUntilCompleted];
            NSMutableData *px = [NSMutableData dataWithLength:860 * 1864 * 4];
            [out getBytes:px.mutableBytes bytesPerRow:860 * 4 fromRegion:MTLRegionMake2D(0, 0, 860, 1864) mipmapLevel:0];
            CGColorSpaceRef sp = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
            CGContextRef c = CGBitmapContextCreate(px.mutableBytes, 860, 1864, 8, 860 * 4, sp, (CGBitmapInfo)kCGBitmapByteOrder32Little | kCGImageAlphaNoneSkipFirst);
            [UIImagePNGRepresentation([UIImage imageWithCGImage:CGBitmapContextCreateImage(c)]) writeToFile:[NSString stringWithFormat:@"%s/w%d.png", argv[1], i] atomically:YES];
            printf("%d top %.2f bottom %.2f\n", i, XRXWallLuminance(v.look, NO), XRXWallLuminance(v.look, YES));
        }
    }
}
