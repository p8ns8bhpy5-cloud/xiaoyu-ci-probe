#pragma once

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class AxsXiaoyuIslandView;

/// 岛承载控制器（对应样本 DSIslandRootViewController）：透明、可在锁屏显示、支持横屏。
@interface AxsXiaoyuRootViewController : UIViewController

- (instancetype)initWithIsland:(AxsXiaoyuIslandView *)island;

@end

NS_ASSUME_NONNULL_END
