#pragma once

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class AxsXiaoyuActivity;

/// 紧凑胶囊内容：自绘图标 + 短文本 / 标题 / 副标题。
@interface AxsXiaoyuCompactContentView : UIView

- (void)configureWithActivity:(AxsXiaoyuActivity *)activity;

@end

NS_ASSUME_NONNULL_END
