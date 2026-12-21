#pragma once

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class AxsXiaoyuView;

/// 窗口根控制器：持有胶囊视图，背景透明。
@interface AxsXiaoyuRootViewController : UIViewController

- (instancetype)initWithIsland:(AxsXiaoyuView *)island;

@end

NS_ASSUME_NONNULL_END
