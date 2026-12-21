#pragma once

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class AxsXiaoyuActivity;

/// 音乐紧凑内容：封面缩略图 + 歌名（两行自适应字号，不滚动），不显示艺术家副标题。
@interface AxsXiaoyuMediaContentView : UIView

- (void)configureWithActivity:(AxsXiaoyuActivity *)activity;

/// 仅刷新电平条，不重建封面/歌名，降低高频刷新开销。
- (void)axs_updateLevels:(NSArray<NSNumber *> *)levels;

@end

NS_ASSUME_NONNULL_END
