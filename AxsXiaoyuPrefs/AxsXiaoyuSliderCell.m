#import "AxsXiaoyuSliderCell.h"
#import <UIKit/UIKit.h>

@interface AxsXiaoyuSliderCell ()
@property (nonatomic, strong) UISlider *slider;
@property (nonatomic, strong) UITextField *valueField;
@property (nonatomic, assign) double step;
@end

@implementation AxsXiaoyuSliderCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier
                    specifier:(PSSpecifier *)specifier {
    self = [super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier specifier:specifier];
    if (self) {
        _slider = [[UISlider alloc] initWithFrame:CGRectZero];
        [_slider addTarget:self action:@selector(axs_xiaoyu_sliderMoved:)
          forControlEvents:UIControlEventValueChanged];
        [_slider addTarget:self action:@selector(axs_xiaoyu_sliderCommitted:)
          forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        [self.contentView addSubview:_slider];

        _valueField = [[UITextField alloc] initWithFrame:CGRectZero];
        _valueField.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightRegular];
        _valueField.textColor = [UIColor secondaryLabelColor];
        _valueField.textAlignment = NSTextAlignmentRight;
        _valueField.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
        _valueField.delegate = self;
        _valueField.returnKeyType = UIReturnKeyDone;
        [self.contentView addSubview:_valueField];

        self.textLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        [self axs_xiaoyu_reloadState];
    }
    return self;
}

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    [self axs_xiaoyu_reloadState];
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.handler = nil;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = CGRectGetWidth(self.contentView.bounds);
    CGFloat height = CGRectGetHeight(self.contentView.bounds);
    CGFloat available = MAX(0.0, width - 32.0);
    CGFloat valueWidth = MIN(56.0, available * 0.25);
    CGFloat titleWidth = MIN(110.0, available * 0.32);
    CGFloat sliderX = 16.0 + titleWidth + 8.0;
    CGFloat valueX = MAX(sliderX, width - 16.0 - valueWidth);
    self.textLabel.frame = CGRectMake(16.0, 0, titleWidth, height);
    self.slider.frame = CGRectMake(sliderX, MAX(0.0, (height - 31.0) / 2.0),
                                  MAX(0.0, valueX - 8.0 - sliderX), 31.0);
    self.valueField.frame = CGRectMake(valueX, 0, valueWidth, height);
}

- (void)axs_xiaoyu_reloadState {
    self.textLabel.text = self.specifier.name ?: @"";
    self.slider.accessibilityLabel = self.textLabel.text;
    double minimum = [[self.specifier propertyForKey:@"min"] doubleValue];
    double maximum = [[self.specifier propertyForKey:@"max"] doubleValue];
    double step = [[self.specifier propertyForKey:@"step"] doubleValue];
    if (!isfinite(minimum)) minimum = 0.0;
    if (!isfinite(maximum) || maximum <= minimum) maximum = minimum + 1.0;
    if (!isfinite(step) || step <= 0.0) step = 0.1;
    self.step = step;
    self.slider.minimumValue = minimum;
    self.slider.maximumValue = maximum;
    id initial = [self.specifier propertyForKey:@"default"];
    double value = self.handler ? [self.handler axs_xiaoyu_sliderValueForSpecifier:self.specifier]
                               : [initial doubleValue];
    if (!isfinite(value)) value = minimum;
    self.slider.value = fmax(minimum, fmin(maximum, value));
    [self axs_xiaoyu_updateLabel];
}

- (void)axs_xiaoyu_updateLabel {
    // 步长小于 1 时保留一位小数，否则取整显示。
    NSString *format = (self.step > 0.0 && self.step < 1.0) ? @"%.1f" : @"%.0f";
    NSString *value = [NSString stringWithFormat:format, self.slider.value];
    if (!self.valueField.isFirstResponder) {
        self.valueField.text = value;
    }
    self.slider.accessibilityValue = value;
}

- (void)axs_xiaoyu_sliderMoved:(UISlider *)sender {
    // 按步长吸附，提升拖动灵敏度与稳定性。
    if (self.step > 0.0) {
        double snapped = round(sender.value / self.step) * self.step;
        sender.value = fmax(self.slider.minimumValue, fmin(self.slider.maximumValue, snapped));
    }
    [self axs_xiaoyu_updateLabel];
    if (UIAccessibilityIsVoiceOverRunning()) {
        [self axs_xiaoyu_sliderCommitted:sender];
    }
}

- (void)axs_xiaoyu_sliderCommitted:(UISlider *)sender {
    [self axs_xiaoyu_updateLabel];
    [self.handler axs_xiaoyu_setSliderValue:sender.value specifier:self.specifier];
}

#pragma mark - 文本输入

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

- (void)textFieldDidEndEditing:(UITextField *)textField {
    NSString *raw = [textField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    double minimum = self.slider.minimumValue;
    double maximum = self.slider.maximumValue;
    double value = minimum;
    BOOL parsed = NO;
    if (raw.length > 0) {
        NSScanner *scanner = [NSScanner scannerWithString:raw];
        double scanned = 0.0;
        if ([scanner scanDouble:&scanned] && [scanner isAtEnd]) {
            value = fmax(minimum, fmin(maximum, scanned));
            parsed = YES;
        }
    }
    if (!parsed) {
        value = self.slider.value;
    }
    self.slider.value = value;
    [self axs_xiaoyu_updateLabel];
    [self.handler axs_xiaoyu_setSliderValue:value specifier:self.specifier];
}

@end
