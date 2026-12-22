// 雨后水珠的 Metal 画法：大珠（XRXDropSim）+ 细水珠，每颗都折射一张「壁纸 + 图标」的快照，珠子以外透明。
// 不依赖 UIKit，Mac 上也能编译，用来离线出图和 v10 对照（tools/dropsim/render.m）
#pragma once
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Metal/Metal.h>
#import "XRXDropSim.h"

NS_ASSUME_NONNULL_BEGIN

@interface XRXDropRender : NSObject
@property (nonatomic, readonly) id<MTLDevice> device;
@property (nonatomic, readonly) BOOL hasScene;
// 模拟按 1/60 秒一步走，画的时刻多半落在两步之间：这里给「离上一步过了几分之几步」（0～1），画的时候顺着速度补上
@property (nonatomic) double ahead;
@property (nonatomic, readonly) BOOL fading;   // 新旧快照正在交替
// size 是 pt，scale 是画布每 pt 几个像素。shader 传 nil 用自带的；编译不过返回 nil。编译要几十毫秒，可以放后台线程
- (nullable instancetype)initWithSize:(CGSize)size scale:(double)scale shader:(nullable NSString *)source error:(NSError **)error;
// 换折射用的快照（壁纸 + 图标，不能带水珠）。已经有一张时用 0.25 秒换过去
- (void)setScene:(CGImageRef)image;
// 重新撒细水珠
- (void)resetFine:(int)count seed:(uint32_t)seed;
// 在细水珠上擦掉一个圆，下次画时生效
- (void)eraseFineAt:(CGPoint)p radius:(double)r;
// 画一帧；drawable 不为空就顺便上屏
- (nullable id<MTLCommandBuffer>)renderSim:(const XRXSim *)sim to:(id<MTLTexture>)target present:(nullable id<MTLDrawable>)drawable;
// 水气（大雨后）：给一张壁纸，先糊好三档；之后按干的程度画，换壁纸才要重给
- (void)setWall:(CGImageRef)image;
- (void)wipeFogAt:(CGPoint)p radius:(double)r;
- (nullable id<MTLCommandBuffer>)renderFog:(double)dry to:(id<MTLTexture>)target present:(nullable id<MTLDrawable>)drawable;
@end

NS_ASSUME_NONNULL_END
