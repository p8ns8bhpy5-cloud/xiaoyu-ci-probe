#import "AxsXiaoyuController.h"
#import "AxsXiaoyuActivity.h"
#import "AxsXiaoyuModule.h"
#import "AxsXiaoyuConfig.h"
#import "AxsXiaoyuLog.h"
#import "AxsXiaoyuWindow.h"
#import "AxsXiaoyuRootViewController.h"
#import "AxsXiaoyuIslandView.h"
#import "AxsXiaoyuContentView.h"
#import "AxsXiaoyuMediaModule.h"
#import "AxsXiaoyuSystemModule.h"
#import "AxsXiaoyuLiveActivityModule.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <AVFoundation/AVFoundation.h>

// 内容视图子类（AxsXiaoyuContentViews.m）。
@interface AxsXiaoyuMediaContentView : AxsXiaoyuContentView @end
@interface AxsXiaoyuCallContentView : AxsXiaoyuContentView @end
@interface AxsXiaoyuFlashlightContentView : AxsXiaoyuContentView @end
@interface AxsXiaoyuBiometricContentView : AxsXiaoyuContentView @end
@interface AxsXiaoyuAlertContentView : AxsXiaoyuContentView @end
@interface AxsXiaoyuLiveContentView : AxsXiaoyuContentView @end

@interface AxsXiaoyuController () <AxsXiaoyuIslandViewDelegate>
@property (nonatomic, strong) NSMutableArray<AxsXiaoyuActivity *> *mutableActivities;
@property (nonatomic, strong) NSMutableArray<AxsXiaoyuModule *> *modules;
@property (nonatomic, strong) AxsXiaoyuWindow *window;
@property (nonatomic, strong) AxsXiaoyuIslandView *island;
@property (nonatomic, strong) AxsXiaoyuRootViewController *rootVC;
@property (nonatomic, assign) BOOL interfaceBuilt;
@property (nonatomic, assign) NSInteger sceneRetries;
@property (nonatomic, assign) BOOL isLocked;
@property (nonatomic, weak) UIWindow *lockHostWindow;
@property (nonatomic, assign) NSUInteger currentIndex;
@property (nonatomic, strong) AxsXiaoyuContentView *currentContentView;
@property (nonatomic, assign) BOOL expanded;
@property (nonatomic, assign) BOOL peeking;
@property (nonatomic, assign) BOOL userInteracting;
@property (nonatomic, strong) NSTimer *collapseTimer;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSTimer *> *transientTimers;
@property (nonatomic, assign) BOOL previewing;
@property (nonatomic, strong) NSTimer *previewTimer;
@property (nonatomic, strong) NSString *frontmostBundle;
@property (nonatomic, assign) AxsXiaoyuLayout layout;
@property (nonatomic, strong) UIImpactFeedbackGenerator *hapticGenerator;
@property (nonatomic, assign) BOOL captureHidden;
@property (nonatomic, assign) BOOL started;
@property (nonatomic, assign) BOOL collapsingToIdle;
@property (nonatomic, assign) BOOL pendingBioDropIn;
@end

@implementation AxsXiaoyuController {
    id _frontmostObserver;
}

+ (instancetype)sharedController {
    static AxsXiaoyuController *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ instance = [[self alloc] init]; });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _mutableActivities = [NSMutableArray array];
        _modules = [NSMutableArray array];
        _currentIndex = 0;
        _hapticGenerator = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    }
    return self;
}

- (NSArray<AxsXiaoyuActivity *> *)activities {
    @synchronized (self.mutableActivities) {
        return [self.mutableActivities copy];
    }
}

- (AxsXiaoyuMediaModule *)mediaModule {
    for (AxsXiaoyuModule *m in self.modules) {
        if ([m isKindOfClass:[AxsXiaoyuMediaModule class]]) return (AxsXiaoyuMediaModule *)m;
    }
    return nil;
}

- (AxsXiaoyuSystemModule *)systemModule {
    for (AxsXiaoyuModule *m in self.modules) {
        if ([m isKindOfClass:[AxsXiaoyuSystemModule class]]) return (AxsXiaoyuSystemModule *)m;
    }
    return nil;
}

- (AxsXiaoyuActivity *)currentActivity {
    NSArray *acts = [self visibleActivities];
    if (acts.count == 0) return nil;
    NSUInteger idx = MIN(self.currentIndex, acts.count - 1);
    return acts[idx];
}

#pragma mark - 启动

- (void)start {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self start]; });
        return;
    }
    if (self.started) return;
    @try {
        if (!self.interfaceBuilt) {
            // 样本实证（install 0x24b9c-0x24bc8）：取不到 scene 时每 0.5s 重试，最多 20 次。
            if ([AxsXiaoyuWindow axs_xiaoyu_pickScene] == nil && self.sceneRetries < 20) {
                self.sceneRetries += 1;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{ [self start]; });
                return;
            }
            [self buildInterface];
            [self registerModules];
            [self registerObservers];
            self.interfaceBuilt = YES;
            axs_xiaoyu_log(@"controller started, modules=%lu", (unsigned long)self.modules.count);
        }
        for (AxsXiaoyuModule *module in self.modules) {
            @try { [module start]; }
            @catch (NSException *e) { axs_xiaoyu_log(@"module start exception: %@ %@", module.class, e.reason); }
        }
        self.started = YES;
        if (self.isLocked) [self axs_syncWindowToLockScreen];
        [self axs_syncIslandHostForLockState];
        [self reloadLayout];
        [self render];
        axs_xiaoyu_log(@"controller start done: enabled=%d acts=%lu",
                       [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_isEnabled] ? 1 : 0,
                       (unsigned long)[self activities].count);
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"controller start exception: %@", e.reason);
    }
}

- (void)buildInterface {
    CGRect screen = [UIScreen mainScreen].bounds;
    self.island = [[AxsXiaoyuIslandView alloc] initWithFrame:screen];
    self.island.delegate = self;
    self.window = [[AxsXiaoyuWindow alloc] init];
    self.rootVC = [[AxsXiaoyuRootViewController alloc] initWithIsland:self.island];
    self.window.rootViewController = self.rootVC;
    self.window.island = self.island;
    __weak typeof(self) weakSelf = self;
    self.window.outsideTouchHandler = ^{ [weakSelf collapseAnimated:YES]; };
    self.window.hidden = YES;
}

- (void)registerModules {
    NSArray<Class> *moduleClasses = @[
        [AxsXiaoyuMediaModule class],
        [AxsXiaoyuLiveActivityModule class],
        [AxsXiaoyuSystemModule class],
    ];
    // 其余模块（通话 / 计时 / 附加通知 / 实验功能）若已编入，按类名加载。
    for (NSString *name in @[@"AxsXiaoyuCallModule", @"AxsXiaoyuTimerModule", @"AxsXiaoyuExtrasModule"]) {
        Class cls = NSClassFromString(name);
        if (cls != Nil) moduleClasses = [moduleClasses arrayByAddingObject:cls];
    }
    for (Class cls in moduleClasses) {
        AxsXiaoyuModule *module = [[cls alloc] initWithController:self];
        if (module != nil) [self.modules addObject:module];
    }
}

- (void)registerObservers {
    CFNotificationCenterRef center = CFNotificationCenterGetDarwinNotifyCenter();
    const char *names[] = {
        "com.apple.springboard.lockstate", "com.apple.springboard.hasBlankedScreen",
        "com.axs.xiaoyu/prefs", "com.axs.xiaoyu.prefs", "com.axs.xiaoyu.calibrate", "com.axs.xiaoyu.diagnose",
        "com.axs.xiaoyu.testpopup", "com.axs.xiaoyu.popup.whatsnew", "com.axs.xiaoyu.updatecheck",
        "com.axs.xiaoyu.updatepreview",
    };
    for (int i = 0; i < (int)(sizeof(names) / sizeof(names[0])); i++) {
        CFNotificationCenterAddObserver(center, (__bridge const void *)self, AxsXiaoyuDarwinHandler,
            CFStringCreateWithCString(NULL, names[i], kCFStringEncodingUTF8), NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately);
        // 面板/发布端存在斜杠与点号两种历史命名，统一同时注册两种，避免漏收通知。
        NSString *orig = [NSString stringWithCString:names[i] encoding:NSUTF8StringEncoding];
        NSString *alt = nil;
        if ([orig hasPrefix:@"com.axs.xiaoyu."]) {
            alt = [@"com.axs.xiaoyu/" stringByAppendingString:[orig substringFromIndex:@"com.axs.xiaoyu.".length]];
        } else if ([orig hasPrefix:@"com.axs.xiaoyu/"]) {
            alt = [@"com.axs.xiaoyu." stringByAppendingString:[orig substringFromIndex:@"com.axs.xiaoyu/".length]];
        }
        if (alt.length > 0) {
            CFNotificationCenterAddObserver(center, (__bridge const void *)self, AxsXiaoyuDarwinHandler,
                (__bridge CFStringRef)alt, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        }
    }
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(frontmostChanged:)
        name:@"UIApplicationDidBecomeActiveNotification" object:nil];
    NSNotificationCenter *dc = [NSNotificationCenter defaultCenter];
    [dc addObserver:self selector:@selector(frontmostChanged:) name:@"SBFrontMostApplicationDidReceiveFocusNotification" object:nil];
    [dc addObserver:self selector:@selector(captureChanged:) name:@"_UIScreenCapturedDidChangeNotification" object:nil];
    [dc addObserver:self selector:@selector(screenshotTaken:) name:@"UIApplicationUserDidTakeScreenshotNotification" object:nil];
    self.isLocked = [self readLocked];
    [self refreshFrontmost];
}

static void AxsXiaoyuDarwinHandler(CFNotificationCenterRef center, void *observer,
                                  CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    AxsXiaoyuController *controller = (__bridge AxsXiaoyuController *)observer;
    NSString *note = (__bridge NSString *)name;
    dispatch_async(dispatch_get_main_queue(), ^{ [controller handleDarwin:note]; });
}

- (void)handleDarwin:(NSString *)note {
    NSString *norm = [note hasPrefix:@"com.axs.xiaoyu/"] ? [@"com.axs.xiaoyu." stringByAppendingString:[note substringFromIndex:@"com.axs.xiaoyu/".length]] : note;
    if ([norm isEqualToString:@"com.axs.xiaoyu.prefs"]) {
        [self prefsDidChange];
    } else if ([norm hasPrefix:@"com.apple.springboard."]) {
        self.isLocked = [self readLocked];
        if ([norm isEqualToString:@"com.apple.springboard.lockstate"]) [self axs_syncWindowToLockScreen];
        [self render];
    } else if ([norm isEqualToString:@"com.axs.xiaoyu.calibrate"]) {
        [self.island flashCalibrationWithDuration:2.0];
    } else if ([norm isEqualToString:@"com.axs.xiaoyu.testpopup"]) {
        [self presentAlertWithTitle:@"小雨弹窗" message:@"所有应用里的弹窗都会像这样显示在刘海里" buttons:@[@"不错"] preferred:0 choice:nil];
    } else if ([norm isEqualToString:@"com.axs.xiaoyu.diagnose"]) {
        [self copyDiagnostics];
    } else if ([norm isEqualToString:@"com.axs.xiaoyu.updatecheck"] || [norm isEqualToString:@"com.axs.xiaoyu.updatepreview"]) {
        [self presentAlertWithTitle:@"小雨" message:@"已是最新版本" buttons:@[@"好"] preferred:0 choice:nil];
    } else if ([norm isEqualToString:@"com.axs.xiaoyu.popup.whatsnew"]) {
        [self presentAlertWithTitle:@"更新内容" message:@"刘海活动、通知提醒与手势操作，全部集中在这里。" buttons:@[@"不错"] preferred:0 choice:nil];
    }
}

- (void)prefsDidChange {
    // 先同步刷新一次快照，避免本回调与 Config 异步 reload 竞态导致仍按旧值布局。
    @try { [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_reload]; } @catch (NSException *e) {}
    [self reloadLayout];
    AxsXiaoyuConfig *cfg = [AxsXiaoyuConfig axs_xiaoyu_shared];
    axs_xiaoyu_log(@"prefs changed: enabled=%d style=%ld sides=%.1f chin=%.1f margin=%.1f wOff=%.1f hOff=%.1f round=%.2f notchRound=%.2f",
        [cfg axs_xiaoyu_isEnabled] ? 1 : 0,
        (long)[cfg axs_xiaoyu_doubleForKey:@"compactStyle" defaultValue:2.0],
        [cfg axs_xiaoyu_doubleForKey:@"sidesWidth" defaultValue:46.0],
        [cfg axs_xiaoyu_doubleForKey:@"chinHeight" defaultValue:30.0],
        [cfg axs_xiaoyu_doubleForKey:@"expandedMargin" defaultValue:8.0],
        [cfg axs_xiaoyu_doubleForKey:@"notchWidthOffset" defaultValue:0.0],
        [cfg axs_xiaoyu_doubleForKey:@"notchHeightOffset" defaultValue:0.0],
        [cfg axs_xiaoyu_doubleForKey:@"roundness" defaultValue:1.0],
        [cfg axs_xiaoyu_doubleForKey:@"notchRoundness" defaultValue:1.0]);
    for (AxsXiaoyuModule *m in self.modules) {
        @try { [m prefsDidChange]; } @catch (NSException *e) {}
    }
    [self render];
    // 没有活动时也短暂显示当前尺寸的岛，方便在设置里拖滑杆时即时看到大小变化。
    [self previewLayoutIfIdle];
}

- (void)previewLayoutIfIdle {
    if (![[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_isEnabled]) return;
    if ([self visibleActivities].count > 0) return;
    self.previewing = YES;
    [self render];
    [self.previewTimer invalidate];
    __weak typeof(self) weakSelf = self;
    self.previewTimer = [NSTimer scheduledTimerWithTimeInterval:1.5 repeats:NO block:^(NSTimer *t) {
        typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf == nil) return;
        strongSelf.previewing = NO;
        [strongSelf render];
    }];
}

#pragma mark - 状态

// 锁屏时把岛视图直接挂进系统 SBCoverSheetWindow（与原生锁屏同一窗口层级），
// 解决锁屏上独立 UIWindow 截图可见但真机不显示的问题；解锁后挂回自己窗口。
- (void)axs_attachIslandToLockHost:(UIWindow *)cover {
    if (self.island == nil || cover == nil) return;
    if (self.island.superview == cover && self.lockHostWindow == cover) return;
    axs_xiaoyu_log(@"island attach to lock host: %@ (cover=%.0fx%.0f level=%.0f)",
                   NSStringFromClass(cover.class), cover.bounds.size.width, cover.bounds.size.height, cover.windowLevel);
    [self.island removeFromSuperview];
    [cover addSubview:self.island];
    [cover bringSubviewToFront:self.island];
    self.island.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.island.frame = cover.bounds;
    self.island.layer.zPosition = 10000.0;
    [self.island setNeedsLayout];
    self.lockHostWindow = cover;
}

- (void)axs_detachIslandFromLockHost {
    if (self.lockHostWindow == nil) return;
    axs_xiaoyu_log(@"island detach from lock host: %@", NSStringFromClass(self.lockHostWindow.class));
    self.lockHostWindow = nil;
    [self.island removeFromSuperview];
    self.island.layer.zPosition = 0.0;
    if (self.rootVC.view != nil) {
        [self.rootVC.view addSubview:self.island];
        self.island.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        self.island.frame = self.rootVC.view.bounds;
    }
    [self.island setNeedsLayout];
}

- (void)axs_syncIslandHostForLockState {
    if (self.isLocked) {
        UIWindow *cover = [AxsXiaoyuWindow axs_xiaoyu_lockScreenWindow];
        if (cover != nil) [self axs_attachIslandToLockHost:cover];
    } else {
        [self axs_detachIslandFromLockHost];
    }
}

// 锁屏时切到锁屏窗口所在 scene 并输出场景/窗口诊断；解锁后切回带主界面的场景。
- (void)axs_syncWindowToLockScreen {
    UIWindow *cover = [AxsXiaoyuWindow axs_xiaoyu_lockScreenWindow];
    NSMutableString *diag = [NSMutableString stringWithString:@"lock windows:"];
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in [(UIWindowScene *)scene windows]) {
            NSString *cls = NSStringFromClass(w.class);
            if (![cls containsString:@"CoverSheet"] && ![cls containsString:@"LockScreen"] &&
                ![cls containsString:@"Wallpaper"] && ![cls containsString:@"HomeScreen"] &&
                ![cls containsString:@"StatusBar"]) continue;
            [diag appendFormat:@" %@(L%.0f,h%d)", cls, w.windowLevel, w.hidden ? 1 : 0];
        }
    }
    axs_xiaoyu_log(@"%@", diag);
    if (self.isLocked && cover != nil) {
        [self.window axs_xiaoyu_attachToSceneOfWindow:cover];
        [self axs_attachIslandToLockHost:cover];
    } else {
        [self axs_detachIslandFromLockHost];
    }
}

- (BOOL)readLocked {
    @try {
        Class cls = NSClassFromString(@"SBLockScreenManager");
        id mgr = [cls performSelector:NSSelectorFromString(@"sharedInstance")];
        return [mgr respondsToSelector:NSSelectorFromString(@"isUILocked")] ? [mgr performSelector:NSSelectorFromString(@"isUILocked")] : NO;
    } @catch (NSException *e) {
        return NO;
    }
}

- (void)frontmostChanged:(NSNotification *)note {
    [self refreshFrontmost];
    [self render];
}

- (void)refreshFrontmost {
    NSString *bundle = nil;
    @try {
        Class cls = NSClassFromString(@"SBFrontMostController");
        id c = [cls performSelector:NSSelectorFromString(@"sharedInstance")];
        id app = [c performSelector:NSSelectorFromString(@"frontMostApplication")];
        bundle = [app performSelector:NSSelectorFromString(@"bundleIdentifier")];
    } @catch (NSException *e) {}
    self.frontmostBundle = bundle ?: @"com.apple.springboard";
}

- (void)captureChanged:(NSNotification *)note {
    BOOL captured = [self isCaptured];
    BOOL hideFromCapture = [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"hideFromCapture" defaultValue:NO];
    self.captureHidden = captured && hideFromCapture;
    [self render];
}

- (BOOL)isCaptured {
    @try {
        return [[UIScreen mainScreen] respondsToSelector:NSSelectorFromString(@"isCaptured")] &&
               [[UIScreen mainScreen] performSelector:NSSelectorFromString(@"isCaptured")];
    } @catch (NSException *e) {
        return NO;
    }
}

- (void)screenshotTaken:(NSNotification *)note {
    if (![[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"hideFromCapture" defaultValue:NO]) return;
    self.captureHidden = YES;
    self.window.hidden = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self.captureHidden = NO;
        [self render];
    });
}

#pragma mark - 布局

- (void)reloadLayout {
    AxsXiaoyuConfig *config = [AxsXiaoyuConfig axs_xiaoyu_shared];
    NSInteger style = (NSInteger)[config axs_xiaoyu_doubleForKey:@"compactStyle" defaultValue:2.0];
    if (style == 2) style = 0; // Auto：竖屏按 Drop Down 处理
    CGFloat sideWidth = [config axs_xiaoyu_doubleForKey:@"sidesWidth" defaultValue:46.0];
    CGFloat wOff = [config axs_xiaoyu_doubleForKey:@"notchWidthOffset" defaultValue:0.0];
    CGFloat hOff = [config axs_xiaoyu_doubleForKey:@"notchHeightOffset" defaultValue:0.0];
    self.layout = AxsXiaoyuLayoutMake(wOff, hOff, style, sideWidth);
    self.island.layout = self.layout;
    self.island.bounciness = [config axs_xiaoyu_doubleForKey:@"bounciness" defaultValue:0.6];
    self.island.animationSpeed = [config axs_xiaoyu_doubleForKey:@"animationSpeed" defaultValue:1.0];
    NSInteger edge = (NSInteger)[config axs_xiaoyu_doubleForKey:@"edgeStyle" defaultValue:0.0];
    CGFloat opacity = [config axs_xiaoyu_doubleForKey:@"highlightOpacity" defaultValue:0.65];
    UIColor *edgeColor = [UIColor systemBlueColor];
    if (edge & 1) edgeColor = [UIColor systemBlueColor];
    if (edge & 2) edgeColor = [UIColor colorWithRed:1.0 green:0.2 blue:0.4 alpha:1.0];
    if (edge & 4) edgeColor = [UIColor systemGreenColor];
    if (edge & 8) edgeColor = [UIColor colorWithRed:0.62 green:0.36 blue:1.0 alpha:1.0];
    [self.island setEdgeColor:edgeColor alpha:(edge != 0) ? opacity : 0.0];
    BOOL hideBackground = [config axs_xiaoyu_boolForKey:@"hideIslandBackground" defaultValue:NO];
    [self.island setBodyBackgroundHidden:hideBackground];
}

- (AxsXiaoyuSize)compactSizeForActivity:(AxsXiaoyuActivity *)activity {
    AxsXiaoyuSize size = AxsXiaoyuCompactBodySize(self.layout);

    NSString *compactText = activity.text.length > 0 ? activity.text : activity.lyric.length > 0 ? activity.lyric : activity.title;
    if (compactText.length > 0 && size.width < 120.0 && self.layout.compactStyle == 1) {
        // Sides 样式带文字时按样本 keptSideForActivity 放宽一侧宽度。
        CGFloat needed = 14.0 + 17.0 + 6.0 + MIN(140.0, [compactText sizeWithAttributes:@{NSFontAttributeName: [UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold]}].width) + 14.0;
        size.width = MAX(size.width, self.layout.notchWidth + needed);
    }
    return size;
}

#pragma mark - 活动队列

- (void)updateActivity:(AxsXiaoyuActivity *)activity {
    if (activity == nil || activity.identifier == nil) return;
    self.collapsingToIdle = NO;
    BOOL isNew = NO;
    NSUInteger newIndex = 0;
    __block BOOL bioWasPresent = NO;
    @synchronized (self.mutableActivities) {
        NSUInteger existing = [self.mutableActivities indexOfObjectPassingTest:^BOOL(AxsXiaoyuActivity *a, NSUInteger idx, BOOL *stop) {
            return [a.identifier isEqualToString:activity.identifier];
        }];
        bioWasPresent = (existing != NSNotFound);
        if (existing == NSNotFound) { [self.mutableActivities addObject:activity]; isNew = YES; }
        else [self.mutableActivities setObject:activity atIndexedSubscript:existing];
        [self.mutableActivities sortUsingComparator:^NSComparisonResult(AxsXiaoyuActivity *a, AxsXiaoyuActivity *b) {
            if (a.priority != b.priority) return a.priority > b.priority ? NSOrderedAscending : NSOrderedDescending;
            return NSOrderedSame;
        }];
        if (isNew) {
            // 新到的活动立刻切到它自己的内容，避免停在旧活动（音乐/充电/截图）上。
            newIndex = [self.mutableActivities indexOfObjectIdenticalTo:activity];
            if (newIndex == NSNotFound) newIndex = 0;
        }
    }
    if (isNew) self.currentIndex = newIndex;
    if (activity.kind == AxsXiaoyuActivityKindBiometric && !bioWasPresent) self.pendingBioDropIn = YES;
    if (activity.duration > 0 && !activity.staysUntilDismissed) [self restartTransientTimerFor:activity];
    [self render];
    [self restartCollapseTimer];
}

- (void)removeActivityWithIdentifier:(NSString *)identifier {
    __block BOOL removedBio = NO;
    @synchronized (self.mutableActivities) {
        NSIndexSet *indexes = [self.mutableActivities indexesOfObjectsPassingTest:^BOOL(AxsXiaoyuActivity *a, NSUInteger idx, BOOL *stop) {
            if ([a.identifier isEqualToString:identifier] && a.kind == AxsXiaoyuActivityKindBiometric) removedBio = YES;
            return [a.identifier isEqualToString:identifier];
        }];
        [self.mutableActivities removeObjectsAtIndexes:indexes];
    }
    if (self.currentIndex >= self.mutableActivities.count) self.currentIndex = 0;
    // 刘海屏：不做“缩成刘海胶囊（灵动岛）”的中间态，整张紧凑卡直接上滑回缩出顶部，动画结束立刻隐藏。
    if (removedBio && self.mutableActivities.count == 0 && self.isLocked && self.window != nil && !self.window.hidden) {
        if (self.collapsingToIdle) return;
        self.collapsingToIdle = YES;
        __weak typeof(self) weakSelf = self;
        [self.island retractBodyUpAnimated:YES completion:^{
            AxsXiaoyuController *ss = weakSelf;
            if (ss == nil || !ss.collapsingToIdle) return;
            ss.collapsingToIdle = NO;
            if (ss.mutableActivities.count == 0 && ss.isLocked) {
                ss.window.hidden = YES;
                [ss.island setBodyVisible:NO];
                [ss.island presentContentView:nil];
                [ss.island resetBodyTransform];
            } else {
                [ss.island resetBodyTransform];
                [ss render];
            }
        }];
        return;
    }
    [self render];
}

- (AxsXiaoyuActivity *)activityWithIdentifier:(NSString *)identifier {
    for (AxsXiaoyuActivity *a in self.activities) {
        if ([a.identifier isEqualToString:identifier]) return a;
    }
    return nil;
}

- (void)axs_refreshMediaLevels:(NSArray<NSNumber *> *)levels {
    AxsXiaoyuActivity *media = [self activityWithIdentifier:@"media"];
    if (media == nil) return;
    media.audioLevels = levels;
    [self.currentContentView setNeedsLayout];
}

// 可见活动：按 hideWhenAppActive 过滤所属 App 在前台的活动；锁屏下按样本全部可见（锁屏由窗口显隐控制）。
- (NSArray<AxsXiaoyuActivity *> *)visibleActivities {
    BOOL hideWhenActive = [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"hideWhenAppActive" defaultValue:YES];
    NSMutableArray *visible = [NSMutableArray array];
    for (AxsXiaoyuActivity *a in self.activities) {
        if (hideWhenActive && a.owningBundleIdentifiers.count > 0 && [a.owningBundleIdentifiers containsObject:self.frontmostBundle]) continue;
        [visible addObject:a];
    }
    return visible;
}

#pragma mark - 渲染

- (void)render {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self render]; });
        return;
    }
    [self axs_syncIslandHostForLockState];
    AxsXiaoyuConfig *config = [AxsXiaoyuConfig axs_xiaoyu_shared];
    BOOL enabled = [config axs_xiaoyu_isEnabled];
    NSArray *acts = [self visibleActivities];
    BOOL virtualNotch = [config axs_xiaoyu_boolForKey:@"virtualNotch" defaultValue:NO];
    BOOL virtualIdle = [config axs_xiaoyu_boolForKey:@"virtualNotchIdle" defaultValue:NO];

    BOOL hideIntoNotch = [config axs_xiaoyu_boolForKey:@"hideIntoNotch" defaultValue:NO];
    BOOL idleNotch = (virtualNotch && virtualIdle) || hideIntoNotch;
    if (!enabled || self.captureHidden || acts.count == 0) {
        if (self.collapsingToIdle && acts.count == 0) return;
        if (!enabled || self.captureHidden || !(idleNotch || self.previewing)) {
            self.window.hidden = YES;
            [self.island setBodyVisible:NO];
            [self stopCollapseTimer];
            [self updateStatusBarFade:NO];
            return;
        }
    }

    self.window.hidden = NO;
    AxsXiaoyuActivity *activity = nil;
    if (acts.count > 0) {
        if (self.currentIndex >= acts.count) self.currentIndex = acts.count - 1;
        activity = acts[self.currentIndex];
    }

    [self updateBubbles:acts];
    [self applyInteractionState];

    if (self.expanded && activity != nil) {
        [self renderExpanded:activity animated:NO];
    } else if (activity != nil) {
        [self renderCompact:activity animated:NO];
    } else {
        // 空闲：虚拟刘海（wantsIdleNotch）/隐藏进刘海（hideIntoNotch）或设置变更预览。
        [self.island setShowsIdleNotch:YES];
        CGSize idleSize = CGSizeMake(self.layout.notchWidth, self.layout.notchHeight);
        CGFloat idleRadius = self.layout.notchRadius;
        if (self.previewing && !idleNotch) {
            AxsXiaoyuSize cs = AxsXiaoyuCompactBodySize(self.layout);
            idleSize = CGSizeMake(cs.width, cs.height);
            idleRadius = AxsXiaoyuCompactCornerRadius(self.layout);
        }
        [self.island setBodySize:idleSize radius:idleRadius animated:NO completion:nil];
        [self.island setBodyVisible:YES];
        [self.island presentContentView:nil];
    }
    [self updateStatusBarFade:self.expanded && [config axs_xiaoyu_boolForKey:@"fadeStatusBar" defaultValue:YES]];
}

- (void)renderCompact:(AxsXiaoyuActivity *)activity animated:(BOOL)animated {
    AxsXiaoyuSize size = [self compactSizeForActivity:activity];
    CGFloat radius = AxsXiaoyuCompactCornerRadius(self.layout);
    axs_xiaoyu_log(@"layout compact: style=%ld notch=%.1fx%.1f side=%.1f chin=%.1f -> body=%.1fx%.1f r=%.1f",
        (long)self.layout.compactStyle, self.layout.notchWidth, self.layout.notchHeight,
        self.layout.sideWidth, self.layout.chinHeight,
        size.width, size.height, radius);
    self.expanded = NO;
    self.island.expanded = NO;
    [self.island setBodyVisible:YES];
    BOOL bioDropIn = (activity.kind == AxsXiaoyuActivityKindBiometric && self.pendingBioDropIn);
    if (activity.kind == AxsXiaoyuActivityKindBiometric) self.pendingBioDropIn = NO;
    if (bioDropIn) {
        [self.island setBodyDropInSize:CGSizeMake(size.width, size.height) radius:radius completion:nil];
    } else {
        [self.island resetBodyTransform];
        [self.island setBodySize:CGSizeMake(size.width, size.height) radius:radius animated:animated completion:nil];
    }
    AxsXiaoyuContentView *content = [self contentViewForActivity:activity];
    content.expanded = NO;
    [content configureWithActivity:activity];
    [content setExpanded:NO];
    if (content.superview == nil) [self.island presentContentView:content];
    self.currentContentView = content;
    [self.island setBubbleVisible:NO];
}

- (void)renderExpanded:(AxsXiaoyuActivity *)activity animated:(BOOL)animated {
    self.expanded = YES;
    self.island.expanded = YES;
    [self.island setBodyVisible:YES];
    AxsXiaoyuContentView *content = [self contentViewForActivity:activity];
    [content configureWithActivity:activity];
    CGFloat height = [content expandedHeight];
    [self.island setBodySize:CGSizeMake(AxsXiaoyuExpandedWidth(self.layout), height) radius:AxsXiaoyuExpandedCornerRadius(self.layout, height) animated:animated completion:nil];
    [content setExpanded:YES];
    if (content.superview == nil) [self.island presentContentView:content];
    self.currentContentView = content;
    [self.island setBubbleVisible:[self visibleActivities].count > 1];
}

- (AxsXiaoyuContentView *)contentViewForActivity:(AxsXiaoyuActivity *)activity {
    Class cls = [AxsXiaoyuContentView class];
    switch (activity.kind) {
        case AxsXiaoyuActivityKindMedia: cls = [AxsXiaoyuMediaContentView class]; break;
        case AxsXiaoyuActivityKindCall: cls = [AxsXiaoyuCallContentView class]; break;
        case AxsXiaoyuActivityKindFlashlight:
        case AxsXiaoyuActivityKindFlashlightBeam:
        case AxsXiaoyuActivityKindFlashlightModern: cls = [AxsXiaoyuFlashlightContentView class]; break;
        case AxsXiaoyuActivityKindBiometric: cls = [AxsXiaoyuBiometricContentView class]; break;
        case AxsXiaoyuActivityKindAlert: cls = [AxsXiaoyuAlertContentView class]; break;
        case AxsXiaoyuActivityKindLive: cls = [AxsXiaoyuLiveContentView class]; break;
        default: cls = [AxsXiaoyuContentView class]; break;
    }
    if (self.currentContentView != nil && [self.currentContentView isMemberOfClass:cls]) return self.currentContentView;
    AxsXiaoyuContentView *view = [[cls alloc] init];
    __weak typeof(self) weakSelf = self;
    view.actionRequest = ^(NSString *action) {
        if ([action isEqualToString:@"expand"]) [weakSelf expandAnimated:YES];
    };
    return view;
}

- (void)updateBubbles:(NSArray<AxsXiaoyuActivity *> *)acts {
    NSMutableArray *glyphs = [NSMutableArray array];
    NSMutableArray *tints = [NSMutableArray array];
    for (AxsXiaoyuActivity *a in acts) {
        UIImage *glyph = a.icon ?: [UIImage systemImageNamed:@"app.fill"];
        [glyphs addObject:glyph];
        [tints addObject:a.tintColor ?: [UIColor blackColor]];
    }
    [self.island setBubbleGlyphs:glyphs current:self.currentIndex tints:tints];
}

- (void)applyInteractionState {
    BOOL notchPeek = [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"notchPeek" defaultValue:YES];
    BOOL idle = [self visibleActivities].count == 0;
    [self.island setNotchTapEnabled:(notchPeek && idle) holdEnabled:idle];
}

#pragma mark - 展开态与定时器

- (void)expandAnimated:(BOOL)animated {
    NSArray *acts = [self visibleActivities];
    if (acts.count == 0) return;
    if (self.currentIndex >= acts.count) self.currentIndex = 0;
    [self haptic];
    [self renderExpanded:acts[self.currentIndex] animated:animated];
    [self restartCollapseTimer];
}

- (void)collapseAnimated:(BOOL)animated {
    if (!self.expanded) return;
    NSArray *acts = [self visibleActivities];
    if (acts.count == 0) { [self render]; return; }
    if (self.currentIndex >= acts.count) self.currentIndex = acts.count - 1;
    [self renderCompact:acts[self.currentIndex] animated:animated];
    [self updateStatusBarFade:NO];
}

- (void)restartCollapseTimer {
    [self stopCollapseTimer];
    NSTimeInterval delay = [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_doubleForKey:@"autoCollapseDelay" defaultValue:5.0];
    if (delay <= 0) return;
    self.collapseTimer = [NSTimer scheduledTimerWithTimeInterval:delay target:self selector:@selector(collapseTimerFired) userInfo:nil repeats:NO];
}

- (void)stopCollapseTimer {
    [self.collapseTimer invalidate];
    self.collapseTimer = nil;
}

- (void)collapseTimerFired {
    self.collapseTimer = nil;
    if (self.userInteracting) { [self restartCollapseTimer]; return; }
    [self collapseAnimated:YES];
}

- (void)restartTransientTimerFor:(AxsXiaoyuActivity *)activity {
    if (activity.duration <= 0 || activity.identifier == nil) return;
    if (self.transientTimers == nil) self.transientTimers = [NSMutableDictionary dictionary];
    NSString *ident = activity.identifier;
    NSTimer *old = self.transientTimers[ident];
    if (old != nil) [old invalidate];
    __weak typeof(self) weakSelf = self;
    NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:activity.duration repeats:NO block:^(NSTimer *t) {
        typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf == nil) return;
        [strongSelf.transientTimers removeObjectForKey:ident];
        // 仅在仍是同一条活动（未被同 id 新事件刷新替换）时移除，避免误删新卡片。
        if ([strongSelf activityWithIdentifier:ident] == activity) {
            [strongSelf removeActivityWithIdentifier:ident];
        }
    }];
    self.transientTimers[ident] = timer;
}

#pragma mark - 手势回调

- (void)islandViewDidTap:(AxsXiaoyuIslandView *)view atPoint:(CGPoint)point {
    [self userDidInteract];
    AxsXiaoyuActivity *activity = [self currentActivity];
    if (activity == nil) return;
    if (activity.kind == AxsXiaoyuActivityKindBiometric) return; // 面容卡不响应点击展开大卡片
    if (activity.kind == AxsXiaoyuActivityKindMedia) {
        // 音乐：点击暂停/播放，长按才打开来源 App；不再展开大卡片。
        [self haptic];
        if (activity.primaryAction) activity.primaryAction();
        return;
    }
    if (self.expanded) {
        // 展开态点击内容：执行主动作或打开来源 App。
        if (activity.primaryAction) { [self haptic]; activity.primaryAction(); return; }
        if (activity.launchBundleIdentifier.length > 0) [self openApplication:activity.launchBundleIdentifier];
        return;
    }
    [self expandAnimated:YES];
}

- (void)islandViewDidLongPress:(AxsXiaoyuIslandView *)view {
    [self haptic];
    AxsXiaoyuActivity *activity = [self currentActivity];
    if (activity == nil) return;
    if (activity.launchBundleIdentifier.length > 0) [self openApplication:activity.launchBundleIdentifier];
}

- (void)islandViewDidSwipeUp:(AxsXiaoyuIslandView *)view {
    if (![[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"swipeUpDismiss" defaultValue:YES]) return;
    AxsXiaoyuActivity *activity = [self currentActivity];
    if (activity == nil) return;
    [self haptic];
    [self removeActivityWithIdentifier:activity.identifier];
}

- (void)islandViewDidSwipeHorizontally:(AxsXiaoyuIslandView *)view direction:(NSInteger)direction {
    [self userDidInteract];
    AxsXiaoyuActivity *activity = [self currentActivity];
    if (activity == nil) return;
    if (activity.kind == AxsXiaoyuActivityKindMedia) {
        // 右滑上一首、左滑下一首（与常见音乐手势一致）。
        if (direction > 0) { if (activity.previousAction) activity.previousAction(); }
        else { if (activity.nextAction) activity.nextAction(); }
        return;
    }
    NSArray *acts = [self visibleActivities];
    if (acts.count <= 1) return;
    NSInteger idx = (NSInteger)self.currentIndex + direction;
    if (idx < 0) idx = (NSInteger)acts.count - 1;
    if (idx >= (NSInteger)acts.count) idx = 0;
    self.currentIndex = (NSUInteger)idx;
    [self render];
}

- (void)islandViewDidTapBubble:(AxsXiaoyuIslandView *)view index:(NSUInteger)index {
    [self userDidInteract];
    if (index < [self visibleActivities].count) {
        self.currentIndex = index;
        [self renderExpanded:[self visibleActivities][index] animated:YES];
    }
}

- (void)islandViewDidTapNotch:(AxsXiaoyuIslandView *)view {
    // notch peek：点刘海短暂展示活动列表（样本 showPeekSlay）。
    NSArray *acts = [self visibleActivities];
    if (acts.count == 0) return;
    [self haptic];
    self.peeking = YES;
    [self renderExpanded:acts[MIN(self.currentIndex, acts.count - 1)] animated:YES];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self.peeking = NO;
        [self collapseAnimated:YES];
    });
}

- (void)islandViewDidHoldNotch:(AxsXiaoyuIslandView *)view {
    [self performHoldAction];
}

- (void)islandViewDidScrub:(AxsXiaoyuIslandView *)view progress:(CGFloat)progress {
    AxsXiaoyuActivity *activity = [self currentActivity];
    if (activity.seekAction && activity.mediaDuration > 0) activity.seekAction(progress * activity.mediaDuration);
}

- (void)islandViewDidStretch:(AxsXiaoyuIslandView *)view offset:(CGFloat)offset {
}

- (void)islandViewDidEndStretch:(AxsXiaoyuIslandView *)view {
    [self restartCollapseTimer];
}

- (void)islandViewDidTapOutside:(AxsXiaoyuIslandView *)view {
    [self collapseAnimated:YES];
}

- (void)userDidInteract {
    self.userInteracting = YES;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(endInteraction) object:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self endInteraction]; });
}

- (void)endInteraction {
    self.userInteracting = NO;
    [self restartCollapseTimer];
}

- (void)haptic {
    if (![[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"haptics" defaultValue:YES]) return;
    @try { [self.hapticGenerator impactOccurred]; } @catch (NSException *e) {}
}

- (void)openApplication:(NSString *)bundle {
    if (![bundle isKindOfClass:[NSString class]] || bundle.length == 0) return;
    NSString *bid = [bundle copy];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.03 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @try {
            Class cls = NSClassFromString(@"LSApplicationWorkspace");
            if (cls == Nil) { axs_xiaoyu_log(@"openApplication: workspace class missing"); return; }
            id ws = ((id (*)(id, SEL))objc_msgSend)(cls, NSSelectorFromString(@"defaultWorkspace"));
            if (ws == nil) { axs_xiaoyu_log(@"openApplication: workspace nil for %@", bid); return; }

            SEL openSel = NSSelectorFromString(@"openApplicationWithBundleID:");
            if ([ws respondsToSelector:openSel]) {
                ((BOOL (*)(id, SEL, NSString *))objc_msgSend)(ws, openSel, bid);
                axs_xiaoyu_log(@"openApplication requested: %@", bid);
                return;
            }
            SEL launchSel = NSSelectorFromString(@"launchApplicationWithIdentifier:suspended:");
            if ([ws respondsToSelector:launchSel]) {
                ((BOOL (*)(id, SEL, NSString *, BOOL))objc_msgSend)(ws, launchSel, bid, NO);
                axs_xiaoyu_log(@"openApplication requested (launch): %@", bid);
            }
        } @catch (NSException *e) {
            axs_xiaoyu_log(@"openApplication failed: %@", e.reason);
        }
    });
}

#pragma mark - 状态栏淡出

- (void)updateStatusBarFade:(BOOL)fade {
    CGFloat alpha = fade ? 0.0 : 1.0;
    // 样本 fadeStatusBar：展开时淡出状态栏（遍历各 scene 的窗口，仅作用于状态栏类窗口）。
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in [(UIWindowScene *)scene windows]) {
            if (w == self.window) continue;
            NSString *cls = NSStringFromClass(w.class);
            BOOL isStatusBar = [cls containsString:@"StatusBar"] || [cls containsString:@"_UIStatusBar"];
            if (!isStatusBar) continue;
            [UIView animateWithDuration:0.25 animations:^{ w.alpha = alpha; }];
        }
    }
}

#pragma mark - 长按刘海动作（样本 performHoldActionAura）

- (void)performHoldAction {
    AxsXiaoyuConfig *config = [AxsXiaoyuConfig axs_xiaoyu_shared];
    NSString *action = [config axs_xiaoyu_valueForKey:@"holdAction" defaultValue:@"off"];
    if (![action isKindOfClass:[NSString class]] || [action isEqualToString:@"off"]) return;
    [self haptic];
    if ([action isEqualToString:@"notchFlashlight"]) {
        [self flashFlashlight];
    } else if ([action isEqualToString:@"camera"]) {
        [self openApplication:@"com.apple.camera"];
    } else if ([action isEqualToString:@"screenshot"]) {
        [self takeScreenshot];
    } else if ([action isEqualToString:@"playpause"]) {
        [[self mediaModule] axs_togglePlayPause];
    } else if ([action isEqualToString:@"clipboard"]) {
        [self notifyExtras:@"clipboard"];
    } else if ([action isEqualToString:@"lock"]) {
        [self lockDevice];
    } else if ([action isEqualToString:@"lowpower"]) {
        [self toggleLowPower];
    } else if ([action isEqualToString:@"rotationlock"]) {
        [self toggleRotationLock];
    } else if ([action isEqualToString:@"controlcenter"]) {
        [self presentControlCenter];
    } else if ([action isEqualToString:@"note"]) {
        [self openApplication:@"com.apple.mobilenotes"];
    } else if ([action isEqualToString:@"app"]) {
        NSString *bundle = [config axs_xiaoyu_valueForKey:@"holdApp" defaultValue:@""];
        if ([bundle isKindOfClass:[NSString class]] && bundle.length > 0) [self openApplication:bundle];
        else [self presentAlertWithTitle:@"打开应用" message:@"请在设置中选择一个应用" buttons:@[@"好"] preferred:0 choice:nil];
    } else if ([action isEqualToString:@"url"]) {
        NSString *url = [config axs_xiaoyu_valueForKey:@"holdURL" defaultValue:@""];
        if ([url isKindOfClass:[NSString class]] && url.length > 0) {
            if (![url containsString:@"://"]) url = [@"https://" stringByAppendingString:url];
            [self openURLString:url];
        } else {
            [self presentAlertWithTitle:@"打开网站" message:@"请在设置中添加一个网站" buttons:@[@"好"] preferred:0 choice:nil];
        }
    } else if ([action isEqualToString:@"shortcut"]) {
        NSString *name = [config axs_xiaoyu_valueForKey:@"holdShortcut" defaultValue:@""];
        if ([name isKindOfClass:[NSString class]] && name.length > 0) {
            NSString *encoded = [name stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
            [self openURLString:[NSString stringWithFormat:@"shortcuts://run-shortcut?name=%@", encoded]];
        } else {
            [self presentAlertWithTitle:@"运行快捷指令" message:@"请在设置中填写快捷指令名称" buttons:@[@"好"] preferred:0 choice:nil];
        }
    } else if ([action isEqualToString:@"message"] || [action isEqualToString:@"call"]) {
        NSString *phone = [config axs_xiaoyu_valueForKey:@"holdContact" defaultValue:@""];
        if ([phone isKindOfClass:[NSString class]] && phone.length > 0) {
                [self openURLString:[NSString stringWithFormat:@"%@:%@", [action isEqualToString:@"message"] ? @"sms" : @"tel", phone]];
        } else {
            [self presentAlertWithTitle:([action isEqualToString:@"message"] ? @"给联系人发信息" : @"给联系人打电话") message:@"请在设置中填写电话号码" buttons:@[@"好"] preferred:0 choice:nil];
        }
    }
}

- (void)notifyExtras:(NSString *)what {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                        (__bridge CFStringRef)[NSString stringWithFormat:@"com.axs.xiaoyu.hold.%@", what], NULL, NULL, YES);
}

- (void)flashFlashlight {
    @try {
        AVCaptureDevice *device = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
        if (device == nil || !device.hasTorch) {
            [self presentAlertWithTitle:@"手电筒" message:@"此设备没有手电筒" buttons:@[@"好"] preferred:0 choice:nil];
            return;
        }
        [device lockForConfiguration:nil];
        device.torchMode = (device.torchMode == AVCaptureTorchModeOn) ? AVCaptureTorchModeOff : AVCaptureTorchModeOn;
        [device unlockForConfiguration];
    } @catch (NSException *e) {
        [self presentAlertWithTitle:@"手电筒" message:@"此设备没有手电筒" buttons:@[@"好"] preferred:0 choice:nil];
    }
}

- (void)takeScreenshot {
    @try {
        Class mgr = NSClassFromString(@"SBScreenshotManager");
        id m = [mgr performSelector:NSSelectorFromString(@"sharedInstance")];
        if ([m respondsToSelector:NSSelectorFromString(@"saveScreenshotsWithCompletion:")]) {
            ((void (*)(id, SEL, id))objc_msgSend)(m, NSSelectorFromString(@"saveScreenshotsWithCompletion:"), ^(id result){});
        }
    } @catch (NSException *e) {}
}

- (void)lockDevice {
    @try {
        Class cls = NSClassFromString(@"SBLockScreenManager");
        id m = [cls performSelector:NSSelectorFromString(@"sharedInstance")];
        SEL sel = NSSelectorFromString(@"lockUIFromSource:withOptions:");
        if ([m respondsToSelector:sel]) ((void (*)(id, SEL, id, NSUInteger))objc_msgSend)(m, sel, @"xiao_yu_hold", 0);
    } @catch (NSException *e) {}
}

- (void)toggleLowPower {
    @try {
        Class cls = NSClassFromString(@"_PMLowPowerMode");
        id mode = [[cls alloc] init];
        SEL get = NSSelectorFromString(@"getPowerMode");
        BOOL on = ((BOOL (*)(id, SEL, id))objc_msgSend)(mode, get, ^(NSNumber *v){});
        SEL set = NSSelectorFromString(@"setPowerMode:error:");
        ((void (*)(id, SEL, BOOL, id))objc_msgSend)(mode, set, !on, nil);
        [self showNoticeWithSymbol:(!on ? @"battery.25" : @"battery.100") title:(!on ? @"低电量模式已开启" : @"低电量模式已关闭") duration:1.6];
    } @catch (NSException *e) {
        [self presentAlertWithTitle:@"低电量模式" message:@"当前 iOS 版本不可用" buttons:@[@"好"] preferred:0 choice:nil];
    }
}

- (void)toggleRotationLock {
    @try {
        Class cls = NSClassFromString(@"SBOrientationLockManager");
        id m = [cls performSelector:NSSelectorFromString(@"sharedInstance")];
        BOOL locked = ((BOOL (*)(id, SEL))objc_msgSend)(m, NSSelectorFromString(@"isUserLocked"));
        ((void (*)(id, SEL))objc_msgSend)(m, locked ? NSSelectorFromString(@"unlock") : NSSelectorFromString(@"lock"));
        [self showNoticeWithSymbol:(locked ? @"lock.open.rotation" : @"lock.rotation") title:(locked ? @"旋转已解锁" : @"旋转已锁定") duration:1.6];
    } @catch (NSException *e) {
        [self presentAlertWithTitle:@"旋转锁定" message:@"当前 iOS 版本不可用" buttons:@[@"好"] preferred:0 choice:nil];
    }
}

- (void)presentControlCenter {
    @try {
        Class cls = NSClassFromString(@"SBControlCenterController");
        id c = [cls performSelector:NSSelectorFromString(@"sharedInstance")];
        SEL sel = NSSelectorFromString(@"presentAnimated:");
        if ([c respondsToSelector:sel]) ((void (*)(id, SEL, BOOL))objc_msgSend)(c, sel, YES);
    } @catch (NSException *e) {}
}

- (void)openURLString:(NSString *)string {
    @try {
        Class cls = NSClassFromString(@"LSApplicationWorkspace");
        id ws = [cls performSelector:NSSelectorFromString(@"defaultWorkspace")];
        NSURL *url = [NSURL URLWithString:string];
        SEL open = NSSelectorFromString(@"openURL:");
        if ([ws respondsToSelector:open]) ((BOOL (*)(id, SEL, NSURL *))objc_msgSend)(ws, open, url);
    } @catch (NSException *e) {}
}

#pragma mark - 弹窗 / 通知卡

- (void)presentAlertWithTitle:(NSString *)title message:(NSString *)message buttons:(NSArray<NSString *> *)buttons preferred:(NSInteger)preferred choice:(void (^)(NSInteger))choice {
    AxsXiaoyuActivity *alert = [[AxsXiaoyuActivity alloc] init];
    alert.identifier = @"alert";
    alert.kind = AxsXiaoyuActivityKindAlert;
    alert.title = title;
    alert.subtitle = message;
    alert.alertButtons = buttons;
    alert.alertPreferredIndex = preferred;
    __weak typeof(self) weakSelf = self;
    alert.alertChoice = ^(NSInteger index) {
        if (choice) choice(index);
        [weakSelf removeActivityWithIdentifier:@"alert"];
    };
    alert.priority = 1000;
    [self updateActivity:alert];
}

- (void)showNoticeWithSymbol:(NSString *)symbol title:(NSString *)title duration:(NSTimeInterval)duration {
    AxsXiaoyuActivity *notice = [[AxsXiaoyuActivity alloc] init];
    notice.identifier = [NSString stringWithFormat:@"hold.%@", symbol];
    notice.kind = AxsXiaoyuActivityKindCompact;
    notice.icon = [UIImage systemImageNamed:symbol];
    notice.text = title;
    notice.duration = duration;
    [self updateActivity:notice];
}

- (void)copyDiagnostics {
    AxsXiaoyuLayout l = self.layout;
    NSString *text = [NSString stringWithFormat:@"小雨诊断信息\n  screen %.0f notch %.0fx%.0f\n  compact %ld sides %.0f chin %.0f margin %.0f roundness %.0f\n  activities %lu",
        l.screenWidth, l.notchWidth, l.notchHeight, (long)l.compactStyle, l.sideWidth, l.chinHeight, l.expandedMargin, l.notchRadius,
        (unsigned long)self.activities.count];
    [UIPasteboard generalPasteboard].string = text;
}

@end
