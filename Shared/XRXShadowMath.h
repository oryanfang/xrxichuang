// 把天上的光源（太阳 / 月亮）换算成桌面上图标影子的偏移。纯 C，有单测。
//
// 约定：屏幕是一扇朝南的窗（南半球朝北，即永远朝向正午太阳那一侧），
// 人在屋里往外看：窗的右手方向 = 屏幕右，天顶 = 屏幕上。
// 图标像浮在玻璃前的一块板，光从窗外照进来，影子落在它背后的「墙」上。
#pragma once
#include "XRXSunMoon.h"

typedef struct {
    double dx;       // 影子偏移，以「图标离墙的高度」为单位；屏幕向右为正
    double dy;       // 屏幕向下为正（UIKit 坐标）
    double strength; // 0～1：光源低于地平线、转到窗背面、贴着窗面掠过时平滑减弱到 0
} XRXShadow;

// maxLength：偏移长度上限（同单位），太阳很低时影子别拖满屏
XRXShadow XRXShadowForLight(XRXSkyPosition light, double latitude, double maxLength);

// 换算成屏幕上真正画的影子：偏移以图标边长为单位。
//
// 晴天：按窗的几何算出来的偏移常常只有 1～3 pt（太阳在正前方时影子落在图标正后面），看不出来。
// 所以只取方向，长度从 [XRX_SHADOW_MIN_LENGTH, XRX_SHADOW_MAX_LENGTH] 里按几何长度单调映射：
// 正午也有一道看得出方向的短影，早晚斜照时拉长。
// 阴天：光是漫射的，影子没有左右方向；光整体从天空上方来，所以是图标正下方稍微下沉的一团软影
// （偏移 0 时暗晕几乎全被图标盖住，真机上看不出来）。亮不亮只看天亮没亮，不看太阳在窗哪一侧。
// direction：1 = 晴（全有方向），0 = 阴（没方向），中间值按比例混合（局部多云）。
#define XRX_SHADOW_MIN_LENGTH 0.08
#define XRX_SHADOW_MAX_LENGTH 0.22
#define XRX_SHADOW_DIFFUSE_DROP 0.04

typedef struct {
    double dx;        // 以图标边长为单位，屏幕向右为正
    double dy;        // 屏幕向下为正
    double strength;  // 0～1，乘到浓淡上
} XRXShadowLook;

XRXShadowLook XRXShadowLookFor(XRXShadow geometric, double maxLength, double sunAltitude, double direction);

// 屏幕上真正画的一叠影子 + 迎光亮边（以图标边长为单位）。
//
// 晴和阴要像两种不同的光，而不是同一团影子浓一点淡一点：
// - 晴：直射光有半影。三层叠起来：贴着图标的一层近、窄、实，往外一层比一层远、糊、淡，
//   方向和长度沿用 XRXShadowLookFor 的晴天结果（各层按它的长度成比例）。迎光一侧加一道暖色细亮边。
// - 多云（haze = 1）：太阳隔着薄云，影子还朝同一个方向，但每层更糊、更宽，贴边那层不再实；
//   亮边变成很淡的冷白。haze 只改直射光那一半的样子。
// - 阴：没有直射光，只剩图标和墙之间那一圈窄暗边（接触阴影）：几乎不偏、不外扩，也没有亮边。
// direction、haze 都线性混合（天况过渡），每层的偏移、半径、浓淡都跟着混。
#define XRX_SHADOW_LAYERS 3

typedef struct {
    double dx, dy;    // 偏移，以图标边长为单位
    double radius;    // 模糊半径（CALayer.shadowRadius），以图标边长为单位
    double opacity;   // 0～1
} XRXShadowLayerSpec;

typedef struct {
    XRXShadowLayerSpec layers[XRX_SHADOW_LAYERS];
    double rimX, rimY;  // 指向光源一侧的单位向量（屏幕坐标，向下为正）
    double rimOpacity;  // 0～1
    double rimWarmth;   // 1 = 暖金（晴天阳光），0 = 冷白（多云），−1 = 淡蓝（月光）
    double rimSharpness;  // 亮边沿图标一圈怎么分布：亮度 = max(0, 边的朝向·光的方向)^rimSharpness。1 = 朗伯余弦（日光），越大越只亮正对光的那一段
    double rimWidth;    // 亮边宽度的倍数（× kXRXRimWidth）
} XRXShadowStack;

XRXShadowStack XRXShadowStackFor(XRXShadow geometric, double maxLength, double sunAltitude, double direction, double haze);

// 白天跟太阳、夜里跟月亮的一叠影子。
//
// 月光就是一束很弱的直射光：画法和晴天一样（分层影子 + 亮边），只是亮边是冷白，整体按月相和
// XRX_MOON_INTENSITY 变淡；新月前后几乎没有，满月最明显。云挡住月亮时（direction → 0）月光跟着没了，
// 夜里没有漫射光可言，所以阴天夜里什么都不画；薄云（haze）同样让月影化开。
// 日落前后：太阳高度从 0° 降到 −6°（民用晨昏蒙影）的这段里，从日光的样子慢慢换成月光的样子。
// 从上面来的光按多大比例算进窗（见 XRXShadowForLight）；光源在头顶时影子长 1/XRX_SKYLIGHT
#define XRX_SKYLIGHT 0.6
#define XRX_MOON_INTENSITY 0.55
// 月光的亮边和日光同一套物理：朗伯余弦（集中程度 1）+ 越贴墙越亮（XRXShadowStackFor 里的 XRXRimGrazing，
// 月光也走它）。只是更冷、更淡（XRX_MOON_INTENSITY × 月相）；宽度先沿用原来的 0.6，等真机截图再挑
#define XRX_MOON_RIM_SHARPNESS 1.0
#define XRX_MOON_RIM_WIDTH 0.6
// 日光的亮边按朗伯余弦：正对光的那条边整条均匀亮，和光平行的边不亮，圆角处过渡；
// 宽度和亮度是对着真机一档档挑出来的（细到 0.5 倍、亮度不加）
#define XRX_SUN_RIM_SHARPNESS 1.0
#define XRX_SUN_RIM_WIDTH 0.5
// 光越贴着墙扫过来（影子越长），边越亮；光直直照进墙里时边几乎不亮。留一个底，免得中午完全没有
#define XRX_RIM_GRAZE_FLOOR 0.35

// 亮边上一点的亮度（0～1）：(nx, ny) 是这一点朝外的方向，(lx, ly) 是指向光的方向，都是屏幕坐标的单位向量
double XRXRimLight(double nx, double ny, double lx, double ly, double sharpness);
// 光有多「贴墙」（0～1）：影子偏移长 len 时为 len / √(1 + len²)
double XRXRimGrazing(XRXShadow geometric);

typedef struct {
    XRXShadow sun;          // XRXShadowForLight 算出的几何影子
    double sunAltitude;     // 弧度
    XRXShadow moon;
    double moonAltitude;
    double moonFraction;    // 月亮被照亮的比例，0 = 新月，1 = 满月
} XRXSky;

XRXShadowStack XRXSkyStackFor(XRXSky sky, double maxLength, double direction, double haze);
// 夜里的程度：0 = 白天，1 = 太阳在 −6° 以下
double XRXNightness(double sunAltitude);
