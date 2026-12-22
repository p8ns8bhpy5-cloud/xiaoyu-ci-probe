#import "AxsXiaoyuIslandView.h"
#import "AxsXiaoyuConfig.h"
#import <QuartzCore/QuartzCore.h>

@interface AxsXiaoyuIslandView ()
@property (nonatomic, strong) UIView *body;
@property (nonatomic, strong) CAShapeLayer *bodyMask;
@property (nonatomic, strong) CAShapeLayer *edgeLayer;
@property (nonatomic, strong) UIView *contentHost;
@property (nonatomic, strong) UIView *contentWrapper;
@property (nonatomic, strong) NSLayoutConstraint *contentTop;
@property (nonatomic, strong) NSLayoutConstraint *contentLeading;
@property (nonatomic, strong) NSLayoutConstraint *contentTrailing;
@property (nonatomic, strong) NSArray<UIView *> *bubbles;
@property (nonatomic, strong) UIStackView *bubbleStack;
@property (nonatomic, strong) UILongPressGestureRecognizer *longPress;
@property (nonatomic, strong) UIPanGestureRecognizer *pan;
@property (nonatomic, strong) UITapGestureRecognizer *tap;
@property (nonatomic, strong) UITapGestureRecognizer *notchTap;
@property (nonatomic, strong) UILongPressGestureRecognizer *notchHold;
@property (nonatomic, assign) CGSize bodySize;
@property (nonatomic, assign) CGFloat bodyRadius;
@property (nonatomic, strong) UIColor *edgeColor;
@property (nonatomic, assign) CGFloat edgeAlpha;
@end

@implementation AxsXiaoyuIslandView {
    CGFloat _stretchOffset;
    CGPoint _panStart;
    BOOL _panIsScrub;
    BOOL _panIsStretch;
    BOOL _didSwipeHorizontal;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.userInteractionEnabled = YES;
        self.clipsToBounds = YES; // 上滑回缩时把 body 裁切在屏幕顶端，避免残影

        _body = [[UIView alloc] init];
        _body.backgroundColor = [UIColor blackColor];
        _body.clipsToBounds = YES;
        _body.layer.cornerCurve = kCACornerCurveContinuous;
        [self addSubview:_body];

        _bodyMask = [CAShapeLayer layer];
        _bodyMask.fillColor = [UIColor blackColor].CGColor;
        _body.layer.mask = _bodyMask;

        _edgeLayer = [CAShapeLayer layer];
        _edgeLayer.fillColor = [UIColor clearColor].CGColor;
        _edgeLayer.lineWidth = 1.5;
        _edgeLayer.lineJoin = kCALineJoinRound;
        [_body.layer addSublayer:_edgeLayer];

        _contentHost = [[UIView alloc] init];
        _contentHost.clipsToBounds = YES;
        [_body addSubview:_contentHost];

        _bubbleStack = [[UIStackView alloc] init];
        _bubbleStack.axis = UILayoutConstraintAxisHorizontal;
        _bubbleStack.spacing = 4.0;
        _bubbleStack.alignment = UIStackViewAlignmentCenter;
        _bubbleStack.hidden = YES;
        [self addSubview:_bubbleStack];

        [self installGestures];
    }
    return self;
}

- (void)installGestures {
    _tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTap:)];
    _tap.delegate = self;
    [self addGestureRecognizer:_tap];

    _longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPress:)];
    _longPress.minimumPressDuration = 0.5;
    _longPress.delegate = self;
    [self addGestureRecognizer:_longPress];

    _pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    _pan.delegate = self;
    _pan.maximumNumberOfTouches = 1;
    [self addGestureRecognizer:_pan];

    _notchTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleNotchTap:)];
    _notchTap.delegate = self;
    _notchTap.enabled = NO;
    [self addGestureRecognizer:_notchTap];

    _notchHold = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleNotchHold:)];
    _notchHold.minimumPressDuration = 0.6;
    _notchHold.enabled = NO;
    [self addGestureRecognizer:_notchHold];

    [_tap requireGestureRecognizerToFail:_pan];
    [_notchTap requireGestureRecognizerToFail:_notchHold];
}

#pragma mark - 布局

- (void)layoutSubviews {
    [super layoutSubviews];
    [self applyBodyPath];
    CGRect body = _body.frame;
    _bubbleStack.frame = CGRectMake(body.origin.x, CGRectGetMaxY(body) + 6.0, body.size.width, 18.0);
}

- (CGRect)bodyRect {
    return _body.frame;
}

// 刘海矩形（竖屏坐标系），body 水平居中贴顶。
- (CGRect)notchRect {
    AxsXiaoyuLayout layout = self.layout;
    return CGRectMake((layout.screenWidth - layout.notchWidth) * 0.5, 0.0, layout.notchWidth, layout.notchHeight);
}

- (void)setBodySize:(CGSize)size radius:(CGFloat)radius animated:(BOOL)animated completion:(void (^)(BOOL))completion {
    CGRect notch = [self notchRect];
    CGFloat x = (self.bounds.size.width - size.width) * 0.5;
    if (self.expanded) {
        x = AxsXiaoyuExpandedMinX(self.layout);
        size.width = AxsXiaoyuExpandedWidth(self.layout);
    }
    CGRect frame = CGRectMake(x, 0.0, size.width, size.height);
    _bodySize = size;
    _bodyRadius = radius;
    void (^apply)(void) = ^{
        self->_body.frame = frame;
        [self applyBodyPath];
    };
    if (!animated) {
        apply();
        if (completion) completion(YES);
        return;
    }
    // 样本 DSEaser：弹簧用面板 bounciness / animationSpeed；sizeBasedSpeed 按位移缩短时长。
    CGFloat damping = MAX(0.45, 1.0 - 0.6 * self.bounciness);
    CGFloat velocity = MAX(0.2, self.animationSpeed);
    CGFloat distance = MAX(fabs(frame.size.width - _body.bounds.size.width), fabs(frame.size.height - _body.bounds.size.height));
    NSTimeInterval duration = 0.5 / velocity;
    if ([self sizeBasedSpeed] && distance < 40.0) duration *= 0.6;
    [UIView animateWithDuration:duration delay:0.0 usingSpringWithDamping:damping initialSpringVelocity:velocity * 0.5
        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
        animations:apply completion:completion];
}

// 直接上滑回缩：整张紧凑卡带着内容一起滑进顶部刘海/屏幕边缘，不缩成任何小胶囊。
- (void)retractBodyUpAnimated:(BOOL)animated completion:(void (^)(void))completion {
    CGFloat dy = -(_body.bounds.size.height + self.layout.notchHeight + 8.0);
    void (^done)(void) = ^{ if (completion) completion(); };
    if (!animated) {
        _body.transform = CGAffineTransformMakeTranslation(0.0, dy);
        done();
        return;
    }
    CGFloat velocity = MAX(0.2, self.animationSpeed);
    NSTimeInterval duration = 0.85 / velocity; // 解锁成功后的消失动作放慢，让回缩更从容
    [UIView animateWithDuration:duration delay:0.0 usingSpringWithDamping:1.0 initialSpringVelocity:0.35
        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
        animations:^{
            self->_body.transform = CGAffineTransformMakeTranslation(0.0, dy);
        } completion:^(BOOL finished) { done(); }];
}

// 直接落下弹出：先把 body 放到屏幕顶端之外，再整张带内容弹簧落到位，不先长成灵动岛。
- (void)setBodyDropInSize:(CGSize)size radius:(CGFloat)radius completion:(void (^)(BOOL))completion {
    [self resetBodyTransform];
    CGRect notch = [self notchRect];
    CGFloat x = (self.bounds.size.width - size.width) * 0.5;
    CGRect frame = CGRectMake(x, 0.0, size.width, size.height);
    _bodySize = size;
    _bodyRadius = radius;
    _body.frame = frame;
    [self applyBodyPath];
    CGFloat dy = -(size.height + self.layout.notchHeight + 8.0);
    _body.transform = CGAffineTransformMakeTranslation(0.0, dy);
    [self setNeedsLayout];
    [self layoutIfNeeded];
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        AxsXiaoyuIslandView *ss = weakSelf;
        if (ss == nil) return;
        CGFloat damping = MAX(0.45, 1.0 - 0.6 * ss.bounciness);
        CGFloat velocity = MAX(0.2, ss.animationSpeed);
        NSTimeInterval duration = 0.5 / velocity;
        [UIView animateWithDuration:duration delay:0.0 usingSpringWithDamping:damping initialSpringVelocity:velocity * 0.5
            options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
            animations:^{
                ss->_body.transform = CGAffineTransformIdentity;
            } completion:completion];
    });
}

- (void)resetBodyTransform {
    [_body.layer removeAllAnimations];
    _body.transform = CGAffineTransformIdentity;
    _body.alpha = 1.0;
}

- (BOOL)sizeBasedSpeed {
    return [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"sizeBasedSpeed" defaultValue:YES];
}

- (void)setExpanded:(BOOL)expanded {
    _expanded = expanded;
}

- (void)applyBodyPath {
    CGRect rect = _body.bounds;
    if (rect.size.width <= 0 || rect.size.height <= 0) {
        _bodyMask.path = nil;
        _edgeLayer.path = nil;
        return;
    }
    CGFloat radius = MIN(_bodyRadius, MIN(rect.size.width, rect.size.height) * 0.5);
    // Drop Down 样式：顶部两角与刘海齐平保持直角，仅底部圆角（样本 restingRadius / continuous 曲线）。
    UIBezierPath *path;
    if (!self.expanded && self.layout.compactStyle != 1) {
        path = [UIBezierPath bezierPathWithRoundedRect:rect byRoundingCorners:(UIRectCornerBottomLeft | UIRectCornerBottomRight) cornerRadii:CGSizeMake(radius, radius)];
    } else {
        path = [UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:radius];
    }
    _bodyMask.path = path.CGPath;
    _edgeLayer.path = path.CGPath;
    CGRect content = CGRectInset(rect, 0.0, 0.0);
    if (!self.expanded && self.layout.compactStyle != 1) {
        content = CGRectMake(0.0, self.layout.notchHeight, rect.size.width, rect.size.height - self.layout.notchHeight);
    }
    _contentHost.frame = content;
}

- (void)setBodyVisible:(BOOL)visible {
    _body.hidden = !visible;
    if (!visible) _bubbleStack.hidden = YES;
}

- (void)setBodyAlpha:(CGFloat)alpha {
    _body.alpha = alpha;
}

- (void)presentContentView:(UIView *)contentView {
    for (UIView *v in _contentHost.subviews) [v removeFromSuperview];
    if (contentView == nil) return;
    contentView.translatesAutoresizingMaskIntoConstraints = NO;
    [_contentHost addSubview:contentView];
    [NSLayoutConstraint activateConstraints:@[
        [contentView.topAnchor constraintEqualToAnchor:_contentHost.topAnchor],
        [contentView.bottomAnchor constraintEqualToAnchor:_contentHost.bottomAnchor],
        [contentView.leadingAnchor constraintEqualToAnchor:_contentHost.leadingAnchor],
        [contentView.trailingAnchor constraintEqualToAnchor:_contentHost.trailingAnchor],
    ]];
}

- (void)setContentTopInset:(CGFloat)inset {
    _contentHost.frame = CGRectOffset(_contentHost.frame, 0, 0);
}

- (void)setContentSideInset:(CGFloat)leading trailing:(CGFloat)trailing {
    CGRect f = _contentHost.frame;
    f.origin.x += leading;
    f.size.width -= leading + trailing;
    _contentHost.frame = f;
}

#pragma mark - 边缘高光 / 背景显隐

- (void)setBodyBackgroundHidden:(BOOL)hidden {
    _body.backgroundColor = hidden ? [UIColor clearColor] : [UIColor blackColor];
    _edgeLayer.hidden = hidden;
    _bodyMask.fillColor = hidden ? [UIColor clearColor].CGColor : [UIColor blackColor].CGColor;
    _body.layer.mask = hidden ? nil : _bodyMask;
}

- (void)setEdgeColor:(UIColor *)color alpha:(CGFloat)alpha {
    _edgeColor = color;
    _edgeAlpha = alpha;
    _edgeLayer.strokeColor = [color colorWithAlphaComponent:alpha].CGColor;
    _edgeLayer.opacity = alpha > 0.01 ? 1.0 : 0.0;
}

#pragma mark - 气泡（翻页点）

- (void)setBubbleGlyphs:(NSArray<UIImage *> *)glyphs current:(NSUInteger)index tints:(NSArray<UIColor *> *)tints {
    for (UIView *v in _bubbleStack.arrangedSubviews) [v removeFromSuperview];
    _bubbles = @[];
    NSMutableArray *views = [NSMutableArray array];
    for (NSUInteger i = 0; i < glyphs.count; i++) {
        UIView *bubble = [[UIView alloc] init];
        bubble.layer.cornerRadius = 9.0;
        BOOL current = (i == index);
        bubble.backgroundColor = [UIColor colorWithWhite:1.0 alpha:current ? 0.95 : 0.35];
        bubble.transform = current ? CGAffineTransformIdentity : CGAffineTransformMakeScale(0.7, 0.7);
        UIImageView *icon = [[UIImageView alloc] initWithImage:glyphs[i]];
        icon.contentMode = UIViewContentModeScaleAspectFit;
        icon.frame = CGRectMake(4.0, 4.0, 10.0, 10.0);
        icon.tintColor = (i < tints.count) ? tints[i] : [UIColor blackColor];
        [bubble addSubview:icon];
        bubble.tag = (NSInteger)i;
        [bubble.heightAnchor constraintEqualToConstant:18.0].active = YES;
        [bubble.widthAnchor constraintEqualToConstant:18.0].active = YES;
        [_bubbleStack addArrangedSubview:bubble];
        [views addObject:bubble];
    }
    _bubbles = views;
    _bubbleStack.hidden = (glyphs.count <= 1);
}

- (void)setBubbleVisible:(BOOL)visible {
    _bubbleStack.hidden = !visible || _bubbles.count <= 1;
}

- (void)layoutBubbles {
    CGRect body = _body.frame;
    [_bubbleStack sizeToFit];
    _bubbleStack.frame = CGRectMake(body.origin.x, CGRectGetMaxY(body) + 6.0, body.size.width, 18.0);
    _bubbleStack.alignment = UIStackViewAlignmentCenter;
}

#pragma mark - 校准 / 空闲

- (void)flashCalibrationWithDuration:(NSTimeInterval)duration {
    CGRect notch = [self notchRect];
    UIView *outline = [[UIView alloc] initWithFrame:notch];
    outline.backgroundColor = [UIColor clearColor];
    outline.layer.borderColor = [UIColor systemRedColor].CGColor;
    outline.layer.borderWidth = 2.0;
    outline.layer.cornerRadius = self.layout.notchRadius;
    [self addSubview:outline];
    [UIView animateWithDuration:0.2 delay:duration options:0 animations:^{ outline.alpha = 0.0; }
                     completion:^(BOOL f) { [outline removeFromSuperview]; }];
}

- (void)setShowsIdleNotch:(BOOL)shows {
    _body.layer.opacity = 1.0;
}

- (void)shake {
    [UIView animateWithDuration:0.07 delay:0.0 options:UIViewAnimationOptionAutoreverse | UIViewAnimationOptionRepeat animations:^{
        self->_body.transform = CGAffineTransformMakeTranslation(4.0, 0.0);
    } completion:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [UIView animateWithDuration:0.1 animations:^{ self->_body.transform = CGAffineTransformIdentity; }];
    });
}

- (void)setNotchTapEnabled:(BOOL)enabled holdEnabled:(BOOL)hold {
    _notchTap.enabled = enabled;
    _notchHold.enabled = hold;
}

- (void)setStretchOffset:(CGFloat)offset {
    _stretchOffset = offset;
    CGFloat stretch = MAX(0.0, [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_doubleForKey:@"stretchiness" defaultValue:1.0]);
    CGFloat dy = offset * 0.35 * stretch;
    _body.layer.transform = CATransform3DMakeScale(1.0 - MIN(0.15, fabs(dy) / 400.0), 1.0 + dy / 60.0, 1.0);
}

- (void)releaseStretch {
    [UIView animateWithDuration:0.45 delay:0.0 usingSpringWithDamping:0.55 initialSpringVelocity:0.4
        options:UIViewAnimationOptionAllowUserInteraction animations:^{
            self->_body.layer.transform = CATransform3DIdentity;
        } completion:nil];
}

#pragma mark - 手势

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (!self.userInteractionEnabled || self.hidden) return nil;
    if (!self.expanded && CGRectContainsPoint([self notchRect], point) && (_notchTap.enabled || _notchHold.enabled)) {
        return self;
    }
    if (CGRectContainsPoint(_body.frame, point)) {
        if (self.expanded) {
            // 展开态允许命中内容视图内的按钮（上一首/播放/下一首等）。
            UIView *hit = [super hitTest:point withEvent:event];
            if (hit != nil) return hit;
        }
        return self;
    }
    if (CGRectContainsPoint(_bubbleStack.frame, point)) return self;
    return nil;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldReceiveTouch:(UITouch *)touch {
    // 内容视图里的按钮自行处理点击，岛手势不再重复响应。
    UIView *v = touch.view;
    while (v != nil) {
        if ([v isKindOfClass:[UIControl class]]) return NO;
        v = v.superview;
    }
    return YES;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return NO;
}

- (void)handleTap:(UITapGestureRecognizer *)g {
    CGPoint p = [g locationInView:self];
    if (CGRectContainsPoint(_bubbleStack.frame, p)) {
        for (NSUInteger i = 0; i < _bubbles.count; i++) {
            if (CGRectContainsPoint(_bubbles[i].frame, [_bubbleStack convertPoint:p fromView:self])) {
                if ([self.delegate respondsToSelector:@selector(islandViewDidTapBubble:index:)]) {
                    [self.delegate islandViewDidTapBubble:self index:i];
                }
                return;
            }
        }
    }
    if ([self.delegate respondsToSelector:@selector(islandViewDidTap:atPoint:)]) {
        [self.delegate islandViewDidTap:self atPoint:p];
    }
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    if ([self.delegate respondsToSelector:@selector(islandViewDidLongPress:)]) {
        [self.delegate islandViewDidLongPress:self];
    }
}

- (void)handleNotchTap:(UITapGestureRecognizer *)g {
    if ([self.delegate respondsToSelector:@selector(islandViewDidTapNotch:)]) {
        [self.delegate islandViewDidTapNotch:self];
    }
}

- (void)handleNotchHold:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    if ([self.delegate respondsToSelector:@selector(islandViewDidHoldNotch:)]) {
        [self.delegate islandViewDidHoldNotch:self];
    }
}

// 跟手 Pan：展开态拖动进度条 = 拖动；紧凑态竖直拉伸；快速上滑 = 收起；水平滑动 = 切歌/翻页。
// 水平滑动改为位移超过阈值即触发（不依赖抬手瞬间速度），左右方向对称识别。
- (void)handlePan:(UIPanGestureRecognizer *)g {
    CGPoint p = [g locationInView:self];
    CGPoint v = [g velocityInView:self];
    CGPoint t = [g translationInView:self];
    switch (g.state) {
        case UIGestureRecognizerStateBegan:
            _panStart = p;
            _panIsScrub = NO;
            _panIsStretch = NO;
            _didSwipeHorizontal = NO;
            break;
        case UIGestureRecognizerStateChanged: {
            CGFloat dx = t.x, dy = t.y;
            if (_didSwipeHorizontal) {
                if (_panIsScrub) {
                    CGFloat progress = (p.x - _body.frame.origin.x) / MAX(1.0, _body.frame.size.width);
                    if ([self.delegate respondsToSelector:@selector(islandViewDidScrub:progress:)]) {
                        [self.delegate islandViewDidScrub:self progress:MIN(1.0, MAX(0.0, progress))];
                    }
                }
                break;
            }
            // 水平滑动：位移够大且明显偏横向，立刻触发一次（左右对称）。
            if (fabs(dx) > 30.0 && fabs(dx) > fabs(dy) * 1.2) {
                _didSwipeHorizontal = YES;
                if (self.expanded) {
                    _panIsScrub = YES;
                    CGFloat progress = (p.x - _body.frame.origin.x) / MAX(1.0, _body.frame.size.width);
                    if ([self.delegate respondsToSelector:@selector(islandViewDidScrub:progress:)]) {
                        [self.delegate islandViewDidScrub:self progress:MIN(1.0, MAX(0.0, progress))];
                    }
                } else if ([self.delegate respondsToSelector:@selector(islandViewDidSwipeHorizontally:direction:)]) {
                    [self.delegate islandViewDidSwipeHorizontally:self direction:dx > 0 ? 1 : -1];
                }
                break;
            }
            if (!self.expanded && fabs(dy) > 8.0 && fabs(dy) > fabs(dx)) {
                _panIsStretch = YES;
                if ([self.delegate respondsToSelector:@selector(islandViewDidStretch:offset:)]) {
                    [self.delegate islandViewDidStretch:self offset:dy];
                }
                [self setStretchOffset:dy];
            }
            break;
        }
        default: {
            CGFloat dx = t.x, dy = t.y;
            CGPoint pEnd = p;
            if (_panIsScrub) {
                CGFloat progress = (pEnd.x - _body.frame.origin.x) / MAX(1.0, _body.frame.size.width);
                if ([self.delegate respondsToSelector:@selector(islandViewDidScrub:progress:)]) {
                    [self.delegate islandViewDidScrub:self progress:MIN(1.0, MAX(0.0, progress))];
                }
            }
            if (_panIsStretch) {
                [self releaseStretch];
                if ([self.delegate respondsToSelector:@selector(islandViewDidEndStretch:)]) {
                    [self.delegate islandViewDidEndStretch:self];
                }
            }
            if (!_didSwipeHorizontal && !_panIsScrub) {
                if (fabs(dx) > 30.0 && fabs(dx) > fabs(dy) * 1.2) {
                    if ([self.delegate respondsToSelector:@selector(islandViewDidSwipeHorizontally:direction:)]) {
                        [self.delegate islandViewDidSwipeHorizontally:self direction:dx > 0 ? 1 : -1];
                    }
                } else if (dy < -30.0 && fabs(dy) > fabs(dx)) {
                    if (v.y < -150.0 && [self.delegate respondsToSelector:@selector(islandViewDidSwipeUp:)]) {
                        [self.delegate islandViewDidSwipeUp:self];
                    }
                }
            }
            _panIsScrub = NO;
            _panIsStretch = NO;
            _didSwipeHorizontal = NO;
            break;
        }
    }
}

#pragma mark - 字体

+ (UIFont *)fontWithStyle:(NSInteger)style size:(CGFloat)size weight:(UIFontWeight)weight {
    UIFont *base = nil;
    switch (style) {
        case 1: base = [UIFont systemFontOfSize:size weight:weight]; break;
        case 2: base = [UIFont systemFontOfSize:size weight:weight]; break; // Serif 在 iOS 17 以 New York 字体描述符实现
        default: base = [UIFont systemFontOfSize:size weight:weight]; break;
    }
    if (style == 1) {
        if (@available(iOS 13.0, *)) {
            UIFontDescriptor *descriptor = [base.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
            UIFont *rounded = [UIFont fontWithDescriptor:descriptor size:size];
            if (rounded != nil) return rounded;
        }
    } else if (style == 2) {
        if (@available(iOS 13.0, *)) {
            UIFontDescriptor *descriptor = [base.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignSerif];
            UIFont *serif = [UIFont fontWithDescriptor:descriptor size:size];
            if (serif != nil) return serif;
        }
    }
    return base;
}

@end
