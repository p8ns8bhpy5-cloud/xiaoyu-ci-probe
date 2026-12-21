#pragma once

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 胶囊本体：贴刘海下方的圆角胶囊，内部承载当前内容视图。
@interface AxsXiaoyuView : UIView

/// 内容视图容器（内容视图加在该容器内）。
@property (nonatomic, strong, readonly) UIView *contentContainer;

/// 顶部避让高度：岛拉高时，内容在“去除刘海段高度”后的剩余区域内居中。
- (void)setContentTopInset:(CGFloat)inset;

/// 根据当前活动刷新胶囊布局与内容（控制器在 render 后调用）。
- (void)refreshLayout;

/// 背景显隐：关闭时背景透明，仅显示内容。
- (void)setBackgroundVisible:(BOOL)visible;

@end

NS_ASSUME_NONNULL_END
