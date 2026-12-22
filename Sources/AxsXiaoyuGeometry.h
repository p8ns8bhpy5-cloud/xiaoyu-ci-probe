#pragma once

#import <UIKit/UIKit.h>
#import <CoreGraphics/CoreGraphics.h>

// 岛布局结构（逐字段对应样本 DSGeometry 的 layout 结构体）。
//   [0] screenWidth  [8] notchWidth  [16] notchHeight  [24] compactStyle
//   [32] sideWidth   [40] chinHeight [48] expandedMargin [56] notchRadius [64] landscape
typedef struct {
    CGFloat screenWidth;
    CGFloat notchWidth;
    CGFloat notchHeight;
    NSInteger compactStyle;     // 0 Drop Down / 1 Sides / 2 Auto
    CGFloat sideWidth;
    CGFloat chinHeight;
    CGFloat expandedMargin;
    CGFloat notchRadius;
    BOOL landscape;
} AxsXiaoyuLayout;

typedef struct {
    CGFloat width;
    CGFloat height;
} AxsXiaoyuSize;

#ifdef __cplusplus
extern "C" {
#endif

// 按偏好与屏幕构造布局（样本 layoutWithWidthOffset:heightOffset:compactStyle:sideWidthBussin:）。
AxsXiaoyuLayout AxsXiaoyuLayoutMake(CGFloat widthOffset, CGFloat heightOffset, NSInteger compactStyle, CGFloat sideWidth);

// 紧凑体尺寸：Drop Down = 刘海宽 × (刘海高 + 下巴高)；Sides = (刘海宽 + 2×侧宽) × 刘海高。
AxsXiaoyuSize AxsXiaoyuCompactBodySize(AxsXiaoyuLayout layout);

// Sides 样式单侧宽度（虚拟刘海下限制不越过屏幕）。
CGFloat AxsXiaoyuCompactSideWidth(AxsXiaoyuLayout layout);

// 紧凑体圆角：Drop Down = max(半高, 20)；Sides = min(半高, 刘海圆角 + 侧宽)。
CGFloat AxsXiaoyuCompactCornerRadius(AxsXiaoyuLayout layout);
// 圆润度系数 0..1 与展开态圆角（同样随圆润度变化）。
CGFloat AxsXiaoyuRoundnessFactor(AxsXiaoyuLayout layout);
CGFloat AxsXiaoyuExpandedCornerRadius(AxsXiaoyuLayout layout, CGFloat height);

// 展开卡宽度 = 屏宽 - 2 × expandedMargin（最小 20；iPad 上限 420）。
CGFloat AxsXiaoyuExpandedWidth(AxsXiaoyuLayout layout);
CGFloat AxsXiaoyuExpandedMinX(AxsXiaoyuLayout layout);

// 刘海矩形（竖屏坐标系，以屏幕左上为原点）。
CGRect AxsXiaoyuNotchRect(AxsXiaoyuLayout layout);

// 设备是否为 iPad 型号。
BOOL AxsXiaoyuIsPad(void);

// 紧凑体在屏幕中的位置（竖屏）。
CGRect AxsXiaoyuCompactBodyRect(AxsXiaoyuLayout layout, BOOL trailing);

#ifdef __cplusplus
}
#endif
