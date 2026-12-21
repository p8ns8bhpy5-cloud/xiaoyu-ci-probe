#import "AxsXiaoyuController.h"
#import "AxsXiaoyuActivity.h"
#import "AxsXiaoyuModule.h"
#import "AxsXiaoyuWindow.h"
#import "AxsXiaoyuRootViewController.h"
#import "AxsXiaoyuView.h"
#import "AxsXiaoyuCompactContentView.h"
#import "AxsXiaoyuMediaContentView.h"
#import "AxsXiaoyuConfig.h"
#import "AxsXiaoyuPreferences.h"
#import "AxsXiaoyuLog.h"

#import <objc/runtime.h>
#import <objc/message.h>

#import "AxsXiaoyuMediaModule.h"
#import "AxsXiaoyuLiveActivityModule.h"
#import "AxsXiaoyuSystemModule.h"

@interface AxsXiaoyuController () <UIGestureRecognizerDelegate>
- (void)axs_probeTopGestures;
- (void)axs_probeGestureInView:(UIView *)view depth:(NSUInteger)depth;
- (void)axs_haptic;
- (void)axs_presentRecordingStopAlert;
- (void)axs_probeScreenshotEditor;
@property (nonatomic, strong) NSMutableArray<AxsXiaoyuActivity *> *mutableActivities;
@property (nonatomic, strong) NSMutableArray<AxsXiaoyuModule *> *modules;
@property (nonatomic, strong) AxsXiaoyuWindow *window;
@property (nonatomic, strong) AxsXiaoyuView *island;
@property (nonatomic, strong) AxsXiaoyuRootViewController *rootVC;
@property (nonatomic, assign) BOOL interfaceBuilt;
@property (nonatomic, assign) NSInteger sceneRetries;
@property (nonatomic, assign) BOOL isLocked;
@property (nonatomic, assign) NSUInteger currentIndex;
@property (nonatomic, strong) UIStackView *dotContainer;
@property (nonatomic, strong) NSMutableArray<UIView *> *dotViews;
@property (nonatomic, strong) UITapGestureRecognizer *tapGesture;
@property (nonatomic, strong) UIPanGestureRecognizer *panGesture;
@property (nonatomic, strong) UILongPressGestureRecognizer *longPressGesture;
@property (nonatomic, weak) UIView *panContentView;
@property (nonatomic, strong) UIView *currentContentView;
@property (nonatomic, assign) CGPoint panStart;
@property (nonatomic, assign) BOOL panAxisLocked;   // 轴方向已锁定
@property (nonatomic, assign) BOOL panTrackAxis;   // YES=水平切歌轴，NO=垂直翻页轴
@property (nonatomic, assign) BOOL panActive;       // 本次拖拽是否已越过判定阈值
@property (nonatomic, assign) BOOL renderAnimated;  // 下一次 render 带淡入回弹过渡（翻页用）
@property (nonatomic, assign) NSInteger renderPageDirection; // 翻页方向：+1 下一页 / -1 上一页
// 录屏停止确认自建浮层窗口（不依赖 SB rootVC present，保证桌面可点可关闭）。
@property (nonatomic, strong) UIWindow *alertWindow;
@property (nonatomic, strong) UIView *alertCard;
@end

@implementation AxsXiaoyuController

+ (instancetype)sharedController {
    static AxsXiaoyuController *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[self alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _mutableActivities = [NSMutableArray array];
        _modules = [NSMutableArray array];
        _interfaceBuilt = NO;
        _currentIndex = 0;
        _dotViews = [NSMutableArray array];
    }
    return self;
}

- (NSArray<AxsXiaoyuActivity *> *)activities {
    return [self.mutableActivities copy];
}

- (AxsXiaoyuMediaModule *)mediaModule {
    for (AxsXiaoyuModule *module in self.modules) {
        if ([module isKindOfClass:[AxsXiaoyuMediaModule class]]) {
            return (AxsXiaoyuMediaModule *)module;
        }
    }
    return nil;
}

/// 当前展示的活动。
- (AxsXiaoyuActivity *)currentActivity {
    if (self.currentIndex >= self.mutableActivities.count) return nil;
    return self.mutableActivities[self.currentIndex];
}

- (AxsXiaoyuSystemModule *)systemModule {
    for (AxsXiaoyuModule *module in self.modules) {
        if ([module isKindOfClass:[AxsXiaoyuSystemModule class]]) {
            return (AxsXiaoyuSystemModule *)module;
        }
    }
    return nil;
}

#pragma mark - 启动

- (void)start {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self start]; });
        return;
    }
    @try {
        if (!self.interfaceBuilt) {
            // 样本实证（install 0x24b9c-0x24bc8）：取不到 scene 时每 0.5s 重试，最多 20 次，
            // 再创建窗口；否则不挂 scene 的窗口在 iOS 17 上不上屏。
            if ([AxsXiaoyuWindow axs_xiaoyu_pickScene] == nil && self.sceneRetries < 20) {
                self.sceneRetries += 1;
                axs_xiaoyu_log(@"start: no window scene yet, retry %d", (int)self.sceneRetries);
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{ [self start]; });
                return;
            }
            [self buildInterface];
            [self registerModules];
            [self observePreferences];
            self.interfaceBuilt = YES;
            axs_xiaoyu_log(@"controller started, modules=%lu", (unsigned long)self.modules.count);
        }
        for (AxsXiaoyuModule *module in self.modules) {
            @try {
                [module start];
            } @catch (NSException *e) {
                axs_xiaoyu_log(@"module start exception: %@ reason=%@", module.class, e.reason);
            }
        }
        // 只读探针：枚举 SB 主窗口上的手势识别器，定位顶部边缘下拉手势，供下一轮阻断标定。
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)),
            dispatch_get_main_queue(), ^{ [self axs_probeTopGestures]; });
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"controller start exception: %@", e.reason);
    }
}

- (void)buildInterface {
    self.island = [[AxsXiaoyuView alloc] init];
    self.window = [[AxsXiaoyuWindow alloc] init];
    self.rootVC = [[AxsXiaoyuRootViewController alloc] initWithIsland:self.island];
    self.window.rootViewController = self.rootVC;
    self.window.island = self.island;
    __weak typeof(self) weakSelf = self;
    self.window.outsideTouchHandler = ^{
        // 首版：点外部不做收起动作，保留穿透。
        (void)weakSelf;
    };
    self.window.hidden = YES;

    // 右侧多 App 圆点指示：竖向 stack 跟随内容区垂直居中，贴右缘约 1.3pt。
    _dotContainer = [[UIStackView alloc] init];
    _dotContainer.axis = UILayoutConstraintAxisVertical;
    _dotContainer.spacing = 4.0;
    _dotContainer.alignment = UIStackViewAlignmentCenter;
    _dotContainer.distribution = UIStackViewDistributionFill;
    _dotContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [self.island addSubview:_dotContainer];
    [NSLayoutConstraint activateConstraints:@[
        [_dotContainer.trailingAnchor constraintEqualToAnchor:self.island.trailingAnchor constant:-1.3],
        [_dotContainer.centerYAnchor constraintEqualToAnchor:self.island.contentContainer.centerYAnchor],
    ]];

    // 整岛区域统一用一个 Pan 手势跟手：垂直翻 App，水平切歌（仅音乐态）。
    self.panGesture = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    self.panGesture.delegate = self;
    self.panGesture.maximumNumberOfTouches = 1;
    [self.island addGestureRecognizer:self.panGesture];

    // 点击：音乐切换暂停/播放；Q 弹动效。
    self.tapGesture = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTap:)];
    [self.island addGestureRecognizer:self.tapGesture];

    // 长按打开当前 App。
    self.longPressGesture = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPress:)];
    self.longPressGesture.minimumPressDuration = 0.45;
    self.longPressGesture.cancelsTouchesInView = NO;
    [self.island addGestureRecognizer:self.longPressGesture];

    // 拖拽识别成功后，tap 不再触发，避免翻页/切歌误触暂停。
    [self.tapGesture requireGestureRecognizerToFail:self.panGesture];
    [self.tapGesture requireGestureRecognizerToFail:self.longPressGesture];

    [self registerLockStateObservers];
}

/// 监听锁屏/亮屏 Darwin 通知；主动读取 SBLockScreenManager 作为兜底。
static void axs_xiaoyu_lockObserver(CFNotificationCenterRef center, void *observer,
    CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    AxsXiaoyuController *controller = (__bridge AxsXiaoyuController *)observer;
    dispatch_async(dispatch_get_main_queue(), ^{
        [controller refreshLockState];
    });
}

- (void)registerLockStateObservers {
    CFNotificationCenterRef center = CFNotificationCenterGetDarwinNotifyCenter();
    const char *names[] = {
        "com.apple.springboard.lockstate",
        "com.apple.springboard.hasBlankedScreen",
    };
    for (int i = 0; i < 2; i++) {
        CFNotificationCenterAddObserver(center, (__bridge const void *)self,
            axs_xiaoyu_lockObserver, CFStringCreateWithCString(NULL, names[i], kCFStringEncodingUTF8),
            NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    }
    [self refreshLockState];
}

/// 主动查询系统锁屏状态；读不到时保持未锁定，避免误隐藏。
- (void)refreshLockState {
    BOOL locked = NO;
    @try {
        Class lockMgr = NSClassFromString(@"SBLockScreenManager");
        if (lockMgr != Nil) {
            SEL shared = NSSelectorFromString(@"sharedInstance");
            SEL lockedSel = NSSelectorFromString(@"isUILocked");
            id manager = nil;
            if ([lockMgr respondsToSelector:shared]) {
                manager = ((id (*)(id, SEL))objc_msgSend)(lockMgr, shared);
            }
            if (manager != nil && [manager respondsToSelector:lockedSel]) {
                locked = ((BOOL (*)(id, SEL))objc_msgSend)(manager, lockedSel);
            }
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"lock state probe exception: %@", e.reason);
    }
    self.isLocked = locked;
    [self render];
}

/// 只读枚举各窗口手势识别器，记录类名 / 所属视图 / 边缘方向，供定位顶部下拉手势。
- (void)axs_probeTopGestures {
    @try {
        for (UIWindow *w in [UIApplication sharedApplication].windows) {
            [self axs_probeGestureInView:w depth:0];
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"gesture probe exception: %@", e.reason);
    }
}

- (void)axs_probeGestureInView:(UIView *)view depth:(NSUInteger)depth {
    if (view == nil || depth > 6) return;
    @try {
        for (UIGestureRecognizer *g in view.gestureRecognizers) {
            NSString *edge = @"";
            SEL edgesSel = NSSelectorFromString(@"edges");
            if ([g respondsToSelector:edgesSel]) {
                NSUInteger e = ((NSUInteger (*)(id, SEL))objc_msgSend)(g, edgesSel);
                edge = [NSString stringWithFormat:@"edges=%lu", (unsigned long)e];
            }
            axs_xiaoyu_log(@"probe gesture: %@ on %@ %@",
                NSStringFromClass(g.class), NSStringFromClass(view.class), edge);
        }
        for (UIView *s in view.subviews) {
            [self axs_probeGestureInView:s depth:depth + 1];
        }
    } @catch (NSException *e) {
    }
}

- (void)registerModules {
    NSArray<Class> *moduleClasses = @[
        [AxsXiaoyuMediaModule class],
        [AxsXiaoyuLiveActivityModule class],
        [AxsXiaoyuSystemModule class],
    ];
    for (Class cls in moduleClasses) {
        AxsXiaoyuModule *module = [[cls alloc] initWithController:self];
        if (module != nil) {
            [self.modules addObject:module];
        }
    }
}

- (void)observePreferences {
    [[NSNotificationCenter defaultCenter] addObserver:self
        selector:@selector(prefsDidChange)
        name:AxsXiaoyuPreferencesChanged object:nil];
}

- (void)prefsDidChange {
    BOOL enabled = [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_isEnabled];
    if (!enabled) {
        @synchronized (self.mutableActivities) {
            [self.mutableActivities removeAllObjects];
        }
    }
    for (AxsXiaoyuModule *module in self.modules) {
        @try {
            [module prefsDidChange];
        } @catch (NSException *e) {
            axs_xiaoyu_log(@"module prefsDidChange exception: %@", e.reason);
        }
    }
    [self render];
}

#pragma mark - 活动队列

- (void)updateActivity:(AxsXiaoyuActivity *)activity {
    if (activity == nil) return;
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self updateActivity:activity]; });
        return;
    }
    @synchronized (self.mutableActivities) {
        NSUInteger index = [self indexOfActivityIdentifier:activity.identifier];
        if (index != NSNotFound) {
            self.mutableActivities[index] = activity;
        } else {
            // 面容识别等瞬时高优先活动排到最前，避免被音乐等持续活动顶到后台页。
            BOOL biometric = [activity.identifier containsString:@"biometric"];
            if (biometric && self.mutableActivities.count > 0) {
                [self.mutableActivities insertObject:activity atIndex:0];
            } else {
                [self.mutableActivities addObject:activity];
            }
            self.currentIndex = biometric ? 0 : self.mutableActivities.count - 1;
        }
    }
    [self render];
}

- (void)removeActivityWithIdentifier:(NSString *)identifier {
    if (identifier.length == 0) return;
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self removeActivityWithIdentifier:identifier]; });
        return;
    }
    @synchronized (self.mutableActivities) {
        NSUInteger index = [self indexOfActivityIdentifier:identifier];
        if (index != NSNotFound) {
            [self.mutableActivities removeObjectAtIndex:index];
        }
    }
    [self render];
}

/// 仅刷新音乐卡电平条，避免高频重建活动/解码封面造成掉帧。
- (void)axs_refreshMediaLevels:(NSArray<NSNumber *> *)levels {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self axs_refreshMediaLevels:levels]; });
        return;
    }
    if ([self.currentContentView isKindOfClass:[AxsXiaoyuMediaContentView class]]) {
        [(AxsXiaoyuMediaContentView *)self.currentContentView axs_updateLevels:levels];
    }
}

- (AxsXiaoyuActivity *)activityWithIdentifier:(NSString *)identifier {
    @synchronized (self.mutableActivities) {
        NSUInteger index = [self indexOfActivityIdentifier:identifier];
        return index != NSNotFound ? self.mutableActivities[index] : nil;
    }
}

- (NSUInteger)indexOfActivityIdentifier:(NSString *)identifier {
    if (identifier.length == 0) return NSNotFound;
    for (NSUInteger i = 0; i < self.mutableActivities.count; i++) {
        if ([self.mutableActivities[i].identifier isEqualToString:identifier]) {
            return i;
        }
    }
    return NSNotFound;
}

#pragma mark - 渲染

/// 顶部刘海段高度：读主窗口 safeArea 顶部与状态栏高度，夹到 16~28，兜底 20。
- (CGFloat)axs_notchHeight {
    CGFloat notch = 20.0;
    @try {
        UIApplication *app = [UIApplication sharedApplication];
        CGFloat candidate = 0.0;
        for (UIWindow *win in app.windows) {
            if (win.isKeyWindow && win.safeAreaInsets.top > 0) {
                candidate = win.safeAreaInsets.top;
                break;
            }
        }
        if (candidate <= 0) {
            CGRect sf = [app statusBarFrame];
            candidate = sf.size.height;
        }
        if (candidate > 0) {
            notch = MAX(16.0, MIN(28.0, candidate));
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"notch height probe exception: %@", e.reason);
    }
    return notch;
}

- (void)render {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self render]; });
        return;
    }
    NSArray<AxsXiaoyuActivity *> *acts = [self.mutableActivities copy];
    UIView *container = self.island.contentContainer;

    if (acts.count == 0) {
        for (UIView *v in container.subviews) [v removeFromSuperview];
        self.currentContentView = nil;
        self.window.hidden = YES;
        self.dotContainer.hidden = YES;
        return;
    }

    if (self.currentIndex >= acts.count) self.currentIndex = acts.count - 1;
    AxsXiaoyuActivity *activity = acts[self.currentIndex];

    // 同类活动跨更新复用同一内容视图；仅在切换活动类型时才销毁重建。
    Class targetClass = [self contentViewClassForActivity:activity];
    BOOL reused = (self.currentContentView != nil && [self.currentContentView isKindOfClass:targetClass]);
    UIView *contentView;
    if (reused) {
        contentView = self.currentContentView;
    } else {
        NSArray<UIView *> *oldViews = [container.subviews copy];
        contentView = [self contentViewForActivity:activity];
        self.currentContentView = contentView;
        [container addSubview:contentView];
        contentView.translatesAutoresizingMaskIntoConstraints = NO;
        [NSLayoutConstraint activateConstraints:@[
            [contentView.topAnchor constraintEqualToAnchor:container.topAnchor],
            [contentView.bottomAnchor constraintEqualToAnchor:container.bottomAnchor],
            [contentView.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
            [contentView.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        ]];
        // 跨类型切换：旧视图淡出后移除，新视图淡入，避免直接硬跳。
        for (UIView *old in oldViews) {
            [UIView animateWithDuration:0.16 delay:0.0 options:UIViewAnimationOptionCurveEaseIn
                animations:^{ old.alpha = 0.0; }
                completion:^(BOOL finished) { [old removeFromSuperview]; }];
        }
        contentView.alpha = 0.0;
        [UIView animateWithDuration:0.22 delay:0.0 options:UIViewAnimationOptionCurveEaseOut
            animations:^{ contentView.alpha = 1.0; } completion:nil];
    }
    if ([contentView respondsToSelector:@selector(configureWithActivity:)]) {
        [(id)contentView configureWithActivity:activity];
    }

    // 复用视图内容更新（如切歌换标题）：轻量淡入过渡，避免文字直接硬跳；翻页弹簧动画优先。
    if (reused && !self.renderAnimated) {
        contentView.alpha = 0.6;
        [UIView animateWithDuration:0.18 delay:0.0 options:UIViewAnimationOptionCurveEaseOut
            animations:^{ contentView.alpha = 1.0; } completion:nil];
    }

    if (self.renderAnimated) {
        self.renderAnimated = NO;
        // 水滴 / 橡皮膜入场：从翻页方向一侧压扁挤入，弹簧带回弹过冲归位。
        CGFloat fromY = 14.0 * (self.renderPageDirection >= 0 ? 1.0 : -1.0);
        CGAffineTransform squeeze = CGAffineTransformTranslate(
            CGAffineTransformMakeScale(0.90, 0.94), 0.0, fromY);
        contentView.alpha = 0.0;
        contentView.transform = squeeze;
        [UIView animateWithDuration:0.34 delay:0.0
            usingSpringWithDamping:0.62 initialSpringVelocity:0.6
            options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction
            animations:^{
                contentView.alpha = 1.0;
                contentView.transform = CGAffineTransformIdentity;
            } completion:nil];
    }

    [self refreshDotsWithCount:acts.count];

    // 胶囊尺寸/位置/背景均由面板偏好控制，内容随岛尺寸自适应铺满。
    AxsXiaoyuConfig *config = [AxsXiaoyuConfig axs_xiaoyu_shared];
    CGRect screen = [UIScreen mainScreen].bounds;
    CGFloat defaultWidth = screen.size.width - 32.0;
    CGFloat width = [config axs_xiaoyu_doubleForKey:@"islandWidth" defaultValue:defaultWidth];
    CGFloat height = [config axs_xiaoyu_doubleForKey:@"islandHeight" defaultValue:44.0];
    CGFloat offsetX = [config axs_xiaoyu_doubleForKey:@"islandOffsetX" defaultValue:0.0];
    // 岛贴顶：基线 y=0，上下偏移仅作为额外下移量。
    CGFloat offsetY = [config axs_xiaoyu_doubleForKey:@"islandOffsetY" defaultValue:0.0];
    CGFloat minWidth = 120.0, maxWidth = screen.size.width;
    CGFloat minHeight = 24.0, maxHeight = 120.0;
    width = MAX(minWidth, MIN(maxWidth, width));
    height = MAX(minHeight, MIN(maxHeight, height));
    CGFloat x = (screen.size.width - width) / 2.0 + offsetX;
    // 刘海段高度：仅明显拉高（高度>56）时把内容下移到刘海段之下居中；
    // 矮岛不避让，内容铺满居中、往上收，避免底部被裁切。
    CGFloat notchH = [self axs_notchHeight];
    CGFloat contentInset = (height > 56.0) ? notchH : 0.0;
    [self.island setContentTopInset:contentInset];
    self.island.frame = CGRectMake(x, offsetY, width, height);

    BOOL showBackground = [config axs_xiaoyu_boolForKey:@"showBackground" defaultValue:YES];
    [self.island setBackgroundVisible:showBackground];

    BOOL hideOnLockScreen = [config axs_xiaoyu_boolForKey:@"hideOnLockScreen" defaultValue:YES];
    // 面容识别活动需要在锁屏界面可见（LocalAuthentication 弹出于锁屏），对其豁免锁屏隐藏。
    BOOL biometricVisible = [activity.identifier containsString:@"biometric"];
    BOOL shouldHide = hideOnLockScreen && self.isLocked && !biometricVisible;
    self.window.hidden = shouldHide;
    // 锁屏不显示诊断：锁态/开关/窗口显隐/所在 scene 激活态/窗口层级。
    axs_xiaoyu_log(@"render: locked=%d hideOnLock=%d shouldHide=%d winHidden=%d scene=%ld level=%.1f acts=%lu",
                        self.isLocked, hideOnLockScreen, shouldHide, self.window.isHidden,
                        (long)self.window.windowScene.activationState, (double)self.window.windowLevel,
                        (unsigned long)acts.count);
    [self.island refreshLayout];
}

- (UIView *)contentViewForActivity:(AxsXiaoyuActivity *)activity {
    switch (activity.kind) {
        case AxsXiaoyuActivityKindMedia:
            return [[AxsXiaoyuMediaContentView alloc] init];
        default:
            return [[AxsXiaoyuCompactContentView alloc] init];
    }
}

- (Class)contentViewClassForActivity:(AxsXiaoyuActivity *)activity {
    return activity.kind == AxsXiaoyuActivityKindMedia
        ? [AxsXiaoyuMediaContentView class]
        : [AxsXiaoyuCompactContentView class];
}

#pragma mark - 圆点指示 / 手势

/// 重建顶部多 App 圆点：当前页放大高亮，其余半透明缩小，按调色板循环配色。
- (void)refreshDotsWithCount:(NSUInteger)count {
    for (UIView *arranged in [self.dotContainer.arrangedSubviews copy]) {
        [arranged removeFromSuperview];
    }
    [self.dotViews removeAllObjects];
    if (count <= 1) {
        self.dotContainer.hidden = YES;
        return;
    }
    self.dotContainer.hidden = NO;
    NSArray<UIColor *> *palette = @[
        [UIColor colorWithRed:0.20 green:0.48 blue:1.00 alpha:1.0],
        [UIColor colorWithRed:0.20 green:0.85 blue:0.45 alpha:1.0],
        [UIColor colorWithRed:1.00 green:0.58 blue:0.16 alpha:1.0],
        [UIColor colorWithRed:0.69 green:0.32 blue:0.87 alpha:1.0],
        [UIColor colorWithRed:1.00 green:0.18 blue:0.35 alpha:1.0]
    ];
    for (NSUInteger i = 0; i < count; i++) {
        BOOL active = (i == self.currentIndex);
        UIView *dot = [[UIView alloc] init];
        dot.translatesAutoresizingMaskIntoConstraints = NO;
        dot.backgroundColor = palette[i % palette.count];
        dot.alpha = active ? 1.0 : 0.45;
        // 槽位统一等高 4.5，圆心固定在槽中心；非当前页用围绕中心的缩放缩小，
        // 切换时尺寸从圆心向四周扩散 / 收缩，圆心不偏移。
        const CGFloat slotDiameter = 4.5;
        const CGFloat smallDiameter = 3.0;
        dot.layer.cornerRadius = slotDiameter / 2.0;
        if (!active) {
            dot.transform = CGAffineTransformMakeScale(smallDiameter / slotDiameter,
                                                       smallDiameter / slotDiameter);
        }
        [self.dotContainer addArrangedSubview:dot];
        [NSLayoutConstraint activateConstraints:@[
            [dot.widthAnchor constraintEqualToConstant:slotDiameter],
            [dot.heightAnchor constraintEqualToConstant:slotDiameter],
            [dot.centerXAnchor constraintEqualToAnchor:self.dotContainer.centerXAnchor],
        ]];
        [self.dotViews addObject:dot];
    }
}

/// Pan 跟手翻页：垂直方向切换 App（循环），水平方向仅音乐态切歌；
/// 拖拽过程内容跟随手指位移，松手按位移/速度阈值判定，弹簧回弹到位。
- (void)handlePan:(UIPanGestureRecognizer *)gesture {
    NSUInteger count = self.mutableActivities.count;
    AxsXiaoyuActivity *activity = self.currentActivity;
    BOOL isMedia = (activity.kind == AxsXiaoyuActivityKindMedia);
    UIView *body = self.island.contentContainer.subviews.lastObject;

    if (gesture.state == UIGestureRecognizerStateBegan) {
        self.panStart = [gesture translationInView:self.island];
        self.panAxisLocked = NO;
        self.panTrackAxis = NO;
        self.panActive = NO;
        self.panContentView = body;
        return;
    }

    CGPoint t = [gesture translationInView:self.island];
    CGPoint v = [gesture velocityInView:self.island];
    CGFloat dx = t.x - self.panStart.x;
    CGFloat dy = t.y - self.panStart.y;

    if (!self.panAxisLocked && (fabs(dx) > 8.0 || fabs(dy) > 8.0)) {
        self.panAxisLocked = YES;
        self.panTrackAxis = (fabs(dx) > fabs(dy));
    }

    UIView *content = self.panContentView ?: body;

    if (gesture.state == UIGestureRecognizerStateChanged) {
        if (!self.panAxisLocked || content == nil) return;
        if (self.panTrackAxis) {
            content.transform = CGAffineTransformMakeTranslation(dx, 0.0);
        } else {
            // 橡皮膜跟手：位移越大纵向越扁、横向略拉宽，松手后弹簧回弹。
            CGFloat stretch = MIN(fabs(dy) / 400.0, 0.06);
            CGAffineTransform tr = CGAffineTransformMakeTranslation(0.0, dy);
            content.transform = CGAffineTransformScale(tr, 1.0 + stretch * 0.8, 1.0 - stretch);
        }
        return;
    }

    // Ended / Cancelled / Failed：未锁定轴视为轻点，直接回弹。
    if (!self.panAxisLocked) {
        [self panResetContent:content];
        return;
    }

    const CGFloat threshold = 30.0;
    if (self.panTrackAxis) {
        // 水平切歌：右往左滑（dx 负）下一首，左往右滑（dx 正）上一首；仅音乐态响应。
        if (isMedia) {
            if (dx < -threshold || v.x < -300.0) {
                axs_xiaoyu_log(@"track pan: next");
                [self.mediaModule axs_nextTrack];
                [self axs_haptic];
            } else if (dx > threshold || v.x > 300.0) {
                axs_xiaoyu_log(@"track pan: previous");
                [self.mediaModule axs_previousTrack];
                [self axs_haptic];
            }
        }
        [self panResetContent:content];
    } else {
        // 垂直翻 App（循环）。
        BOOL didPage = NO;
        if (count > 1) {
            if (dy < -threshold || v.y < -300.0) {
                self.currentIndex = (self.currentIndex + 1) % count;
                didPage = YES;
            } else if (dy > threshold || v.y > 300.0) {
                self.currentIndex = (self.currentIndex == 0) ? count - 1 : self.currentIndex - 1;
                didPage = YES;
            }
        }
        if (didPage) {
            self.renderAnimated = YES;
            self.renderPageDirection = (dy < 0 || v.y < -300.0) ? 1 : -1;
            [self axs_haptic];
            [UIView animateWithDuration:0.30 delay:0.0
                usingSpringWithDamping:0.78 initialSpringVelocity:0.4
                options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction
                animations:^{ content.transform = CGAffineTransformIdentity; }
                completion:^(BOOL finished) { [self render]; }];
        } else {
            [self panResetContent:content];
        }
    }
}

/// 弹簧回弹到原位。
- (void)panResetContent:(UIView *)content {
    if (content == nil) return;
    [UIView animateWithDuration:0.24 delay:0.0
        usingSpringWithDamping:0.80 initialSpringVelocity:0.3
        options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction
        animations:^{ content.transform = CGAffineTransformIdentity; }
        completion:nil];
}

/// 轻量触控反馈：点击 / 翻页 / 长按触发一次轻微冲击振动；全程 @try，失败不影响手势。
- (void)axs_haptic {
    @try {
        UIImpactFeedbackGenerator *gen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        [gen prepare];
        [gen impactOccurred];
    } @catch (NSException *e) { }
}

- (void)handleTap:(UITapGestureRecognizer *)gesture {
    AxsXiaoyuActivity *activity = self.currentActivity;
    if (activity == nil) return;
    if (activity.kind == AxsXiaoyuActivityKindMedia) {
        [self.mediaModule axs_togglePlayPause];
    } else if ([activity.identifier containsString:@"recording"]) {
        // 先弹“取消 / 停止”确认面板，选停止才调用停止接口（对齐原生控制中心录屏操作）。
        [self axs_presentRecordingStopAlert];
    } else if ([activity.identifier containsString:@"screenshot"]) {
        // 定位现存系统截图预览窗口并激活远程视图（编辑器）；探针类 dump 保留在 axs_probeScreenshotEditor。
        axs_xiaoyu_log(@"tap: screenshot activity tapped, activating preview");
        [self.systemModule axs_activateScreenshotPreview];
    }
    [self axs_haptic];
    [self axs_bounce];
}

/// 录屏停止确认：自建覆盖浮层窗口（白色圆角卡片，取消 / 停止双按钮），
/// 不挂 SB 桌面 rootVC，避免弹窗被岛手势 / 层级挡住点不动、关不掉。
- (void)axs_presentRecordingStopAlert {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self axs_presentRecordingStopAlert]; });
        return;
    }
    @try {
        [self axs_dismissRecordingAlert];

        UIWindowScene *scene = [self axs_alertScene];
        UIWindow *window = scene != nil
            ? [[UIWindow alloc] initWithWindowScene:scene]
            : [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
        window.frame = [UIScreen mainScreen].bounds;
        // 必须高于岛窗口（1e7），否则弹窗被岛盖住。
        window.windowLevel = 10000001.0;
        window.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.35];
        window.rootViewController = [[UIViewController alloc] init];
        self.alertWindow = window;

        // 白色圆角卡片。
        UIView *card = [[UIView alloc] init];
        card.backgroundColor = [UIColor colorWithWhite:0.96 alpha:1.0];
        card.layer.cornerRadius = 16.0;
        card.clipsToBounds = YES;
        card.translatesAutoresizingMaskIntoConstraints = NO;
        [window.rootViewController.view addSubview:card];
        self.alertCard = card;

        UILabel *title = [[UILabel alloc] init];
        title.text = @"录屏";
        title.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightSemibold];
        title.textColor = [UIColor blackColor];
        title.textAlignment = NSTextAlignmentCenter;
        title.translatesAutoresizingMaskIntoConstraints = NO;
        [card addSubview:title];

        UILabel *message = [[UILabel alloc] init];
        message.text = @"停止录屏？";
        message.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightRegular];
        message.textColor = [UIColor colorWithWhite:0.35 alpha:1.0];
        message.textAlignment = NSTextAlignmentCenter;
        message.translatesAutoresizingMaskIntoConstraints = NO;
        [card addSubview:message];

        UIButton *cancel = [UIButton buttonWithType:UIButtonTypeSystem];
        [cancel setTitle:@"取消" forState:UIControlStateNormal];
        [cancel setTitleColor:[UIColor colorWithRed:0.0 green:0.48 blue:1.0 alpha:1.0]
                     forState:UIControlStateNormal];
        cancel.titleLabel.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightRegular];
        cancel.translatesAutoresizingMaskIntoConstraints = NO;
        [cancel addTarget:self action:@selector(axs_alertCancel) forControlEvents:UIControlEventTouchUpInside];
        [card addSubview:cancel];

        UIButton *stop = [UIButton buttonWithType:UIButtonTypeSystem];
        [stop setTitle:@"停止" forState:UIControlStateNormal];
        [stop setTitleColor:[UIColor colorWithRed:1.0 green:0.23 blue:0.19 alpha:1.0]
                    forState:UIControlStateNormal];
        stop.tintColor = [UIColor colorWithRed:1.0 green:0.23 blue:0.19 alpha:1.0];
        stop.titleLabel.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightRegular];
        stop.translatesAutoresizingMaskIntoConstraints = NO;
        [stop addTarget:self action:@selector(axs_alertStop) forControlEvents:UIControlEventTouchUpInside];
        [card addSubview:stop];

        UIView *vDivider = [[UIView alloc] init];
        vDivider.backgroundColor = [UIColor colorWithWhite:0.85 alpha:1.0];
        vDivider.translatesAutoresizingMaskIntoConstraints = NO;
        [card addSubview:vDivider];
        UIView *hDivider = [[UIView alloc] init];
        hDivider.backgroundColor = [UIColor colorWithWhite:0.85 alpha:1.0];
        hDivider.translatesAutoresizingMaskIntoConstraints = NO;
        [card addSubview:hDivider];

        CGFloat cardW = 260.0;
        [NSLayoutConstraint activateConstraints:@[
            [card.centerXAnchor constraintEqualToAnchor:window.rootViewController.view.centerXAnchor],
            [card.centerYAnchor constraintEqualToAnchor:window.rootViewController.view.centerYAnchor],
            [card.widthAnchor constraintEqualToConstant:cardW],

            [title.topAnchor constraintEqualToAnchor:card.topAnchor constant:18.0],
            [title.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:12.0],
            [title.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-12.0],

            [message.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:6.0],
            [message.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:12.0],
            [message.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-12.0],

            [hDivider.topAnchor constraintEqualToAnchor:message.bottomAnchor constant:18.0],
            [hDivider.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
            [hDivider.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
            [hDivider.heightAnchor constraintEqualToConstant:0.5],

            [cancel.topAnchor constraintEqualToAnchor:hDivider.bottomAnchor],
            [cancel.bottomAnchor constraintEqualToAnchor:card.bottomAnchor],
            [cancel.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
            [cancel.widthAnchor constraintEqualToAnchor:card.widthAnchor multiplier:0.5],
            [cancel.heightAnchor constraintEqualToConstant:44.0],

            [stop.topAnchor constraintEqualToAnchor:hDivider.bottomAnchor],
            [stop.bottomAnchor constraintEqualToAnchor:card.bottomAnchor],
            [stop.leadingAnchor constraintEqualToAnchor:vDivider.trailingAnchor],
            [stop.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
            [stop.widthAnchor constraintEqualToAnchor:card.widthAnchor multiplier:0.5],
            [stop.heightAnchor constraintEqualToConstant:44.0],

            [vDivider.topAnchor constraintEqualToAnchor:hDivider.bottomAnchor],
            [vDivider.bottomAnchor constraintEqualToAnchor:card.bottomAnchor],
            [vDivider.centerXAnchor constraintEqualToAnchor:card.centerXAnchor],
            [vDivider.widthAnchor constraintEqualToConstant:0.5],
        ]];

        window.hidden = NO;
        [window layoutIfNeeded];
        for (UIView *sv in card.subviews) {
            if ([sv isKindOfClass:[UIButton class]]) {
                UIButton *b = (UIButton *)sv;
                axs_xiaoyu_log(@"alert button: title=%@ frame=%@ titleLabel=%@",
                                    b.titleLabel.text, NSStringFromCGRect(b.frame),
                                    NSStringFromCGRect(b.titleLabel.frame));
            }
        }
        axs_xiaoyu_log(@"recording stop alert: self-presented overlay shown");
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"recording stop alert exception: %@", e.reason);
        [self.systemModule axs_stopRecording];
    }
}

/// 取前台激活主屏 scene（弹窗窗口绑定场景，与岛窗口同一路径）。
- (nullable UIWindowScene *)axs_alertScene {
    UIApplication *app = [UIApplication sharedApplication];
    for (UIScene *scene in app.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *ws = (UIWindowScene *)scene;
        if (ws.screen != [UIScreen mainScreen]) continue;
        if (ws.activationState != UISceneActivationStateForegroundActive) continue;
        return ws;
    }
    return nil;
}

- (void)axs_alertCancel {
    axs_xiaoyu_log(@"recording stop alert: cancel");
    [self axs_dismissRecordingAlert];
}

- (void)axs_alertStop {
    axs_xiaoyu_log(@"recording stop alert: stop");
    [self axs_dismissRecordingAlert];
    [self.systemModule axs_stopRecording];
}

- (void)axs_dismissRecordingAlert {
    if (self.alertWindow != nil) {
        self.alertWindow.hidden = YES;
        [self.alertWindow.rootViewController.view.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
        self.alertWindow = nil;
        self.alertCard = nil;
    }
}

/// 截图编辑入口标定探针：枚举已加载类中含 Screenshot/Editor/Thumbnail/Preview 的类名；
/// 对候选类 dump 实例/类方法列表，供真机回传标定拉起入口；若系统截图预览窗仍在层级中，尝试激活。
- (void)axs_probeScreenshotEditor {
    @try {
        NSMutableArray *hits = [NSMutableArray array];
        unsigned int count = 0;
        Class *classes = objc_copyClassList(&count);
        for (unsigned int i = 0; i < count; i++) {
            const char *name = class_getName(classes[i]);
            if (name == NULL) continue;
            NSString *s = [NSString stringWithUTF8String:name];
            if ([s containsString:@"Screenshot"] || [s containsString:@"Editor"] ||
                [s containsString:@"Thumbnail"] || [s containsString:@"Preview"]) {
                [hits addObject:s];
            }
        }
        free(classes);
        axs_xiaoyu_log(@"screenshot editor probe classes: %@", hits);

        // 候选类：dump 实例方法与类方法 selector，标定预览/编辑器拉起链路。
        NSArray<NSString *> *candidates = @[
            @"SSScreenshotsWindow", @"SSScreenshotsWindowRootViewController",
            @"SSUIShowScreenshotServiceRequest", @"SSUIShowScreenshotUIWithImageServiceRequest",
            @"SSScreenshotAction", @"SSScreenCapturer", @"SBScreenshotManager",
        ];
        for (NSString *cn in candidates) {
            Class cls = NSClassFromString(cn);
            if (cls == Nil) {
                axs_xiaoyu_log(@"screenshot editor probe: %@ not loaded", cn);
                continue;
            }
            NSMutableArray<NSString *> *instSels = [NSMutableArray array];
            unsigned int im = 0;
            Method *insts = class_copyMethodList(cls, &im);
            for (unsigned int j = 0; j < im; j++) {
                SEL s = method_getName(insts[j]);
                if (s != NULL) [instSels addObject:NSStringFromSelector(s)];
            }
            free(insts);
            NSMutableArray<NSString *> *clsSels = [NSMutableArray array];
            unsigned int cm = 0;
            Method *clss = class_copyMethodList(object_getClass(cls), &cm);
            for (unsigned int j = 0; j < cm; j++) {
                SEL s = method_getName(clss[j]);
                if (s != NULL) [clsSels addObject:NSStringFromSelector(s)];
            }
            free(clss);
            axs_xiaoyu_log(@"screenshot editor probe [%@] instance: %@", cn, instSels);
            axs_xiaoyu_log(@"screenshot editor probe [%@] meta: %@", cn, clsSels);
        }

        // 遍历现有窗口，找 SSScreenshotsWindow 实例并尝试激活远程 VC（入口未标定，先只读探测）。
        Class winCls = NSClassFromString(@"SSScreenshotsWindow");
        for (UIWindow *w in [UIApplication sharedApplication].windows) {
            if (winCls != Nil && [w isKindOfClass:winCls]) {
                SEL activate = NSSelectorFromString(@"activateRemoteViewControllerIfAppropriate");
                if ([w respondsToSelector:activate]) {
                    ((void (*)(id, SEL))objc_msgSend)(w, activate);
                    axs_xiaoyu_log(@"screenshot editor: activated existing SSScreenshotsWindow");
                }
            }
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"screenshot editor probe exception: %@", e.reason);
    }
}

/// 不允许识别器同时抢占，保证 Pan 轴判定唯一、切歌/翻页不被其他手势打断。
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return NO;
}

/// 点击轻微 Q 弹：内容先缩到 0.96，再弹簧顺滑回弹，避免过冲晃动。
- (void)axs_bounce {
    UIView *body = self.island.contentContainer;
    if (body == nil) body = self.island;
    body.transform = CGAffineTransformMakeScale(0.96, 0.96);
    [UIView animateWithDuration:0.28 delay:0.0
        usingSpringWithDamping:0.72 initialSpringVelocity:0.5
        options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction
        animations:^{ body.transform = CGAffineTransformIdentity; }
        completion:nil];
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    axs_xiaoyu_log(@"longPress began, index=%lu count=%lu", (unsigned long)self.currentIndex, (unsigned long)self.mutableActivities.count);
    [self axs_haptic];
    if (self.currentIndex >= self.mutableActivities.count) return;
    AxsXiaoyuActivity *activity = self.mutableActivities[self.currentIndex];
    NSString *bundleID = activity.launchBundleIdentifier;
    if (bundleID.length == 0) {
        // 音乐态无 bundleID：先经 SBMediaController 探针取，再按 PID 反查兜底。
        bundleID = [self axs_bundleFromMediaController];
    }
    if (bundleID.length == 0 && activity.launchPID > 0) {
        bundleID = [self axs_bundleForPID:activity.launchPID];
    }
    if (bundleID.length == 0) {
        axs_xiaoyu_log(@"longPress: empty bundle/pid for activity %@ pid=%d", activity.identifier, activity.launchPID);
        return;
    }
    [self axs_launchBundle:bundleID];
}

/// 经 SBMediaController.nowPlayingApplication 取当前播放 App bundleID（样本实证链路）。
- (NSString *)axs_bundleFromMediaController {
    @try {
        Class mc = NSClassFromString(@"SBMediaController");
        if (mc == Nil) return nil;
        SEL sharedSel = NSSelectorFromString(@"sharedInstance");
        if (![mc respondsToSelector:sharedSel]) return nil;
        id ctrl = ((id (*)(id, SEL))objc_msgSend)(mc, sharedSel);
        if (ctrl == nil) return nil;
        SEL appSel = NSSelectorFromString(@"nowPlayingApplication");
        if (![ctrl respondsToSelector:appSel]) return nil;
        id app = ((id (*)(id, SEL))objc_msgSend)(ctrl, appSel);
        SEL bidSel = NSSelectorFromString(@"bundleIdentifier");
        if (app != nil && [app respondsToSelector:bidSel]) {
            NSString *bid = ((id (*)(id, SEL))objc_msgSend)(app, bidSel);
            axs_xiaoyu_log(@"longPress media controller bundle: %@", bid);
            return [bid isKindOfClass:[NSString class]] ? bid : nil;
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"longPress media controller probe exception: %@", e.reason);
    }
    return nil;
}

/// 按进程 PID 反查 bundleID（音乐态长按拉起用）；接口选择器经真机探针标定。
- (NSString *)axs_bundleForPID:(int)pid {
    if (pid <= 0) return nil;
    @try {
        Class ctrlCls = NSClassFromString(@"SBApplicationController");
        if (ctrlCls == Nil) { axs_xiaoyu_log(@"pid probe: SBApplicationController nil"); return nil; }
        SEL sharedSel = NSSelectorFromString(@"sharedInstance");
        id ctrl = [ctrlCls respondsToSelector:sharedSel] ? ((id (*)(id, SEL))objc_msgSend)(ctrlCls, sharedSel) : nil;
        if (ctrl == nil) { axs_xiaoyu_log(@"pid probe: controller nil"); return nil; }
        SEL appsSel = NSSelectorFromString(@"applications");
        if (![ctrl respondsToSelector:appsSel]) { axs_xiaoyu_log(@"pid probe: no applications selector"); return nil; }
        NSArray *apps = ((id (*)(id, SEL))objc_msgSend)(ctrl, appsSel);
        for (id app in apps) {
            SEL pidSel = NSSelectorFromString(@"processIdentifier");
            SEL bidSel = NSSelectorFromString(@"bundleIdentifier");
            NSNumber *p = [app respondsToSelector:pidSel] ? ((id (*)(id, SEL))objc_msgSend)(app, pidSel) : nil;
            NSString *bid = [app respondsToSelector:bidSel] ? ((id (*)(id, SEL))objc_msgSend)(app, bidSel) : nil;
            if (p != nil && [p intValue] == pid && bid.length > 0) {
                axs_xiaoyu_log(@"pid probe: pid=%d -> %@", pid, bid);
                return bid;
            }
        }
        axs_xiaoyu_log(@"pid probe: pid=%d not found among %lu apps", pid, (unsigned long)apps.count);
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"pid probe exception: %@", e.reason);
    }
    return nil;
}

/// 按样本 openApplication: 双路径拉起 App：先 UIApplication launchApplicationWithIdentifier:suspended:，
/// 再 LSApplicationWorkspace / SBApplicationController defaultWorkspace openApplicationWithBundleID: 兜底。
- (void)axs_launchBundle:(NSString *)bundleID {
    if (bundleID.length == 0) return;
    @try {
        // 路径 1：UIApplication sharedApplication。
        Class appCls = NSClassFromString(@"UIApplication");
        SEL sharedSel = NSSelectorFromString(@"sharedApplication");
        SEL launchSel = NSSelectorFromString(@"launchApplicationWithIdentifier:suspended:");
        if (appCls != Nil && [appCls respondsToSelector:sharedSel]) {
            id app = ((id (*)(id, SEL))objc_msgSend)(appCls, sharedSel);
            if (app != nil && [app respondsToSelector:launchSel]) {
                ((BOOL (*)(id, SEL, NSString *, BOOL))objc_msgSend)(app, launchSel, bundleID, NO);
                axs_xiaoyu_log(@"launch via UIApplication: %@", bundleID);
                return;
            }
        }

        // 路径 2/3：工作区兜底。
        NSArray<Class> *workspaceClasses = @[
            NSClassFromString(@"LSApplicationWorkspace"),
            NSClassFromString(@"SBApplicationController"),
        ];
        SEL defaultSel = NSSelectorFromString(@"defaultWorkspace");
        SEL openSel = NSSelectorFromString(@"openApplicationWithBundleID:");
        for (Class wsCls in workspaceClasses) {
            if (wsCls == Nil || ![wsCls respondsToSelector:defaultSel]) continue;
            id workspace = ((id (*)(id, SEL))objc_msgSend)(wsCls, defaultSel);
            if (workspace != nil && [workspace respondsToSelector:openSel]) {
                ((BOOL (*)(id, SEL, NSString *))objc_msgSend)(workspace, openSel, bundleID);
                axs_xiaoyu_log(@"launch via workspace %@: %@", NSStringFromClass(wsCls), bundleID);
                return;
            }
        }
        axs_xiaoyu_log(@"launch workspace unavailable for: %@", bundleID);
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"launch bundle exception: %@ reason=%@", bundleID, e.reason);
    }
}

@end
