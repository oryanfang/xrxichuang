// 三步：
// 1. 细水珠图：撒一次就留着，之后只在上面擦（大珠滑过、手指擦）
// 2. 大珠图：每帧重画。红绿 = 折射方向，蓝 = 厚度，透明度是一团软边；相邻的软边叠起来超过门槛，看着就连成一颗
// 3. 合成：两张图各自按门槛切出硬边，用折射方向去快照里取景，盖上高光。先细水珠，再大珠
// 大雨后另有一层水气（renderFog），画在单独一张画布上，垫在图标下面
// 大珠的形状和取景照 Codrops RainEffect，细水珠照 raindrop-fx（MIT），贴图换成了算式
#import "XRXDropRender.h"
#import <QuartzCore/QuartzCore.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>

typedef struct { float x, y, hw, hh, depth, kind; } XRXSprite;   // pt；kind 0 大珠，1 细水珠，2 橡皮
typedef struct { float w, h, scale, mix, dry, pad[3]; } XRXFrameInfo;

static NSString *const kShader = @""
"#include <metal_stdlib>\n"
"using namespace metal;\n"
"struct Sprite { float x, y, hw, hh, depth, kind; };\n"
"struct Info { float w, h, scale, mixv, dry; float pad[3]; };\n"
"struct V { float4 pos [[position]]; float2 uv; float depth [[flat]]; };\n"
"\n"
"// ---- 可调 ----\n"
"constant float kNear = 80, kFar = 150;        // 大珠取景有多远（pt）：薄处 / 厚处\n"
"constant float kBright = 1.04;                // 大珠亮度\n"
"constant float kSpec = 0.85;                  // 大珠高光\n"
"constant float kFineReach = 0.4;              // 细水珠取景有多远（占屏幕）\n"
"constant float2 kFineEdge = float2(0.96, 0.99);\n"
"constant float kFineLight = 0.2, kFineShade = 0.8;\n"
"\n"
"vertex V spriteV(uint vid [[vertex_id]], uint iid [[instance_id]], const device Sprite *s [[buffer(0)]], constant Info &f [[buffer(1)]]) {\n"
"    float2 q = float2(vid & 1, vid >> 1) * 2 - 1;\n"
"    Sprite d = s[iid];\n"
"    float2 p = float2(d.x + q.x * d.hw, d.y + q.y * d.hh) / float2(f.w, f.h);\n"
"    V o; o.pos = float4(p.x * 2 - 1, 1 - p.y * 2, 0, 1); o.uv = q; o.depth = d.depth; return o;\n"
"}\n"
"fragment float4 bigF(V i [[stage_in]]) {\n"
"    float2 q = i.uv;\n"
"    float a = 0.96 * exp(-dot(q, q) / 0.1719) * smoothstep(-0.68, -0.45, q.y);\n"
"    float2 n = 0.627 * q - 0.149 * q * abs(q);\n"
"    n *= q.y < 0 ? saturate(1 - pow(min(1.0, -2 * q.y), 1.8)) : 1.0;   // 上沿平一些，像水往下坠\n"
"    return float4((0.5 - n) * a, i.depth * a, a);\n"
"}\n"
"fragment float4 fineF(V i [[stage_in]]) {\n"
"    float2 q = i.uv;\n"
"    float r2 = dot(q, q);\n"
"    float a = exp(-r2 * 1.1 - r2 * r2 * 9.0) * smoothstep(1.0, 0.8, sqrt(r2));\n"
"    float2 n = 0.5 * q * saturate(0.85 + 1.4 * q.y);\n"
"    return float4((0.5 + float2(n.x, -n.y)) * a, 0, a);\n"
"}\n"
"fragment float4 eraseF(V i [[stage_in]]) { return float4(0, 0, 0, 1 - smoothstep(0.8, 1.0, length(i.uv))); }\n"
"\n"
"vertex V fullV(uint vid [[vertex_id]]) {\n"
"    float2 q = float2((vid << 1) & 2, vid & 2);\n"
"    V o; o.pos = float4(q.x * 2 - 1, 1 - q.y * 2, 0, 1); o.uv = q; o.depth = 0; return o;\n"
"}\n"
"fragment float4 composeF(V i [[stage_in]], constant Info &f [[buffer(1)]], texture2d<float> big [[texture(0)]], texture2d<float> fine [[texture(1)]],\n"
"                         texture2d<float> now [[texture(2)]], texture2d<float> was [[texture(3)]]) {\n"
"    constexpr sampler near(filter::nearest), fold(filter::linear, mip_filter::linear, address::mirrored_repeat);\n"
"    float4 out = float4(0);\n"
"    float4 d = fine.sample(near, i.uv);\n"
"    float m = smoothstep(kFineEdge.x + 0.03 * f.dry, kFineEdge.y + 0.01 * f.dry, d.a) * (1 - f.dry * f.dry * f.dry);\n"
"    if (m > 0) {\n"
"        float2 c = float2(d.r - 0.5, 0.5 - d.g);\n"
"        float2 uv = i.uv - c * kFineReach;\n"
"        float3 col = mix(was.sample(fold, uv, level(0)).rgb, now.sample(fold, uv, level(0)).rgb, f.mixv);\n"
"        float lam = saturate(dot(normalize(float3(-1, -1, 2)), normalize(float3(c * 2, 1))));\n"
"        col = saturate(col + (lam - kFineShade) * kFineLight);\n"
"        out = float4(col * m, m);\n"
"    }\n"
"    float4 b = big.sample(near, i.uv);\n"
"    float a = saturate(b.a * 6 - 3);\n"
"    if (a > 0) {\n"
"        float3 k = b.rgb / b.a;\n"
"        float2 r = (k.rg - 0.5) * 2;\n"
"        float2 uv = i.uv + r * mix(kNear, kFar, k.b) / float2(f.w, f.h);\n"
"        float3 col = mix(was.sample(fold, uv, level(1)).rgb, now.sample(fold, uv, level(1)).rgb, f.mixv) * kBright;\n"
"        float3 n = normalize(float3(r * 1.4, 1)), l = normalize(float3(-0.35, -0.55, 1));\n"
"        col = saturate(col + kSpec * pow(max(reflect(-l, n).z, 0.0), 48.0));\n"
"        out = float4(col * a, a) + out * (1 - a);\n"
"    }\n"
"    return out;\n"
"}\n"
"fragment float4 wipeF(V i [[stage_in]]) { return float4(1 - smoothstep(0.75, 1.0, length(i.uv))); }\n"
"\n"
"// ---- 水气（大雨后）：糊掉的壁纸，垫在图标下面。从上往下退、整片变薄 ----\n"
"float h1(float n) { return fract(sin(fmod(n, 1024.0) * 12.9898 + 4.1) * 43758.5453); }\n"
"float n1(float x) { float i = floor(x), f = x - i; return mix(h1(i), h1(i + 1), f * f * (3 - 2 * f)); }\n"
"float n2(float x, float y) { return n1(x + n1(y * 1.7) * 37.3 + y * 13.1 + 100); }\n"
"float3 foggy(float3 c) { float g = dot(c, float3(0.2126, 0.7152, 0.0722)); return mix(saturate(mix(float3(g), c, 0.9) * 1.04), float3(0.882, 0.91, 0.949), 0.06); }\n"
"fragment float4 fogF(V i [[stage_in]], constant Info &f [[buffer(1)]], texture2d<float> mist [[texture(0)]], texture2d<float> mid [[texture(1)]],\n"
"                     texture2d<float> thick [[texture(2)]], texture2d<float> wiped [[texture(3)]]) {\n"
"    constexpr sampler s(filter::linear, address::clamp_to_edge);\n"
"    float p = f.dry, x = i.uv.x * f.w, y = i.uv.y * f.h;\n"
"    float line = f.h * 0.3 + p * p * f.h, thin = pow(1 - p, 1.3);\n"
"    float yc = line - (x - f.w / 2) * 0.12 + (n2(x * 0.004 + 5, 3) - 0.5) * 40 + (n2(x * 0.02 + 11, y * 0.01) - 0.5) * 50;\n"
"    float v = smoothstep(0.0, 1.0, (y - yc + 70) / 220);\n"
"    float mv = saturate((y - (line - f.h * 0.35 * (1 - p)) + (n2(x * 0.015 + 2, y * 0.012) - 0.5) * 80) / 160) * thin;\n"
"    float keep = 1 - wiped.sample(s, i.uv).a;\n"
"    float a1 = max(mv, saturate(v * 2) * thin) * keep, a2 = saturate(v * 2) * thin * keep, a3 = saturate(v * 2 - 1) * thin * keep;\n"
"    float4 o = float4(foggy(mist.sample(s, i.uv).rgb) * a1, a1);\n"
"    o = float4(foggy(mid.sample(s, i.uv).rgb) * a2, a2) + o * (1 - a2);\n"
"    return float4(foggy(thick.sample(s, i.uv).rgb) * a3, a3) + o * (1 - a3);\n"
"}\n";

static void XRXSprites(id<MTLRenderCommandEncoder> e, id<MTLDevice> device, id<MTLRenderPipelineState> pipe, NSData *sprites) {
    if (!sprites.length) return;
    [e setRenderPipelineState:pipe];
    [e setVertexBuffer:[device newBufferWithBytes:sprites.bytes length:sprites.length options:0] offset:0 atIndex:0];
    [e drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4 instanceCount:sprites.length / sizeof(XRXSprite)];
}

@implementation XRXDropRender {
    id<MTLCommandQueue> _queue;
    id<MTLRenderPipelineState> _big, _fine, _erase, _compose, _wipe, _fog;
    id<MTLTexture> _bigMap, _fineMap, _now, _was, _wipeMap, _blur[3];
    BOOL _wipeFresh;
    NSMutableData *_wipes;
    NSMutableData *_erasers, *_fineSprites;
    CGSize _size;
    double _scale;
    CFTimeInterval _swapped;
}

- (id<MTLRenderPipelineState>)pipe:(id<MTLLibrary>)lib v:(NSString *)v f:(NSString *)f blend:(int)blend error:(NSError **)error {
    MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new];
    d.vertexFunction = [lib newFunctionWithName:v];
    d.fragmentFunction = [lib newFunctionWithName:f];
    if (!d.vertexFunction || !d.fragmentFunction) return nil;
    MTLRenderPipelineColorAttachmentDescriptor *c = d.colorAttachments[0];
    c.pixelFormat = blend ? MTLPixelFormatRGBA8Unorm : MTLPixelFormatBGRA8Unorm;
    if (blend) {
        c.blendingEnabled = YES;
        c.sourceAlphaBlendFactor = MTLBlendFactorOne;
        c.destinationAlphaBlendFactor = c.destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        c.sourceRGBBlendFactor = MTLBlendFactorOne;
        if (blend == 2) {   // 细水珠互相「排除」着叠，挤在一起的地方方向乱掉，形状才不规则
            c.sourceRGBBlendFactor = MTLBlendFactorOneMinusDestinationColor;
            c.destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceColor;
        } else if (blend == 3) {
            c.sourceRGBBlendFactor = c.sourceAlphaBlendFactor = MTLBlendFactorZero;
        }
    }
    return [_device newRenderPipelineStateWithDescriptor:d error:error];
}

- (id<MTLTexture>)mapWidth:(int)w height:(int)h {
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:w height:h mipmapped:NO];
    d.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    d.storageMode = MTLStorageModePrivate;
    return [_device newTextureWithDescriptor:d];
}

- (instancetype)initWithSize:(CGSize)size scale:(double)scale shader:(NSString *)source error:(NSError **)error {
    if (!(self = [super init])) return nil;
    _device = MTLCreateSystemDefaultDevice();
    _queue = [_device newCommandQueue];
    _size = size;
    _scale = scale;
    id<MTLLibrary> lib = [_device newLibraryWithSource:source ?: kShader options:nil error:error];
    if (!lib) return nil;
    _big = [self pipe:lib v:@"spriteV" f:@"bigF" blend:1 error:error];
    _fine = [self pipe:lib v:@"spriteV" f:@"fineF" blend:2 error:error];
    _erase = [self pipe:lib v:@"spriteV" f:@"eraseF" blend:3 error:error];
    _compose = [self pipe:lib v:@"fullV" f:@"composeF" blend:0 error:error];
    _wipe = [self pipe:lib v:@"spriteV" f:@"wipeF" blend:1 error:error];
    _fog = [self pipe:lib v:@"fullV" f:@"fogF" blend:0 error:error];
    int w = (int)round(size.width * scale), h = (int)round(size.height * scale);
    _bigMap = [self mapWidth:w height:h];
    _fineMap = [self mapWidth:w height:h];
    if (!_big || !_fine || !_erase || !_compose || !_wipe || !_fog || !_bigMap || !_fineMap) return nil;
    _erasers = [NSMutableData data];
    _wipes = [NSMutableData data];
    return self;
}

- (BOOL)hasScene { return _now != nil; }
- (BOOL)fading { return CACurrentMediaTime() - _swapped < 0.3; }

- (id<MTLTexture>)textureFrom:(CGImageRef)image {
    size_t w = CGImageGetWidth(image), h = CGImageGetHeight(image);
    NSMutableData *px = [NSMutableData dataWithLength:w * h * 4];
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef c = CGBitmapContextCreate(px.mutableBytes, w, h, 8, w * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextDrawImage(c, CGRectMake(0, 0, w, h), image);
    CGContextRelease(c);
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:w height:h mipmapped:YES];
    d.usage = MTLTextureUsageShaderRead;
    id<MTLTexture> t = [_device newTextureWithDescriptor:d];
    [t replaceRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:0 withBytes:px.bytes bytesPerRow:w * 4];
    id<MTLCommandBuffer> cb = [_queue commandBuffer];
    id<MTLBlitCommandEncoder> b = [cb blitCommandEncoder];
    [b generateMipmapsForTexture:t];
    [b endEncoding];
    [cb commit];
    return t;
}

- (void)setWall:(CGImageRef)image {
    id<MTLTexture> t = [self textureFrom:image];
    const float radius[3] = { 3, 6.5, 10 };   // pt；水气 / 半糊 / 糊
    id<MTLCommandBuffer> cb = [_queue commandBuffer];
    for (int i = 0; i < 3; i++) {
        MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:t.width height:t.height mipmapped:NO];
        d.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
        d.storageMode = MTLStorageModePrivate;
        _blur[i] = [_device newTextureWithDescriptor:d];
        MPSImageGaussianBlur *g = [[MPSImageGaussianBlur alloc] initWithDevice:_device sigma:radius[i] * t.width / _size.width];
        g.edgeMode = MPSImageEdgeModeClamp;
        [g encodeToCommandBuffer:cb sourceTexture:t destinationTexture:_blur[i]];
    }
    [cb commit];
    if (!_wipeMap) {
        _wipeMap = [self mapWidth:(int)(_size.width / 2) height:(int)(_size.height / 2)];
        _wipeFresh = YES;
    }
}

- (void)wipeFogAt:(CGPoint)p radius:(double)r {
    XRXSprite s = { p.x, p.y, r, r, 0, 2 };
    [_wipes appendBytes:&s length:sizeof s];
}

- (id<MTLCommandBuffer>)renderFog:(double)dry to:(id<MTLTexture>)target present:(id<MTLDrawable>)drawable {
    if (!_blur[0]) return nil;
    XRXFrameInfo info = { _size.width, _size.height, _scale, 1, dry };
    id<MTLCommandBuffer> cb = [_queue commandBuffer];
    id<MTLRenderCommandEncoder> e;
    if (_wipeFresh || _wipes.length) {
        e = [self pass:cb to:_wipeMap load:_wipeFresh ? MTLLoadActionClear : MTLLoadActionLoad info:&info];
        XRXSprites(e, _device, _wipe, _wipes);
        [e endEncoding];
        _wipeFresh = NO;
        _wipes.length = 0;
    }
    e = [self pass:cb to:target load:MTLLoadActionClear info:&info];
    [e setRenderPipelineState:_fog];
    for (int i = 0; i < 3; i++) [e setFragmentTexture:_blur[i] atIndex:i];
    [e setFragmentTexture:_wipeMap atIndex:3];
    [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [e endEncoding];
    if (drawable) [cb presentDrawable:drawable];
    [cb commit];
    return cb;
}

- (void)setScene:(CGImageRef)image {
    id<MTLTexture> t = [self textureFrom:image];
    _was = _now ?: t;
    if (_now) _swapped = CACurrentMediaTime();
    _now = t;
}

- (void)resetFine:(int)count seed:(uint32_t)seed {
    _fineSprites = [NSMutableData dataWithLength:MAX(1, count) * sizeof(XRXSprite)];
    XRXSprite *s = _fineSprites.mutableBytes;
    __block uint64_t g = seed * 0x9E3779B97F4A7C15ULL + 99;
    double (^rnd)(void) = ^{ g ^= g >> 12; g ^= g << 25; g ^= g >> 27; return (double)((g * 2685821657736338717ULL) >> 11) / 9007199254740992.0; };
    for (int i = 0; i < count; i++) {
        float half = (6 + 9 * rnd()) / 2;   // 看得见的部分约是它的 1/3
        s[i] = (XRXSprite){ rnd() * _size.width, rnd() * _size.height, half, half, 0, 1 };
    }
    if (count <= 0) s[0] = (XRXSprite){ -100, -100, 1, 1, 0, 1 };
    _erasers.length = 0;
}

- (void)eraseFineAt:(CGPoint)p radius:(double)r {
    XRXSprite s = { p.x, p.y, r, r, 0, 2 };
    [_erasers appendBytes:&s length:sizeof s];
}

- (id<MTLRenderCommandEncoder>)pass:(id<MTLCommandBuffer>)cb to:(id<MTLTexture>)t load:(MTLLoadAction)load info:(const XRXFrameInfo *)info {
    MTLRenderPassDescriptor *p = [MTLRenderPassDescriptor renderPassDescriptor];
    p.colorAttachments[0].texture = t;
    p.colorAttachments[0].loadAction = load;
    p.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0);   // 默认的 alpha 是 1
    p.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTLRenderCommandEncoder> e = [cb renderCommandEncoderWithDescriptor:p];
    [e setVertexBytes:info length:sizeof *info atIndex:1];
    [e setFragmentBytes:info length:sizeof *info atIndex:1];
    return e;
}

- (id<MTLCommandBuffer>)renderSim:(const XRXSim *)sim to:(id<MTLTexture>)target present:(id<MTLDrawable>)drawable {
    if (!_now) return nil;
    id<MTLCommandBuffer> cb = [_queue commandBuffer];
    double k = fmin(1, (CACurrentMediaTime() - _swapped) / 0.25);
    XRXFrameInfo info = { _size.width, _size.height, _scale, k * k * (3 - 2 * k), XRXSimDryness(sim) };
    if (_fineSprites || _erasers.length) {
        id<MTLRenderCommandEncoder> e = [self pass:cb to:_fineMap load:_fineSprites ? MTLLoadActionClear : MTLLoadActionLoad info:&info];
        XRXSprites(e, _device, _fine, _fineSprites);
        XRXSprites(e, _device, _erase, _erasers);
        [e endEncoding];
        _fineSprites = nil;
        _erasers.length = 0;
    }
    NSMutableData *big = [NSMutableData dataWithCapacity:sim->n * sizeof(XRXSprite)];
    for (int i = 0; i < sim->n; i++) {
        const XRXSimDrop *d = &sim->drops[i];
        double depth = fmax(0, fmin(1, (d->r - sim->o.minR) / (sim->o.maxR - sim->o.minR) * 0.9)) / ((d->spreadX + d->spreadY) * 0.5 + 1);
        double go = _ahead * sim->o.speed;
        XRXSprite s = { d->x + d->momentumX * go, d->y + d->momentum * go, d->r * (d->spreadX + 1), d->r * 1.5 * (d->spreadY + 1), depth, 0 };
        [big appendBytes:&s length:sizeof s];
    }
    id<MTLRenderCommandEncoder> e = [self pass:cb to:_bigMap load:MTLLoadActionClear info:&info];
    XRXSprites(e, _device, _big, big);
    [e endEncoding];
    e = [self pass:cb to:target load:MTLLoadActionClear info:&info];
    [e setRenderPipelineState:_compose];
    [e setFragmentTexture:_bigMap atIndex:0];
    [e setFragmentTexture:_fineMap atIndex:1];
    [e setFragmentTexture:_now atIndex:2];
    [e setFragmentTexture:_was atIndex:3];
    [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [e endEncoding];
    if (drawable) [cb presentDrawable:drawable];
    [cb commit];
    return cb;
}
@end
