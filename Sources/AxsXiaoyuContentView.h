#pragma once

#import <UIKit/UIKit.h>
#import "AxsXiaoyuActivity.h"

NS_ASSUME_NONNULL_BEGIN

@class AxsXiaoyuContentView;

// 内容视图基类（对应样本 DSContentView）：紧凑态由基类统一渲染
// （图标 / 自绘字形 + 文本 + 电平填充 + 走马灯），展开态由子类按活动类型绘制。
@interface AxsXiaoyuContentView : UIView

@property (nonatomic, strong, nullable) AxsXiaoyuActivity *activity;
@property (nonatomic, assign) BOOL expanded;
@property (nonatomic, copy, nullable) void (^tapHandler)(CGPoint point);
@property (nonatomic, copy, nullable) void (^actionRequest)(NSString *action);

- (void)configureWithActivity:(AxsXiaoyuActivity *)activity;
- (void)setExpanded:(BOOL)expanded;
// 展开态高度（默认 118）。
- (CGFloat)expandedHeight;
// 点击命中：紧凑态点击默认 = 展开。
- (void)handleTapAtPoint:(CGPoint)point;

// 展开态重绘（子类可覆写后再调 super）。
- (void)renderExpanded;
// 子类自带完整展开布局（如音乐大封面）时返回 YES，基类不再显示通用展开栈。
- (BOOL)usesCustomExpandedLayout;
- (void)xy_setBaseCompactHidden:(BOOL)hidden;

// 字体（面板 fontStyle / shrinkText）。
+ (UIFont *)xy_fontWithSize:(CGFloat)size weight:(UIFontWeight)weight;
+ (BOOL)xy_shrinkText;
+ (UIColor *)xy_textColorForActivity:(AxsXiaoyuActivity *)activity;

@end

NS_ASSUME_NONNULL_END
