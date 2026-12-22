#import "AxsXiaoyuContentView.h"
#import "AxsXiaoyuConfig.h"
#import "AxsXiaoyuIslandView.h"



@implementation AxsXiaoyuContentView {
    UIImageView *_iconView;
    UILabel *_textLabel;
    UILabel *_leadingLabel;
    UIImageView *_artworkView;
    UIView *_levelFill;
    UIStackView *_expandedStack;
    UILabel *_expTitle;
    UILabel *_expSubtitle;
    UIProgressView *_expProgress;
    UIStackView *_buttonRow;
    CADisplayLink *_marqueeLink;
    CGFloat _marqueeOffset;
    BOOL _marqueeNeeded;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        _iconView = [[UIImageView alloc] init];
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        _iconView.tintColor = [UIColor whiteColor];
        [self addSubview:_iconView];

        _artworkView = [[UIImageView alloc] init];
        _artworkView.contentMode = UIViewContentModeScaleAspectFill;
        _artworkView.clipsToBounds = YES;
        _artworkView.layer.cornerRadius = 5.0;
        [self addSubview:_artworkView];

        _levelFill = [[UIView alloc] init];
        _levelFill.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.22];
        [self addSubview:_levelFill];

        _textLabel = [[UILabel alloc] init];
        _textLabel.textColor = [UIColor whiteColor];
        _textLabel.font = [AxsXiaoyuContentView xy_fontWithSize:14.0 weight:UIFontWeightSemibold];
        _textLabel.lineBreakMode = NSLineBreakByClipping;
        _textLabel.clipsToBounds = YES;
        [self addSubview:_textLabel];

        _leadingLabel = [[UILabel alloc] init];
        _leadingLabel.textColor = [UIColor colorWithWhite:0.7 alpha:1.0];
        _leadingLabel.font = [AxsXiaoyuContentView xy_fontWithSize:12.0 weight:UIFontWeightMedium];
        [self addSubview:_leadingLabel];

        [self buildExpandedStack];
    }
    return self;
}

- (void)buildExpandedStack {
    _expandedStack = [[UIStackView alloc] init];
    _expandedStack.axis = UILayoutConstraintAxisVertical;
    _expandedStack.alignment = UIStackViewAlignmentCenter;
    _expandedStack.spacing = 6.0;
    _expandedStack.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_expandedStack];

    _expTitle = [[UILabel alloc] init];
    _expTitle.textColor = [UIColor whiteColor];
    _expTitle.font = [AxsXiaoyuContentView xy_fontWithSize:17.0 weight:UIFontWeightSemibold];
    _expTitle.textAlignment = NSTextAlignmentCenter;
    _expTitle.adjustsFontSizeToFitWidth = YES;

    _expSubtitle = [[UILabel alloc] init];
    _expSubtitle.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
    _expSubtitle.font = [AxsXiaoyuContentView xy_fontWithSize:13.0 weight:UIFontWeightRegular];
    _expSubtitle.textAlignment = NSTextAlignmentCenter;

    _expProgress = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    _expProgress.progressTintColor = [UIColor whiteColor];
    _expProgress.trackTintColor = [UIColor colorWithWhite:1.0 alpha:0.2];
    _expProgress.translatesAutoresizingMaskIntoConstraints = NO;

    _buttonRow = [[UIStackView alloc] init];
    _buttonRow.axis = UILayoutConstraintAxisHorizontal;
    _buttonRow.spacing = 14.0;
    _buttonRow.alignment = UIStackViewAlignmentCenter;
    _buttonRow.distribution = UIStackViewDistributionEqualCentering;

    [_expandedStack addArrangedSubview:_expTitle];
    [_expandedStack addArrangedSubview:_expSubtitle];
    [_expandedStack addArrangedSubview:_expProgress];
    [_expandedStack addArrangedSubview:_buttonRow];
    [NSLayoutConstraint activateConstraints:@[
        [_expandedStack.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
        [_expandedStack.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [_expandedStack.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.leadingAnchor constant:20.0],
        [_expandedStack.trailingAnchor constraintLessThanOrEqualToAnchor:self.trailingAnchor constant:-20.0],
        [_expProgress.widthAnchor constraintEqualToConstant:220.0],
    ]];
    _expandedStack.hidden = YES;
}

+ (UIFont *)xy_fontWithSize:(CGFloat)size weight:(UIFontWeight)weight {
    NSInteger style = (NSInteger)[[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_doubleForKey:@"fontStyle" defaultValue:1.0];
    return [AxsXiaoyuIslandView fontWithStyle:style size:size weight:weight];
}

+ (BOOL)xy_shrinkText {
    return [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"shrinkText" defaultValue:YES];
}

+ (UIColor *)xy_textColorForActivity:(AxsXiaoyuActivity *)activity {
    return activity.textColor ?: [UIColor whiteColor];
}

- (void)configureWithActivity:(AxsXiaoyuActivity *)activity {
    self.activity = activity;
    [self setNeedsLayout];
}

- (CGFloat)expandedHeight {
    return 118.0;
}

- (BOOL)usesCustomExpandedLayout {
    return NO;
}

// 子类（媒体卡）自己画紧凑内容时，隐藏基类的图标/文字/封面/进度，避免两套文字重叠。
- (void)xy_setBaseCompactHidden:(BOOL)hidden {
    for (UIView *v in @[_iconView, _textLabel, _leadingLabel, _levelFill, _artworkView]) {
        v.hidden = hidden;
    }
    for (NSInteger tag = 920; tag <= 923; tag++) {
        [self viewWithTag:tag].hidden = hidden;
    }
}

- (void)setExpanded:(BOOL)expanded {
    _expanded = expanded;
    BOOL custom = [self usesCustomExpandedLayout];
    _expandedStack.hidden = !expanded || custom;
    for (UIView *v in @[_iconView, _textLabel, _leadingLabel, _levelFill, _artworkView]) {
        v.hidden = expanded;
    }
    for (NSInteger tag = 920; tag <= 923; tag++) {
        [self viewWithTag:tag].hidden = expanded;
    }
    if (expanded && !custom) {
        [self renderExpanded];
    }
    [self setNeedsLayout];
}

- (void)renderExpanded {
    AxsXiaoyuActivity *a = self.activity;
    if (a == nil) return;
    _expTitle.text = a.title.length > 0 ? a.title : a.text;
    _expSubtitle.text = a.subtitle ?: a.leadingText;
    _expProgress.hidden = !(a.mediaDuration > 0);
    if (a.mediaDuration > 0) _expProgress.progress = MIN(1.0, a.mediaElapsed / a.mediaDuration);
    for (UIView *v in _buttonRow.arrangedSubviews) [v removeFromSuperview];
    for (NSDictionary *button in a.buttons) {
        NSString *symbol = button[@"symbol"];
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightSemibold];
        [b setImage:[UIImage systemImageNamed:symbol ?: @"circle" withConfiguration:cfg] forState:UIControlStateNormal];
        [b setTintColor:[UIColor whiteColor]];
        [b addTarget:self action:@selector(buttonTapped:) forControlEvents:UIControlEventTouchUpInside];
        b.tag = (NSInteger)_buttonRow.arrangedSubviews.count;
        [b.widthAnchor constraintEqualToConstant:44.0].active = YES;
        [b.heightAnchor constraintEqualToConstant:44.0].active = YES;
        [_buttonRow addArrangedSubview:b];
    }
    _buttonRow.hidden = (a.buttons.count == 0);
}

- (void)buttonTapped:(UIButton *)sender {
    NSInteger index = (NSInteger)sender.tag;
    NSArray *buttons = self.activity.buttons;
    if (index < buttons.count) {
        void (^action)(void) = buttons[index][@"action"];
        if (action) action();
    }
}

- (void)handleTapAtPoint:(CGPoint)point {
    if (!self.expanded) {
        if (self.actionRequest) self.actionRequest(@"expand");
    }
}

#pragma mark - 紧凑态布局

#pragma mark - 走马灯
// 超长文本且不允许缩放时走马灯（样本 DSMarqueeLabel）。
- (void)marqueeTick:(CADisplayLink *)link {
    if (!_marqueeNeeded) return;
    _marqueeOffset += 0.4;
    CGFloat width = _textLabel.bounds.size.width;
    if (_marqueeOffset > width + 20.0) _marqueeOffset = -CGRectGetWidth(self.bounds);
    _textLabel.transform = CGAffineTransformMakeTranslation(-_marqueeOffset, 0);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (self.expanded) return;
    AxsXiaoyuActivity *a = self.activity;
    CGRect bounds = self.bounds;
    CGFloat h = bounds.size.height;
    if (h <= 0 || a == nil) return;

    NSString *ident = a.identifier ?: @"";
    // 音量卡：扬声器图标 + 圆角轨道 + 白色填充条 + 百分比（原生音量条样式）。
    BOOL isVolume = [ident rangeOfString:@"volume"].location != NSNotFound ||
                    (a.icon == nil && a.text == nil && a.title.length == 0 && a.ringProgress > 0.0001);
    if (isVolume) {
        for (UIView *v in @[_iconView, _artworkView, _textLabel, _leadingLabel, _levelFill]) v.hidden = YES;
        [self layoutVolumeWithLevel:MIN(1.0, MAX(0.0, a.ringProgress)) bounds:bounds];
        _marqueeNeeded = NO;
        _textLabel.transform = CGAffineTransformIdentity;
        return;
    }
    for (NSInteger tag = 920; tag <= 923; tag++) [self viewWithTag:tag].hidden = YES;

    BOOL hasArtwork = (a.artwork != nil);
    CGFloat iconSide = hasArtwork ? MIN(h - 10.0, 22.0) : MIN(h - 8.0, 17.0);
    CGFloat pad = 14.0;
    CGFloat x = pad;
    UIImage *resolvedIcon = a.icon;
    UIColor *resolvedTint = a.tintColor ?: [UIColor whiteColor];
    NSInteger tintTag = 0;
    // 静音 / 铃声：无 icon 时按静音态自绘铃铛（静音红标）。
    if (resolvedIcon == nil && ([ident rangeOfString:@"ringer"].location != NSNotFound || a.mutedOn)) {
        resolvedIcon = [UIImage systemImageNamed:(a.mutedOn ? @"bell.slash.fill" : @"bell.fill")];
        if (a.mutedOn) { resolvedTint = [UIColor systemRedColor]; tintTag = 1; }
    }
    // 电池卡：无 icon 时按电量选电池符号，充电叠加闪电色。
    if (resolvedIcon == nil && ([ident rangeOfString:@"battery"].location != NSNotFound || a.batteryPercent > 0.0001)) {
        CGFloat p = MAX(0.0, MIN(1.0, a.batteryPercent));
        NSString *sym = p <= 0.125 ? @"battery.0" : (p <= 0.375 ? @"battery.25" : (p <= 0.625 ? @"battery.50" : (p <= 0.875 ? @"battery.75" : @"battery.100")));
        if (a.batteryCharging) resolvedTint = [UIColor systemGreenColor];
        resolvedIcon = [UIImage systemImageNamed:sym] ?: [UIImage systemImageNamed:@"battery.100"];
    }
    // 手电筒兜底。
    if (resolvedIcon == nil && [ident rangeOfString:@"flashlight"].location != NSNotFound) {
        resolvedIcon = [UIImage systemImageNamed:@"flashlight.on.fill"];
        resolvedTint = [UIColor systemYellowColor];
    }
    if (hasArtwork) {
        _artworkView.image = a.artwork;
        _artworkView.frame = CGRectMake(x, (h - iconSide) * 0.5, iconSide, iconSide);
        x += iconSide + 6.0;
    } else if (resolvedIcon != nil || a.text.length > 0 || a.title.length > 0) {
        _iconView.image = resolvedIcon ?: [UIImage systemImageNamed:@"info.circle"];
        _iconView.tintColor = resolvedTint;
        _iconView.frame = CGRectMake(x, (h - iconSide) * 0.5, iconSide, iconSide);
        _iconView.hidden = (resolvedIcon == nil && a.text.length == 0 && a.title.length == 0);
        x += iconSide + 6.0;
    }
    _iconView.hidden = hasArtwork || (_iconView.image == nil);
    _artworkView.hidden = !hasArtwork;

    NSString *text = a.shortText.length > 0 ? a.shortText : a.text;
    if (text.length == 0) text = a.title;
    if (text.length == 0 && a.subtitle.length > 0) text = a.subtitle;
    _textLabel.textColor = (tintTag == 1) ? [UIColor systemRedColor] : [AxsXiaoyuContentView xy_textColorForActivity:a];
    _textLabel.font = [AxsXiaoyuContentView xy_fontWithSize:(h < 28 ? 12.0 : 14.0) weight:UIFontWeightSemibold];
    CGFloat maxTextWidth = CGRectGetMaxX(bounds) - pad - x;
    CGSize textSize = [text sizeWithAttributes:@{NSFontAttributeName: _textLabel.font}];
    if (textSize.width > maxTextWidth) {
        if ([AxsXiaoyuContentView xy_shrinkText]) {
            CGFloat scale = MAX(0.7, maxTextWidth / textSize.width);
            _textLabel.font = [UIFont fontWithDescriptor:_textLabel.font.fontDescriptor size:_textLabel.font.pointSize * scale];
            textSize = [text sizeWithAttributes:@{NSFontAttributeName: _textLabel.font}];
        }
    }
    _textLabel.text = text;
    _textLabel.frame = CGRectMake(x, (h - textSize.height) * 0.5, MIN(textSize.width + 1.0, maxTextWidth), textSize.height + 1.0);
    // 超长文本且不允许缩放时走马灯（样本 DSMarqueeLabel）。
    if (textSize.width <= CGRectGetWidth(self.bounds) - 28.0 || [AxsXiaoyuContentView xy_shrinkText]) {
        _marqueeNeeded = NO;
        _textLabel.transform = CGAffineTransformIdentity;
    } else {
        _marqueeNeeded = YES;
        if (_marqueeLink == nil) {
            _marqueeLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(marqueeTick:)];
            [_marqueeLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
        }
    }
    if (x <= pad) { // 仅文本
        _textLabel.frame = CGRectMake((bounds.size.width - textSize.width) * 0.5, (h - textSize.height) * 0.5, MIN(textSize.width + 1.0, maxTextWidth), textSize.height + 1.0);
    }

    // 走在前面的文本（计时器剩余时间等）紧贴文字左侧。
    _leadingLabel.text = a.leadingText;
    if (a.leadingText.length > 0) {
        CGSize ls = [a.leadingText sizeWithAttributes:@{NSFontAttributeName: _leadingLabel.font}];
        _leadingLabel.frame = CGRectMake(x - ls.width - 6.0, (h - ls.height) * 0.5, ls.width, ls.height);
    }

    // 电平填充：从左侧按比例铺到图标下方（样本 layoutLevelFillAura）。
    _levelFill.hidden = !(a.level > 0.0);
    if (a.level > 0.0) {
        _levelFill.frame = CGRectMake(0.0, h - 3.0, bounds.size.width * MIN(1.0, a.level), 3.0);
    }
}



- (void)layoutVolumeWithLevel:(CGFloat)level bounds:(CGRect)bounds {
    CGFloat h = bounds.size.height, w = bounds.size.width;
    UIImageView *icon = (UIImageView *)[self viewWithTag:920];
    if (icon == nil) {
        icon = [[UIImageView alloc] init];
        icon.tag = 920;
        icon.contentMode = UIViewContentModeScaleAspectFit;
        [self addSubview:icon];
    }
    UIView *track = [self viewWithTag:921];
    if (track == nil) {
        track = [[UIView alloc] init];
        track.tag = 921;
        track.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.22];
        track.layer.cornerRadius = 2.5;
        track.clipsToBounds = YES;
        [self addSubview:track];
    }
    UIView *fill = [self viewWithTag:922];
    if (fill == nil) {
        fill = [[UIView alloc] init];
        fill.tag = 922;
        fill.backgroundColor = [UIColor whiteColor];
        fill.layer.cornerRadius = 2.5;
        [track addSubview:fill];
    }
    UILabel *label = (UILabel *)[self viewWithTag:923];
    if (label == nil) {
        label = [[UILabel alloc] init];
        label.tag = 923;
        label.textColor = [UIColor whiteColor];
        label.font = [AxsXiaoyuContentView xy_fontWithSize:12.0 weight:UIFontWeightSemibold];
        label.textAlignment = NSTextAlignmentRight;
        [self addSubview:label];
    }
    for (UIView *v in @[icon, track, label]) v.hidden = NO;
    fill.hidden = NO;
    NSString *sym = level <= 0.001 ? @"speaker.slash.fill" : (level < 0.34 ? @"speaker.fill" : (level < 0.67 ? @"speaker.wave.1.fill" : @"speaker.wave.2.fill"));
    icon.image = [UIImage systemImageNamed:sym] ?: [UIImage systemImageNamed:@"speaker.wave.2.fill"];
    icon.tintColor = [UIColor whiteColor];
    CGFloat iconSide = 17.0;
    icon.frame = CGRectMake(14.0, (h - iconSide) * 0.5, iconSide, iconSide);
    label.text = a_pct_text(level);
    CGFloat labelW = 38.0;
    label.frame = CGRectMake(w - 14.0 - labelW, 0.0, labelW, h);
    CGFloat trackX = CGRectGetMaxX(icon.frame) + 7.0;
    CGFloat trackW = MAX(10.0, CGRectGetMinX(label.frame) - 7.0 - trackX);
    track.frame = CGRectMake(trackX, (h - 5.0) * 0.5, trackW, 5.0);
    fill.frame = CGRectMake(0.0, 0.0, trackW * level, 5.0);
}

static NSString *a_pct_text(CGFloat level) {
    return [NSString stringWithFormat:@"%ld%%", (long)lround(level * 100.0)];
}

- (void)dealloc {
    [_marqueeLink invalidate];
}

@end
