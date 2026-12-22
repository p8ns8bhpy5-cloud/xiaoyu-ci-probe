#import "AxsXiaoyuContentView.h"
#import "AxsXiaoyuConfig.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <QuartzCore/QuartzCore.h>

// ---------------------------------------------------------------------------
// 音乐（对应样本 DSMediaContentView）：紧凑 = 封面 + 波形 + 歌名；
// 展开 = 大封面 + 歌名 / 艺人 + 进度 + 上一首 / 播放 / 下一首。
// 展开态全部采用 frame 布局（避免在旋转/弹簧动画期间 Auto Layout 反复重建子视图）。
// ---------------------------------------------------------------------------
@interface AxsXiaoyuMediaContentView : AxsXiaoyuContentView
@end

@implementation AxsXiaoyuMediaContentView {
    CAGradientLayer *_compactProgressGradient;
    NSTimer *_progressTimer;
    NSTimer *_lyricTimer;
    CGFloat _lyricScrollX;
    NSTimeInterval _baselineElapsed;
    NSTimeInterval _baselineTime;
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
    for (NSInteger tag = 901; tag <= 905; tag++) {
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
        [self stopProgressTimer];
        [self stopLyricTimer];
        [self buildExpandedMediaIfNeeded];
    }
    [self hiddenForExpanded:expanded];
    [self setNeedsLayout];
}

- (void)configureWithActivity:(AxsXiaoyuActivity *)activity {
    [super configureWithActivity:activity];
    _baselineElapsed = activity.mediaElapsed;
    _baselineTime = CACurrentMediaTime();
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
    CGFloat rightPad = 10.0;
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
    if (a.artwork != nil) {
        x += side + 6.0;
        if ([self artGlow]) {
            art.layer.shadowColor = a.tintColor ? a.tintColor.CGColor : [UIColor whiteColor].CGColor;
            art.layer.shadowOpacity = 0.6;
            art.layer.shadowRadius = 6.0;
            art.layer.shadowOffset = CGSizeZero;
        }
    }

    self.clipsToBounds = YES;

    UILabel *oldLabel = [self viewWithTag:902] ?: [[UILabel alloc] init];
    UILabel *newLabel = [self viewWithTag:905] ?: [[UILabel alloc] init];
    oldLabel.tag = 902;
    newLabel.tag = 905;
    for (UILabel *label in @[oldLabel, newLabel]) {
        if (label.superview != self) {
            label.translatesAutoresizingMaskIntoConstraints = YES;
            label.textColor = [UIColor whiteColor];
            label.lineBreakMode = NSLineBreakByClipping;
            label.clipsToBounds = NO;
            [self addSubview:label];
        }
    }
    NSString *lyric = a.lyric.length > 0 ? a.lyric : (a.title.length > 0 ? a.title : a.subtitle);
    if (![newLabel.text isEqualToString:lyric]) {
        if (newLabel.text.length > 0) {
            oldLabel.text = newLabel.text;
            oldLabel.alpha = 1.0;
            oldLabel.hidden = NO;
            newLabel.text = lyric;
            newLabel.alpha = 0.0;
            [UIView animateWithDuration:0.28 delay:0.0 options:UIViewAnimationOptionCurveEaseInOut animations:^{
                oldLabel.alpha = 0.0;
                newLabel.alpha = 1.0;
            } completion:nil];
        } else {
            oldLabel.text = nil;
            oldLabel.hidden = YES;
            newLabel.text = lyric;
            newLabel.alpha = 1.0;
        }
        _lyricScrollX = 0.0;
    }

    UIFont *lyricFont = [AxsXiaoyuContentView xy_fontWithSize:12.5 weight:UIFontWeightSemibold];
    oldLabel.font = lyricFont;
    newLabel.font = lyricFont;

    CGFloat maxW = MAX(20.0, w - rightPad - x);
    CGSize oldSize = [oldLabel.text sizeWithAttributes:@{NSFontAttributeName: lyricFont}];
    CGSize newSize = [newLabel.text sizeWithAttributes:@{NSFontAttributeName: lyricFont}];
    CGFloat gap = 18.0;
    BOOL showOld = !oldLabel.hidden && oldLabel.text.length > 0;
    CGFloat oldW = showOld ? oldSize.width : 0.0;
    CGFloat newW = newSize.width;
    CGFloat totalW = showOld ? oldW + gap + newW : newW;

    CGFloat labelH = MAX(15.0, newSize.height + 1.0);
    CGRect lyricRect = CGRectMake(x, 4.0, maxW, labelH);
    if (totalW <= maxW) {
        _lyricScrollX = 0.0;
        oldLabel.frame = CGRectMake(lyricRect.origin.x, lyricRect.origin.y, oldW, labelH);
        newLabel.frame = CGRectMake(lyricRect.origin.x + (showOld ? oldW + gap : 0.0), lyricRect.origin.y, newW, labelH);
        [self stopLyricTimer];
    } else {
        CGFloat offset = _lyricScrollX;
        if (showOld && offset >= oldW + gap) {
            oldLabel.hidden = YES;
            showOld = NO;
            offset = 0.0;
            _lyricScrollX = 0.0;
        }
        oldLabel.frame = CGRectMake(lyricRect.origin.x - offset, lyricRect.origin.y, oldW, labelH);
        CGFloat newX = lyricRect.origin.x + (showOld ? oldW + gap : 0.0) - offset;
        if (!showOld && newX + newW <= lyricRect.origin.x) {
            offset = 0.0;
            _lyricScrollX = 0.0;
            newX = lyricRect.origin.x;
        }
        newLabel.frame = CGRectMake(newX, lyricRect.origin.y, newW, labelH);
        [self startLyricTimer];
    }

    // 荧光渐变进度线放在歌词下方：跟随当前播放进度。
    UIView *track = [self viewWithTag:903] ?: [[UIView alloc] init];
    track.tag = 903;
    if (track.superview != self) {
        track.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.18];
        track.layer.cornerRadius = 0.75;
        track.clipsToBounds = YES;
        track.translatesAutoresizingMaskIntoConstraints = YES;
        [self addSubview:track];
    }
    UIView *fill = [self viewWithTag:904] ?: [[UIView alloc] init];
    fill.tag = 904;
    if (fill.superview != track) {
        fill.backgroundColor = [UIColor clearColor];
        fill.layer.cornerRadius = 0.75;
        fill.translatesAutoresizingMaskIntoConstraints = YES;
        [track addSubview:fill];
        _compactProgressGradient = [CAGradientLayer layer];
        _compactProgressGradient.startPoint = CGPointMake(0.0, 0.5);
        _compactProgressGradient.endPoint = CGPointMake(1.0, 0.5);
        [fill.layer addSublayer:_compactProgressGradient];
    }
    CGFloat lineY = MIN(CGRectGetMaxY(lyricRect) + 2.0, h - 3.5);
    track.frame = CGRectMake(x, lineY, maxW, 1.5);
    NSTimeInterval elapsed = a.mediaElapsed;
    if (a.playing && a.mediaDuration > 0.0) {
        elapsed = _baselineElapsed + (CACurrentMediaTime() - _baselineTime) * MAX(0.0, a.mediaRate);
    }
    CGFloat progress = (a.mediaDuration > 0.0) ? MIN(1.0, MAX(0.0, elapsed / a.mediaDuration)) : 0.0;
    CGFloat fillW = maxW * progress;
    fill.frame = CGRectMake(0.0, 0.0, fillW, 1.5);
    _compactProgressGradient.frame = fill.bounds;
    UIColor *glow = a.tintColor ?: [UIColor whiteColor];
    _compactProgressGradient.colors = @[
        (__bridge id)glow.CGColor,
        (__bridge id)[UIColor whiteColor].CGColor,
    ];
    _compactProgressGradient.locations = @[@0.0, @1.0];
    track.layer.shadowColor = glow.CGColor;
    track.layer.shadowOpacity = 0.35;
    track.layer.shadowRadius = 3.0;
    track.layer.shadowOffset = CGSizeZero;

    if (a.playing && a.mediaDuration > 0.0) {
        [self startProgressTimer];
    } else {
        [self stopProgressTimer];
    }
}

- (BOOL)artGlow {
    return [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"musicGlow" defaultValue:YES];
}

- (void)startProgressTimer {
    if (_progressTimer != nil) return;
    __weak typeof(self) weakSelf = self;
    _progressTimer = [NSTimer scheduledTimerWithTimeInterval:0.3 repeats:YES block:^(NSTimer *timer) {
        [weakSelf setNeedsLayout];
    }];
}

- (void)stopProgressTimer {
    [_progressTimer invalidate];
    _progressTimer = nil;
}

- (void)startLyricTimer {
    if (_lyricTimer != nil) return;
    __weak typeof(self) weakSelf = self;
    _lyricTimer = [NSTimer scheduledTimerWithTimeInterval:0.08 repeats:YES block:^(NSTimer *timer) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf == nil) return;
        strongSelf->_lyricScrollX += 2.2;
        [strongSelf setNeedsLayout];
    }];
}

- (void)stopLyricTimer {
    [_lyricTimer invalidate];
    _lyricTimer = nil;
}

- (void)dealloc {
    [self stopProgressTimer];
    [self stopLyricTimer];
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

static NSArray<UIImage *> *AxsXiaoyuSmileFrames(void) {
    static NSArray<UIImage *> *frames = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSMutableArray<UIImage *> *arr = [NSMutableArray arrayWithCapacity:51];
        NSArray<NSString *> *dirs = @[
            @"/var/jb/Library/Application Support/AxsXiaoyu/smile",
            @"/Library/Application Support/AxsXiaoyu/smile",
        ];
        for (NSUInteger i = 0; i <= 50; i++) {
            UIImage *img = nil;
            NSString *name = [NSString stringWithFormat:@"frame-%lu.png", (unsigned long)i];
            for (NSString *dir in dirs) {
                img = [UIImage imageWithContentsOfFile:[dir stringByAppendingPathComponent:name]];
                if (img != nil) break;
            }
            if (img != nil) [arr addObject:[img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
        }
        frames = [arr copy];
    });
    return frames ?: @[];
}

@implementation AxsXiaoyuBiometricContentView {
    UIImageView *_bioIcon;
    UILabel *_bioLabel;
    NSInteger _bioState;
}

- (void)axs_buildBioSubviewsIfNeeded {
    if (_bioIcon != nil) return;
    // 素材包的锁头/笑脸动画图标 + 三态文字（面容识别 / 识别成功 / 识别失败）；未识别时只常驻锁头。
    _bioIcon = [[UIImageView alloc] init];
    _bioIcon.contentMode = UIViewContentModeScaleAspectFit;
    _bioIcon.tag = 903;
    [self addSubview:_bioIcon];
    _bioLabel = [[UILabel alloc] init];
    _bioLabel.textAlignment = NSTextAlignmentLeft;
    _bioLabel.lineBreakMode = NSLineBreakByClipping;
    _bioLabel.hidden = YES;
    [self addSubview:_bioLabel];
}

- (void)configureWithActivity:(AxsXiaoyuActivity *)activity {
    [super configureWithActivity:activity];
    [self axs_buildBioSubviewsIfNeeded];
    NSInteger oldState = _bioState;
    NSInteger state = activity.biometricState;
    _bioState = state;

    if (oldState != state) {
        [_bioIcon.layer removeAllAnimations];
        _bioIcon.transform = CGAffineTransformIdentity;
        _bioIcon.alpha = 1.0;
    }
    NSArray<UIImage *> *frames = AxsXiaoyuSmileFrames();
    UIImage *lockIcon = frames.count ? frames.firstObject : nil;
    UIImage *smileIcon = frames.count ? frames.lastObject : nil;
    if (lockIcon == nil) lockIcon = [UIImage systemImageNamed:@"lock.fill"] ?: [UIImage systemImageNamed:@"faceid"];
    if (smileIcon == nil) smileIcon = [UIImage systemImageNamed:@"face.smiling"] ?: lockIcon;
    UIColor *white = [UIColor whiteColor];
    UIColor *red = [UIColor systemRedColor];
    UIColor *green = [UIColor colorWithRed:0.25 green:1.0 blue:0.56 alpha:1.0];
    _bioIcon.hidden = NO;
    _bioIcon.transform = CGAffineTransformIdentity;
    _bioIcon.alpha = 1.0;
    _bioLabel.hidden = YES;

    if (state == 0) {
        // 识别中：锁头呼吸 + 「面容识别」。
        _bioIcon.image = lockIcon;
        _bioIcon.tintColor = white;
        _bioLabel.text = activity.title.length ? activity.title : @"面容识别";
        _bioLabel.textColor = white;
        _bioLabel.hidden = NO;
        if (oldState != 0 || [_bioIcon.layer animationForKey:@"bio.breathe"] == nil) {
            CABasicAnimation *breathe = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
            breathe.fromValue = @0.86; breathe.toValue = @1.10;
            breathe.duration = 1.0; breathe.autoreverses = YES; breathe.repeatCount = HUGE_VALF;
            breathe.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
            [_bioIcon.layer addAnimation:breathe forKey:@"bio.breathe"];
            CABasicAnimation *glow = [CABasicAnimation animationWithKeyPath:@"opacity"];
            glow.fromValue = @0.72; glow.toValue = @1.0;
            glow.duration = 1.0; glow.autoreverses = YES; glow.repeatCount = HUGE_VALF;
            glow.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
            [_bioIcon.layer addAnimation:glow forKey:@"bio.breathalpha"];
        }
    } else if (state == 1) {
        // 识别成功：按素材包 51 帧从锁头变成笑脸并停留 + 「识别成功」。
        _bioIcon.image = smileIcon;
        _bioIcon.tintColor = white;
        _bioLabel.text = activity.title.length ? activity.title : @"识别成功";
        _bioLabel.textColor = green;
        _bioLabel.hidden = NO;
        if (oldState != 1) {
            if (frames.count >= 2) {
                NSMutableArray *values = [NSMutableArray arrayWithCapacity:frames.count];
                NSMutableArray<NSNumber *> *times = [NSMutableArray arrayWithCapacity:frames.count];
                for (NSUInteger i = 0; i < frames.count; i++) {
                    [values addObject:(__bridge id)frames[i].CGImage];
                    [times addObject:@((CGFloat)i / 60.0)];
                }
                CAKeyframeAnimation *morph = [CAKeyframeAnimation animationWithKeyPath:@"contents"];
                morph.values = values;
                morph.keyTimes = times;
                morph.duration = 1.0;
                morph.calculationMode = kCAAnimationDiscrete;
                morph.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
                [_bioIcon.layer addAnimation:morph forKey:@"bio.morph"];
            } else {
                CAKeyframeAnimation *pop = [CAKeyframeAnimation animationWithKeyPath:@"transform.scale"];
                pop.values = @[@0.86, @1.10, @0.98, @1.0];
                pop.duration = 0.35;
                [_bioIcon.layer addAnimation:pop forKey:@"bio.smilepop"];
            }
        }
    } else if (state == 2) {
        // 识别失败：红色锁头居中抖动 + 「识别失败」。
        _bioIcon.image = lockIcon;
        _bioIcon.tintColor = red;
        _bioLabel.text = activity.title.length ? activity.title : @"识别失败";
        _bioLabel.textColor = red;
        _bioLabel.hidden = NO;
        if (oldState != 2 || [_bioIcon.layer animationForKey:@"bio.shake"] == nil) {
            CAKeyframeAnimation *shake = [CAKeyframeAnimation animationWithKeyPath:@"transform.translation.x"];
            shake.values = @[@0, @-8, @8, @-6, @6, @-3, @3, @0];
            shake.duration = 0.45;
            [_bioIcon.layer addAnimation:shake forKey:@"bio.shake"];
            CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
            fade.fromValue = @0.1; fade.toValue = @1.0; fade.duration = 0.18;
            [_bioIcon.layer addAnimation:fade forKey:@"bio.failfade"];
        }
    } else {
        // 4/其他：锁屏常驻锁头，居中、静止、无文字。
        _bioIcon.image = lockIcon;
        _bioIcon.tintColor = white;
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

- (CALayer *)iconLayer { return _bioIcon.layer ?: self.layer; }
- (void)startPulse { }
- (void)bounce {
    CAKeyframeAnimation *pop = [CAKeyframeAnimation animationWithKeyPath:@"transform.scale"];
    pop.values = @[@0.86, @1.10, @0.98, @1.0];
    pop.duration = 0.3;
    [_bioIcon.layer addAnimation:pop forKey:@"bio.smilepop"];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (self.expanded) return;
    [self xy_setBaseCompactHidden:YES];
    CGRect b = self.bounds;
    CGFloat w = b.size.width, h = b.size.height;
    // 图标加大到接近内容区全高（约30pt高），文字与图标作为一组整体水平居中。
    CGFloat iconH = MIN(h - 3.0, 30.0);
    CGFloat iconW = iconH * 147.0 / 132.0;
    BOOL showLabel = (_bioLabel.hidden == NO && _bioLabel.text.length > 0 && _bioState != 4);
    if (!showLabel) {
        _bioLabel.hidden = YES;
        _bioIcon.frame = CGRectMake((w - iconW) * 0.5, (h - iconH) * 0.5, iconW, iconH);
        return;
    }
    _bioLabel.font = [AxsXiaoyuContentView xy_fontWithSize:15.0 weight:UIFontWeightSemibold];
    CGSize ts = [_bioLabel.text sizeWithAttributes:@{NSFontAttributeName: _bioLabel.font}];
    CGFloat gap = 5.0;
    CGFloat total = iconW + gap + ts.width;
    CGFloat x0 = MAX(0.0, (w - total) * 0.5);
    _bioIcon.frame = CGRectMake(x0, (h - iconH) * 0.5, iconW, iconH);
    _bioLabel.frame = CGRectMake(x0 + iconW + gap, (h - ts.height) * 0.5, ts.width + 2.0, ts.height + 1.0);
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
