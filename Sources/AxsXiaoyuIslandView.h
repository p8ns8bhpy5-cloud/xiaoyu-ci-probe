#pragma once

#import <UIKit/UIKit.h>
#import "AxsXiaoyuGeometry.h"

NS_ASSUME_NONNULL_BEGIN

@class AxsXiaoyuIslandView;

@protocol AxsXiaoyuIslandViewDelegate <NSObject>
@optional
- (void)islandViewDidTap:(AxsXiaoyuIslandView *)view atPoint:(CGPoint)point;
- (void)islandViewDidLongPress:(AxsXiaoyuIslandView *)view;
- (void)islandViewDidSwipeUp:(AxsXiaoyuIslandView *)view;
- (void)islandViewDidSwipeHorizontally:(AxsXiaoyuIslandView *)view direction:(NSInteger)direction; // -1 左 / +1 右
- (void)islandViewDidTapBubble:(AxsXiaoyuIslandView *)view index:(NSUInteger)index;
- (void)islandViewDidTapNotch:(AxsXiaoyuIslandView *)view;
- (void)islandViewDidHoldNotch:(AxsXiaoyuIslandView *)view;
- (void)islandViewDidScrub:(AxsXiaoyuIslandView *)view progress:(CGFloat)progress;
- (void)islandViewDidStretch:(AxsXiaoyuIslandView *)view offset:(CGFloat)offset;
- (void)islandViewDidEndStretch:(AxsXiaoyuIslandView *)view;
- (void)islandViewDidTapOutside:(AxsXiaoyuIslandView *)view;
@end

// 岛本体（对应样本 DSIslandView + DSIslandBody + DSBubbleView + DSEarView）：
// 全屏透明承载视图，内部黑色 body 胶囊、内容宿主、边缘高光、翻页气泡与刘海点击/长按区域。
@interface AxsXiaoyuIslandView : UIView <UIGestureRecognizerDelegate>

@property (nonatomic, weak, nullable) id<AxsXiaoyuIslandViewDelegate> delegate;
@property (nonatomic, assign) AxsXiaoyuLayout layout;
@property (nonatomic, assign) BOOL expanded;
@property (nonatomic, readonly) UIView *contentHost;
@property (nonatomic, readonly) CGRect bodyRect;

// 弹簧参数（面板 bounciness / animationSpeed）。
@property (nonatomic, assign) CGFloat bounciness;
@property (nonatomic, assign) CGFloat animationSpeed;

- (void)setBodySize:(CGSize)size radius:(CGFloat)radius animated:(BOOL)animated completion:(nullable void (^)(BOOL))completion;
- (void)setBodyVisible:(BOOL)visible;
// 刘海屏专用：不做“缩成刘海胶囊”的中间态，直接从屏幕顶端/刘海后方弹簧落下、直接上滑回缩出去。
- (void)setBodyDropInSize:(CGSize)size radius:(CGFloat)radius completion:(nullable void (^)(BOOL))completion;
- (void)retractBodyUpAnimated:(BOOL)animated completion:(nullable void (^)(void))completion;
- (void)resetBodyTransform;
- (void)setBodyAlpha:(CGFloat)alpha;
- (void)setContentTopInset:(CGFloat)inset;
- (void)setContentSideInset:(CGFloat)leading trailing:(CGFloat)trailing;
- (void)presentContentView:(nullable UIView *)contentView;
- (void)setBubbleGlyphs:(NSArray<UIImage *> *)glyphs current:(NSUInteger)index tints:(NSArray<UIColor *> *)tints;
- (void)setBubbleVisible:(BOOL)visible;
- (void)setEdgeColor:(nullable UIColor *)color alpha:(CGFloat)alpha;
- (void)setBodyBackgroundHidden:(BOOL)hidden;
- (void)setShowsIdleNotch:(BOOL)shows;
- (void)flashCalibrationWithDuration:(NSTimeInterval)duration;
- (void)shake;
- (void)setNotchTapEnabled:(BOOL)enabled holdEnabled:(BOOL)hold;
- (void)setStretchOffset:(CGFloat)offset;
- (void)releaseStretch;

+ (UIFont *)fontWithStyle:(NSInteger)style size:(CGFloat)size weight:(UIFontWeight)weight;

@end

NS_ASSUME_NONNULL_END
