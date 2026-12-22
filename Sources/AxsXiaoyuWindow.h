#pragma once

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class AxsXiaoyuIslandView;

// 透明穿透浮层窗（对应样本 DSIslandWindow）：不抢键盘焦点，命中交由岛视图判定，其余穿透。
@interface AxsXiaoyuWindow : UIWindow

+ (nullable UIWindowScene *)axs_xiaoyu_pickScene;
+ (nullable UIWindow *)axs_xiaoyu_lockScreenWindow;
- (void)axs_xiaoyu_attachToSceneOfWindow:(nullable UIWindow *)target;
@property (nonatomic, strong, nullable) AxsXiaoyuIslandView *island;
@property (nonatomic, copy, nullable) void (^outsideTouchHandler)(void);

@end

NS_ASSUME_NONNULL_END
