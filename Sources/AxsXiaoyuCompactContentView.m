#import "AxsXiaoyuCompactContentView.h"
#import "AxsXiaoyuActivity.h"

@interface AxsXiaoyuCompactContentView ()
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UIView *textStack;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) NSLayoutConstraint *subtitleTopConstraint;
@property (nonatomic, strong) NSLayoutConstraint *iconWidthConstraint;
@property (nonatomic, assign) CGFloat batteryPercent;
@property (nonatomic, assign) BOOL batteryCharging;
@property (nonatomic, strong) CAShapeLayer *batteryOutlineLayer;
@property (nonatomic, strong) CAShapeLayer *batteryFillLayer;
@property (nonatomic, strong) UIImageView *boltView;
@property (nonatomic, strong) UILabel *batteryPercentLabel;
// 音量原生长条：轨道 + 白色填充段。
@property (nonatomic, strong) UIView *volumeTrack;
@property (nonatomic, strong) UIView *volumeFill;
@property (nonatomic, assign) CGFloat volumeLevel;
// 当前活动类型（电池 / 音量 / 静音 / 普通）。
@property (nonatomic, copy) NSString *cardKind;
@end

@implementation AxsXiaoyuCompactContentView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _iconView = [[UIImageView alloc] init];
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        _iconView.translatesAutoresizingMaskIntoConstraints = NO;

        _textStack = [[UIView alloc] init];
        _textStack.translatesAutoresizingMaskIntoConstraints = NO;

        _titleLabel = [[UILabel alloc] init];
        _titleLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];
        _titleLabel.textColor = [UIColor whiteColor];
        _titleLabel.textAlignment = NSTextAlignmentRight;
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _titleLabel.translatesAutoresizingMaskIntoConstraints = NO;

        _subtitleLabel = [[UILabel alloc] init];
        _subtitleLabel.font = [UIFont systemFontOfSize:10.5 weight:UIFontWeightRegular];
        _subtitleLabel.textColor = [UIColor colorWithWhite:0.72 alpha:1.0];
        _subtitleLabel.textAlignment = NSTextAlignmentRight;
        _subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _subtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;

        [self addSubview:_iconView];
        [self addSubview:_textStack];
        [_textStack addSubview:_titleLabel];
        [_textStack addSubview:_subtitleLabel];

        // 原生音量长条：深灰轨道 + 白色填充段；填充层不挂自动约束，纯 frame 按电平比例绘制，
        // 避免 auto 约束把填充宽度压成近 0（白色段不显示）。
        _volumeTrack = [[UIView alloc] init];
        _volumeTrack.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.22];
        _volumeTrack.layer.cornerRadius = 2.5;
        _volumeTrack.layer.masksToBounds = YES;
        _volumeTrack.translatesAutoresizingMaskIntoConstraints = NO;
        _volumeFill = [[UIView alloc] init];
        _volumeFill.backgroundColor = [UIColor whiteColor];
        _volumeFill.layer.cornerRadius = 2.0;
        [self addSubview:_volumeTrack];
        [_volumeTrack addSubview:_volumeFill];
        _volumeTrack.hidden = YES;

        [NSLayoutConstraint activateConstraints:@[
            [_volumeTrack.leadingAnchor constraintEqualToAnchor:_iconView.trailingAnchor constant:10.0],
            [_volumeTrack.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [_volumeTrack.widthAnchor constraintEqualToConstant:64.0],
            [_volumeTrack.heightAnchor constraintEqualToConstant:5.0],
        ]];

        self.subtitleTopConstraint = [_subtitleLabel.topAnchor constraintEqualToAnchor:_titleLabel.bottomAnchor constant:1.5];

        [NSLayoutConstraint activateConstraints:@[
            // 转向箭头固定靠左，垂直居中。
            [_iconView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:12.0],
            [_iconView.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            (self.iconWidthConstraint = [_iconView.widthAnchor constraintEqualToConstant:20.0]),
            [_iconView.heightAnchor constraintEqualToConstant:20.0],

            // 文字两行整体在岛内垂直居中，不随岛高靠上或靠下。
            [_textStack.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [_textStack.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-12.0],
            [_textStack.leadingAnchor constraintGreaterThanOrEqualToAnchor:_iconView.trailingAnchor constant:8.0],

            [_titleLabel.topAnchor constraintEqualToAnchor:_textStack.topAnchor],
            [_titleLabel.trailingAnchor constraintEqualToAnchor:_textStack.trailingAnchor],
            [_titleLabel.leadingAnchor constraintEqualToAnchor:_textStack.leadingAnchor],

            self.subtitleTopConstraint,
            [_subtitleLabel.trailingAnchor constraintEqualToAnchor:_textStack.trailingAnchor],
            [_subtitleLabel.leadingAnchor constraintEqualToAnchor:_textStack.leadingAnchor],
            [_subtitleLabel.bottomAnchor constraintEqualToAnchor:_textStack.bottomAnchor],
        ]];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = self.bounds.size.height;
    BOOL hasSub = self.subtitleLabel.text.length > 0;
    CGFloat titleSize, subSize, gap;
    if (h >= 38.0) {
        titleSize = 13.5; subSize = 10.5; gap = 1.5;
    } else if (h >= 30.0) {
        titleSize = 12.0; subSize = 9.5; gap = 1.0;
    } else {
        titleSize = 11.5; subSize = 9.0; gap = 0.5;
    }
    // 静音/铃声卡文字单独放大一档并加粗。
    BOOL isRingerCard = [self.cardKind isEqualToString:@"ringer"];
    if (isRingerCard) {
        titleSize += 1.5; subSize += 1.0;
    }
    self.titleLabel.font = [UIFont systemFontOfSize:titleSize weight:isRingerCard ? UIFontWeightBold : UIFontWeightSemibold];
    self.subtitleLabel.font = [UIFont systemFontOfSize:subSize weight:isRingerCard ? UIFontWeightSemibold : UIFontWeightRegular];
    self.subtitleTopConstraint.constant = hasSub ? gap : 0.0;
    if (self.batteryOutlineLayer != nil) {
        [self layoutBatteryIcon];
    }
    if (!self.volumeTrack.hidden) {
        // 白色填充直接覆盖整个灰色轨道（同高同圆角、不留灰边），按音量比例从左铺满。
        CGFloat trackW = self.volumeTrack.bounds.size.width;
        CGFloat trackH = self.volumeTrack.bounds.size.height;
        CGFloat fillW = MAX(0.0, trackW * self.volumeLevel);
        self.volumeFill.frame = CGRectMake(0.0, 0.0, fillW, trackH);
        self.volumeFill.layer.cornerRadius = self.volumeTrack.layer.cornerRadius;
    }
}

- (void)configureWithActivity:(AxsXiaoyuActivity *)activity {
    NSString *ident = activity.identifier ?: @"";
    BOOL isBattery = [ident containsString:@"battery"] || activity.batteryPercent > 0;
    BOOL isVolume = [ident containsString:@"volume"];
    BOOL isRinger = [ident containsString:@"ringer"];

    // 清掉上一类型残留的子视图 / 层。
    [self teardownCardKind];

    if (isBattery) {
        self.cardKind = @"battery";
        self.batteryPercent = activity.batteryPercent;
        self.batteryCharging = activity.batteryCharging;
        _iconView.image = nil;
        _volumeTrack.hidden = YES;
        _textStack.hidden = NO;
        self.iconWidthConstraint.constant = 38.0;
        [self setupBatteryLayers];
    } else if (isVolume) {
        self.cardKind = @"volume";
        self.volumeLevel = MAX(0.0, MIN(1.0, activity.ringProgress));
        _iconView.image = [UIImage systemImageNamed:@"speaker.wave.2.fill"
            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:15.0
                                  weight:UIImageSymbolWeightSemibold]];
        _iconView.tintColor = [UIColor whiteColor];
        _iconView.hidden = NO;
        _textStack.hidden = YES;
        _volumeTrack.hidden = NO;
        [self setNeedsLayout];
    } else if (isRinger) {
        self.cardKind = @"ringer";
        NSString *bellName = activity.mutedOn ? @"bell.slash.fill" : @"bell.fill";
        UIImage *bell = [UIImage systemImageNamed:bellName
            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16.0
                                  weight:UIImageSymbolWeightSemibold]];
        if (bell == nil) {
            bell = [UIImage systemImageNamed:@"bell.fill"
                withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16.0
                                      weight:UIImageSymbolWeightSemibold]];
        }
        _iconView.image = bell;
        _iconView.tintColor = activity.mutedOn
            ? [UIColor colorWithRed:1.0 green:0.23 blue:0.19 alpha:1.0]
            : [UIColor whiteColor];
        _iconView.hidden = NO;
        _volumeTrack.hidden = YES;
        _textStack.hidden = NO;
        // 图标脉冲动画（对齐原生铃铛动效）。
        if (activity.pulsesIcon) [self startIconPulse];
    } else {
        self.cardKind = @"info";
        UIImage *glyph = nil;
        if (activity.leadingText.length > 0) {
            glyph = [self turnImageForName:activity.leadingText];
        }
        if (glyph == nil) {
            glyph = activity.icon;
        }
        _iconView.image = glyph;
        _iconView.hidden = (glyph == nil);
        if (glyph != nil) {
            _iconView.tintColor = activity.tintColor ?: [UIColor whiteColor];
        }
        if (activity.pulsesIcon) [self startIconPulse];
        [self.boltView removeFromSuperview];
        self.boltView = nil;
        _volumeTrack.hidden = YES;
        _textStack.hidden = NO;
    }

    NSString *title = activity.title.length > 0 ? activity.title
        : (activity.shortText.length > 0 ? activity.shortText : activity.text);
    _titleLabel.text = title;
    _subtitleLabel.text = activity.subtitle.length > 0 ? activity.subtitle : nil;
    _subtitleLabel.hidden = _subtitleLabel.text == nil;
    [self setNeedsLayout];
}

/// 切换活动类型时移除上一类型的电池层 / 脉冲动画，避免图层残留。
- (void)teardownCardKind {
    [self.batteryOutlineLayer removeFromSuperlayer];
    [self.batteryFillLayer removeFromSuperlayer];
    self.batteryOutlineLayer = nil;
    self.batteryFillLayer = nil;
    [self.boltView removeFromSuperview];
    self.boltView = nil;
    [self.batteryPercentLabel removeFromSuperview];
    self.batteryPercentLabel = nil;
    self.iconWidthConstraint.constant = 20.0;
    [_iconView.layer removeAnimationForKey:@"axsPulse"];
}

/// 图标缩放脉冲叠加左右轻摇，模拟原生静音铃铛出现动效。
- (void)startIconPulse {
    CABasicAnimation *scale = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    scale.fromValue = @(1.0);
    scale.toValue = @(1.12);
    scale.duration = 0.18;
    scale.autoreverses = YES;
    scale.repeatCount = 2;

    CABasicAnimation *swing = [CABasicAnimation animationWithKeyPath:@"transform.rotation"];
    swing.fromValue = @(-0.18);
    swing.toValue = @(0.18);
    swing.duration = 0.16;
    swing.autoreverses = YES;
    swing.repeatCount = 3;

    CAAnimationGroup *group = [CAAnimationGroup animation];
    group.animations = @[scale, swing];
    group.duration = 0.55;
    group.repeatCount = 1;
    [_iconView.layer addAnimation:group forKey:@"axsPulse"];
}

/// 电池卡：在图标容器内挂轮廓 / 填充 / 百分比数字 / 充电闪电图层，几何在 layoutSubviews 按 bounds 重绘。
- (void)setupBatteryLayers {
    if (self.batteryOutlineLayer == nil) {
        // 灰底槽：纯灰填充打底，无描边（对齐原生电池；电极头同样纯色填充不描边）。
        self.batteryOutlineLayer = [CAShapeLayer layer];
        self.batteryOutlineLayer.fillColor = [UIColor colorWithWhite:1.0 alpha:0.28].CGColor;
        self.batteryOutlineLayer.strokeColor = nil;
        self.batteryOutlineLayer.lineWidth = 0.0;
        [_iconView.layer addSublayer:self.batteryOutlineLayer];

        self.batteryFillLayer = [CAShapeLayer layer];
        self.batteryFillLayer.fillColor = [UIColor whiteColor].CGColor;
        [_iconView.layer addSublayer:self.batteryFillLayer];

        self.batteryPercentLabel = [[UILabel alloc] init];
        self.batteryPercentLabel.font = [UIFont systemFontOfSize:7.5 weight:UIFontWeightHeavy];
        self.batteryPercentLabel.textAlignment = NSTextAlignmentCenter;
        [_iconView addSubview:self.batteryPercentLabel];

        self.boltView = [[UIImageView alloc] init];
        self.boltView.contentMode = UIViewContentModeScaleAspectFit;
        UIImage *bolt = [UIImage systemImageNamed:@"bolt.fill"
            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:6.0
                                  weight:UIImageSymbolWeightHeavy]];
        self.boltView.image = [bolt imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        self.boltView.tintColor = [UIColor whiteColor];
        [_iconView addSubview:self.boltView];
    }
    self.boltView.hidden = !self.batteryCharging;
    [self setNeedsLayout];
}

/// 按状态栏系统电池重绘：灰底槽打底 → 彩色填充按电量比例从左铺 → 百分比数字与
/// 充电闪电在最上层跨叠灰槽与填充。主体圆角矩形 + 右端电极；低电红、充电绿、其余白。
- (void)layoutBatteryIcon {
    CGRect b = _iconView.bounds;
    if (b.size.width <= 0 || b.size.height <= 0) return;
    // 按状态栏原生电池像素比例（56×33px ≈ 1.7:1）：主体短而高、圆角约 1/3 高、正极头小厚椭圆。
    CGFloat bw = 20.0, bh = 12.0;
    CGFloat bodyR = 3.5;
    CGFloat by = (b.size.height - bh) / 2.0;
    CGFloat tipGap = 0.6;
    CGFloat tipRx = 1.2, tipRy = 2.6;
    CGFloat totalW = bw + tipGap + tipRx;
    CGFloat bx = (b.size.width - totalW) / 2.0;
    CGRect body = CGRectMake(bx, by, bw, bh);

    // 灰底槽主体（无描边纯色填充）。
    UIBezierPath *outline = [UIBezierPath bezierPathWithRoundedRect:body cornerRadius:bodyR];
    // 右端正极头：竖椭圆右半，小而厚，紧贴主体。
    CGFloat tipCx = bx + bw + tipGap;
    CGFloat tipCy = by + bh / 2.0;
    UIBezierPath *tipPath = [UIBezierPath bezierPath];
    [tipPath addArcWithCenter:CGPointZero radius:1.0 startAngle:-M_PI_2 endAngle:M_PI_2 clockwise:YES];
    [tipPath applyTransform:CGAffineTransformMakeScale(tipRx, tipRy)];
    [tipPath applyTransform:CGAffineTransformMakeTranslation(tipCx, tipCy)];
    [tipPath closePath];
    [outline appendPath:tipPath];
    self.batteryOutlineLayer.path = outline.CGPath;

    // 填充与灰槽同心同圆角：由内向外填满整个灰槽（不留灰边），数字闪电叠在最上层。
    CGFloat pct = MAX(0.0, MIN(1.0, self.batteryPercent));
    CGFloat innerW = MAX(0.0, bw) * pct;
    CGRect inner = CGRectMake(bx, by, innerW, bh);
    // 填充左两角跟随灰槽圆角，右缘直切（满电时四角同圆角）。
    UIBezierPath *fill = innerW >= bw - 0.01
        ? [UIBezierPath bezierPathWithRoundedRect:inner cornerRadius:bodyR]
        : [UIBezierPath bezierPathWithRoundedRect:inner byRoundingCorners:UIRectCornerBottomLeft | UIRectCornerTopLeft cornerRadii:CGSizeMake(bodyR, bodyR)];
    self.batteryFillLayer.path = fill.CGPath;

    BOOL charging = self.batteryCharging;
    BOOL low = (pct <= 0.20f);
    UIColor *fillColor = charging
        ? [UIColor colorWithRed:0.20 green:0.79 blue:0.36 alpha:1.0]
        : (low ? [UIColor colorWithRed:1.0 green:0.23 blue:0.19 alpha:1.0]
               : [UIColor whiteColor]);
    self.batteryFillLayer.fillColor = fillColor.CGColor;

    // 百分比数字在最上层，加粗；彩色填充上白字，白填充上深灰字。右侧留给内置闪电。
    NSInteger whole = (NSInteger)lroundf(pct * 100.0f);
    self.batteryPercentLabel.text = [NSString stringWithFormat:@"%ld", (long)whole];
    self.batteryPercentLabel.textColor = charging || low
        ? [UIColor whiteColor]
        : [UIColor colorWithWhite:0.15 alpha:1.0];
    CGFloat boltSpace = charging ? 6.5 : 0.0;
    self.batteryPercentLabel.frame = CGRectMake(bx, by, bw - boltSpace, bh);

    if (self.boltView != nil) {
        // 充电闪电紧贴数字右侧，6pt。
        self.boltView.frame = CGRectMake(bx + bw - 6.8, by + bh / 2.0 - 3.0, 6.0, 6.0);
    }
}

- (UIImage *)turnImageForName:(NSString *)name {
    if (name.length == 0) return nil;
    NSString *lower = name.lowercaseString;
    NSString *sf = nil;
    if ([lower containsString:@"arrive"] || [lower containsString:@"destination"]) {
        sf = @"mappin.and.ellipse";
    } else if ([lower containsString:@"left"]) {
        sf = @"arrow.turn.up.left";
    } else if ([lower containsString:@"right"]) {
        sf = @"arrow.turn.up.right";
    } else if ([lower containsString:@"straight"] || [lower containsString:@"forward"]) {
        sf = @"arrow.up";
    } else {
        sf = @"arrow.up";
    }
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:15.0 weight:UIImageSymbolWeightSemibold];
    UIImage *image = [UIImage systemImageNamed:sf withConfiguration:cfg];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

@end
