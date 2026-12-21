#pragma once

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class AxsXiaoyuView;

/// 透明穿透浮层窗：不抢键盘/焦点，hitTest 只在胶囊/卡片区域命中，其余穿透到下层。
@interface AxsXiaoyuWindow : UIWindow

+ (nullable UIWindowScene *)axs_xiaoyu_pickScene;
/// 胶囊本体视图（命中判定依据）。
@property (nonatomic, strong, nullable) AxsXiaoyuView *island;

/// 点在胶囊/卡片之外的回调（用于收起展开态）。
@property (nonatomic, copy, nullable) void (^outsideTouchHandler)(void);

@end

NS_ASSUME_NONNULL_END
