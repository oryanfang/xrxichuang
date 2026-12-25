// 雨后水珠（桌面）：一层透明的 Metal 画布盖在图标上，每颗水珠折射「壁纸 + 图标」的快照。
// 模拟在 XRXDropSim，画法在 XRXDropRender，这里管什么时候取快照、什么时候画、手指擦。
// 对外是一张函数表，调试版可以从另编的 dylib 里拿一张新的换上（make drops-hot），不用注销
#pragma once
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef struct {
    // 在 home 上铺第 tier 档（1 小雨后、2 中雨后、3 大雨后）；已经铺着同一档就只是显示出来。content 是图标层。画不了返回 NO
    BOOL (*show)(UIView *home, UIView *content, int tier);
    // 看不见时藏起来，不画也不算；回来时把这段时间的变干补上
    void (*hide)(void);
    // 翻页中 YES，停下 NO。水珠里的图标跟着手翻；没取过的页停稳后取快照，淡入
    void (*scrolling)(BOOL on);
    // 手指擦：phase 0 按下、1 移动、2 抬起或取消；point 是 home 坐标
    void (*wipe)(CGPoint point, int phase);
    void (*remove)(void);
    BOOL (*showing)(void);
    // 下一次 show 新铺时从雨停后第几秒开始（默认 0）；放在表的最后，老的调试包载入新引擎也对得上
    void (*startAt)(double elapsed);
} XRXDropEngine;

const XRXDropEngine *XRXDropEngineGet(void);

NS_ASSUME_NONNULL_END
