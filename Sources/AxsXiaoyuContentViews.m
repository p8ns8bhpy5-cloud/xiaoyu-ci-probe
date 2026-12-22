#import "AxsXiaoyuContentView.h"
#import "AxsXiaoyuConfig.h"
#import <objc/runtime.h>
#import <objc/message.h>

// ---------------------------------------------------------------------------
// 音乐（对应样本 DSMediaContentView）：紧凑 = 封面 + 波形 + 歌名；
// 展开 = 大封面 + 歌名 / 艺人 + 进度 + 上一首 / 播放 / 下一首。
// 展开态全部采用 frame 布局（避免在旋转/弹簧动画期间 Auto Layout 反复重建子视图）。
// ---------------------------------------------------------------------------
@interface AxsXiaoyuMediaContentView : AxsXiaoyuContentView
@end

@implementation AxsXiaoyuMediaContentView {
    UIView *_waveView;
    CADisplayLink *_link;
    UIImageView *_bigArt;
    UILabel *_expTitle;
    UILabel *_artist;
    UIView *_progressTrack;
    UIView *_progressFill;
    UIButton *_prevButton;
    UIButton *_playButton;
    UIButton *_nextButton;
}

- (BOOL)usesCustomExpandedLayout {
    return YES;
}

- (void)buildExpandedMediaIfNeeded {
    if (_bigArt != nil) return;
    _bigArt = [[UIImageView alloc] init];
    _bigArt.contentMode = UIViewContentModeScaleAspectFill;
    _bigArt.clipsToBounds = YES;
    _bigArt.layer.cornerRadius = 12.0;
    _bigArt.layer.cornerCurve = kCACornerCurveContinuous;
    _bigArt.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    [self addSubview:_bigArt];

    _expTitle = [[UILabel alloc] init];
    _expTitle.textColor = [UIColor whiteColor];
    _expTitle.lineBreakMode = NSLineBreakByTruncatingTail;
    [self addSubview:_expTitle];

    _artist = [[UILabel alloc] init];
    _artist.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
    _artist.lineBreakMode = NSLineBreakByTruncatingTail;
    [self addSubview:_artist];

    _progressTrack = [[UIView alloc] init];
    _progressTrack.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.2];
    _progressTrack.layer.cornerRadius = 1.5;
    _progressTrack.clipsToBounds = YES;
    [self addSubview:_progressTrack];

    _progressFill = [[UIView alloc] init];
    _progressFill.backgroundColor = [UIColor whiteColor];
    _progressFill.layer.cornerRadius = 1.5;
    [_progressTrack addSubview:_progressFill];

    _prevButton = [UIButton buttonWithType:UIButtonTypeSystem];
    _playButton = [UIButton buttonWithType:UIButtonTypeSystem];
    _nextButton = [UIButton buttonWithType:UIButtonTypeSystem];
    for (UIButton *b in @[_prevButton, _playButton, _nextButton]) {
        b.tintColor = [UIColor whiteColor];
        b.userInteractionEnabled = YES;
        [self addSubview:b];
    }
    [_prevButton addTarget:self action:@selector(prevTapped) forControlEvents:UIControlEventTouchUpInside];
    [_playButton addTarget:self action:@selector(playTapped) forControlEvents:UIControlEventTouchUpInside];
    [_nextButton addTarget:self action:@selector(nextTapped) forControlEvents:UIControlEventTouchUpInside];
}

- (void)hiddenForExpanded:(BOOL)expanded {
    if (!expanded) [self xy_setBaseCompactHidden:YES];
    _waveView.hidden = expanded || ![self showWave];
    for (NSInteger tag = 901; tag <= 902; tag++) {
        [self viewWithTag:tag].hidden = expanded;
    }
    if (_bigArt != nil) {
        for (UIView *v in @[_bigArt, _expTitle, _artist, _progressTrack, _prevButton, _playButton, _nextButton]) {
            v.hidden = !expanded;
        }
    }
}

- (void)setExpanded:(BOOL)expanded {
    [super setExpanded:expanded];
    if (expanded) {
        [self stopWave];
        [self buildExpandedMediaIfNeeded];
    }
    [self hiddenForExpanded:expanded];
    [self setNeedsLayout];
}

- (void)configureWithActivity:(AxsXiaoyuActivity *)activity {
    [super configureWithActivity:activity];
    if (self.expanded) {
        [self buildExpandedMediaIfNeeded];
        [self updateExpandedMedia:activity];
        [self hiddenForExpanded:YES];
    }
    [self setNeedsLayout];
}

- (void)updateExpandedMedia:(AxsXiaoyuActivity *)a {
    _bigArt.image = a.artwork;
    _expTitle.text = a.title ?: a.text;
    _artist.text = a.subtitle.length > 0 ? a.subtitle : @"";
    CGFloat progress = (a.mediaDuration > 0) ? MIN(1.0, MAX(0.0, a.mediaElapsed / a.mediaDuration)) : 0.0;
    CGRect pb = _progressTrack.bounds;
    _progressFill.frame = CGRectMake(0.0, 0.0, pb.size.width * progress, pb.size.height);
    UIImageSymbolConfiguration *bigCfg = [UIImageSymbolConfiguration configurationWithPointSize:24.0 weight:UIImageSymbolWeightSemibold];
    UIImageSymbolConfiguration *smallCfg = [UIImageSymbolConfiguration configurationWithPointSize:17.0 weight:UIImageSymbolWeightSemibold];
    [_prevButton setImage:[UIImage systemImageNamed:@"backward.fill" withConfiguration:smallCfg] forState:UIControlStateNormal];
    [_playButton setImage:[UIImage systemImageNamed:(a.playing ? @"pause.fill" : @"play.fill") withConfiguration:bigCfg] forState:UIControlStateNormal];
    [_nextButton setImage:[UIImage systemImageNamed:@"forward.fill" withConfiguration:smallCfg] forState:UIControlStateNormal];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    AxsXiaoyuActivity *a = self.activity;
    if (!self.expanded) {
        if (a != nil) [self layoutCompactMedia:a];
        return;
    }
    [self buildExpandedMediaIfNeeded];
    CGRect b = self.bounds;
    CGFloat h = b.size.height, w = b.size.width;
    if (h <= 0 || w <= 0) return;
    CGFloat coverSide = MIN(88.0, h - 22.0);
    CGFloat coverX = 18.0;
    _bigArt.frame = CGRectMake(coverX, (h - coverSide) * 0.5, coverSide, coverSide);
    CGFloat textX = coverX + coverSide + 14.0;
    CGFloat rightPad = 20.0;
    CGFloat textW = MAX(60.0, w - textX - rightPad);

    UIFont *titleFont = [AxsXiaoyuContentView xy_fontWithSize:16.0 weight:UIFontWeightSemibold];
    UIFont *artistFont = [AxsXiaoyuContentView xy_fontWithSize:12.5 weight:UIFontWeightRegular];
    _expTitle.font = titleFont;
    _artist.font = artistFont;
    _expTitle.frame = CGRectMake(textX, 16.0, textW, 22.0);
    _artist.frame = CGRectMake(textX, 39.0, textW, 17.0);
    _progressTrack.frame = CGRectMake(textX, 62.0, textW, 3.0);
    _progressFill.frame = CGRectMake(0.0, 0.0, _progressTrack.bounds.size.width * ((a.mediaDuration > 0) ? MIN(1.0, MAX(0.0, a.mediaElapsed / a.mediaDuration)) : 0.0), 3.0);

    // 上一首 / 播放 / 下一首：横向居中排在文字区下方。
    CGFloat midX = textX + textW * 0.5;
    CGFloat centerY = 88.0;
    _playButton.frame = CGRectMake(midX - 22.0, centerY - 22.0, 44.0, 44.0);
    _prevButton.frame = CGRectMake(_playButton.frame.origin.x - 22.0 - 42.0, centerY - 19.0, 38.0, 38.0);
    _nextButton.frame = CGRectMake(CGRectGetMaxX(_playButton.frame) + 22.0, centerY - 19.0, 38.0, 38.0);
    [self updateExpandedMedia:a];
}

- (void)prevTapped {
    AxsXiaoyuActivity *a = self.activity;
    if (a.previousAction) a.previousAction();
}

- (void)playTapped {
    AxsXiaoyuActivity *a = self.activity;
    if (a.primaryAction) a.primaryAction();
}

- (void)nextTapped {
    AxsXiaoyuActivity *a = self.activity;
    if (a.nextAction) a.nextAction();
}

- (void)layoutCompactMedia:(AxsXiaoyuActivity *)a {
    [self xy_setBaseCompactHidden:YES];
    [self hiddenForExpanded:NO];
    CGRect b = self.bounds;
    CGFloat h = b.size.height, w = b.size.width;
    CGFloat pad = 12.0;
    CGFloat x = pad;
    CGFloat side = MIN(h - 8.0, 20.0);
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
    if (a.artwork != nil) x += side + 6.0;
    if ([self artGlow] && a.artwork != nil) {
        art.layer.shadowColor = a.tintColor ? a.tintColor.CGColor : [UIColor whiteColor].CGColor;
        art.layer.shadowOpacity = 0.6;
        art.layer.shadowRadius = 6.0;
        art.layer.shadowOffset = CGSizeZero;
    }

    // 波形固定在右侧，歌名/歌词在封面与波形之间（给文字至少留出 24pt，不被波形压住）。
    BOOL waveOn = [self showWave];
    CGFloat rightPad = 10.0;
    CGFloat waveWidth = 0.0;
    if (waveOn) {
        CGFloat avail = w - x - rightPad - 5.0 - 24.0;
        waveWidth = MIN(26.0, MAX(14.0, avail));
    }
    if (_waveView == nil) {
        _waveView = [[UIView alloc] init];
        _waveView.backgroundColor = [UIColor clearColor];
        [self addSubview:_waveView];
    }
    _waveView.frame = CGRectMake(w - rightPad - waveWidth, 0.0, waveWidth, h);
    _waveView.hidden = !waveOn;

    UILabel *label = [self viewWithTag:902] ?: [[UILabel alloc] init];
    label.tag = 902;
    if (label.superview != self) {
        label.translatesAutoresizingMaskIntoConstraints = YES;
        label.textColor = [UIColor whiteColor];
        label.lineBreakMode = NSLineBreakByTruncatingTail;
        label.clipsToBounds = YES;
        [self addSubview:label];
    }
    label.clipsToBounds = YES;
    label.font = [AxsXiaoyuContentView xy_fontWithSize:12.5 weight:UIFontWeightSemibold];
    BOOL titleOn = [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"mediaTitle" defaultValue:YES];
    label.text = titleOn ? a.title : nil;
    CGFloat titleEnd = waveOn ? CGRectGetMinX(_waveView.frame) - 4.0 : w - rightPad;
    CGFloat maxW = MAX(8.0, titleEnd - x);
    CGSize ts = [label.text sizeWithAttributes:@{NSFontAttributeName: label.font}];
    if (ts.width > maxW) {
        CGFloat scale = MAX(0.75, maxW / MAX(1.0, ts.width));
        label.font = [UIFont fontWithDescriptor:label.font.fontDescriptor size:label.font.pointSize * scale];
        ts = [label.text sizeWithAttributes:@{NSFontAttributeName: label.font}];
    }
    label.frame = CGRectMake(x, (h - ts.height) * 0.5, maxW, ts.height + 1.0);
    [self startWave];
}

- (BOOL)showWave {
    return [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"tapWaveform" defaultValue:YES];
}

- (BOOL)artGlow {
    return [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"musicGlow" defaultValue:YES];
}

- (void)startWave {
    if (_link != nil || _waveView == nil || _waveView.hidden || self.expanded) return;
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(waveTick:)];
    [_link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

- (void)stopWave {
    [_link invalidate];
    _link = nil;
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
    CGFloat barW = 2.2, gap = 1.2;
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
        [mode setTitle:@"模式" forState:UIControlStateNormal];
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

static NSArray *AxsXiaoyuOrbSpinValues(CGFloat tilt) {
    NSMutableArray *arr = [NSMutableArray arrayWithCapacity:25];
    for (NSInteger i = 0; i <= 24; i++) {
        CGFloat angle = (CGFloat)i / 24.0 * M_PI * 2.0;
        CATransform3D t = CATransform3DIdentity;
        t.m34 = -0.035;
        t = CATransform3DRotate(t, tilt, 1.0, 0.0, 0.0);
        t = CATransform3DRotate(t, angle, 0.0, 1.0, 0.0);
        t = CATransform3DRotate(t, tilt * 0.5, 0.0, 0.0, 1.0);
        [arr addObject:[NSValue valueWithCATransform3D:t]];
    }
    return arr;
}

@implementation AxsXiaoyuBiometricContentView {
    UIImageView *_bioIcon;
    UIImageView *_checkIcon;
    UILabel *_bioLabel;
    NSInteger _bioState;
    UIView *_orbView;
    CAShapeLayer *_orbRing;
    CAShapeLayer *_orbRing2;
    CAShapeLayer *_orbCore;
}

- (void)axs_buildBioSubviewsIfNeeded {
    if (_bioIcon != nil) return;
    _orbView = [[UIView alloc] init];
    _orbView.userInteractionEnabled = NO;
    _orbView.hidden = YES;
    _orbCore = [CAShapeLayer layer];
    _orbCore.fillColor = [UIColor colorWithRed:0.22 green:1.0 blue:0.55 alpha:0.18].CGColor;
    [_orbView.layer addSublayer:_orbCore];
    _orbRing = [CAShapeLayer layer];
    _orbRing.fillColor = [UIColor clearColor].CGColor;
    _orbRing.strokeColor = [UIColor colorWithRed:0.25 green:1.0 blue:0.56 alpha:1.0].CGColor;
    _orbRing.lineWidth = 2.1;
    _orbRing.lineCap = kCALineCapRound;
    _orbRing.shadowColor = [UIColor colorWithRed:0.20 green:1.0 blue:0.50 alpha:1.0].CGColor;
    _orbRing.shadowOpacity = 1.0;
    _orbRing.shadowRadius = 3.0;
    _orbRing.shadowOffset = CGSizeZero;
    [_orbView.layer addSublayer:_orbRing];
    _orbRing2 = [CAShapeLayer layer];
    _orbRing2.fillColor = [UIColor clearColor].CGColor;
    _orbRing2.strokeColor = [UIColor colorWithRed:0.20 green:0.90 blue:0.46 alpha:0.55].CGColor;
    _orbRing2.lineWidth = 1.0;
    [_orbView.layer addSublayer:_orbRing2];
    [self addSubview:_orbView];

    _bioIcon = [[UIImageView alloc] init];
    _bioIcon.contentMode = UIViewContentModeScaleAspectFit;
    _bioIcon.tag = 903;
    [self addSubview:_bioIcon];
    _checkIcon = [[UIImageView alloc] init];
    _checkIcon.contentMode = UIViewContentModeScaleAspectFit;
    _checkIcon.image = [UIImage systemImageNamed:@"checkmark"];
    _checkIcon.tintColor = [UIColor colorWithRed:0.25 green:1.0 blue:0.56 alpha:1.0];
    [self addSubview:_checkIcon];
    _bioLabel = [[UILabel alloc] init];
    _bioLabel.textAlignment = NSTextAlignmentCenter;
    _bioLabel.lineBreakMode = NSLineBreakByClipping;
    [self addSubview:_bioLabel];
}

- (void)configureWithActivity:(AxsXiaoyuActivity *)activity {
    [super configureWithActivity:activity];
    [self axs_buildBioSubviewsIfNeeded];
    NSInteger oldState = _bioState;
    NSInteger state = activity.biometricState;
    _bioState = state;

    [_bioIcon.layer removeAllAnimations];
    [_checkIcon.layer removeAllAnimations];
    [_bioLabel.layer removeAllAnimations];
    [_orbView.layer removeAllAnimations];
    [_orbRing removeAllAnimations];
    [_orbRing2 removeAllAnimations];
    _bioIcon.transform = CGAffineTransformIdentity;
    _checkIcon.transform = CGAffineTransformIdentity;
    _bioLabel.transform = CGAffineTransformIdentity;
    _orbView.transform = CGAffineTransformIdentity;
    _orbView.layer.transform = CATransform3DIdentity;

    UIColor *white = [UIColor whiteColor];
    UIColor *green = [UIColor colorWithRed:0.25 green:1.0 blue:0.56 alpha:1.0];
    UIColor *red = [UIColor systemRedColor];

    _bioIcon.hidden = YES;
    _checkIcon.hidden = YES;
    _orbView.hidden = YES;
    _bioLabel.hidden = (state == 2 || state == 3);

    if (state == 0) {
        _orbView.hidden = NO;
        _orbRing.strokeColor = green.CGColor;
        _orbRing.shadowColor = green.CGColor;
        _orbRing.lineWidth = 2.1;
        _orbRing.opacity = 1.0;
        _orbRing2.hidden = NO;
        _orbRing2.opacity = 0.7;
        _orbCore.hidden = NO;
        _bioLabel.text = activity.title.length ? activity.title : @"面容识别";
        _bioLabel.textColor = white;
        // 绿色发光圆环带透视做 3D 翻转旋转 + 外环呼吸，模拟 iOS 17/18 扫描光球。
        CAKeyframeAnimation *spin = [CAKeyframeAnimation animationWithKeyPath:@"transform"];
        spin.values = AxsXiaoyuOrbSpinValues(0.38);
        spin.duration = 1.25;
        spin.repeatCount = HUGE_VALF;
        spin.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
        [_orbRing addAnimation:spin forKey:@"bio.orbspin"];
        CAKeyframeAnimation *spin2 = [CAKeyframeAnimation animationWithKeyPath:@"transform"];
        spin2.values = AxsXiaoyuOrbSpinValues(-0.28);
        spin2.duration = 1.55;
        spin2.repeatCount = HUGE_VALF;
        spin2.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
        [_orbRing2 addAnimation:spin2 forKey:@"bio.orbspin2"];
        CABasicAnimation *breathe = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
        breathe.fromValue = @0.90; breathe.toValue = @1.12;
        breathe.duration = 0.85; breathe.autoreverses = YES; breathe.repeatCount = HUGE_VALF;
        breathe.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [_orbView.layer addAnimation:breathe forKey:@"bio.breathe"];
    } else if (state == 1) {
        // 成功：光环原地收成完整圆环，内部对勾弹入；与识别态同一视图连续过渡。
        _orbView.hidden = NO;
        _orbRing.strokeColor = green.CGColor;
        _orbRing.shadowColor = green.CGColor;
        _orbRing.lineWidth = 1.9;
        _orbRing.opacity = 1.0;
        _orbRing2.hidden = YES;
        _orbCore.hidden = YES;
        _checkIcon.hidden = NO;
        _checkIcon.tintColor = green;
        _bioLabel.text = activity.title.length ? activity.title : @"已解锁";
        _bioLabel.textColor = green;
        CAKeyframeAnimation *pop = [CAKeyframeAnimation animationWithKeyPath:@"transform.scale"];
        pop.values = @[@0.55, @1.22, @0.94, @1.06, @1.0];
        pop.keyTimes = @[@0.0, @0.35, @0.6, @0.82, @1.0];
        pop.duration = 0.5;
        pop.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        [_orbView.layer addAnimation:pop forKey:@"bio.pop"];
        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
        fade.fromValue = @0.0; fade.toValue = @1.0; fade.duration = 0.22;
        [_checkIcon.layer addAnimation:fade forKey:@"bio.checkfade"];
        CAKeyframeAnimation *cp = [CAKeyframeAnimation animationWithKeyPath:@"transform.scale"];
        cp.values = @[@0.3, @1.18, @0.96, @1.0];
        cp.keyTimes = @[@0.0, @0.55, @0.82, @1.0];
        cp.duration = 0.45;
        [_checkIcon.layer addAnimation:cp forKey:@"bio.checkpop"];
    } else if (state == 2) {
        // 失败：仅红色 faceid 图标，左右抖动 + 一次错误震动。
        _bioIcon.hidden = NO;
        _bioIcon.image = [UIImage systemImageNamed:@"faceid"] ?: activity.icon;
        _bioIcon.tintColor = red;
        CAKeyframeAnimation *shake = [CAKeyframeAnimation animationWithKeyPath:@"transform.translation.x"];
        shake.values = @[@0, @-9, @9, @-7, @7, @-4, @4, @0];
        shake.duration = 0.5;
        [_bioIcon.layer addAnimation:shake forKey:@"bio.shake"];
        CAKeyframeAnimation *pulse = [CAKeyframeAnimation animationWithKeyPath:@"transform.scale"];
        pulse.values = @[@1.18, @0.94, @1.06, @1.0];
        pulse.duration = 0.5;
        [_bioIcon.layer addAnimation:pulse forKey:@"bio.failpulse"];
    } else {
        // state3：已切到密码键盘页面，仅显示键盘图标。
        _bioIcon.hidden = NO;
        _bioIcon.image = [UIImage systemImageNamed:@"keyboard.fill"] ?: [UIImage systemImageNamed:@"keyboard"];
        _bioIcon.tintColor = white;
        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
        fade.fromValue = @0.1; fade.toValue = @1.0; fade.duration = 0.2;
        [_bioIcon.layer addAnimation:fade forKey:@"bio.kbfade"];
    }
    [self setNeedsLayout];
}

- (void)setExpanded:(BOOL)expanded {
    [super setExpanded:expanded];
    if (!expanded) {
        [self xy_setBaseCompactHidden:YES];
        [self setNeedsLayout];
    }
}

- (CALayer *)iconLayer {
    return _bioIcon.layer ?: self.layer;
}

- (void)startPulse {
    if (_orbView == nil) return;
    CABasicAnimation *breathe = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    breathe.fromValue = @0.90; breathe.toValue = @1.12;
    breathe.duration = 0.85; breathe.autoreverses = YES; breathe.repeatCount = HUGE_VALF;
    [_orbView.layer addAnimation:breathe forKey:@"bio.breathe"];
}

- (void)bounce {
    CAKeyframeAnimation *pop = [CAKeyframeAnimation animationWithKeyPath:@"transform.scale"];
    pop.values = @[@0.55, @1.22, @0.94, @1.06, @1.0];
    pop.keyTimes = @[@0.0, @0.35, @0.6, @0.82, @1.0];
    pop.duration = 0.5;
    [_orbView.layer addAnimation:pop forKey:@"bio.pop"];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (self.expanded) return;
    [self xy_setBaseCompactHidden:YES];
    CGRect b = self.bounds;
    CGFloat w = b.size.width, h = b.size.height;
    CGFloat iconSide = MIN(h - 8.0, 18.0);
    CGFloat pad = 14.0;
    CGFloat x = pad;
    BOOL centered = (_bioState == 2 || _bioState == 3);
    if (centered) x = (w - iconSide) * 0.5;
    CGRect iconFrame = CGRectMake(x, (h - iconSide) * 0.5, iconSide, iconSide);
    _bioIcon.frame = iconFrame;
    _orbView.frame = iconFrame;
    CGPoint c = CGPointMake(iconSide * 0.5, iconSide * 0.5);
    CGFloat r = iconSide * 0.36;
    _orbRing.path = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(c.x - r, c.y - r, r * 2.0, r * 2.0)].CGPath;
    _orbRing.frame = _orbView.bounds;
    _orbRing.position = c;
    CGFloat r2 = r * 0.68;
    _orbRing2.path = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(c.x - r2, c.y - r2, r2 * 2.0, r2 * 2.0)].CGPath;
    _orbRing2.frame = _orbView.bounds;
    _orbRing2.position = c;
    CGFloat cr = iconSide * 0.13;
    _orbCore.path = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(c.x - cr, c.y - cr, cr * 2.0, cr * 2.0)].CGPath;
    _orbCore.frame = _orbView.bounds;
    _orbCore.position = c;
    _checkIcon.frame = _orbView.frame;
    if (centered) {
        _bioLabel.hidden = YES;
        return;
    }
    x += iconSide + 6.0;
    _bioLabel.font = [AxsXiaoyuContentView xy_fontWithSize:14.0 weight:UIFontWeightSemibold];
    CGSize ts = [_bioLabel.text sizeWithAttributes:@{NSFontAttributeName: _bioLabel.font}];
    CGFloat maxW = MAX(8.0, w - x - pad);
    _bioLabel.frame = CGRectMake(x, (h - ts.height) * 0.5, maxW, ts.height + 1.0);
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
    NSArray<NSString *> *titles = self.activity.alertButtons.count ? self.activity.alertButtons : @[@"好"];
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
