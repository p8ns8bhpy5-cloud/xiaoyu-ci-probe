#import "AxsXiaoyuGeometry.h"
#import "AxsXiaoyuConfig.h"
#import <sys/utsname.h>

// 刘海硬件尺寸（pt）：iPhone 12/13/14 系列 210×32；iPhone X/11 系列 209×33；iPad 无刘海。
static BOOL AxsXiaoyuDeviceHasNotch(void) {
    struct utsname systemInfo;
    uname(&systemInfo);
    NSString *model = [NSString stringWithCString:systemInfo.machine encoding:NSUTF8StringEncoding];
    NSArray<NSString *> *notched = @[
        @"iPhone10,3", @"iPhone10,6", @"iPhone11,2", @"iPhone11,4", @"iPhone11,6", @"iPhone11,8",
        @"iPhone12,1", @"iPhone12,3", @"iPhone12,5", @"iPhone13,1", @"iPhone13,2", @"iPhone13,3",
        @"iPhone13,4", @"iPhone14,4", @"iPhone14,5", @"iPhone14,2", @"iPhone14,7", @"iPhone14,3", @"iPhone14,8", @"iPhone17,5",
    ];
    return [notched containsObject:model];
}

BOOL AxsXiaoyuIsPad(void) {
    struct utsname systemInfo;
    uname(&systemInfo);
    NSString *model = [NSString stringWithCString:systemInfo.machine encoding:NSUTF8StringEncoding];
    return [model hasPrefix:@"iPad"] || UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad;
}

static CGFloat AxsXiaoyuPortraitScreenWidth(void) {
    CGRect bounds = [UIScreen mainScreen].bounds;
    return MIN(CGRectGetWidth(bounds), CGRectGetHeight(bounds));
}

AxsXiaoyuLayout AxsXiaoyuLayoutMake(CGFloat widthOffset, CGFloat heightOffset, NSInteger compactStyle, CGFloat sideWidth) {
    AxsXiaoyuLayout layout;
    layout.screenWidth = AxsXiaoyuPortraitScreenWidth();
    layout.compactStyle = compactStyle;
    layout.sideWidth = sideWidth;
    AxsXiaoyuConfig *config = [AxsXiaoyuConfig axs_xiaoyu_shared];
    layout.chinHeight = [config axs_xiaoyu_doubleForKey:@"chinHeight" defaultValue:30.0];
    layout.expandedMargin = [config axs_xiaoyu_doubleForKey:@"expandedMargin" defaultValue:8.0];
    if (AxsXiaoyuIsPad()) {
        layout.notchWidth = 0.0;
        layout.notchHeight = 0.0;
    } else if (AxsXiaoyuDeviceHasNotch()) {
        layout.notchWidth = round(layout.screenWidth * 0.4);
        layout.notchHeight = 32.0;
    } else {
        layout.notchWidth = round(layout.screenWidth * 0.4);
        layout.notchHeight = 32.0;
    }
    layout.notchWidth = MAX(1.0, layout.notchWidth + widthOffset);
    layout.notchHeight = MAX(1.0, layout.notchHeight + heightOffset);
    CGFloat mainRoundness = [config axs_xiaoyu_doubleForKey:@"roundness" defaultValue:1.0];
    CGFloat calRoundness = [config axs_xiaoyu_doubleForKey:@"notchRoundness" defaultValue:1.0];
    CGFloat roundness = MAX(0.0, mainRoundness) * MIN(1.0, MAX(0.0, calRoundness));
    layout.notchRadius = MIN(layout.notchHeight * 0.5, layout.notchHeight * 0.5 * roundness);
    layout.landscape = NO;
    return layout;
}

AxsXiaoyuSize AxsXiaoyuCompactBodySize(AxsXiaoyuLayout layout) {
    AxsXiaoyuSize size;
    if (layout.compactStyle == 1) {
        size.width = layout.notchWidth + 2.0 * AxsXiaoyuCompactSideWidth(layout);
        size.height = layout.notchHeight;
    } else {
        size.width = layout.notchWidth;
        size.height = layout.notchHeight + layout.chinHeight;
    }
    return size;
}

CGFloat AxsXiaoyuCompactSideWidth(AxsXiaoyuLayout layout) {
    CGFloat width = floor(MAX(0.0, layout.sideWidth));
    if (layout.landscape) return width;
    BOOL virtualNotch = [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"virtualNotch" defaultValue:NO];
    if (virtualNotch) {
        CGFloat limit = floor(MAX(0.0, (layout.screenWidth - layout.notchWidth) * 0.5 - 40.0));
        width = MIN(width, limit);
    }
    return MAX(0.0, width);
}

// 圆润度系数（0..1）：由 notchRadius 反推圆润度*刘海圆润度，0 为直角，1 为满圆角胶囊。
CGFloat AxsXiaoyuRoundnessFactor(AxsXiaoyuLayout layout) {
    CGFloat base = layout.notchHeight * 0.5;
    if (base <= 0.001) return 1.0;
    return MAX(0.0, MIN(1.0, layout.notchRadius / base));
}

CGFloat AxsXiaoyuCompactCornerRadius(AxsXiaoyuLayout layout) {
    AxsXiaoyuSize size = AxsXiaoyuCompactBodySize(layout);
    CGFloat half = size.height * 0.5;
    return MIN(half, half * AxsXiaoyuRoundnessFactor(layout));
}

CGFloat AxsXiaoyuExpandedCornerRadius(AxsXiaoyuLayout layout, CGFloat height) {
    CGFloat half = MAX(0.0, height) * 0.5;
    return MIN(half, 34.0 * AxsXiaoyuRoundnessFactor(layout));
}

CGFloat AxsXiaoyuExpandedWidth(AxsXiaoyuLayout layout) {
    CGFloat width = layout.screenWidth;
    if (layout.compactStyle == 1) width = MIN(width, layout.screenWidth);
    CGFloat expanded = MAX(20.0, width - 2.0 * layout.expandedMargin);
    if (AxsXiaoyuIsPad()) expanded = MIN(expanded, 420.0);
    return expanded;
}

CGFloat AxsXiaoyuExpandedMinX(AxsXiaoyuLayout layout) {
    return (layout.screenWidth - AxsXiaoyuExpandedWidth(layout)) * 0.5;
}

CGRect AxsXiaoyuNotchRect(AxsXiaoyuLayout layout) {
    CGFloat x = (layout.screenWidth - layout.notchWidth) * 0.5;
    return CGRectMake(x, 0.0, layout.notchWidth, layout.notchHeight);
}

CGRect AxsXiaoyuCompactBodyRect(AxsXiaoyuLayout layout, BOOL trailing) {
    AxsXiaoyuSize size = AxsXiaoyuCompactBodySize(layout);
    CGRect notch = AxsXiaoyuNotchRect(layout);
    if (layout.compactStyle == 1) {
        CGFloat side = AxsXiaoyuCompactSideWidth(layout);
        CGFloat x = trailing ? CGRectGetMaxX(notch) - 1.0 : CGRectGetMinX(notch) - side * 2.0 + 1.0;
        return CGRectMake(x, 0.0, size.width, size.height);
    }
    return CGRectMake(CGRectGetMinX(notch), 0.0, size.width, size.height);
}
