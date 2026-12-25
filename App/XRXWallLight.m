#import "XRXWallLight.h"
#import <Metal/Metal.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <math.h>
#import "XRXChristmas.h"
#import "XRXDebug.h"

enum { kLevels = 7 };
static const float kSigma[kLevels] = { 1.2, 2.5, 5, 10, 20, 42, 90 };   // 每一档大约虚一倍
static const double kPad = 0.4;            // 遮罩四周留的黑边（× 窗宽），糊得最开的一档也散得完，光斑外面才没有硬边
static const double kMaskScale = 0.8;
static const double kDesignWidth = 816;   // 光斑的四个角按这个宽度定，机型不同等比缩放

static NSString *const kShader = @""
"#include <metal_stdlib>\n"
"using namespace metal;\n"
"struct U { float4 m0, m1, m2, size, blur, mixes, light, top, bottom, lamp; };\n"
"struct V { float4 p [[position]]; };\n"
"vertex V wv(uint i [[vertex_id]]) { float2 q = float2((i << 1) & 2, i & 2); return { float4(q * 2 - 1, 0, 1) }; }\n"
"constexpr sampler s(filter::linear, address::clamp_to_zero);\n"
"static float3 mask(texture2d_array<float> t, float2 uv, float level) {\n"   // 窗面 0～1 → 带黑边的遮罩
"  uv = uv * float2(0.555556, 0.567568) + float2(0.222222, 0.216216);"
"  level = clamp(level, 0.0, 6.0); int a = int(level), b = min(a + 1, 6);\n"
"  return mix(t.sample(s, uv, a).rgb, t.sample(s, uv, b).rgb, level - a); }\n"
"static float hash(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }\n"
"static float noise(float2 p) { float2 i = floor(p), f = p - i; f = f * f * (3 - 2 * f);\n"
"  return mix(mix(hash(i), hash(i + float2(1, 0)), f.x), mix(hash(i + float2(0, 1)), hash(i + 1), f.x), f.y) - 0.5; }\n"
"fragment float4 wf(V in [[stage_in]], constant U &u [[buffer(0)]], texture2d_array<float> t [[texture(0)]]) {\n"
"  float2 p = in.p.xy * u.size.z, wall = in.p.xy / u.size.xy;\n"   // p：以设计宽度为单位的墙面坐标
"  float3 q = float3(dot(u.m0.xyz, float3(p, 1)), dot(u.m1.xyz, float3(p, 1)), dot(u.m2.xyz, float3(p, 1)));\n"
"  float2 uv = q.xy / q.z;\n"
"  float side = u.size.w > 0 ? wall.x : 1 - wall.x;\n"             // 离窗近的一头清楚，远的一头虚
"  float far = clamp((wall.y * 0.78 + (1 - side) * 0.63) / 1.41, 0.0, 1.0);\n"
"  float level = u.blur.x + far * u.blur.y;\n"
"  float3 near = mask(t, uv, level);\n"
"  float drop = mix(1.0, mask(t, uv, level - u.blur.z).g * 2, u.mixes.y);\n"
"  float lit = near.r * drop, bounce = mask(t, uv, 6).r;\n"
"  float3 c = mix(u.top.rgb, u.bottom.rgb, wall.y * 0.7 + wall.x * 0.3);\n"
"  c += u.light.rgb * u.mixes.z * (lit * u.mixes.w + bounce * 0.32);\n"
"  float2 g = (float2(wall.x, wall.y * u.size.y / u.size.x) - float2(0.97, 2.18)) / float2(0.74, 0.85);\n"
"  c += u.lamp.rgb * exp(-dot(g, g));\n"
"  c *= 1 + noise(p / 5) * 0.012 + noise(p / 170) * 0.05 + (hash(in.p.xy) - 0.5) * 0.026;\n"   // 墙面的细纹和颗粒
"  return float4(1 - exp(-c * 1.55), 1); }\n";

typedef struct { float m0[4], m1[4], m2[4], size[4], blur[4], mixes[4], light[4], top[4], bottom[4], lamp[4]; } XRXWallUniforms;

static double XRXStep(double a, double b, double x) { double t = fmax(0, fmin(1, (x - a) / (b - a))); return t * t * (3 - 2 * t); }
static XRXRGB XRXMix(XRXRGB a, XRXRGB b, double t) { return (XRXRGB){ a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t }; }
static XRXRGB XRXTimes(XRXRGB a, double k) { return (XRXRGB){ a.r * k, a.g * k, a.b * k }; }

XRXWallLook XRXWallLookFor(double sunAlt, double sunAz, double moonAlt, double moonAz, double moonFraction,
                           double direction, double haze, int after, BOOL raining, BOOL lit) {
    const double deg = M_PI / 180;
    double high = XRXStep(2 * deg, 24 * deg, sunAlt), night = 1 - XRXStep(-9 * deg, 1 * deg, sunAlt);
    double sun = XRXStep(-4 * deg, 3 * deg, sunAlt);
    double moon = night * XRXStep(0, 8 * deg, moonAlt) * fmin(1, moonFraction * 1.4) * direction;
    XRXWallLook k = { 0 };
    // 晴天的墙：低太阳偏橙紫，高太阳偏米白；阴天整个退成灰
    XRXRGB light = XRXMix((XRXRGB){ 1.25, .66, .34 }, (XRXRGB){ 1.15, .90, .58 }, high);
    XRXRGB top = XRXMix((XRXRGB){ .50, .41, .43 }, (XRXRGB){ .74, .67, .60 }, high);
    XRXRGB bottom = XRXMix((XRXRGB){ .36, .29, .33 }, (XRXRGB){ .56, .49, .43 }, high);
    // 没有直射光：阴天是柔的暖白，下雨偏蓝、暗一些
    double grey = 1 - direction, bright = .5 + .5 * high;
    XRXRGB dullLight = raining ? (XRXRGB){ .50, .56, .62 } : (XRXRGB){ .74, .70, .63 };
    XRXRGB dullTop = raining ? (XRXRGB){ .42, .455, .49 } : (XRXRGB){ .66, .63, .585 };
    XRXRGB dullBottom = raining ? (XRXRGB){ .30, .32, .35 } : (XRXRGB){ .53, .495, .455 };
    light = XRXMix(light, XRXTimes(dullLight, bright), grey * .9);
    top = XRXMix(top, XRXTimes(dullTop, bright), grey * .9);
    bottom = XRXMix(bottom, XRXTimes(dullBottom, bright), grey * .9);
    // 夜里：月光冷，屋里有一点烛光。没有月亮时窗外只剩一点天光
    double glow = night * (.16 + .84 * moon);
    k.light = XRXMix(XRXTimes(light, fmax(.35, sun)), XRXTimes((XRXRGB){ .165, .20, .29 }, glow), night);
    k.top = XRXMix(top, (XRXRGB){ .075, .085, .135 }, night);
    k.bottom = XRXMix(bottom, (XRXRGB){ .05, .055, .09 }, night);
    k.lamp = XRXTimes((XRXRGB){ .52, .255, .095 }, night);
    if (!lit) { k.light = XRXTimes(k.light, .12); k.top = XRXTimes(k.top, .8); k.bottom = XRXTimes(k.bottom, .8); }
    k.altitude = night > .5 ? fmax(moonAlt, 12 * deg) : fmax(sunAlt, 0);
    k.azimuth = night > .5 ? moonAz : sunAz;
    k.clarity = (night > .5 ? moon : direction * sun) * (1 - .45 * haze);
    k.softness = night > .5 ? 1.6 : after ? .45 : 1.0;
    k.drops = after ? 1 : raining ? .85 : 0;
    return k;
}

double XRXWallLuminance(XRXWallLook k, BOOL lower) {
    XRXRGB c = lower ? k.bottom : k.top;
    double up = lower ? .06 : .5 + .5 * k.clarity, lamp = lower ? .35 : 0;
    double v = .30 * (c.r + k.light.r * up + k.lamp.r * lamp) + .59 * (c.g + k.light.g * up + k.lamp.g * lamp) + .11 * (c.b + k.light.b * up + k.lamp.b * lamp);
    return 1 - exp(-v * 1.55);
}

// 墙面坐标 → 窗面坐标（0～1）的透视变换：四个角对四个角，解八元一次方程
static void XRXHomography(const double wall[4][2], double out[9]) {
    static const double win[4][2] = { { 0, 0 }, { 1, 0 }, { 1, 1 }, { 0, 1 } };
    double a[8][9];
    for (int i = 0; i < 4; i++) {
        double x = wall[i][0], y = wall[i][1], u = win[i][0], v = win[i][1];
        double r0[9] = { x, y, 1, 0, 0, 0, -u * x, -u * y, u }, r1[9] = { 0, 0, 0, x, y, 1, -v * x, -v * y, v };
        memcpy(a[i * 2], r0, sizeof r0);
        memcpy(a[i * 2 + 1], r1, sizeof r1);
    }
    for (int c = 0; c < 8; c++) {
        int best = c;
        for (int r = c + 1; r < 8; r++) if (fabs(a[r][c]) > fabs(a[best][c])) best = r;
        for (int k = 0; k < 9; k++) { double t = a[c][k]; a[c][k] = a[best][k]; a[best][k] = t; }
        for (int r = 0; r < 8; r++) {
            if (r == c) continue;
            double f = a[r][c] / a[c][c];
            for (int k = c; k < 9; k++) a[r][k] -= f * a[c][k];
        }
    }
    for (int i = 0; i < 8; i++) out[i] = a[i][8] / a[i][i];
    out[8] = 1;
}

@implementation XRXWallLight {
    id<MTLDevice> _device;
    id<MTLCommandQueue> _queue;
    id<MTLRenderPipelineState> _pipe;
    id<MTLTexture> _mask;
    CADisplayLink *_link;
    CFTimeInterval _began;
    double _strength;
}

+ (Class)layerClass { return CAMetalLayer.class; }

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _strength = 1;
    _device = MTLCreateSystemDefaultDevice();
    _queue = [_device newCommandQueue];
    CAMetalLayer *layer = (CAMetalLayer *)self.layer;
    layer.device = _device;
    layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    layer.colorspace = srgb;
    CGColorSpaceRelease(srgb);
    layer.contentsScale = 2;
    NSError *error = nil;
    id<MTLLibrary> lib = [_device newLibraryWithSource:kShader options:nil error:&error];
    MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new];
    d.vertexFunction = [lib newFunctionWithName:@"wv"];
    d.fragmentFunction = [lib newFunctionWithName:@"wf"];
    d.colorAttachments[0].pixelFormat = layer.pixelFormat;
    if (lib) _pipe = [_device newRenderPipelineStateWithDescriptor:d error:&error];
    if (!_pipe) XRXDebugLog(@"[Home] 墙面画不了：%@", error);
    [self loadMask];
    return self;
}

// 遮罩先糊成一叠由清楚到虚的层，画的时候按离墙远近挑着取
- (void)loadMask {
    CGImageRef cg = [UIImage imageNamed:XRXChristmasToday() ? @"home-mask-xmas.png" : @"home-mask.png"].CGImage;   // 圣诞那三天窗台上是小圣诞树
    if (!cg || !_device) { XRXDebugLog(@"[Home] 缺窗影素材或 Metal"); return; }
    double iw = CGImageGetWidth(cg) * kMaskScale, ih = CGImageGetHeight(cg) * kMaskScale, pad = iw * kPad;
    size_t w = (size_t)lround(iw + pad * 2), h = (size_t)lround(ih + pad * 2);
    NSMutableData *px = [NSMutableData dataWithLength:w * h * 4];
    CGContextRef c = CGBitmapContextCreate(px.mutableBytes, w, h, 8, w * 4, CGImageGetColorSpace(cg), (CGBitmapInfo)kCGImageAlphaNoneSkipLast);
    CGContextSetRGBFillColor(c, 0, .5, 1, 1);   // 窗外的墙挡光；水珠那层在黑边里算「没东西」，免得窗边发暗
    CGContextFillRect(c, CGRectMake(0, 0, w, h));
    CGContextSetInterpolationQuality(c, kCGInterpolationHigh);
    CGContextDrawImage(c, CGRectMake(pad, pad, iw, ih), cg);
    CGContextRelease(c);
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:w height:h mipmapped:NO];
    d.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    id<MTLTexture> sharp = [_device newTextureWithDescriptor:d], soft = [_device newTextureWithDescriptor:d];
    [sharp replaceRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:0 withBytes:px.bytes bytesPerRow:w * 4];
    d.textureType = MTLTextureType2DArray;
    d.arrayLength = kLevels;
    _mask = [_device newTextureWithDescriptor:d];
    id<MTLCommandBuffer> cb = [_queue commandBuffer];
    for (int i = 0; i < kLevels; i++) {
        MPSImageGaussianBlur *blur = [[MPSImageGaussianBlur alloc] initWithDevice:_device sigma:kSigma[i] * kMaskScale];
        blur.edgeMode = MPSImageEdgeModeZero;
        [blur encodeToCommandBuffer:cb sourceTexture:sharp destinationTexture:soft];
        id<MTLBlitCommandEncoder> b = [cb blitCommandEncoder];
        [b copyFromTexture:soft sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0, 0, 0) sourceSize:MTLSizeMake(w, h, 1)
                 toTexture:_mask destinationSlice:i destinationLevel:0 destinationOrigin:MTLOriginMake(0, 0, 0)];
        [b endEncoding];
    }
    [cb commit];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize s = CGSizeMake(round(self.bounds.size.width * 2), round(self.bounds.size.height * 2));
    CAMetalLayer *layer = (CAMetalLayer *)self.layer;
    if (s.width < 1 || CGSizeEqualToSize(layer.drawableSize, s)) return;
    layer.drawableSize = s;
    [self redraw];
}

- (void)setLook:(XRXWallLook)look {
    _look = look;
    [self redraw];
}

- (void)arrive {
    if (UIAccessibilityIsReduceMotionEnabled()) { _strength = 1; [self redraw]; return; }
    [_link invalidate];
    _began = CACurrentMediaTime();
    _strength = 0;
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step)];
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

- (void)step {
    double t = (CACurrentMediaTime() - _began) / 1.1;
    _strength = XRXStep(0, 1, t);
    if (t >= 1) { [_link invalidate]; _link = nil; }
    [self redraw];
}

- (void)redraw {
    CAMetalLayer *layer = (CAMetalLayer *)self.layer;
    if (!_pipe || !_mask || layer.drawableSize.width < 1) return;
    id<CAMetalDrawable> drawable = [layer nextDrawable];
    if (drawable) [self drawTo:drawable.texture present:drawable];
}

- (id<MTLCommandBuffer>)drawTo:(id<MTLTexture>)target present:(id<MTLDrawable>)drawable {
    // 太阳越高，光斑越陡、落得越低；随方位左右挪。上午的光从另一边来，整块左右翻过去
    double high = fmax(0, fmin(1, _look.altitude / (50 * M_PI / 180)));
    static const double low4[4][2] = { { 90, -360 }, { 1060, -700 }, { 790, 950 }, { -330, 1400 } };
    static const double high4[4][2] = { { 60, -420 }, { 1130, -700 }, { 700, 1080 }, { -420, 1480 } };
    double shift = 110 * (.65 - fmin(1.3, fabs(_look.azimuth) / (M_PI / 2))), quad[4][2], m[9];
    BOOL flip = _look.azimuth < 0;
    for (int i = 0; i < 4; i++) {
        double x = low4[i][0] + (high4[i][0] - low4[i][0]) * high + shift;
        quad[i][0] = flip ? kDesignWidth - x : x;
        quad[i][1] = low4[i][1] + (high4[i][1] - low4[i][1]) * high;
    }
    XRXHomography(quad, m);
    CGSize s = CGSizeMake(target.width, target.height);
    double foggy = 1 - _look.clarity;
    XRXWallLook k = _look;
    XRXWallUniforms u = {
        { m[0], m[1], m[2] }, { m[3], m[4], m[5] }, { m[6], m[7], m[8] },
        { s.width, s.height, kDesignWidth / s.width, flip ? -1 : 1 },
        { k.softness + foggy * 2.4, 1.9, k.drops * foggy * 2.2 },   // 没直射光时水珠比窗格清楚一点，不然就看不见了
        { 0, k.drops, _strength, 1 - .5 * foggy },
        { k.light.r, k.light.g, k.light.b }, { k.top.r, k.top.g, k.top.b }, { k.bottom.r, k.bottom.g, k.bottom.b }, { k.lamp.r, k.lamp.g, k.lamp.b },
    };
    id<MTLCommandBuffer> cb = [_queue commandBuffer];
    MTLRenderPassDescriptor *p = [MTLRenderPassDescriptor renderPassDescriptor];
    p.colorAttachments[0].texture = target;
    p.colorAttachments[0].loadAction = MTLLoadActionDontCare;
    p.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTLRenderCommandEncoder> e = [cb renderCommandEncoderWithDescriptor:p];
    [e setRenderPipelineState:_pipe];
    [e setFragmentBytes:&u length:sizeof u atIndex:0];
    [e setFragmentTexture:_mask atIndex:0];
    [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [e endEncoding];
    if (drawable) [cb presentDrawable:drawable];
    [cb commit];
    return cb;
}
@end
