#import "AxsXiaoyuMediaContentView.h"
#import "AxsXiaoyuActivity.h"
#import <QuartzCore/QuartzCore.h>

/// 采样封面主色：缩到 16×16 位图求平均 RGB，亮度不足时向白混合，保证深色岛上可见。
static UIColor *axs_waveColorFromImage(UIImage *image) {
    if (image == nil) return [UIColor whiteColor];
    CGImageRef cgImage = image.CGImage;
    if (cgImage == NULL) return [UIColor whiteColor];
    const NSUInteger w = 16, h = 16;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, 0, space,
        kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (ctx == NULL) return [UIColor whiteColor];
    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cgImage);
    const unsigned char *data = CGBitmapContextGetData(ctx);
    if (data == NULL) { CGContextRelease(ctx); return [UIColor whiteColor]; }
    CGFloat r = 0, g = 0, b = 0;
    NSUInteger count = 0;
    for (NSUInteger y = 0; y < h; y++) {
        for (NSUInteger x = 0; x < w; x++) {
            NSUInteger idx = (y * w + x) * 4;
            r += data[idx]; g += data[idx + 1]; b += data[idx + 2]; count++;
        }
    }
    CGContextRelease(ctx);
    if (count == 0) return [UIColor whiteColor];
    r = r / count / 255.0; g = g / count / 255.0; b = b / count / 255.0;
    CGFloat lum = 0.299 * r + 0.587 * g + 0.114 * b;
    if (lum < 0.66) {
        CGFloat k = (0.66 - lum) / (1.0 - lum + 1e-6);
        r += (1.0 - r) * k; g += (1.0 - g) * k; b += (1.0 - b) * k;
    }
    return [UIColor colorWithRed:r green:g blue:b alpha:1.0];
}

@interface AxsXiaoyuMediaContentView ()
@property (nonatomic, strong) UIImageView *artworkView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIView *waveformContainer;
@property (nonatomic, strong) NSLayoutConstraint *waveWidthConstraint;
@property (nonatomic, strong) NSMutableArray<UIView *> *barViews;
@property (nonatomic, copy, nullable) NSArray<NSNumber *> *levels;
@property (nonatomic, copy, nullable) NSString *titleText;
@property (nonatomic, strong) UIColor *waveColor;
@end

@implementation AxsXiaoyuMediaContentView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _artworkView = [[UIImageView alloc] init];
        _artworkView.contentMode = UIViewContentModeScaleAspectFill;
        _artworkView.layer.cornerRadius = 5.0;
        _artworkView.clipsToBounds = YES;
        _artworkView.translatesAutoresizingMaskIntoConstraints = NO;

        _titleLabel = [[UILabel alloc] init];
        _titleLabel.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightSemibold];
        _titleLabel.textColor = [UIColor whiteColor];
        _titleLabel.textAlignment = NSTextAlignmentLeft;
        _titleLabel.numberOfLines = 2;
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _titleLabel.translatesAutoresizingMaskIntoConstraints = NO;

        _waveformContainer = [[UIView alloc] init];
        _waveformContainer.translatesAutoresizingMaskIntoConstraints = NO;
        _barViews = [NSMutableArray array];
        for (NSUInteger i = 0; i < 5; i++) {
            UIView *bar = [[UIView alloc] init];
            bar.backgroundColor = [UIColor whiteColor];
            bar.layer.cornerRadius = 1.0;
            bar.translatesAutoresizingMaskIntoConstraints = NO;
            [_waveformContainer addSubview:bar];
            [_barViews addObject:bar];
        }

        [self addSubview:_artworkView];
        [self addSubview:_titleLabel];
        [self addSubview:_waveformContainer];

        [NSLayoutConstraint activateConstraints:@[
            [_artworkView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:8.0],
            [_artworkView.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [_artworkView.widthAnchor constraintEqualToConstant:22.0],
            [_artworkView.heightAnchor constraintEqualToConstant:22.0],

            [_waveformContainer.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-8.0],
            [_waveformContainer.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            self.waveWidthConstraint = [_waveformContainer.widthAnchor constraintEqualToConstant:22.0],
            [_waveformContainer.topAnchor constraintEqualToAnchor:self.topAnchor constant:5.0],
            [_waveformContainer.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-5.0],

            [_titleLabel.leadingAnchor constraintEqualToAnchor:_artworkView.trailingAnchor constant:6.0],
            [_titleLabel.trailingAnchor constraintEqualToAnchor:_waveformContainer.leadingAnchor constant:-6.0],
            [_titleLabel.topAnchor constraintEqualToAnchor:self.topAnchor constant:4.0],
            [_titleLabel.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-4.0],
        ]];
    }
    return self;
}

- (void)configureWithActivity:(AxsXiaoyuActivity *)activity {
    _artworkView.image = activity.artwork ?: activity.icon;
    self.waveColor = axs_waveColorFromImage(activity.artwork ?: activity.icon);
    self.titleText = activity.title.length > 0 ? activity.title : activity.shortText;
    self.titleLabel.text = self.titleText;
    self.levels = activity.audioLevels;
    self.waveformContainer.hidden = NO;
    self.waveWidthConstraint.constant = 22.0;
    [self relayoutTitle];
    [self setNeedsLayout];
}

/// 按可用宽度与歌名长度自适应字号：两行内尽量大，缩到下限后截断。
- (void)relayoutTitle {
    CGFloat width = self.titleLabel.bounds.size.width;
    if (width <= 0 || self.titleText.length == 0) return;
    const CGFloat base = 12.0, min = 9.0;
    CGFloat fontSize = base;
    // 中文/全角字符宽≈字号；两行可容纳字符数 = 2 × 宽度 / 字号。
    while (fontSize > min) {
        CGFloat charsPerLine = width / fontSize;
        if (self.titleText.length <= 2.0 * charsPerLine) break;
        fontSize -= 0.5;
    }
    self.titleLabel.font = [UIFont systemFontOfSize:fontSize weight:UIFontWeightSemibold];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self relayoutTitle];
    [self layoutBars];
}

- (void)layoutBars {
    CGFloat h = self.waveformContainer.bounds.size.height;
    if (h <= 0) return;
    NSUInteger n = self.barViews.count;
    CGFloat barWidth = 2.2;
    CGFloat gap = 2.2;
    CGFloat totalWidth = n * barWidth + (n - 1) * gap;
    CGFloat startX = (self.waveformContainer.bounds.size.width - totalWidth) / 2.0;
    NSUInteger levelCount = self.levels.count;
    // 条高固定在矮胖区间（3.5~11pt），不随岛高拉满，避免拉高变形。
    const CGFloat barMin = 3.5, barMax = 11.0;
    for (NSUInteger i = 0; i < n; i++) {
        UIView *bar = self.barViews[i];
        CGFloat level = 0.0;
        if (levelCount > 0) {
            NSUInteger idx = (NSUInteger)((CGFloat)i / n * levelCount);
            level = self.levels[idx].doubleValue;
        }
        level = MAX(0.0, MIN(1.0, level));
        CGFloat barHeight = barMin + level * (barMax - barMin);
        CGFloat x = startX + i * (barWidth + gap);
        bar.frame = CGRectMake(x, (h - barHeight) / 2.0, barWidth, barHeight);
        bar.backgroundColor = self.waveColor ?: [UIColor whiteColor];
        bar.alpha = levelCount > 0 ? (0.55 + 0.45 * level) : 0.45;
    }
}

- (void)axs_updateLevels:(NSArray<NSNumber *> *)levels {
    self.levels = levels;
    [self setNeedsLayout];
}

@end
