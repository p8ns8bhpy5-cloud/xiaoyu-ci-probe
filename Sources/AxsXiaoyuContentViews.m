#import "AxsXiaoyuContentView.h"
#import "AxsXiaoyuConfig.h"
#import <objc/runtime.h>
#import <objc/message.h>

// ---------------------------------------------------------------------------
// 音乐（对应样本 DSMediaContentView）：紧凑 = 封面 + 波形 + 歌名；
// 展开 = 大封面 + 标题 / 艺人 + 进度 + 上一首 / 播放 / 下一首 + 音量条。
// ---------------------------------------------------------------------------
@interface AxsXiaoyuMediaContentView : AxsXiaoyuContentView
- (void)addControl:(NSString *)symbol action:(void (^)(void))action big:(BOOL)big;
- (NSTimeInterval)linkTime:(NSUInteger)i;
- (void)controlTapped:(UIButton *)sender;
@end

@implementation AxsXiaoyuMediaContentView {
    UIView *_waveView;
    CADisplayLink *_link;
    NSArray<NSNumber *> *_levels;
    UIProgressView *_progress;
    UILabel *_artist;
    UIImageView *_bigArt;
    UIStackView *_controls;
}

- (void)layoutSubviews {
    AxsXiaoyuActivity *a = self.activity;
    if (!self.expanded && a != nil) {
        // 紧凑：封面 → 波形 → 歌名（自绘，不走基类）。
        [self layoutCompactMedia:a];
        return;
    }
    [super layoutSubviews];
    if (self.expanded) [self layoutExpandedMedia:a];
}

- (void)layoutCompactMedia:(AxsXiaoyuActivity *)a {
    CGRect b = self.bounds;
    CGFloat h = b.size.height, x = 14.0;
    CGFloat side = MIN(h - 8.0, 22.0);
    UIImageView *art = [self viewWithTag:901] ?: [[UIImageView alloc] init];
    art.tag = 901;
    if (art.superview != self) {
        art.contentMode = UIViewContentModeScaleAspectFill;
        art.clipsToBounds = YES;
        art.layer.cornerRadius = 5.0;
        art.translatesAutoresizingMaskIntoConstraints = YES;
        [self addSubview:art];
    }
    art.image = a.artwork;
    art.frame = CGRectMake(x, (h - side) * 0.5, side, side);
    art.hidden = (a.artwork == nil);
    if (a.artwork != nil) x += side + 8.0;
    if ([self artGlow] && a.artwork != nil) {
        art.layer.shadowColor = a.tintColor ? a.tintColor.CGColor : [UIColor whiteColor].CGColor;
        art.layer.shadowOpacity = 0.6;
        art.layer.shadowRadius = 6.0;
        art.layer.shadowOffset = CGSizeZero;
    }

    CGFloat waveWidth = MIN(44.0, CGRectGetWidth(b) - x - 14.0);
    if (_waveView == nil) {
        _waveView = [[UIView alloc] init];
        _waveView.backgroundColor = [UIColor clearColor];
        [self addSubview:_waveView];
    }
    _waveView.frame = CGRectMake(x, 0.0, waveWidth, h);
    _waveView.hidden = ![self showWave];
    if ([self showWave]) x += waveWidth + 6.0;

    UILabel *label = [self viewWithTag:902] ?: [[UILabel alloc] init];
    label.tag = 902;
    if (label.superview != self) {
        label.translatesAutoresizingMaskIntoConstraints = YES;
        label.textColor = [UIColor whiteColor];
        label.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:label];
    }
    label.font = [AxsXiaoyuContentView xy_fontWithSize:13.0 weight:UIFontWeightSemibold];
    BOOL titleOn = [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"mediaTitle" defaultValue:YES];
    label.text = titleOn ? a.title : nil;
    CGFloat maxW = CGRectGetMaxX(b) - 14.0 - x;
    CGSize ts = [a.title sizeWithAttributes:@{NSFontAttributeName: label.font}];
    if (ts.width > maxW && [AxsXiaoyuContentView xy_shrinkText]) {
        label.font = [UIFont fontWithDescriptor:label.font.fontDescriptor size:label.font.pointSize * MAX(0.7, maxW / ts.width)];
    }
    label.frame = CGRectMake(x, (h - ts.height) * 0.5, MIN(maxW, ts.width + 1.0), ts.height + 1.0);
    [self startWave];
}

- (void)layoutExpandedMedia:(AxsXiaoyuActivity *)a {
    if (_bigArt == nil) [self buildExpandedMedia];
    _bigArt.image = a.artwork;
    _artist.text = a.subtitle.length > 0 ? a.subtitle : @"";
    _progress.progress = (a.mediaDuration > 0) ? MIN(1.0, a.mediaElapsed / a.mediaDuration) : 0.0;
    for (UIView *v in _controls.arrangedSubviews) [v removeFromSuperview];
    void (^prev)(void) = ^{ if (a.previousAction) a.previousAction(); };
    void (^play)(void) = ^{ if (a.primaryAction) a.primaryAction(); };
    void (^next)(void) = ^{ if (a.nextAction) a.nextAction(); };
    [self addControl:@"backward.fill" action:prev big:NO];
    [self addControl:(a.playing ? @"pause.fill" : @"play.fill") action:play big:YES];
    [self addControl:@"forward.fill" action:next big:NO];
}

- (void)buildExpandedMedia {
    _bigArt = [[UIImageView alloc] init];
    _bigArt.contentMode = UIViewContentModeScaleAspectFill;
    _bigArt.clipsToBounds = YES;
    _bigArt.layer.cornerRadius = 12.0;
    _bigArt.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_bigArt];
    _artist = [[UILabel alloc] init];
    _artist.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
    _artist.font = [AxsXiaoyuContentView xy_fontWithSize:13.0 weight:UIFontWeightRegular];
    _artist.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_artist];
    _progress = [[UIProgressView alloc] init];
    _progress.progressTintColor = [UIColor whiteColor];
    _progress.trackTintColor = [UIColor colorWithWhite:1.0 alpha:0.2];
    _progress.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_progress];
    _controls = [[UIStackView alloc] init];
    _controls.axis = UILayoutConstraintAxisHorizontal;
    _controls.spacing = 28.0;
    _controls.alignment = UIStackViewAlignmentCenter;
    _controls.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_controls];
    [NSLayoutConstraint activateConstraints:@[
        [_bigArt.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:18.0],
        [_bigArt.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [_bigArt.widthAnchor constraintEqualToConstant:82.0],
        [_bigArt.heightAnchor constraintEqualToConstant:82.0],
        [_artist.leadingAnchor constraintEqualToAnchor:_bigArt.trailingAnchor constant:16.0],
        [_artist.topAnchor constraintEqualToAnchor:self.topAnchor constant:30.0],
        [_progress.leadingAnchor constraintEqualToAnchor:_bigArt.trailingAnchor constant:16.0],
        [_progress.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-18.0],
        [_progress.topAnchor constraintEqualToAnchor:_artist.bottomAnchor constant:14.0],
        [_controls.centerXAnchor constraintEqualToAnchor:self.centerXAnchor constant:40.0],
        [_controls.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-14.0],
    ]];
}

- (void)addControl:(NSString *)symbol action:(void (^)(void))action big:(BOOL)big {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:(big ? 24.0 : 16.0) weight:UIImageSymbolWeightSemibold];
    [b setImage:[UIImage systemImageNamed:symbol withConfiguration:cfg] forState:UIControlStateNormal];
    [b setTintColor:[UIColor whiteColor]];
    b.translatesAutoresizingMaskIntoConstraints = NO;
    [b addTarget:self action:@selector(controlTapped:) forControlEvents:UIControlEventTouchUpInside];
    objc_setAssociatedObject(b, "action", [action copy], OBJC_ASSOCIATION_COPY_NONATOMIC);
    [_controls addArrangedSubview:b];
}

- (void)controlTapped:(UIButton *)sender {
    void (^action)(void) = objc_getAssociatedObject(sender, "action");
    if (action) action();
}

- (BOOL)showWave {
    return [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"tapWaveform" defaultValue:YES];
}

- (BOOL)artGlow {
    return [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"musicGlow" defaultValue:YES];
}

- (void)startWave {
    if (_link != nil || _waveView.hidden) return;
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(waveTick:)];
    [_link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

- (void)waveTick:(CADisplayLink *)link {
    [self drawWave];
}

- (void)drawWave {
    if (_waveView.hidden) return;
    [_waveView.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
    NSArray<NSNumber *> *levels = self.activity.audioLevels;
    if (levels.count == 0) {
        levels = @[@0.3, @0.6, @0.4, @0.8, @0.5, @0.7, @0.35];
    }
    CGFloat barW = 2.5, gap = 1.5;
    CGFloat x = 0.0;
    CGFloat maxH = _waveView.bounds.size.height - 10.0;
    for (NSUInteger i = 0; i < levels.count && x < _waveView.bounds.size.width; i++) {
        CGFloat v = MIN(1.0, MAX(0.08, levels[i].floatValue));
        if (self.activity.playing) v = MIN(1.0, v + 0.08 * sin([self linkTime:i]));
        CGFloat hh = MAX(3.0, v * maxH);
        UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(x, (maxH - hh) * 0.5 + 5.0, barW, hh)];
        bar.backgroundColor = self.activity.barColors.count > i ? self.activity.barColors[i % self.activity.barColors.count] : [UIColor whiteColor];
        bar.layer.cornerRadius = barW * 0.5;
        [_waveView addSubview:bar];
        x += barW + gap;
    }
}

- (NSTimeInterval)linkTime:(NSUInteger)i {
    return CACurrentMediaTime() * 6.0 + i * 0.9;
}

- (void)dealloc {
    [_link invalidate];
}

@end

// ---------------------------------------------------------------------------
// 通话（对应样本 DSCallContentView）
// ---------------------------------------------------------------------------
@interface AxsXiaoyuCallContentView : AxsXiaoyuContentView
- (void)tick;
- (NSString *)elapsedText;
@end

@implementation AxsXiaoyuCallContentView {
    UILabel *_timer;
    NSTimer *_clock;
}

- (void)configureWithActivity:(AxsXiaoyuActivity *)activity {
    [super configureWithActivity:activity];
    if (activity.clockDate != nil && _clock == nil) {
        _clock = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self selector:@selector(tick) userInfo:nil repeats:YES];
    }
    if (activity.clockDate == nil) { [_clock invalidate]; _clock = nil; }
}

- (void)tick {
    if (self.expanded) [self renderExpanded];
    [self setNeedsLayout];
}

- (CGFloat)expandedHeight { return 124.0; }

- (void)renderExpanded {
    AxsXiaoyuActivity *a = self.activity;
    NSString *elapsed = [self elapsedText];
    a.subtitle = [a.subtitle stringByReplacingOccurrencesOfString:@"{{t}}" withString:elapsed];
    [super renderExpanded];
    if (_timer == nil) {
        _timer = [[UILabel alloc] init];
        _timer.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
        _timer.font = [AxsXiaoyuContentView xy_fontWithSize:13.0 weight:UIFontWeightMedium];
        _timer.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_timer];
        [_timer.centerXAnchor constraintEqualToAnchor:self.centerXAnchor].active = YES;
        [_timer.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-14.0].active = YES;
    }
    _timer.text = elapsed;
}

- (NSString *)elapsedText {
    NSTimeInterval elapsed = self.activity.clockTotalDuration > 0 ? self.activity.clockTotalDuration : -[self.activity.clockDate timeIntervalSinceNow];
    NSInteger s = (NSInteger)MAX(0, elapsed);
    return [NSString stringWithFormat:@"%ld:%02ld", (long)(s / 60), (long)(s % 60)];
}

- (void)dealloc { [_clock invalidate]; }

@end

// ---------------------------------------------------------------------------
// 手电筒（对应样本 DSFlashlightContentView）：紧凑 = 光束字形；展开 = 亮度分级 + 光模式
// ---------------------------------------------------------------------------
@interface AxsXiaoyuFlashlightContentView : AxsXiaoyuContentView
- (void)levelTapped:(UIButton *)sender;
- (void)modeTapped;
@end

@implementation AxsXiaoyuFlashlightContentView {
    UIStackView *_levels;
}

- (CGFloat)expandedHeight { return 110.0; }

- (void)renderExpanded {
    [super renderExpanded];
    if (_levels == nil) {
        _levels = [[UIStackView alloc] init];
        _levels.axis = UILayoutConstraintAxisHorizontal;
        _levels.spacing = 16.0;
        _levels.alignment = UIStackViewAlignmentCenter;
        _levels.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_levels];
        [_levels.centerXAnchor constraintEqualToAnchor:self.centerXAnchor].active = YES;
        [_levels.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-16.0].active = YES;
    }
    for (UIView *v in _levels.arrangedSubviews) [v removeFromSuperview];
    NSArray<NSNumber *> *steps = @[@0.25, @0.5, @1.0];
    for (NSNumber *step in steps) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        [b setTitle:[NSString stringWithFormat:@"%@%%", @((int)(step.floatValue * 100))] forState:UIControlStateNormal];
        [b setTintColor:[UIColor whiteColor]];
        b.titleLabel.font = [AxsXiaoyuContentView xy_fontWithSize:14.0 weight:UIFontWeightSemibold];
        [b addTarget:self action:@selector(levelTapped:) forControlEvents:UIControlEventTouchUpInside];
        b.tag = (NSInteger)(step.floatValue * 100);
        [b.widthAnchor constraintEqualToConstant:64.0].active = YES;
        [b.heightAnchor constraintEqualToConstant:32.0].active = YES;
        [_levels addArrangedSubview:b];
    }
    if (self.activity.lightModeAction) {
        UIButton *mode = [UIButton buttonWithType:UIButtonTypeSystem];
        [mode setTitle:@"Mode" forState:UIControlStateNormal];
        [mode setTintColor:[UIColor systemYellowColor]];
        [mode addTarget:self action:@selector(modeTapped) forControlEvents:UIControlEventTouchUpInside];
        [_levels addArrangedSubview:mode];
    }
}

- (void)levelTapped:(UIButton *)sender {
    if (self.activity.quickAction) self.activity.quickAction();
}

- (void)modeTapped {
    if (self.activity.lightModeAction) self.activity.lightModeAction((self.activity.lightMode + 1) % 3);
}

@end

// ---------------------------------------------------------------------------
// 生物识别（对应样本 DSBiometricContentView）：识别中 / 成功 / 失败 三态
// ---------------------------------------------------------------------------
@interface AxsXiaoyuBiometricContentView : AxsXiaoyuContentView
- (CALayer *)iconLayer;
- (void)startPulse;
- (void)bounce;
@end

@implementation AxsXiaoyuBiometricContentView

- (void)configureWithActivity:(AxsXiaoyuActivity *)activity {
    [super configureWithActivity:activity];
    if (activity.biometricState == 1) {
        [self startPulse];
    } else {
        [self.iconLayer removeAnimationForKey:@"pulse"];
    }
    if (activity.biometricState == 2) [self bounce];
}

- (CALayer *)iconLayer {
    return [self viewWithTag:903].layer ?: self.layer;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    AxsXiaoyuActivity *a = self.activity;
    UIImageView *icon = (UIImageView *)[self viewWithTag:903];
    if (icon != nil && a.biometricState == 1) {
        icon.transform = CGAffineTransformIdentity;
        CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
        pulse.fromValue = @0.9; pulse.toValue = @1.12;
        pulse.duration = 0.7; pulse.autoreverses = YES; pulse.repeatCount = HUGE_VALF;
        [icon.layer addAnimation:pulse forKey:@"pulse"];
    }
}

- (void)startPulse {}

- (void)bounce {
    [UIView animateWithDuration:0.25 delay:0.0 usingSpringWithDamping:0.5 initialSpringVelocity:0.8
        options:0 animations:^{ self.transform = CGAffineTransformMakeScale(1.12, 1.12); }
        completion:^(BOOL f) { self.transform = CGAffineTransformIdentity; }];
}

@end

// ---------------------------------------------------------------------------
// 弹窗（对应样本 DSAlertContentView）：标题 + 按钮
// ---------------------------------------------------------------------------
@interface AxsXiaoyuAlertContentView : AxsXiaoyuContentView
- (void)choiceTapped:(UIButton *)sender;
@end

@implementation AxsXiaoyuAlertContentView {
    UIStackView *_row;
}

- (CGFloat)expandedHeight { return 132.0; }

- (void)renderExpanded {
    [super renderExpanded];
    if (_row == nil) {
        _row = [[UIStackView alloc] init];
        _row.axis = UILayoutConstraintAxisHorizontal;
        _row.spacing = 12.0;
        _row.alignment = UIStackViewAlignmentCenter;
        _row.distribution = UIStackViewDistributionFillEqually;
        _row.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_row];
        [_row.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:18.0].active = YES;
        [_row.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-18.0].active = YES;
        [_row.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-14.0].active = YES;
        [_row.heightAnchor constraintEqualToConstant:40.0].active = YES;
    }
    for (UIView *v in _row.arrangedSubviews) [v removeFromSuperview];
    NSArray<NSString *> *titles = self.activity.alertButtons.count ? self.activity.alertButtons : @[@"OK"];
    for (NSUInteger i = 0; i < titles.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        [b setTitle:titles[i] forState:UIControlStateNormal];
        BOOL preferred = ((NSInteger)i == self.activity.alertPreferredIndex);
        b.backgroundColor = [UIColor colorWithWhite:1.0 alpha:preferred ? 0.9 : 0.15];
        [b setTitleColor:preferred ? [UIColor blackColor] : [UIColor whiteColor] forState:UIControlStateNormal];
        b.layer.cornerRadius = 12.0;
        b.tag = (NSInteger)i;
        [b addTarget:self action:@selector(choiceTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_row addArrangedSubview:b];
    }
}

- (void)choiceTapped:(UIButton *)sender {
    if (self.activity.alertChoice) self.activity.alertChoice((NSInteger)sender.tag);
}

@end

// ---------------------------------------------------------------------------
// 实时活动（对应样本 DSLiveContentView）：宿主视图控制器视图
// ---------------------------------------------------------------------------
@interface AxsXiaoyuLiveContentView : AxsXiaoyuContentView
@end

@implementation AxsXiaoyuLiveContentView

- (void)setExpanded:(BOOL)expanded {
    [super setExpanded:expanded];
    UIViewController *hosted = self.activity.hostedViewController;
    if (hosted == nil) return;
    if (expanded) {
        if (hosted.view.superview != self) {
            [self addSubview:hosted.view];
            hosted.view.frame = self.bounds;
            hosted.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        }
        hosted.view.hidden = NO;
    } else {
        hosted.view.hidden = YES;
    }
}

- (CGFloat)expandedHeight { return self.activity.hostedContentSize.height > 0 ? self.activity.hostedContentSize.height : 150.0; }

@end
