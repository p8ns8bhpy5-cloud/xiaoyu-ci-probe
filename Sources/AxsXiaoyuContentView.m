#import "AxsXiaoyuContentView.h"
#import "AxsXiaoyuConfig.h"
#import "AxsXiaoyuIslandView.h"

@interface AxsXiaoyuContentView ()
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *textLabel;
@property (nonatomic, strong) UILabel *leadingLabel;
@property (nonatomic, strong) UIImageView *artworkView;
@property (nonatomic, strong) UIView *levelFill;
@property (nonatomic, strong) UIStackView *expandedStack;
@property (nonatomic, strong) UILabel *expTitle;
@property (nonatomic, strong) UILabel *expSubtitle;
@property (nonatomic, strong) UIProgressView *expProgress;
@property (nonatomic, strong) UIStackView *buttonRow;
@property (nonatomic, strong) CADisplayLink *marqueeLink;
@property (nonatomic, assign) CGFloat marqueeOffset;
@property (nonatomic, assign) BOOL marqueeNeeded;
@end

@implementation AxsXiaoyuContentView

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

    _expProgress = [[UIProgressView alloc] init initWithProgressViewStyle:UIProgressViewStyleDefault];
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

- (void)setExpanded:(BOOL)expanded {
    _expanded = expanded;
    _expandedStack.hidden = !expanded;
    for (UIView *v in @[self->iconView, self->textLabel, self->leadingLabel, self->levelFill, self->artworkView]) {
        v.hidden = expanded;
    }
    if (expanded) {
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
        b.tag = (NSInteger)[_buttonRow.arrangedSubviews count];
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

- (void)layoutSubviews {
    [super layoutSubviews];
    if (self.expanded) return;
    AxsXiaoyuActivity *a = self.activity;
    CGRect bounds = self.bounds;
    CGFloat h = bounds.size.height;
    if (h <= 0) return;

    BOOL hasArtwork = (a.artwork != nil);
    CGFloat iconSide = hasArtwork ? MIN(h - 10.0, 22.0) : MIN(h - 8.0, 17.0);
    CGFloat pad = 14.0;
    CGFloat x = pad;
    if (hasArtwork) {
        _artworkView.image = a.artwork;
        _artworkView.frame = CGRectMake(x, (h - iconSide) * 0.5, iconSide, iconSide);
        x += iconSide + 6.0;
    } else if (a.icon != nil || a.text != nil) {
        _iconView.image = a.icon ?: [UIImage systemImageNamed:@"info.circle"];
        _iconView.tintColor = a.tintColor ?: [UIColor whiteColor];
        _iconView.frame = CGRectMake(x, (h - iconSide) * 0.5, iconSide, iconSide);
        x += iconSide + 6.0;
    }
    _iconView.hidden = hasArtwork;
    _artworkView.hidden = !hasArtwork;

    NSString *text = a.shortText.length > 0 ? a.shortText : a.text;
    _textLabel.textColor = [AxsXiaoyuContentView xy_textColorForActivity:a];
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
    [self startMarqueeIfNeeded:textSize:text];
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

/// 超长文本且不允许缩放时走马灯（样本 DSMarqueeLabel）。
- (void)startMarqueeIfNeeded:(CGSize)textSize text:(NSString *)text {
    if (textSize.width <= CGRectGetWidth(self.bounds) - 28.0 || [AxsXiaoyuContentView xy_shrinkText]) {
        self.marqueeNeeded = NO;
        _textLabel.transform = CGAffineTransformIdentity;
        return;
    }
    self.marqueeNeeded = YES;
    if (_marqueeLink == nil) {
        _marqueeLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(marqueeTick:)];
        [_marqueeLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    }
}

- (void)marqueeTick:(CADisplayLink *)link {
    if (!self.marqueeNeeded) return;
    _marqueeOffset += 0.4;
    CGFloat width = _textLabel.bounds.size.width;
    if (_marqueeOffset > width + 20.0) _marqueeOffset = -CGRectGetWidth(self.bounds);
    _textLabel.transform = CGAffineTransformMakeTranslation(-_marqueeOffset, 0);
}

- (void)dealloc {
    [_marqueeLink invalidate];
}

@end
