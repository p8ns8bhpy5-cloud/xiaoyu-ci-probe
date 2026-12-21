#import "AxsXiaoyuView.h"
#import "AxsXiaoyuConfig.h"
#import <math.h>

@interface AxsXiaoyuView ()
@property (nonatomic, strong) UIView *contentContainer;
@property (nonatomic, strong) NSLayoutConstraint *contentTopConstraint;
@end

@implementation AxsXiaoyuView {
    BOOL _backgroundVisible;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor blackColor];
        self.clipsToBounds = YES;
        self.userInteractionEnabled = YES;

        _contentContainer = [[UIView alloc] init];
        _contentContainer.translatesAutoresizingMaskIntoConstraints = NO;
        _contentContainer.clipsToBounds = YES;
        [self addSubview:_contentContainer];

        self.contentTopConstraint = [_contentContainer.topAnchor constraintEqualToAnchor:self.topAnchor constant:0.0];
        [NSLayoutConstraint activateConstraints:@[
            self.contentTopConstraint,
            [_contentContainer.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
            [_contentContainer.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
            [_contentContainer.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        ]];
    }
    return self;
}

- (void)setContentTopInset:(CGFloat)inset {
    inset = MAX(0.0, inset);
    if (fabs(self.contentTopConstraint.constant - inset) > 0.01) {
        self.contentTopConstraint.constant = inset;
        [self setNeedsLayout];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self applyCornerMask];
}

/// 分角圆角：顶部两角保持直角（不画顶部弧），底部两角走大胶囊圆角。
/// mask 只画底部圆角单路径；appendPath 是并集，不能用顶部直角矩形段去覆盖底部圆角。
- (void)applyCornerMask {
    CGRect bounds = self.bounds;
    if (bounds.size.width <= 0 || bounds.size.height <= 0) {
        self.layer.mask = nil;
        self.layer.cornerRadius = 0.0;
        return;
    }
    CGFloat configured = [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_doubleForKey:@"bottomCornerRadius" defaultValue:22.0];
    CGFloat bottomR = MIN(bounds.size.height / 2.0, MAX(14.0, configured));

    UIRectCorner bottomCorners = UIRectCornerBottomLeft | UIRectCornerBottomRight;
    UIBezierPath *bottomPath = [UIBezierPath bezierPathWithRoundedRect:bounds
                                                      byRoundingCorners:bottomCorners
                                                            cornerRadii:CGSizeMake(bottomR, bottomR)];

    CAShapeLayer *mask = [CAShapeLayer layer];
    mask.path = bottomPath.CGPath;
    self.layer.cornerRadius = 0.0;
    self.layer.mask = mask;
}

/// 背景显隐：关闭时背景透明，仅显示内容；圆角随高度自适应。
- (void)setBackgroundVisible:(BOOL)visible {
    _backgroundVisible = visible;
    self.backgroundColor = visible ? [UIColor blackColor] : [UIColor clearColor];
}

- (void)refreshLayout {
    [self setNeedsLayout];
    [self layoutIfNeeded];
}

/// 岛内触摸统一归岛视图：命中边界内返回 self，不把触摸漏给下层通知中心手势。
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (!self.userInteractionEnabled || self.hidden || self.alpha <= 0.01) return nil;
    if (CGRectContainsPoint(self.bounds, point)) return self;
    return nil;
}

@end
