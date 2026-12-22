#import "AxsXiaoyuSystemModule.h"
#import "AxsXiaoyuController.h"
#import "AxsXiaoyuActivity.h"
#import "AxsXiaoyuConfig.h"
#import "AxsXiaoyuLog.h"
#import <dlfcn.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <math.h>
#import <string.h>

// 活动标识前缀，避免与音乐 / 实时活动冲突。
static NSString *const kAxsXySysPrefix = @"axs.sys.";

// 提前声明私有方法，供文件顶部的纯 runtime replacement 回调调用。
@interface AxsXiaoyuSystemModule ()
- (void)axs_publishScreenshotEvent;
- (void)axs_xiaoyu_statusBarIndicatorsToHide:(BOOL *)hideRecording sensor:(BOOL *)hideSensor;
- (void)axs_publishVolumeEventWithLevel:(float)level;
- (void)axs_publishNotificationWithBundle:(nullable NSString *)bundle
                                    title:(nullable NSString *)title
                                     body:(nullable NSString *)body
                               identifier:(nullable NSString *)ident;
- (nullable NSString *)axs_timeToFullChargeText;
- (nullable NSNumber *)axs_iokitTimeToFullCharge;
- (void)axs_probeScreenshotClasses;
- (void)axs_probeBiometricResource;
- (void)axs_registerBiometricObserver;
- (void)axs_publishLockScreenUnlockActivity;
- (void)axs_publishRingerSnapshot;
- (void)axs_publishVolumeActivityWithLevel:(float)level;
- (void)axs_publishBatteryActivityWithTitle:(NSString *)title
                                    percent:(CGFloat)percent
                                   charging:(BOOL)charging
                                expireAfter:(NSTimeInterval)expire;
- (void)axs_publishEventWithIdentifier:(NSString *)ident
                                  image:(nullable UIImage *)icon
                                  title:(NSString *)title
                               subtitle:(nullable NSString *)subtitle
                             expireAfter:(NSTimeInterval)expire;
- (UIImage *)axs_bluetoothRuneImage;
@end

// 只读取消息 id：respondsToSelector 校验后再 objc_msgSend。
static id axs_safeId(id obj, SEL sel) {
    if (obj == nil) return nil;
    if (![obj respondsToSelector:sel]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(obj, sel);
}

static NSString *axs_safeString(id obj, SEL sel) {
    id v = axs_safeId(obj, sel);
    if ([v isKindOfClass:[NSString class]]) return (NSString *)v;
    if ([v isKindOfClass:[NSNumber class]]) return [(NSNumber *)v stringValue];
    return nil;
}

#pragma mark - 私有 hook 状态（纯 runtime，独立 orig + 安装前签名校验）

static AxsXiaoyuSystemModule *g_sysModule = nil;

static IMP g_origScreenshot = NULL;
static void (*g_origScreenshotFn)(id, SEL) = NULL;
static BOOL g_screenshotHookInstalled = NO;

// 截图预览窗（SSScreenCapturer screenshotWindowWillBeDisplayed）独立 orig，阻断原生预览浮窗。
static IMP g_origShotWin = NULL;
static void (*g_origShotWinFn)(id, SEL) = NULL;
static BOOL g_shotWinHookInstalled = NO;

// 真机探针标定（trace35）：SSScreenCapturer 元类方法 shouldUseScreenCapturerForScreenshots（无参 BOOL），
// 与旧版 hidescreenshotpreview 的 shouldUseScreenCapturerForScreen: 不同；playScreenshotSound 同为类方法。
static IMP g_origShouldUse = NULL;
static BOOL (*g_origShouldUseFn)(id, SEL) = NULL;
static BOOL g_shouldUseHookInstalled = NO;

static IMP g_origPlaySound = NULL;
static void (*g_origPlaySoundFn)(id, SEL) = NULL;
static BOOL g_playSoundHookInstalled = NO;
static NSTimeInterval g_lastShotPublish = 0.0;

// 缓存最近一次截图 manager / capturer 实例，供点击截图卡时定位预览窗口。
static id g_lastScreenshotManager = nil;
static id g_lastScreenCapturer = nil;

// 锁屏 Face ID：缓存 SBUIBiometricResource 单例，保持观察者注册不被释放。
static id g_bioResource = nil;
static BOOL g_bioOngoing = NO;
static BOOL g_bioSuccessLatch = NO;
static NSInteger g_bioUIState = 0; // 0=无 1=识别中 2=识别失败 3=成功
static BOOL g_bioLastLocked = NO;
static unsigned long long g_bioLastEvent = 0;

static IMP g_origVolume = NULL;
static void (*g_origVolumeFn)(id, SEL, float) = NULL;
static BOOL g_volumeHookInstalled = NO;

static IMP g_origNotif = NULL;
static void (*g_origNotifFn)(id, SEL, id) = NULL;
static BOOL g_notifHookInstalled = NO;

// 低电量弹窗拦截：SBAlertItemsController activateAlertItem:，按 item 类名识别 SBLowPowerAlertItem。
static IMP g_origActivateAlert = NULL;
static void (*g_origActivateAlertFn)(id, SEL, id) = NULL;
static BOOL g_activateAlertHookInstalled = NO;

// 静音 / 铃声：缓存最新静音位（来自 cache:didUpdateRingerMuted:）；阻断原生 pill / HUD 弹窗。
static BOOL g_ringerMuted = NO;
static IMP g_origRingerCache = NULL;
static void (*g_origRingerCacheFn)(id, SEL, id, BOOL) = NULL;
static BOOL g_ringerCacheHookInstalled = NO;
static IMP g_origRingerAlertPresent = NULL;
static void (*g_origRingerAlertPresentFn)(id, SEL, id) = NULL;
static BOOL g_ringerAlertPresentHookInstalled = NO;
static IMP g_origRingerHUDPresent = NULL;
static void (*g_origRingerHUDPresentFn)(id, SEL, id) = NULL;
static BOOL g_ringerHUDPresentHookInstalled = NO;

// 状态栏原生指示“上岛后隐藏”（样本 DynamicSethStatusBar 部件机制复刻）：
// 样本 hook _UIStatusBar 的数据更新入口，对 _UIStatusBarData 复制后把 backgroundActivityEntry（录屏红条）
// / sensorActivityEntry（相机·麦克风绿点）的 enabled 置 NO，再交给原实现。仅当岛上正持有对应活动时生效。
static IMP g_origStatusBarUpdate = NULL;
static void (*g_origStatusBarUpdateFn)(id, SEL, id) = NULL;
static BOOL g_statusBarUpdateHookInstalled = NO;
static IMP g_origStatusBarItems = NULL;
static void (*g_origStatusBarItemsFn)(id, SEL, id, id, id) = NULL;
static BOOL g_statusBarItemsHookInstalled = NO;
static __weak id g_lastStatusBar = nil;

// 复制 _UIStatusBarData 并禁用指定 entry（保留 entry 类型，只翻 enabled 位，避免下游按子类读取 type 崩溃）。
static void axs_statusBarDisableEntry(id data, NSString *getter, NSString *setter) {
    SEL get = NSSelectorFromString(getter);
    SEL set = NSSelectorFromString(setter);
    if (![data respondsToSelector:get] || ![data respondsToSelector:set]) return;
    id entry = ((id (*)(id, SEL))objc_msgSend)(data, get);
    if (entry == nil || ![entry conformsToProtocol:@protocol(NSCopying)]) return;
    id copy = ((id (*)(id, SEL, id))objc_msgSend)(entry, @selector(copyWithZone:), NULL);
    SEL setEnabled = NSSelectorFromString(@"setEnabled:");
    if (copy && [copy respondsToSelector:setEnabled]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(copy, setEnabled, NO);
        ((void (*)(id, SEL, id))objc_msgSend)(data, set, copy);
    }
}

static id axs_filterStatusBarData(id data) {
    AxsXiaoyuSystemModule *mod = g_sysModule;
    if (mod == nil || data == nil) return data;
    BOOL hideRecording = NO, hideSensor = NO;
    @try {
        [mod axs_xiaoyu_statusBarIndicatorsToHide:&hideRecording sensor:&hideSensor];
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"statusbar indicator gate exception: %@", e.reason);
        return data;
    }
    BOOL clearAll = [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"expClearStatusBar" defaultValue:NO];
    if (!hideRecording && !hideSensor && !clearAll) return data;
    if (![data conformsToProtocol:@protocol(NSCopying)]) return data;
    id copy = ((id (*)(id, SEL, id))objc_msgSend)(data, @selector(copyWithZone:), NULL);
    if (copy == nil || copy == data) return data;
    if (hideRecording) axs_statusBarDisableEntry(copy, @"backgroundActivityEntry", @"setBackgroundActivityEntry:");
    if (hideSensor) axs_statusBarDisableEntry(copy, @"sensorActivityEntry", @"setSensorActivityEntry:");
    if (clearAll) {
        // 样本 expClearStatusBar：清空状态栏全部条目（复制后逐项 enabled=NO）。
        NSArray *entries = @[@"foregroundActivityEntry", @"cellularEntry", @"wifiEntry", @"batteryEntry",
                              @"timeStringEntry", @"dataNetworkEntry", @"serviceProviderEntry", @"numericDataNetworkEntry",
                              @"touchIDEntry", @"locationEntry", @"orientationLockEntry", @"airplaneModeEntry",
                              @"quietModeEntry", @"batteryDetailEntry", @"downloadsEntry"];
        for (NSString *key in entries) {
            @try {
                id entry = [copy valueForKey:key];
                if (entry != nil) [entry setValue:@NO forKey:@"enabled"];
            } @catch (NSException *e) {}
        }
    }
    return copy;
}

static void axs_statusBarUpdateHook(id self, SEL _cmd, id data) {
    g_lastStatusBar = self;
    if (g_origStatusBarUpdateFn) g_origStatusBarUpdateFn(self, _cmd, axs_filterStatusBarData(data));
}

static void axs_statusBarItemsHook(id self, SEL _cmd, id data, id style, id anims) {
    g_lastStatusBar = self;
    if (g_origStatusBarItemsFn) g_origStatusBarItemsFn(self, _cmd, axs_filterStatusBarData(data), style, anims);
}

// 岛上录屏活动出现/移除后，主动用当前数据重驱一次状态栏，使红条立即隐藏/恢复（否则要等下一次系统更新）。
static void axs_refreshStatusBarIndicators(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        @try {
            id bar = g_lastStatusBar;
            if (bar == nil) return;
            SEL cur = NSSelectorFromString(@"currentData");
            SEL force = NSSelectorFromString(@"_updateWithData:force:");
            SEL upd = NSSelectorFromString(@"updateWithData:");
            if (![bar respondsToSelector:cur]) return;
            id data = ((id (*)(id, SEL))objc_msgSend)(bar, cur);
            if (data == nil) return;
            if ([bar respondsToSelector:force]) {
                ((void (*)(id, SEL, id, BOOL))objc_msgSend)(bar, force, data, YES);
            } else if ([bar respondsToSelector:upd]) {
                ((void (*)(id, SEL, id))objc_msgSend)(bar, upd, data);
            }
        } @catch (NSException *e) {
            axs_xiaoyu_log(@"statusbar refresh exception: %@", e.reason);
        }
    });
}

static void axs_screenshotHook(id self, SEL _cmd) {
    // 先放行原实现，保证截图本身正常保存。
    if (g_origScreenshotFn) g_origScreenshotFn(self, _cmd);
    @try {
        g_lastScreenshotManager = self;
        AxsXiaoyuSystemModule *mod = g_sysModule;
        dispatch_async(dispatch_get_main_queue(), ^{
            @try { [mod axs_publishScreenshotEvent]; } @catch (NSException *e) {
                axs_xiaoyu_log(@"screenshot event exception: %@", e.reason);
            }
        });
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"screenshot hook exception: %@", e.reason);
    }
}

// 截图预览窗即将展示：上岛开关开启时阻断原生左下角预览浮窗（截图已保存，不受影响）。
static void axs_shotWinHook(id self, SEL _cmd) {
    g_lastScreenCapturer = self;
    BOOL suppress = [[AxsXiaoyuConfig axs_xiaoyu_shared]
        axs_xiaoyu_boolForKey:@"screenshot" defaultValue:YES];
    if (suppress) {
        axs_xiaoyu_log(@"screenshot: native preview window suppressed");
        @try {
            AxsXiaoyuSystemModule *mod = g_sysModule;
            dispatch_async(dispatch_get_main_queue(), ^{
                @try { [mod axs_publishScreenshotEvent]; } @catch (NSException *e) {
                    axs_xiaoyu_log(@"screenshot event exception: %@", e.reason);
                }
            });
        } @catch (NSException *e) {
            axs_xiaoyu_log(@"screenshot hook exception: %@", e.reason);
        }
    } else if (g_origShotWinFn) {
        g_origShotWinFn(self, _cmd);
    }
}

// shouldUseScreenCapturerForScreenshots（元类无参 BOOL）：开关开启时返回 NO，不使用该 capturer 展示预览/缩略图。
static BOOL axs_shouldUseHook(id self, SEL _cmd) {
    BOOL suppress = [[AxsXiaoyuConfig axs_xiaoyu_shared]
        axs_xiaoyu_boolForKey:@"screenshot" defaultValue:YES];
    if (suppress) {
        NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
        if (now - g_lastShotPublish > 3.0) {
            g_lastShotPublish = now;
            @try {
                AxsXiaoyuSystemModule *mod = g_sysModule;
                dispatch_async(dispatch_get_main_queue(), ^{
                    @try { [mod axs_publishScreenshotEvent]; } @catch (NSException *e) {
                        axs_xiaoyu_log(@"screenshot event exception: %@", e.reason);
                    }
                });
            } @catch (NSException *e) {
                axs_xiaoyu_log(@"screenshot shouldUse hook exception: %@", e.reason);
            }
        }
        axs_xiaoyu_log(@"screenshot: shouldUseScreenCapturerForScreenshots=NO (suppressed)");
        return NO;
    }
    return g_origShouldUseFn ? g_origShouldUseFn(self, _cmd) : YES;
}

// playScreenshotSound：开关开启时不播放截图音效，不调原 IMP。
static void axs_playSoundHook(id self, SEL _cmd) {
    BOOL suppress = [[AxsXiaoyuConfig axs_xiaoyu_shared]
        axs_xiaoyu_boolForKey:@"screenshot" defaultValue:YES];
    if (suppress) {
        axs_xiaoyu_log(@"screenshot: playScreenshotSound suppressed");
        return;
    }
    if (g_origPlaySoundFn) g_origPlaySoundFn(self, _cmd);
}

static void axs_volumeHook(id self, SEL _cmd, float volume) {
    // 上岛开关开启时，用岛卡替代系统音量条：阻断原生 HUD 展示（音量调节由 AVSystemController
    // 独立处理，不随展示入口被阻断而失效）；开关关闭时放行原生 HUD。
    BOOL suppress = [[AxsXiaoyuConfig axs_xiaoyu_shared]
        axs_xiaoyu_boolForKey:@"expVolumeSystem" defaultValue:YES];
    if (suppress) {
        axs_xiaoyu_log(@"volume: native HUD suppressed (level=%d)", (int)lroundf(volume * 100.0f));
    } else if (g_origVolumeFn) {
        g_origVolumeFn(self, _cmd, volume);
    }
    @try {
        AxsXiaoyuSystemModule *mod = g_sysModule;
        dispatch_async(dispatch_get_main_queue(), ^{
            @try { [mod axs_publishVolumeEventWithLevel:volume]; } @catch (NSException *e) {
                axs_xiaoyu_log(@"volume event exception: %@", e.reason);
            }
        });
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"volume hook exception: %@", e.reason);
    }
}

// 从 UNNotificationRequest 只读提取 bundleID / 标题 / 正文 / 去重 ID（多层兜底 selector）。
static void axs_notifExtract(id request, NSString **bundleOut, NSString **titleOut,
                             NSString **bodyOut, NSString **identOut) {
    if (request == nil) return;
    SEL selSection = NSSelectorFromString(@"section");
    SEL selSource = NSSelectorFromString(@"source");
    SEL selContent = NSSelectorFromString(@"content");
    id section = axs_safeId(request, selSection);
    id source = axs_safeId(request, selSource);
    id content = axs_safeId(request, selContent);

    NSString *bundle = axs_safeString(request, NSSelectorFromString(@"bundleIdentifier"));
    if (bundle.length == 0) bundle = axs_safeString(content, NSSelectorFromString(@"bundleIdentifier"));
    if (bundle.length == 0) bundle = axs_safeString(source, NSSelectorFromString(@"bundleIdentifier"));
    if (bundle.length == 0) bundle = axs_safeString(section, NSSelectorFromString(@"identifier"));
    if (bundle.length == 0) bundle = axs_safeString(request, NSSelectorFromString(@"sectionIdentifier"));

    NSString *title = axs_safeString(content, NSSelectorFromString(@"title"));
    NSString *body = axs_safeString(content, NSSelectorFromString(@"body"));
    NSString *subtitle = axs_safeString(content, NSSelectorFromString(@"subtitle"));
    if (body.length == 0 && subtitle.length > 0) body = subtitle;

    NSString *ident = axs_safeString(request, NSSelectorFromString(@"notificationIdentifier"));
    if (ident.length == 0) ident = axs_safeString(request, NSSelectorFromString(@"identifier"));
    if (ident.length == 0) ident = axs_safeString(content, NSSelectorFromString(@"threadIdentifier"));

    if (bundleOut) *bundleOut = bundle;
    if (titleOut) *titleOut = title;
    if (bodyOut) *bodyOut = body;
    if (identOut) *identOut = ident;
}

static void axs_notifHook(id self, SEL _cmd, id request) {
    // 快照在阻塞前完成，避免主线程访问私有通知对象异常。
    NSString *bundle = nil, *title = nil, *body = nil, *ident = nil;
    @try {
        axs_notifExtract(request, &bundle, &title, &body, &ident);
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"notif snapshot exception: %@", e.reason);
    }

    // 默认放行原生横幅；仅当用户开启“隐藏原生通知横幅”开关时才阻断原 IMP。
    BOOL hideNative = [[AxsXiaoyuConfig axs_xiaoyu_shared]
        axs_xiaoyu_boolForKey:@"expNotifNotch" defaultValue:NO];
    if (!hideNative) {
        if (g_origNotifFn) g_origNotifFn(self, _cmd, request);
    } else {
        axs_xiaoyu_log(@"notif: native banner suppressed (bundle=%@ ident=%@)", bundle, ident);
    }

    @try {
        AxsXiaoyuSystemModule *mod = g_sysModule;
        NSString *b = bundle, *t = title, *bd = body, *idt = ident;
        dispatch_async(dispatch_get_main_queue(), ^{
            @try { [mod axs_publishNotificationWithBundle:b title:t body:bd identifier:idt]; }
            @catch (NSException *e) {
                axs_xiaoyu_log(@"notif event exception: %@", e.reason);
            }
        });
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"notif hook exception: %@", e.reason);
    }
}

// 拦截低电量原生确认弹窗：识别 SBLowPowerAlertItem，电池上岛开关开启时不激活原弹窗。
static void axs_activateAlertHook(id self, SEL _cmd, id item) {
    BOOL block = NO;
    @try {
        Class lowCls = NSClassFromString(@"SBLowPowerAlertItem");
        if (lowCls != Nil && item != nil && [item isKindOfClass:lowCls]) {
            BOOL suppress = [[AxsXiaoyuConfig axs_xiaoyu_shared]
                axs_xiaoyu_boolForKey:@"battery" defaultValue:YES];
            block = suppress;
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"activate alert classify exception: %@", e.reason);
    }
    if (block) {
        axs_xiaoyu_log(@"low-power alert: native popup suppressed");
        return;
    }
    if (g_origActivateAlertFn) g_origActivateAlertFn(self, _cmd, item);
}

// 静音位快照：avCache 回调 cache:didUpdateRingerMuted:，放行原 IMP，仅缓存最新静音态。
static void axs_ringerCacheHook(id self, SEL _cmd, id cache, BOOL muted) {
    g_ringerMuted = muted;
    @try {
        AxsXiaoyuSystemModule *mod = g_sysModule;
        dispatch_async(dispatch_get_main_queue(), ^{
            @try { [mod axs_publishRingerSnapshot]; } @catch (NSException *e) {
                axs_xiaoyu_log(@"ringer cache exception: %@", e.reason);
            }
        });
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"ringer cache hook exception: %@", e.reason);
    }
    if (g_origRingerCacheFn) g_origRingerCacheFn(self, _cmd, cache, muted);
}

// 原生静音 pill / HUD 即将展示：铃声上岛开关开启时阻断原弹窗（状态更新不受影响）。
static void axs_ringerAlertPresentHook(id self, SEL _cmd, id element) {
    BOOL suppress = [[AxsXiaoyuConfig axs_xiaoyu_shared]
        axs_xiaoyu_boolForKey:@"ringer" defaultValue:YES];
    if (suppress) {
        axs_xiaoyu_log(@"ringer: native alert pill suppressed");
        return;
    }
    if (g_origRingerAlertPresentFn) g_origRingerAlertPresentFn(self, _cmd, element);
}

static void axs_ringerHUDPresentHook(id self, SEL _cmd, id hvc) {
    BOOL suppress = [[AxsXiaoyuConfig axs_xiaoyu_shared]
        axs_xiaoyu_boolForKey:@"ringer" defaultValue:YES];
    if (suppress) {
        axs_xiaoyu_log(@"ringer: native HUD suppressed");
        return;
    }
    if (g_origRingerHUDPresentFn) g_origRingerHUDPresentFn(self, _cmd, hvc);
}

@interface AxsXiaoyuSystemModule ()
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSTimer *> *expireTimers;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSDate *> *lastNotifAt;
@property (nonatomic, assign) BOOL observersInstalled;
// 充电会话门控：一次插电只弹一次充电卡；拔电后复位，重新插电再弹。
@property (nonatomic, assign) BOOL chargingSessionAnnounced;
// 锁屏密码页实时跟随：轮询当前是否处于锁屏密码键盘页面，出现显示键盘图标，取消/消失立即移除。
@property (nonatomic, strong) NSTimer *bioWatchTimer;
@property (nonatomic, assign) NSInteger bioPasscodeMissCount;
- (void)axs_xiaoyu_statusBarIndicatorsToHide:(BOOL *)hideRecording sensor:(BOOL *)hideSensor;
@end

@implementation AxsXiaoyuSystemModule

- (instancetype)initWithController:(AxsXiaoyuController *)controller {
    self = [super initWithController:controller];
    if (self) {
        _expireTimers = [NSMutableDictionary dictionary];
        _lastNotifAt = [NSMutableDictionary dictionary];
    }
    return self;
}

- (BOOL)wanted {
    return [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_isEnabled];
}

- (void)start {
    if (self.observersInstalled) return;
    if (![self wanted]) return;
    self.observersInstalled = YES;
    g_sysModule = self;

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];

    // —— 截图（标准通知，系统在本进程内投递）——
    [nc addObserver:self selector:@selector(axs_handleScreenshot:)
                name:UIApplicationUserDidTakeScreenshotNotification object:nil];

    // —— 电池 / 低电量模式（公开通知）——
    [nc addObserver:self selector:@selector(axs_handleBattery:)
                name:UIDeviceBatteryStateDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(axs_handleBattery:)
                name:UIDeviceBatteryLevelDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(axs_handlePowerState:)
                name:NSProcessInfoPowerStateDidChangeNotification object:nil];

    // —— 音量（通知兜底；主入口 SBVolumeControl hook 待真机标定后补）——
    [nc addObserver:self selector:@selector(axs_handleVolume:)
                name:@"AVSystemController_SystemVolumeDidChangeNotification" object:nil];

    // —— 录屏（公开通知 + UIScreen.isCaptured）——
    [nc addObserver:self selector:@selector(axs_handleRecording:)
                name:@"UIScreenCapturedDidChangeNotification" object:nil];

    // —— 蓝牙（通知探针；BluetoothManager.framework 轮询待标定）——
    for (NSString *name in @[
        @"BluetoothPowerChangedNotification",
        @"BluetoothDeviceConnectSuccessNotification",
        @"BluetoothDeviceDisconnectSuccessNotification"]) {
        [nc addObserver:self selector:@selector(axs_handleBluetooth:) name:name object:nil];
    }

    // —— Darwin 跨进程通知（SB 一定能收到）——
    NSArray<NSString *> *darwin = @[
        @"com.apple.springboard.ringerstate",
        @"com.apple.springboard.lockstate",
        @"com.apple.springboard.hasBlankedScreen",
        @"com.apple.system.config.network_change",
        @"com.apple.donotdisturb",
        @"com.apple.donotdisturb.control-center.module",
        @"donotdisturb.mode.default",
        @"com.apple.focus",
        @"com.apple.LocalAuthentication.ui.presented",
        @"com.apple.LocalAuthentication.ui.dismissed",
    ];
    CFNotificationCenterRef center = CFNotificationCenterGetDarwinNotifyCenter();
    for (NSString *name in darwin) {
        CFNotificationCenterAddObserver(center, (__bridge const void *)self,
                                        axs_xiaoyu_sys_darwinCallback,
                                        (__bridge CFStringRef)name, NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
    }

    axs_xiaoyu_log(@"system module started, nc+darwin observers=%lu", (unsigned long)darwin.count);

    // 启动面容/密码页实时跟随轮询（0.2s，仅在锁屏时检查）。
    [self axs_startBioWatchTimer];

    // 初始快照一次，便于探针确认当前音量 / 录屏 / 电池状态。
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            [self axs_publishVolumeSnapshot];
            [self axs_publishRecordingSnapshot];
            [self axs_publishBatterySnapshot];
        } @catch (NSException *e) {
            axs_xiaoyu_log(@"system snapshot exception: %@", e.reason);
        }
    });

    // 延迟安装 SB 私有方法 hook（截图 / 音量），确保目标类已在 SB 进程注册（样本静态安装，我们延后到启动稳定后）。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        @try { [self axs_installPrivateHooks]; } @catch (NSException *e) {
            axs_xiaoyu_log(@"install hooks exception: %@", e.reason);
        }
    });
}

// 纯 runtime 安装私有 hook：安装前校验参数个数与类型编码；独立 orig 指针；先放行原 IMP。
- (void)axs_installPrivateHooks {
    [self axs_probeScreenshotClasses];
    [self axs_probeBiometricResource];
    [self axs_registerBiometricObserver];
    // —— 截图：SBScreenshotManager saveScreenshots（无参，argCount=2）——
    @try {
        Class cls = NSClassFromString(@"SBScreenshotManager");
        SEL sel = NSSelectorFromString(@"saveScreenshots");
        Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
        if (m && method_getNumberOfArguments(m) == 2) {
            g_origScreenshot = method_getImplementation(m);
            g_origScreenshotFn = (void (*)(id, SEL))g_origScreenshot;
            method_setImplementation(m, (IMP)axs_screenshotHook);
            g_screenshotHookInstalled = YES;
            axs_xiaoyu_log(@"screenshot hook installed (SBScreenshotManager.saveScreenshots)");
        } else {
            axs_xiaoyu_log(@"screenshot hook skip: cls=%@ sel=%@ args=%d",
                               NSStringFromClass(cls), NSStringFromSelector(sel),
                               method_getNumberOfArguments(m));
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"screenshot hook install exception: %@", e.reason);
    }

    // —— 截图预览窗：SSScreenCapturer screenshotWindowWillBeDisplayed（无参，argCount=2）——
    @try {
        Class cls = NSClassFromString(@"SSScreenCapturer");
        SEL sel = NSSelectorFromString(@"screenshotWindowWillBeDisplayed");
        Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
        if (m && method_getNumberOfArguments(m) == 2) {
            g_origShotWin = method_getImplementation(m);
            g_origShotWinFn = (void (*)(id, SEL))g_origShotWin;
            method_setImplementation(m, (IMP)axs_shotWinHook);
            g_shotWinHookInstalled = YES;
            axs_xiaoyu_log(@"screenshot preview-window hook installed (SSScreenCapturer)");
        } else {
            axs_xiaoyu_log(@"screenshot preview-window skip: cls=%@ sel=%@ args=%d",
                               NSStringFromClass(cls), NSStringFromSelector(sel),
                               method_getNumberOfArguments(m));
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"screenshot preview-window install exception: %@", e.reason);
    }

    // —— 截图隐藏（真机 trace35 标定）：SSScreenCapturer 元类方法 shouldUseScreenCapturerForScreenshots（无参 BOOL）——
    @try {
        Class cls = NSClassFromString(@"SSScreenCapturer");
        SEL sel = NSSelectorFromString(@"shouldUseScreenCapturerForScreenshots");
        Method m = cls ? class_getClassMethod(cls, sel) : NULL;
        BOOL isClassMethod = (m != NULL);
        if (m == NULL && cls) m = class_getInstanceMethod(cls, sel);
        const char *enc = m ? method_getTypeEncoding(m) : "";
        BOOL boolReturn = enc && strchr(enc, 'B') != NULL;
        if (m && method_getNumberOfArguments(m) == 2 && boolReturn) {
            g_origShouldUse = method_getImplementation(m);
            g_origShouldUseFn = (BOOL (*)(id, SEL))g_origShouldUse;
            method_setImplementation(m, (IMP)axs_shouldUseHook);
            g_shouldUseHookInstalled = YES;
            axs_xiaoyu_log(@"screenshot shouldUse hook installed (class=%d enc=%s)", isClassMethod, enc ?: "");
        } else {
            axs_xiaoyu_log(@"screenshot shouldUse skip: cls=%@ args=%d enc=%s",
                               NSStringFromClass(cls), method_getNumberOfArguments(m), enc ?: "(null)");
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"screenshot shouldUse install exception: %@", e.reason);
    }

    // —— 截图隐藏：SSScreenCapturer playScreenshotSound（无参 void）——
    @try {
        Class cls = NSClassFromString(@"SSScreenCapturer");
        SEL sel = NSSelectorFromString(@"playScreenshotSound");
        Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
        if (m == NULL && cls) m = class_getClassMethod(cls, sel);
        if (m && method_getNumberOfArguments(m) == 2) {
            g_origPlaySound = method_getImplementation(m);
            g_origPlaySoundFn = (void (*)(id, SEL))g_origPlaySound;
            method_setImplementation(m, (IMP)axs_playSoundHook);
            g_playSoundHookInstalled = YES;
            axs_xiaoyu_log(@"screenshot playSound hook installed (playScreenshotSound)");
        } else {
            axs_xiaoyu_log(@"screenshot playSound skip: cls=%@ args=%d",
                               NSStringFromClass(cls), method_getNumberOfArguments(m));
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"screenshot playSound install exception: %@", e.reason);
    }

    // —— 音量：SBVolumeControl _presentVolumeHUDWithVolume:（float 参，argCount=3）——
    @try {
        Class cls = NSClassFromString(@"SBVolumeControl");
        SEL sel = NSSelectorFromString(@"_presentVolumeHUDWithVolume:");
        Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
        const char *enc = m ? method_getTypeEncoding(m) : "";
        BOOL floatArg = enc && strchr(enc, 'f') != NULL;
        if (m && method_getNumberOfArguments(m) == 3 && floatArg) {
            g_origVolume = method_getImplementation(m);
            g_origVolumeFn = (void (*)(id, SEL, float))g_origVolume;
            method_setImplementation(m, (IMP)axs_volumeHook);
            g_volumeHookInstalled = YES;
            axs_xiaoyu_log(@"volume hook installed (SBVolumeControl, enc=%s)", enc);
        } else {
            axs_xiaoyu_log(@"volume hook skip: cls=%@ sel=%@ args=%d enc=%s",
                               NSStringFromClass(cls), NSStringFromSelector(sel),
                               method_getNumberOfArguments(m), enc ?: "(null)");
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"volume hook install exception: %@", e.reason);
    }

    // —— 通知横幅：SBNotificationBannerDestination postNotificationRequest:（id 参，argCount=3）——
    @try {
        Class cls = NSClassFromString(@"SBNotificationBannerDestination");
        SEL sel = NSSelectorFromString(@"postNotificationRequest:");
        Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
        const char *enc = m ? method_getTypeEncoding(m) : "";
        BOOL idArg = enc && strchr(enc, '@') != NULL;
        if (m && method_getNumberOfArguments(m) == 3 && idArg) {
            g_origNotif = method_getImplementation(m);
            g_origNotifFn = (void (*)(id, SEL, id))g_origNotif;
            method_setImplementation(m, (IMP)axs_notifHook);
            g_notifHookInstalled = YES;
            axs_xiaoyu_log(@"notification hook installed (SBNotificationBannerDestination, enc=%s)", enc);
        } else {
            axs_xiaoyu_log(@"notification hook skip: cls=%@ sel=%@ args=%d enc=%s",
                               NSStringFromClass(cls), NSStringFromSelector(sel),
                               method_getNumberOfArguments(m), enc ?: "(null)");
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"notification hook install exception: %@", e.reason);
    }

    // —— 低电量弹窗：SBAlertItemsController activateAlertItem:（id 参，argCount=3）——
    @try {
        Class cls = NSClassFromString(@"SBAlertItemsController");
        SEL sel = NSSelectorFromString(@"activateAlertItem:");
        Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
        const char *enc = m ? method_getTypeEncoding(m) : "";
        BOOL idArg = enc && strchr(enc, '@') != NULL;
        if (m && method_getNumberOfArguments(m) == 3 && idArg) {
            g_origActivateAlert = method_getImplementation(m);
            g_origActivateAlertFn = (void (*)(id, SEL, id))g_origActivateAlert;
            method_setImplementation(m, (IMP)axs_activateAlertHook);
            g_activateAlertHookInstalled = YES;
            axs_xiaoyu_log(@"low-power alert hook installed (SBAlertItemsController, enc=%s)", enc);
        } else {
            axs_xiaoyu_log(@"low-power alert hook skip: cls=%@ args=%d enc=%s",
                               NSStringFromClass(cls), method_getNumberOfArguments(m), enc ?: "(null)");
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"low-power alert hook install exception: %@", e.reason);
    }

    // —— 静音位快照：SBRingerControl cache:didUpdateRingerMuted:（id 参 + BOOL，argCount=4）——
    @try {
        Class cls = NSClassFromString(@"SBRingerControl");
        SEL sel = NSSelectorFromString(@"cache:didUpdateRingerMuted:");
        Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
        const char *enc = m ? method_getTypeEncoding(m) : "";
        BOOL boolArg = enc && strchr(enc, 'B') != NULL;
        if (m && method_getNumberOfArguments(m) == 4 && boolArg) {
            g_origRingerCache = method_getImplementation(m);
            g_origRingerCacheFn = (void (*)(id, SEL, id, BOOL))g_origRingerCache;
            method_setImplementation(m, (IMP)axs_ringerCacheHook);
            g_ringerCacheHookInstalled = YES;
            axs_xiaoyu_log(@"ringer cache hook installed (enc=%s)", enc);
        } else {
            axs_xiaoyu_log(@"ringer cache skip: cls=%@ args=%d enc=%s",
                               NSStringFromClass(cls), method_getNumberOfArguments(m), enc ?: "(null)");
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"ringer cache install exception: %@", e.reason);
    }

    // —— 静音原生 pill 弹窗：SBRingerControl ringerAlertElementWantsToBePresented:（id 参，argCount=3）——
    @try {
        Class cls = NSClassFromString(@"SBRingerControl");
        SEL sel = NSSelectorFromString(@"ringerAlertElementWantsToBePresented:");
        Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
        if (m && method_getNumberOfArguments(m) == 3) {
            g_origRingerAlertPresent = method_getImplementation(m);
            g_origRingerAlertPresentFn = (void (*)(id, SEL, id))g_origRingerAlertPresent;
            method_setImplementation(m, (IMP)axs_ringerAlertPresentHook);
            g_ringerAlertPresentHookInstalled = YES;
            axs_xiaoyu_log(@"ringer alert pill hook installed");
        } else {
            axs_xiaoyu_log(@"ringer alert pill skip: cls=%@ args=%d",
                               NSStringFromClass(cls), method_getNumberOfArguments(m));
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"ringer alert pill install exception: %@", e.reason);
    }

    // —— 静音原生 HUD：SBRingerControl ringerHUDViewControllerWantsToBePresented:（id 参，argCount=3）——
    @try {
        Class cls = NSClassFromString(@"SBRingerControl");
        SEL sel = NSSelectorFromString(@"ringerHUDViewControllerWantsToBePresented:");
        Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
        if (m && method_getNumberOfArguments(m) == 3) {
            g_origRingerHUDPresent = method_getImplementation(m);
            g_origRingerHUDPresentFn = (void (*)(id, SEL, id))g_origRingerHUDPresent;
            method_setImplementation(m, (IMP)axs_ringerHUDPresentHook);
            g_ringerHUDPresentHookInstalled = YES;
            axs_xiaoyu_log(@"ringer HUD hook installed");
        } else {
            axs_xiaoyu_log(@"ringer HUD skip: cls=%@ args=%d",
                               NSStringFromClass(cls), method_getNumberOfArguments(m));
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"ringer HUD install exception: %@", e.reason);
    }

    // —— 状态栏原生指示上岛后隐藏：_UIStatusBar updateWithData:（argCount=3）与
    //    _updateDisplayedItemsWithData:styleAttributes:extraAnimations:（argCount=5）——
    @try {
        Class cls = NSClassFromString(@"_UIStatusBar");
        SEL upd = NSSelectorFromString(@"updateWithData:");
        Method m = cls ? class_getInstanceMethod(cls, upd) : NULL;
        if (m && method_getNumberOfArguments(m) == 3) {
            g_origStatusBarUpdate = method_getImplementation(m);
            g_origStatusBarUpdateFn = (void (*)(id, SEL, id))g_origStatusBarUpdate;
            method_setImplementation(m, (IMP)axs_statusBarUpdateHook);
            g_statusBarUpdateHookInstalled = YES;
            axs_xiaoyu_log(@"statusbar updateWithData: hook installed");
        } else {
            axs_xiaoyu_log(@"statusbar updateWithData: skip cls=%@ args=%d",
                               NSStringFromClass(cls), method_getNumberOfArguments(m));
        }
        SEL items = NSSelectorFromString(@"_updateDisplayedItemsWithData:styleAttributes:extraAnimations:");
        m = cls ? class_getInstanceMethod(cls, items) : NULL;
        if (m && method_getNumberOfArguments(m) == 5) {
            g_origStatusBarItems = method_getImplementation(m);
            g_origStatusBarItemsFn = (void (*)(id, SEL, id, id, id))g_origStatusBarItems;
            method_setImplementation(m, (IMP)axs_statusBarItemsHook);
            g_statusBarItemsHookInstalled = YES;
            axs_xiaoyu_log(@"statusbar displayedItems hook installed");
        } else {
            axs_xiaoyu_log(@"statusbar displayedItems skip args=%d", method_getNumberOfArguments(m));
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"statusbar hook install exception: %@", e.reason);
    }
}

// 岛上正持有录屏活动时，隐藏状态栏录屏红条；sensor 绿点暂无对应岛活动，先不隐藏（保持系统行为）。
- (void)axs_xiaoyu_statusBarIndicatorsToHide:(BOOL *)hideRecording sensor:(BOOL *)hideSensor {
    NSString *ident = [kAxsXySysPrefix stringByAppendingString:@"recording"];
    AxsXiaoyuActivity *act = [self.controller activityWithIdentifier:ident];
    BOOL hidePill = [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"hideRecordingPill" defaultValue:YES];
    *hideRecording = (act != nil) && hidePill;
    // 相机/麦克风绿点已在岛上显示时隐藏状态栏原生绿点。
    AxsXiaoyuActivity *sensorAct = [self.controller activityWithIdentifier:@"axs.x.sensorDot"];
    BOOL sensorOn = [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"sensorDot" defaultValue:YES];
    *hideSensor = (sensorAct != nil) && sensorOn;
}

- (void)prefsDidChange {
    if (![self wanted]) {
        // 总开关关闭：清掉本模块上报的活动。
        for (NSString *key in [self.expireTimers.allKeys copy]) {
            [self.controller removeActivityWithIdentifier:key];
        }
        return;
    }
    // 子开关关闭：移除对应残留活动。
    NSArray<NSArray<NSString *> *> *pairs = @[
        @[@"screenshot", @"screenshot"],
        @[@"battery", @"battery"],
        @[@"expVolumeSystem", @"volume"],
        @[@"recording", @"recording"],
        @[@"bluetooth", @"bluetooth"],
        @[@"ringer", @"ringer"],
        @[@"focus", @"focus"],
        @[@"unlock", @"biometric"],
        @[@"charging", @"battery"],
    ];
    for (NSArray<NSString *> *pair in pairs) {
        if (![self axs_sysEnabled:pair[0]]) {
            [self.controller removeActivityWithIdentifier:[kAxsXySysPrefix stringByAppendingString:pair[1]]];
        }
    }
}

#pragma mark - Darwin 回调

static void axs_xiaoyu_sys_darwinCallback(CFNotificationCenterRef center, void *observer,
                                   CFStringRef name, const void *object, CFDictionaryRef info) {
    AxsXiaoyuSystemModule *module = (__bridge AxsXiaoyuSystemModule *)observer;
    NSString *note = (__bridge NSString *)name;
    axs_xiaoyu_log(@"sys darwin: %@", note);
    @try {
        [module axs_handleDarwin:note];
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"sys darwin exception %@: %@", note, e.reason);
    }
}

- (void)axs_handleDarwin:(NSString *)note {
    if ([note hasSuffix:@"ringerstate"]) {
        [self axs_publishRingerSnapshot];
    } else if ([note hasSuffix:@"donotdisturb"] || [note hasSuffix:@"focus"] ||
               [note hasSuffix:@"donotdisturb.control-center.module"] ||
               [note hasPrefix:@"donotdisturb.mode"]) {
        [self axs_publishFocusSnapshot];
    } else if ([note hasSuffix:@"LocalAuthentication.ui.presented"]) {
        [self axs_publishBiometricSnapshot:YES];
    } else if ([note hasSuffix:@"LocalAuthentication.ui.dismissed"]) {
        [self axs_publishBiometricSnapshot:NO];
    } else if ([note isEqualToString:@"com.apple.springboard.lockstate"]) {
        // 面容三态与解锁共用同一张卡（同一 identifier）：解锁过程不删卡、不重建，避免岛收起后重新弹出。
        BOOL locked = [self axs_deviceIsUILocked];
        if (locked) {
            if (g_bioUIState != 4 && !g_bioLastLocked) {
                // 真正重新锁屏，或仍在锁屏且没有成功态：清理上一轮识别卡，等下一轮 12 事件重建。
                g_bioSuccessLatch = NO;
                g_bioUIState = 0;
                g_bioOngoing = NO;
                [self.controller removeActivityWithIdentifier:[kAxsXySysPrefix stringByAppendingString:@"biometric"]];
            }
        } else {
            // 已进入解锁流程：保留成功卡原标识原地更新，不清除。
            g_bioOngoing = NO;
        }
        g_bioLastLocked = locked;
        if (locked) {
            __weak typeof(self) weakSelf = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [weakSelf axs_checkPasscodeUI];
            });
        }
    }
    // lockstate / hasBlankedScreen / network_change：仅探针，供后续锁屏联动与飞行 / 网络标定。
}

#pragma mark - 通知回调

- (void)axs_handleScreenshot:(NSNotification *)note {
    if (![self axs_gateSwitchKey:@"screenshot" activitySuffix:@"screenshot"]) return;
    axs_xiaoyu_log(@"sys event: screenshot");
    [self axs_publishEventWithIdentifier:[kAxsXySysPrefix stringByAppendingString:@"screenshot"]
                                symbol:@"camera.fill"
                                 title:@"已截图"
                              subtitle:nil
                            expireAfter:4.5];
}

- (void)axs_handleBattery:(NSNotification *)note {
    [self axs_publishBatterySnapshot];
}

- (void)axs_handlePowerState:(NSNotification *)note {
    axs_xiaoyu_log(@"sys event: power state changed");
    [self axs_publishBatterySnapshot];
}

- (void)axs_handleVolume:(NSNotification *)note {
    axs_xiaoyu_log(@"sys event: volume changed, userInfo=%@", note.userInfo);
    [self axs_publishVolumeSnapshot];
}

- (void)axs_handleRecording:(NSNotification *)note {
    axs_xiaoyu_log(@"sys event: screen captured changed");
    [self axs_publishRecordingSnapshot];
}

- (void)axs_handleBluetooth:(NSNotification *)note {
    if (![self axs_sysEnabled:@"bluetooth"]) return;
    NSString *name = [self axs_bluetoothDeviceName:note.userInfo];
    BOOL connected = [note.name hasSuffix:@"ConnectSuccessNotification"];
    axs_xiaoyu_log(@"sys event: bluetooth %@ name=%@ info=%@", note.name, name, note.userInfo);
    NSString *ident = [kAxsXySysPrefix stringByAppendingString:@"bluetooth"];
    [self axs_publishEventWithIdentifier:ident
                                    image:[self axs_bluetoothRuneImage]
                                    title:connected ? @"蓝牙已连接" : @"蓝牙已断开"
                                 subtitle:name.length ? name : nil
                              expireAfter:2.5];
}

// 自绘标准蓝牙符文（Balthasar 几何，对齐系统蓝牙符号比例）；避免 SF Symbol `bluetooth`
// 在部分版本返回 nil 导致图标变圆圈兜底。
- (UIImage *)axs_bluetoothRuneImage {
    CGFloat s = 16.0;
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale = 2.0;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(s, s) format:fmt];
    UIImage *img = [renderer imageWithActions:^(UIGraphicsImageRendererContext * _Nonnull ctx) {
        CGContextRef cg = ctx.CGContext;
        CGContextSetStrokeColorWithColor(cg, [UIColor whiteColor].CGColor);
        CGContextSetLineWidth(cg, 1.1);
        CGContextSetLineCap(cg, kCGLineCapRound);
        CGContextSetLineJoin(cg, kCGLineJoinRound);
        CGFloat cx = s / 2.0;
        CGFloat top = 2.5, bottom = 13.5, mid = 8.0;
        CGFloat half = 3.5;
        // 上三角：顶 → 右上 → 中心 → 左上
        CGContextMoveToPoint(cg, cx, top);
        CGContextAddLineToPoint(cg, cx + half, top + (mid - top) / 2.0);
        CGContextAddLineToPoint(cg, cx, mid);
        CGContextAddLineToPoint(cg, cx - half, top + (mid - top) / 2.0);
        // 下三角：左下 → 中心 → 右下 → 底
        CGContextMoveToPoint(cg, cx - half, mid + (bottom - mid) / 2.0);
        CGContextAddLineToPoint(cg, cx, mid);
        CGContextAddLineToPoint(cg, cx + half, mid + (bottom - mid) / 2.0);
        CGContextAddLineToPoint(cg, cx, bottom);
        // 中心竖线
        CGContextMoveToPoint(cg, cx, top);
        CGContextAddLineToPoint(cg, cx, bottom);
        CGContextStrokePath(cg);
    }];
    return [img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

// 从蓝牙通知 userInfo 只读兜底提取设备名（键名随系统版本不同，多键尝试）。
- (nullable NSString *)axs_bluetoothDeviceName:(nullable NSDictionary *)info {
    if (![info isKindOfClass:[NSDictionary class]]) return nil;
    NSArray<NSString *> *nameKeys = @[@"BluetoothDeviceName", @"name", @"deviceName", @"localName"];
    for (NSString *key in nameKeys) {
        id v = info[key];
        if ([v isKindOfClass:[NSString class]] && ((NSString *)v).length > 0) {
            return (NSString *)v;
        }
    }
    for (id v in info.allValues) {
        if ([v isKindOfClass:[NSString class]]) {
            NSString *s = (NSString *)v;
            if (s.length > 0 && ![s containsString:@":"] && ![s hasPrefix:@"0x"]) return s;
        }
    }
    return nil;
}

#pragma mark - 快照构造

- (void)axs_publishVolumeSnapshot {
    if (![self axs_gateSwitchKey:@"expVolumeSystem" activitySuffix:@"volume"]) return;
    float volume = [self axs_queryActiveVolume];
    if (volume < 0) volume = 0.0f;
    [self axs_publishVolumeActivityWithLevel:volume];
}

// 音量卡专用：原生长条填充比例，不显示百分比文字。
- (void)axs_publishVolumeActivityWithLevel:(float)level {
    NSString *ident = [kAxsXySysPrefix stringByAppendingString:@"volume"];
    AxsXiaoyuActivity *activity = [[AxsXiaoyuActivity alloc] init];
    activity.identifier = ident;
    activity.kind = AxsXiaoyuActivityKindInfo;
    activity.ringProgress = MAX(0.0f, MIN(1.0f, level));
    activity.title = @"";
    activity.subtitle = nil;
    [self.controller updateActivity:activity];
    [self axs_resetExpireTimerForIdentifier:ident expireAfter:2.0];
}

// 截图 hook 事件（私有方法回调入口，独立门控）。
- (void)axs_publishScreenshotEvent {
    if (![self axs_gateSwitchKey:@"screenshot" activitySuffix:@"screenshot"]) return;
    axs_xiaoyu_log(@"sys event: screenshot via hook");
    [self axs_publishEventWithIdentifier:[kAxsXySysPrefix stringByAppendingString:@"screenshot"]
                                symbol:@"camera.fill"
                                 title:@"已截图"
                              subtitle:nil
                            expireAfter:4.5];
}

// 音量 hook 事件（SBVolumeControl 回调，level 为 0..1）。
- (void)axs_publishVolumeEventWithLevel:(float)level {
    if (![self axs_gateSwitchKey:@"expVolumeSystem" activitySuffix:@"volume"]) return;
    axs_xiaoyu_log(@"sys event: volume via hook = %d%%", (int)lroundf(MAX(0.0f, MIN(1.0f, level)) * 100.0f));
    [self axs_publishVolumeActivityWithLevel:level];
}

// 只读查询当前屏幕是否被录制（录屏/镜像）；通知回调与快照轮询复用，异常按未录制处理。
- (BOOL)axs_isScreenCaptured {
    @try {
        UIScreen *screen = [UIScreen mainScreen];
        SEL sel = NSSelectorFromString(@"isCaptured");
        if (screen != nil && [screen respondsToSelector:sel]) {
            return ((BOOL (*)(id, SEL))objc_msgSend)(screen, sel);
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"recording capture query exception: %@", e.reason);
    }
    return NO;
}

- (void)axs_publishRecordingSnapshot {
    if (![self axs_gateSwitchKey:@"recording" activitySuffix:@"recording"]) return;
    BOOL captured = [self axs_isScreenCaptured];
    axs_xiaoyu_log(@"recording snapshot: captured=%d", captured);
    NSString *ident = [kAxsXySysPrefix stringByAppendingString:@"recording"];
    if (captured) {
        [self axs_publishEventWithIdentifier:ident symbol:@"record.circle.fill"
                                       title:@"正在录屏" subtitle:nil expireAfter:0];
        axs_refreshStatusBarIndicators();
        // 停止瞬间通知可能先于 isCaptured 翻转到达：0.8s 后复核一次，已停止则移除，避免误贴常驻。
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            @try {
                if (![weakSelf axs_isScreenCaptured]) {
                    axs_xiaoyu_log(@"recording snapshot: delayed recheck, not captured, remove");
                    [weakSelf.controller removeActivityWithIdentifier:ident];
                    axs_refreshStatusBarIndicators();
                }
            } @catch (NSException *e) {
                axs_xiaoyu_log(@"recording recheck exception: %@", e.reason);
            }
        });
    } else {
        // 停止录屏后 captured=0 会经 captured changed 通知回调到达；以此为准移除卡片。
        [self.controller removeActivityWithIdentifier:ident];
        axs_refreshStatusBarIndicators();
    }
}

- (void)axs_publishBatterySnapshot {
    NSProcessInfo *info = [NSProcessInfo processInfo];
    BOOL lowPower = [info respondsToSelector:@selector(isLowPowerModeEnabled)]
        ? [info isLowPowerModeEnabled] : NO;

    UIDevice *device = [UIDevice currentDevice];
    device.batteryMonitoringEnabled = YES;
    float level = device.batteryLevel;
    NSUInteger state = (NSUInteger)device.batteryState; // 0 未知 1 未插电 2 充电 3 满电
    BOOL plugged = (state == 2 || state == 3);
    if (!plugged) {
        // 拔掉电源：结束本次充电会话，下次插电可再次弹出一次。
        if (self.chargingSessionAnnounced) axs_xiaoyu_log(@"battery: unplugged, charging session reset");
        self.chargingSessionAnnounced = NO;
    } else if (self.chargingSessionAnnounced) {
        // 本次插电已经弹过：电量变化/状态重复回调不再重复上岛。
        return;
    }
    // 充电类（接入电源/充满）看「充电」开关，低电量/低电量模式看「低电量」开关。
    NSString *gate = (state == 2 || state == 3) ? @"charging" : @"battery";
    if (![self axs_gateSwitchKey:gate activitySuffix:@"battery"]) return;

    if (plugged) self.chargingSessionAnnounced = YES;
    NSString *title = nil;
    BOOL charging = (state == 2);
    NSTimeInterval expire = 0.0;
    int pct = (int)lroundf(level * 100.0f);
    if (state == 2) {
        // 只显充电完成时间；取不到时回退“充电中”，5~10 秒后自动消失。
        NSString *ttf = [self axs_timeToFullChargeText];
        title = ttf.length > 0 ? ttf : @"充电中";
        expire = 8.0;
    } else if (state == 3) {
        title = @"电量已充满";
        expire = 6.0;
    } else if (level > 0 && level <= 0.20f) {
        title = @"低电量";
        expire = 5.0;
    } else if (lowPower) {
        title = @"低电量模式已开启";
        expire = 5.0;
    } else {
        // 正常电量不弹卡，避免打扰。
        [self.controller removeActivityWithIdentifier:[kAxsXySysPrefix stringByAppendingString:@"battery"]];
        return;
    }
    axs_xiaoyu_log(@"battery snapshot: state=%lu level=%d%% charging=%d title=%@",
                       (unsigned long)state, pct, charging, title);
    [self axs_publishBatteryActivityWithTitle:title
                                       percent:MAX(0.0f, MIN(1.0f, level))
                                      charging:charging
                                     expireAfter:expire];
}

// 电池卡专用发布：图标由内容视图按电量自绘内嵌电量电池，不使用 SF Symbol 电池图标。
- (void)axs_publishBatteryActivityWithTitle:(NSString *)title
                                     percent:(CGFloat)percent
                                    charging:(BOOL)charging
                                 expireAfter:(NSTimeInterval)expire {
    NSString *ident = [kAxsXySysPrefix stringByAppendingString:@"battery"];
    AxsXiaoyuActivity *activity = [[AxsXiaoyuActivity alloc] init];
    activity.identifier = ident;
    activity.kind = AxsXiaoyuActivityKindInfo;
    activity.title = title;
    activity.subtitle = nil;
    activity.batteryPercent = percent;
    activity.batteryCharging = charging;
    [self.controller updateActivity:activity];
    [self axs_resetExpireTimerForIdentifier:ident expireAfter:expire];
}

// 私有探针：读取剩余充满时间（秒），取不到返回 nil；全程 @try，不臆造数值。
- (nullable NSString *)axs_timeToFullChargeText {
    @try {
        // 1) IOKit AppleSmartBattery: TimeToFullCharge（秒），取不到再走 ObjC 私有候选。
        NSNumber *secNum = [self axs_iokitTimeToFullCharge];
        if (secNum != nil) {
            double sec = secNum.doubleValue;
            if (sec > 0) {
                long mins = lround(sec / 60.0);
                if (mins >= 60) return [NSString stringWithFormat:@"约 %ld 小时充满", mins / 60];
                return [NSString stringWithFormat:@"约 %ld 分钟充满", mins];
            }
        }
        NSArray<NSString *> *clsNames = @[@"BatteryManager", @"BatteryMonitor", @"BatteryInfo"];
        NSArray<NSString *> *selNames = @[@"timeToFullCharge", @"timeToFullChargeSeconds",
            @"remainingChargeTime", @"timeToFull", @"chargeRemainingTime"];
        NSArray<NSString *> *mgrSel = @[@"sharedInstance", @"defaultManager", @"sharedManager"];
        for (NSString *cn in clsNames) {
            Class cls = NSClassFromString(cn);
            if (cls == Nil) continue;
            id mgr = nil;
            for (NSString *sn in mgrSel) {
                SEL s = NSSelectorFromString(sn);
                if ([cls respondsToSelector:s]) {
                    mgr = ((id (*)(id, SEL))objc_msgSend)(cls, s);
                    break;
                }
            }
            if (mgr == nil) continue;
            for (NSString *vn in selNames) {
                SEL v = NSSelectorFromString(vn);
                if (![mgr respondsToSelector:v]) continue;
                id val = ((id (*)(id, SEL))objc_msgSend)(mgr, v);
                if ([val isKindOfClass:[NSNumber class]]) {
                    double sec = ((NSNumber *)val).doubleValue;
                    if (sec > 0) {
                        long mins = lround(sec / 60.0);
                        if (mins >= 60) return [NSString stringWithFormat:@"约 %ld 小时充满", mins / 60];
                        return [NSString stringWithFormat:@"约 %ld 分钟充满", mins];
                    }
                }
            }
        }
        // 只读标定：枚举 UIDevice 上含 charge/remaining/battery 的方法名，落日志供下一轮标定。
        @try {
            UIDevice *dev = [UIDevice currentDevice];
            unsigned int mcount = 0;
            Method *ms = class_copyMethodList([dev class], &mcount);
            NSMutableArray<NSString *> *hits = [NSMutableArray array];
            for (unsigned int i = 0; i < mcount; i++) {
                NSString *n = NSStringFromSelector(method_getName(ms[i]));
                if ([n localizedCaseInsensitiveContainsString:@"charge"] ||
                    [n localizedCaseInsensitiveContainsString:@"remaining"] ||
                    [n localizedCaseInsensitiveContainsString:@"battery"]) {
                    [hits addObject:n];
                }
            }
            free(ms);
            axs_xiaoyu_log(@"device battery sels: %@", hits);
        } @catch (NSException *e) { }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"timeToFullCharge probe exception: %@", e.reason);
    }
    return nil;
}

// IOKit 只读探针：经 AppleSmartBattery 服务读 TimeToFullCharge（秒）；并 dump 全部电池键名。
// 全程 @try，dlopen/dlsym 动态取符号，不链接 IOKit；取不到返回 nil，不臆造分钟数。
- (nullable NSNumber *)axs_iokitTimeToFullCharge {
    @try {
        void *h = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW);
        if (h == NULL) {
            axs_xiaoyu_log(@"iokit: dlopen failed");
            return nil;
        }
        typedef CFMutableDictionaryRef (*matchingFn)(CFStringRef);
        matchingFn matching = (matchingFn)dlsym(h, "IOServiceMatching");
        typedef uint32_t (*getMatchFn)(uint32_t, CFMutableDictionaryRef, uint32_t *);
        getMatchFn getMatch = (getMatchFn)dlsym(h, "IOServiceGetMatchingService");
        typedef CFTypeRef (*propFn)(uint32_t, CFStringRef, CFAllocatorRef);
        propFn getProp = (propFn)dlsym(h, "IORegistryEntryCreateCFProperty");
        typedef int (*propsFn)(uint32_t, CFMutableDictionaryRef *, CFIndex, uint32_t);
        propsFn getProps = (propsFn)dlsym(h, "IORegistryEntryCreateCFProperties");
        if (matching == NULL || getMatch == NULL || getProp == NULL) {
            axs_xiaoyu_log(@"iokit: core symbols missing");
            return nil;
        }
        CFMutableDictionaryRef dict = matching(CFSTR("AppleSmartBattery"));
        uint32_t svc = 0;
        uint32_t kr = getMatch(0, dict, &svc);
        if (kr != 0 || svc == 0) {
            axs_xiaoyu_log(@"iokit: AppleSmartBattery not found kr=%u", kr);
            return nil;
        }
        if (getProps != NULL) {
            CFMutableDictionaryRef props = NULL;
            if (getProps(svc, &props, 0, 0) == 0 && props != NULL) {
                CFIndex n = CFDictionaryGetCount(props);
                const void **kk = malloc(sizeof(void *) * (size_t)(n > 0 ? n : 1));
                CFDictionaryGetKeysAndValues(props, kk, NULL);
                NSMutableArray *keys = [NSMutableArray array];
                for (CFIndex i = 0; i < n; i++) {
                    if (kk[i] != NULL) [keys addObject:(__bridge id)kk[i]];
                }
                free(kk);
                axs_xiaoyu_log(@"iokit battery keys: %@", keys);
                CFRelease(props);
            }
        }
        CFTypeRef val = getProp(svc, CFSTR("TimeToFullCharge"), kCFAllocatorDefault);
        if (val != NULL && CFGetTypeID(val) == CFNumberGetTypeID()) {
            double sec = 0;
            if (CFNumberGetValue((CFNumberRef)val, kCFNumberDoubleType, &sec)) {
                return @(sec);
            }
        }
        axs_xiaoyu_log(@"iokit: TimeToFullCharge unavailable");
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"iokit probe exception: %@", e.reason);
    }
    return nil;
}

// 截图相关候选类方法列表标定探针：落日志供下一轮定位缩略图 / 预览展示与编辑器入口。
- (void)axs_probeScreenshotClasses {
    NSArray<NSString *> *names = @[
        @"SSScreenCapturer", @"SBScreenshotManager", @"SSScreenshotsWindow",
        @"SSScreenshotAction", @"SSScreenshotsWindowRootViewController",
        @"SSUIShowScreenshotServiceRequest", @"SSUIShowScreenshotUIWithImageServiceRequest",
        @"SSScreenshotAssetManager", @"SSScreenshotAssetManagerRegistrationOptions"
    ];
    for (NSString *n in names) {
        Class cls = NSClassFromString(n);
        if (cls == Nil) { axs_xiaoyu_log(@"probe shot class missing: %@", n); continue; }
        NSMutableArray<NSString *> *inst = [NSMutableArray array];
        unsigned int mc = 0; Method *ms = class_copyMethodList(cls, &mc);
        for (unsigned int i = 0; i < mc; i++) {
            [inst addObject:NSStringFromSelector(method_getName(ms[i]))];
        }
        free(ms);
        NSMutableArray<NSString *> *clsm = [NSMutableArray array];
        Class meta = objc_getMetaClass([n UTF8String]);
        if (meta != Nil) {
            unsigned int mm = 0; Method *m2 = class_copyMethodList(meta, &mm);
            for (unsigned int i = 0; i < mm; i++) {
                [clsm addObject:NSStringFromSelector(method_getName(m2[i]))];
            }
            free(m2);
        }
        axs_xiaoyu_log(@"probe shot %@ instance: %@", n, inst);
        axs_xiaoyu_log(@"probe shot %@ meta: %@", n, clsm);
    }
}

// 锁屏 Face ID 探针：dump SBUIBiometricResource 的类/实例方法与单例候选，
// 事件枚举与观察者注册选择器待真机回传后再标定，不在未标定前臆造注册。
- (void)axs_probeBiometricResource {
    @try {
        Class cls = NSClassFromString(@"SBUIBiometricResource");
        if (cls == Nil) {
            axs_xiaoyu_log(@"probe bio: SBUIBiometricResource not loaded");
            return;
        }
        NSMutableArray<NSString *> *inst = [NSMutableArray array];
        unsigned int mc = 0; Method *ms = class_copyMethodList(cls, &mc);
        for (unsigned int i = 0; i < mc; i++) {
            [inst addObject:NSStringFromSelector(method_getName(ms[i]))];
        }
        free(ms);
        NSMutableArray<NSString *> *clsm = [NSMutableArray array];
        Class meta = object_getClass(cls);
        if (meta != Nil) {
            unsigned int mm = 0; Method *m2 = class_copyMethodList(meta, &mm);
            for (unsigned int i = 0; i < mm; i++) {
                [clsm addObject:NSStringFromSelector(method_getName(m2[i]))];
            }
            free(m2);
        }
        axs_xiaoyu_log(@"probe bio SBUIBiometricResource instance: %@", inst);
        axs_xiaoyu_log(@"probe bio SBUIBiometricResource meta: %@", clsm);

        // 候选单例选择器：哪个类方法响应就取实例并 dump 其实例方法。
        for (NSString *ms in @[@"sharedInstance", @"sharedResource", @"biometricResource",
                               @"defaultResource", @"sharedBiometricResource"]) {
            SEL s = NSSelectorFromString(ms);
            if ([cls respondsToSelector:s]) {
                id res = ((id (*)(id, SEL))objc_msgSend)(cls, s);
                axs_xiaoyu_log(@"probe bio: singleton selector=%@ instance=%@", ms, res != nil ? @"yes" : @"nil");
                if (res != Nil) {
                    NSMutableArray<NSString *> *rinst = [NSMutableArray array];
                    unsigned int rc = 0; Method *rm = class_copyMethodList(object_getClass(res), &rc);
                    for (unsigned int i = 0; i < rc; i++) {
                        [rinst addObject:NSStringFromSelector(method_getName(rm[i]))];
                    }
                    free(rm);
                    axs_xiaoyu_log(@"probe bio singleton instance methods: %@", rinst);
                }
            }
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"probe bio exception: %@", e.reason);
    }
}

// 注册 SBUIBiometricResource 观察者，接收锁屏 Face ID 匹配事件（协议方法
// biometricResource:observeEvent:，事件为 unsigned long long 枚举）。
- (void)axs_registerBiometricObserver {
    @try {
        Class cls = NSClassFromString(@"SBUIBiometricResource");
        if (cls == Nil) {
            axs_xiaoyu_log(@"bio observer: SBUIBiometricResource not loaded");
            return;
        }
        SEL shared = @selector(sharedInstance);
        if (![cls respondsToSelector:shared]) {
            axs_xiaoyu_log(@"bio observer: sharedInstance not found");
            return;
        }
        id resource = ((id (*)(id, SEL))objc_msgSend)(cls, shared);
        if (resource == nil) {
            axs_xiaoyu_log(@"bio observer: resource nil");
            return;
        }
        g_bioResource = resource;
        SEL addObs = NSSelectorFromString(@"addObserver:");
        if ([resource respondsToSelector:addObs]) {
            ((void (*)(id, SEL, id))objc_msgSend)(resource, addObs, self);
            axs_xiaoyu_log(@"bio observer: registered on SBUIBiometricResource");
        } else {
            axs_xiaoyu_log(@"bio observer: addObserver: not found");
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"bio observer exception: %@", e.reason);
    }
}

// SBUIBiometricResourceObserver 协议回调：事件枚举头文件未暴露明文取值。
// 样本 DSSystemModule biometricEvent: 实证：event==4 走 state1（成功/结果态），
// event∈{9,10,11} 走 state2（识别中态），其余事件样本直接忽略；真机锁屏序列
// 12→29→13→13→3→4 未含 9/10/11，故保留 12/29/13/3 兜底为识别中，便于锁屏可见。
- (void)biometricResource:(id)resource observeEvent:(unsigned long long)event {
    @try {
        g_bioLastEvent = event;
        axs_xiaoyu_log(@"bio observeEvent: %llu", event);
        [self axs_handleBiometricEvent:event];
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"bio observeEvent exception: %@", e.reason);
    }
}

- (void)axs_handleBiometricEvent:(unsigned long long)event {
    NSString *ident = [kAxsXySysPrefix stringByAppendingString:@"biometric"];
    // 成功后系统还会补发 3、10、12 等收尾/下一次尝试事件；成功卡展示的 2.5 秒内忽略这些补发。
    if (g_bioSuccessLatch) return;
    BOOL unlockOn = [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"unlock" defaultValue:YES];
    if (![self axs_sysEnabled:@"expBiometrics"] && !unlockOn) {
        g_bioOngoing = NO;
        [self.controller removeActivityWithIdentifier:ident];
        return;
    }
    if (self.controller == nil) {
        axs_xiaoyu_log(@"bio: controller nil, skip publish");
        return;
    }

    // 真机实证：4=识别成功；9/10/11=未识别（失败）；12/21/29/31/28/13/16=新一轮识别过程；2/30 为单轮收尾。
    if (event == 4) {
        g_bioSuccessLatch = YES;
        g_bioUIState = 3;
        g_bioOngoing = NO;
        [self axs_publishBiometricState:1 ident:ident];
        [self axs_biometricHaptic:YES];
        axs_xiaoyu_log(@"bio: matched success, showing success state");
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            AxsXiaoyuSystemModule *ss = weakSelf;
            if (ss == nil || g_bioUIState != 3) return;
            g_bioSuccessLatch = NO;
            g_bioUIState = 0;
            [ss.controller removeActivityWithIdentifier:[kAxsXySysPrefix stringByAppendingString:@"biometric"]];
            axs_xiaoyu_log(@"bio: success state auto dismissed after 2.5s");
        });
        return;
    }
    // 密码页显示期间，面容观察者的识别/失败/收尾事件都不能覆盖键盘卡。
    if ([self axs_deviceIsUILocked] && [self axs_passcodeUIVisible]) {
        if (g_bioUIState != 4) {
            g_bioUIState = 4;
            [self axs_publishBiometricState:3 ident:ident];
            axs_xiaoyu_log(@"bio: passcode page active, keeping keyboard icon");
        }
        return;
    }
    if (event == 9 || event == 10 || event == 11) {
        if (g_bioUIState != 2) [self axs_biometricHaptic:NO];
        g_bioUIState = 2;
        g_bioOngoing = NO;
        [self axs_publishBiometricState:2 ident:ident];
        axs_xiaoyu_log(@"bio: not recognised, showing failure state");
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf axs_checkPasscodeUI];
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf axs_checkPasscodeUI];
        });
        return;
    }
    // 失败态/键盘态下 2、30、3、0 是本轮收尾，不改变画面；其余事件说明系统开始重新识别。
    if ((g_bioUIState == 2 || g_bioUIState == 4) && (event == 2 || event == 30 || event == 3 || event == 0)) return;
    if (event == 12) {
        g_bioUIState = 1;
        g_bioOngoing = YES;
        [self axs_publishBiometricState:0 ident:ident];
        axs_xiaoyu_log(@"bio: new attempt, showing recognizing state");
        return;
    }
    if (g_bioUIState == 1 && (event == 2 || event == 30 || event == 3 || event == 0)) return;
    g_bioUIState = 1;
    g_bioOngoing = YES;
    [self axs_publishBiometricState:0 ident:ident];
    axs_xiaoyu_log(@"bio: ongoing, showing recognizing state");
}

- (BOOL)axs_deviceIsUILocked {
    BOOL locked = NO;
    @try {
        Class cl = NSClassFromString(@"SBLockScreenManager");
        id mgr = [cl performSelector:NSSelectorFromString(@"sharedInstance")];
        SEL sel = NSSelectorFromString(@"isUILocked");
        if ([mgr respondsToSelector:sel]) locked = ((BOOL(*)(id, SEL))[mgr methodForSelector:sel])(mgr, sel);
    } @catch (NSException *e) {}
    return locked;
}

- (void)axs_startBioWatchTimer {
    [self.bioWatchTimer invalidate];
    __weak typeof(self) weakSelf = self;
    self.bioWatchTimer = [NSTimer scheduledTimerWithTimeInterval:0.2 repeats:YES block:^(NSTimer *timer) {
        AxsXiaoyuSystemModule *ss = weakSelf;
        if (ss == nil) { [timer invalidate]; return; }
        @try { [ss axs_bioWatchTick]; }
        @catch (NSException *e) { axs_xiaoyu_log(@"bio watch exception: %@", e.reason); }
    }];
}

- (void)axs_bioWatchTick {
    if (g_sysModule == nil) return;
    BOOL locked = [self axs_deviceIsUILocked];
    if (!locked) {
        // 离开锁屏：密码页状态（键盘图标）必须立即结束。
        if (g_bioUIState == 4) {
            g_bioUIState = 0;
            [self.controller removeActivityWithIdentifier:[kAxsXySysPrefix stringByAppendingString:@"biometric"]];
            axs_xiaoyu_log(@"bio: left lock screen, keyboard icon removed");
        }
        return;
    }
    BOOL unlockOn = [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"unlock" defaultValue:YES];
    if (![self axs_sysEnabled:@"expBiometrics"] && !unlockOn) return;
    [self axs_checkPasscodeUI];
}

- (BOOL)axs_viewSubtreeIsPasscode:(UIView *)view {
    if (view == nil || view.hidden || view.alpha < 0.05) return NO;
    if (view.window == nil || view.window.hidden || view.window.alpha < 0.05) return NO;
    // 强信号 1：密码输入框成为第一响应者（取消密码页后会 resign，不会误报）。
    if ([view isKindOfClass:[UITextField class]]) {
        UITextField *tf = (UITextField *)view;
        if (tf.isSecureTextEntry && tf.isFirstResponder) return YES;
    }
    // 强信号 2：密码页/数字键盘具体类名；不再用泛化的 "lockview"（锁屏根视图常驻，取消后仍误判）。
    NSString *cls = NSStringFromClass(view.class).lowercaseString;
    if ([cls containsString:@"passcode"] || [cls containsString:@"keypad"] ||
        [cls containsString:@"pinentry"] || [cls containsString:@"pinkeypad"] ||
        [cls containsString:@"numberpad"] || [cls containsString:@"pinview"]) {
        if (view.bounds.size.width > 1.0 && view.bounds.size.height > 1.0) return YES;
    }
    for (UIView *sub in view.subviews) {
        if ([self axs_viewSubtreeIsPasscode:sub]) return YES;
    }
    return NO;
}

- (BOOL)axs_passcodeUIVisible {
    NSMutableString *found = [NSMutableString string];
    BOOL visible = NO;
    Class ourWinCls = NSClassFromString(@"AxsXiaoyuWindow");
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in [(UIWindowScene *)scene windows]) {
            if (w.hidden || w.alpha < 0.05) continue;
            if (ourWinCls != Nil && [w isKindOfClass:ourWinCls]) continue;
            if (w.bounds.size.width < 100.0 || w.bounds.size.height < 100.0) continue;
            NSString *wcls = NSStringFromClass(w.class);
            if ([self axs_viewSubtreeIsPasscode:w]) { visible = YES; [found appendFormat:@" %@", wcls]; }
        }
    }
    static NSString *lastLogged = nil;
    NSString *sig = visible ? found : @"none";
    if (![sig isEqualToString:lastLogged]) {
        lastLogged = [sig copy];
        axs_xiaoyu_log(@"bio passcode UI: %@", sig);
    }
    return visible;
}

- (void)axs_checkPasscodeUI {
    if (g_bioSuccessLatch) return;
    NSString *ident = [kAxsXySysPrefix stringByAppendingString:@"biometric"];
    BOOL passcode = [self axs_passcodeUIVisible];
    if (passcode) {
        self.bioPasscodeMissCount = 0;
        if (g_bioUIState != 4) {
            g_bioUIState = 4;
            [self axs_publishBiometricState:3 ident:ident];
            axs_xiaoyu_log(@"bio: passcode page visible, showing keyboard icon");
        }
    } else if (g_bioUIState == 4) {
        // 连续两次（约 0.4s）都检测不到密码页才撤键盘卡，避免入场动画瞬间误清；取消后会自动撤掉。
        self.bioPasscodeMissCount += 1;
        if (self.bioPasscodeMissCount < 2) return;
        self.bioPasscodeMissCount = 0;
        g_bioUIState = 0;
        [self.controller removeActivityWithIdentifier:ident];
        axs_xiaoyu_log(@"bio: passcode page dismissed, keyboard icon removed");
    }
}

- (void)axs_biometricHaptic:(BOOL)success {
    if (![[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"haptics" defaultValue:YES]) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        UINotificationFeedbackGenerator *gen = [[UINotificationFeedbackGenerator alloc] init];
        [gen prepare];
        [gen notificationOccurred:success ? UINotificationFeedbackTypeSuccess : UINotificationFeedbackTypeError];
    });
}

// 锁屏解锁成功（Face ID 匹配成功、未上滑进桌面）持续显示的解锁岛；identifier 与解锁事件一致（axs.x.unlock）。
- (void)axs_publishLockScreenUnlockActivity {
    if (![[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"unlock" defaultValue:YES]) return;
    AxsXiaoyuActivity *a = [[AxsXiaoyuActivity alloc] init];
    a.identifier = @"axs.x.unlock";
    a.kind = AxsXiaoyuActivityKindCompact;
    a.icon = [UIImage systemImageNamed:@"lock.open.fill"];
    a.text = @"已解锁";
    a.priority = 10;
    a.staysUntilDismissed = YES;
    a.duration = 0;
    [self.controller updateActivity:a];
    axs_xiaoyu_log(@"unlock: lock-screen success card published (stays until swipe unlock)");
}

// 面容状态上岛：state=0 识别中（faceid+面容识别），state=1 成功（对勾绿+已解锁），state=2 失败（红色 faceid+未识别）。
- (void)axs_publishBiometricState:(NSInteger)state ident:(NSString *)ident {
    // state=0 识别中（绿色3D光环+面容识别），1 成功（圆环+对勾+已解锁，2.5秒自动消失），
    // 2 失败（红色faceid图标，跟随下一轮重新识别），3 密码页（键盘图标）。
    [self.controller removeActivityWithIdentifier:@"axs.x.lockstate"];
    AxsXiaoyuActivity *activity = [[AxsXiaoyuActivity alloc] init];
    activity.identifier = ident;
    activity.kind = AxsXiaoyuActivityKindBiometric;
    activity.biometricState = state;
    activity.priority = 20;

    BOOL persistent = NO;
    NSTimeInterval expire = 2.6;
    if (state == 1) {
        activity.title = @"已解锁";
        activity.tintColor = [UIColor colorWithRed:0.25 green:1.0 blue:0.56 alpha:1.0];
        expire = 2.5;
    } else if (state == 2) {
        activity.title = @"";
        activity.tintColor = [UIColor systemRedColor];
        persistent = YES;
        expire = 0.0;
    } else if (state == 3) {
        activity.title = @"";
        activity.icon = [UIImage systemImageNamed:@"keyboard.fill"] ?: [UIImage systemImageNamed:@"keyboard"];
        activity.tintColor = [UIColor whiteColor];
        persistent = YES;
        expire = 0.0;
    } else {
        activity.title = @"面容识别";
        activity.tintColor = [UIColor whiteColor];
        expire = 2.6;
    }
    activity.staysUntilDismissed = persistent;
    activity.duration = 0;
    [self.controller updateActivity:activity];
    [self axs_resetExpireTimerForIdentifier:ident expireAfter:persistent ? 0.0 : expire];
}

- (void)axs_publishBiometricSnapshot:(BOOL)presented {
    NSString *ident = [kAxsXySysPrefix stringByAppendingString:@"biometric"];
    BOOL unlockOn = [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"unlock" defaultValue:YES];
    if (![self axs_sysEnabled:@"expBiometrics"] && !unlockOn) {
        [self.controller removeActivityWithIdentifier:ident];
        return;
    }
    if (presented) {
        g_bioOngoing = YES;
        [self axs_publishBiometricState:0 ident:ident];
    } else {
        g_bioOngoing = NO;
        [self.controller removeActivityWithIdentifier:ident];
    }
}

- (void)axs_publishRingerSnapshot {
    if (![self axs_gateSwitchKey:@"ringer" activitySuffix:@"ringer"]) return;
    NSString *ident = [kAxsXySysPrefix stringByAppendingString:@"ringer"];
    BOOL muted = g_ringerMuted;
    AxsXiaoyuActivity *activity = [[AxsXiaoyuActivity alloc] init];
    activity.identifier = ident;
    activity.kind = AxsXiaoyuActivityKindInfo;
    activity.mutedOn = muted;
    activity.pulsesIcon = YES;
    activity.title = muted ? @"静音模式" : @"铃声";
    activity.subtitle = muted ? @"开" : @"关";
    [self.controller updateActivity:activity];
    // 瞬时提示：几秒后自动消失。
    [self axs_resetExpireTimerForIdentifier:ident expireAfter:3.0];
    axs_xiaoyu_log(@"ringer snapshot: muted=%d", muted);
}

- (void)axs_publishFocusSnapshot {
    if (![self axs_gateSwitchKey:@"focus" activitySuffix:@"focus"]) return;
    [self axs_publishEventWithIdentifier:[kAxsXySysPrefix stringByAppendingString:@"focus"]
                                symbol:@"moon.fill"
                                 title:@"专注模式" subtitle:nil expireAfter:0];
}

// 通知镜像：把横幅通知上岛；去重 ID 缺失时用 bundle+正文生成稳定标识。
- (void)axs_publishNotificationWithBundle:(nullable NSString *)bundle
                                    title:(nullable NSString *)title
                                     body:(nullable NSString *)body
                               identifier:(nullable NSString *)ident {
    // 录屏开始通知（ReplayKit）：独立录屏开关门控，不受通知总开关影响。
    if ([bundle isEqualToString:@"com.apple.ReplayKitNotifications"]) {
        if (![self axs_sysEnabled:@"recording"]) return;
        // 停止后可能有一条延迟的同名通知到达；先核实当前确实在录制，否则忽略，避免卡常驻。
        if (![self axs_isScreenCaptured]) {
            axs_xiaoyu_log(@"sys: replaykit notification ignored, not captured");
            return;
        }
        axs_xiaoyu_log(@"sys: replaykit recording started");
        [self axs_publishEventWithIdentifier:[kAxsXySysPrefix stringByAppendingString:@"recording"]
                                    symbol:@"record.circle.fill"
                                     title:@"正在录屏" subtitle:nil expireAfter:0];
        return;
    }

    if (![self axs_sysEnabled:@"expNotifNotch"]) return;

    NSString *cleanTitle = title.length ? title : (body.length ? body : @"通知");
    NSString *subtitle = (body.length > 0 && title.length > 0) ? body : nil;

    NSString *stable = ident.length ? ident : [NSString stringWithFormat:@"%@|%@", bundle ?: @"", body ?: @""];
    NSString *identKey = [NSString stringWithFormat:@"%@notif.%lu", kAxsXySysPrefix,
                          (unsigned long)[stable hash]];
    // 同一通知 3s 内重复投递（如横幅刷新/重发）不重复上岛。
    NSDate *last = self.lastNotifAt[identKey];
    if (last != nil && -[last timeIntervalSinceNow] < 3.0) {
        axs_xiaoyu_log(@"sys notif: deduped bundle=%@ ident=%@", bundle, ident);
        return;
    }
    self.lastNotifAt[identKey] = [NSDate date];
    axs_xiaoyu_log(@"sys notif: bundle=%@ title=%@ body=%@ ident=%@", bundle, title, body, ident);
    [self axs_publishEventWithIdentifier:identKey
                                symbol:@"bell.badge.fill"
                                 title:cleanTitle
                              subtitle:subtitle
                            expireAfter:4.0];
}

#pragma mark - 通用发布

// 读取某一类系统事件的独立开关（默认开启）。
- (BOOL)axs_sysEnabled:(NSString *)key {
    return [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:key defaultValue:YES];
}

// 开关关闭时移除对应活动并返回 YES。
- (BOOL)axs_gateSwitchKey:(NSString *)switchKey activitySuffix:(NSString *)suffix {
    if ([self axs_sysEnabled:switchKey]) return YES;
    [self.controller removeActivityWithIdentifier:[kAxsXySysPrefix stringByAppendingString:suffix]];
    return NO;
}

// 点击录屏卡：经标定接口停止录屏并移除本地卡；全程 @try，调用前校验方法存在与签名归属。
- (void)axs_stopRecording {
    NSString *ident = [kAxsXySysPrefix stringByAppendingString:@"recording"];
    // 带 completion/handler 的私有方法必须传非空 block；传 nil 会让 XPC 解包 reply block 直接抛异常。
    void (^noopBlock)(void) = ^{ };

    // 段 1：RPScreenRecorder（样本实证主路径）：先系统录制 stopSystemRecording:，退回应用内 stopRecordingWithHandler:。
    @try {
        Class rpCls = NSClassFromString(@"RPScreenRecorder");
        if (rpCls != Nil) {
            SEL sharedSel = @selector(sharedRecorder);
            if ([rpCls respondsToSelector:sharedSel]) {
                id recorder = ((id (*)(id, SEL))objc_msgSend)(rpCls, sharedSel);
                if (recorder != nil) {
                    SEL stopSystem = NSSelectorFromString(@"stopSystemRecording:");
                    SEL stopInApp = NSSelectorFromString(@"stopRecordingWithHandler:");
                    axs_xiaoyu_log(@"stopRecording: recorder responds system=%d inApp=%d",
                                        [recorder respondsToSelector:stopSystem],
                                        [recorder respondsToSelector:stopInApp]);
                    if ([recorder respondsToSelector:stopSystem]) {
                        ((void (*)(id, SEL, id))objc_msgSend)(recorder, stopSystem, (id)noopBlock);
                        axs_xiaoyu_log(@"stopRecording: recorder stopSystemRecording:");
                    }
                    if ([recorder respondsToSelector:stopInApp]) {
                        ((void (*)(id, SEL, id))objc_msgSend)(recorder, stopInApp, (id)noopBlock);
                        axs_xiaoyu_log(@"stopRecording: recorder stopRecordingWithHandler:");
                    }
                } else {
                    axs_xiaoyu_log(@"stopRecording: recorder nil");
                }
            }
        } else {
            axs_xiaoyu_log(@"stopRecording: RPScreenRecorder not found");
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"stopRecording recorder segment exception: %@", e.reason);
    }

    // 段 2：RPDaemonProxy（ReplayKit daemon 代理）：系统录屏会话真正结束在 daemon 侧。
    // +daemonProxy 取单例；stopSystemRecordingWithHandler: / stopAllActiveClients 依次停系统录制并清活跃客户端。
    // 所有带 handler 的私有方法必须传非空 block（传 nil 会让 XPC 解包 reply block 直接抛异常）。
    @try {
        Class daemonCls = NSClassFromString(@"RPDaemonProxy");
        if (daemonCls != Nil) {
            SEL proxySel = NSSelectorFromString(@"daemonProxy");
            id proxy = nil;
            if ([daemonCls respondsToSelector:proxySel]) {
                proxy = ((id (*)(id, SEL))objc_msgSend)(daemonCls, proxySel);
            }
            axs_xiaoyu_log(@"stopRecording daemonProxy: proxy=%d", proxy != nil);
            if (proxy != nil) {
                SEL stopSys = NSSelectorFromString(@"stopSystemRecordingWithHandler:");
                if ([proxy respondsToSelector:stopSys]) {
                    ((void (*)(id, SEL, id))objc_msgSend)(proxy, stopSys, (id)noopBlock);
                    axs_xiaoyu_log(@"stopRecording: daemonProxy stopSystemRecordingWithHandler:");
                }
                SEL stopAll = NSSelectorFromString(@"stopAllActiveClients");
                if ([proxy respondsToSelector:stopAll]) {
                    ((void (*)(id, SEL))objc_msgSend)(proxy, stopAll);
                    axs_xiaoyu_log(@"stopRecording: daemonProxy stopAllActiveClients");
                }
                // stopCurrentActiveSessionWithHandler:：结束当前活跃会话（之前崩是因传 nil reply block；传 no-op 即可）。
                SEL stopCur = NSSelectorFromString(@"stopCurrentActiveSessionWithHandler:");
                if ([proxy respondsToSelector:stopCur]) {
                    ((void (*)(id, SEL, id))objc_msgSend)(proxy, stopCur, (id)noopBlock);
                    axs_xiaoyu_log(@"stopRecording: daemonProxy stopCurrentActiveSessionWithHandler:");
                }
            }
        } else {
            axs_xiaoyu_log(@"stopRecording: RPDaemonProxy not found");
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"stopRecording daemon segment exception: %@", e.reason);
    }

    // 段 3：私有代理 RPControlCenterAngelProxy stopCurrentSession：先判类方法，再判实例方法。独立容错。
    @try {
        Class proxyCls = NSClassFromString(@"RPControlCenterAngelProxy");
        if (proxyCls != Nil) {
            SEL sess = NSSelectorFromString(@"stopCurrentSession");
            Method classM = class_getClassMethod(proxyCls, sess);
            Method instM = class_getInstanceMethod(proxyCls, sess);
            axs_xiaoyu_log(@"stopRecording angel proxy: classMethod=%d instanceMethod=%d",
                                classM != NULL, instM != NULL);
            if (classM != NULL) {
                ((void (*)(id, SEL))objc_msgSend)(proxyCls, sess);
                axs_xiaoyu_log(@"stopRecording: called angel proxy stopCurrentSession (class)");
            } else if (instM != NULL) {
                id proxy = nil;
                for (NSString *ms in @[@"sharedProxy", @"sharedInstance", @"defaultProxy", @"currentProxy"]) {
                    SEL s = NSSelectorFromString(ms);
                    if ([proxyCls respondsToSelector:s]) {
                        proxy = ((id (*)(id, SEL))objc_msgSend)(proxyCls, s);
                        break;
                    }
                }
                if (proxy != nil && [proxy respondsToSelector:sess]) {
                    ((void (*)(id, SEL))objc_msgSend)(proxy, sess);
                    axs_xiaoyu_log(@"stopRecording: called angel proxy stopCurrentSession (instance)");
                }
            }
        } else {
            axs_xiaoyu_log(@"stopRecording: RPControlCenterAngelProxy not found");
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"stopRecording angel segment exception: %@", e.reason);
    }

    // 段 4：样本实证（stopScreenRecording 0x64d58）：遍历控制中心模块实例，
    // 对响应 stopCurrentSession 的模块调用——系统录屏由控制中心录屏模块持有，这一步才真正结束会话。
    @try {
        Class mgrCls = NSClassFromString(@"CCUIModuleInstanceManager");
        id mgr = nil;
        SEL sharedSel = NSSelectorFromString(@"sharedInstance");
        if (mgrCls != Nil && [mgrCls respondsToSelector:sharedSel]) {
            mgr = ((id (*)(id, SEL))objc_msgSend)(mgrCls, sharedSel);
        }
        axs_xiaoyu_log(@"stopRecording CC module manager: manager=%d", mgr != nil);
        if (mgr != nil) {
            SEL instSel = NSSelectorFromString(@"moduleInstances");
            NSArray *modules = nil;
            if ([mgr respondsToSelector:instSel]) {
                modules = ((id (*)(id, SEL))objc_msgSend)(mgr, instSel);
            }
            axs_xiaoyu_log(@"stopRecording CC modules: count=%lu", (unsigned long)modules.count);
            SEL sess = NSSelectorFromString(@"stopCurrentSession");
            for (id module in modules) {
                if (![module respondsToSelector:sess]) continue;
                ((void (*)(id, SEL))objc_msgSend)(module, sess);
                axs_xiaoyu_log(@"stopRecording: CC module %@ stopCurrentSession",
                                   NSStringFromClass([module class]));
            }
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"stopRecording CC module segment exception: %@", e.reason);
    }

    [self.controller removeActivityWithIdentifier:ident];
    axs_refreshStatusBarIndicators();
}

// 点击截图卡：仅当现存系统截图预览窗（SSScreenshotsWindow）确实存在时激活其远程视图；
// 被压制未创建的窗口不强拉，也不调用带 completion 的私有 prepare 方法（传 nil handler 会硬崩）。
- (void)axs_activateScreenshotPreview {
    @try {
        Class winCls = NSClassFromString(@"SSScreenshotsWindow");
        NSMutableArray *windows = [NSMutableArray array];

        // 1) 优先取最近 capturer 缓存的预览窗（screenshotsWindow 只读 getter，内部 _serviceWindow）。
        if (g_lastScreenCapturer != nil) {
            SEL winSel = NSSelectorFromString(@"screenshotsWindow");
            if ([g_lastScreenCapturer respondsToSelector:winSel]) {
                id win = ((id (*)(id, SEL))objc_msgSend)(g_lastScreenCapturer, winSel);
                if ([win isKindOfClass:[UIWindow class]]) [windows addObject:win];
            }
        }
        // 2) 遍历当前 windowScene 上的全部窗口兜底。
        UIApplication *app = [UIApplication sharedApplication];
        for (UIScene *scene in app.connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            UIWindowScene *ws = (UIWindowScene *)scene;
            for (UIWindow *w in ws.windows) {
                if ([w isKindOfClass:[UIWindow class]]) [windows addObject:w];
            }
        }

        id found = nil;
        for (id w in windows) {
            if (winCls != Nil && [w isKindOfClass:winCls]) { found = w; break; }
        }

        // 诊断：列出候选窗口类名 / frame / visible，便于真机判断预览窗是否被压制未创建。
        NSMutableString *cand = [NSMutableString string];
        for (UIWindow *w in windows) {
            [cand appendFormat:@"%@(%@hidden=%d) ", NSStringFromClass(w.class),
             NSStringFromCGRect(w.frame), w.isHidden];
        }
        axs_xiaoyu_log(@"screenshot preview: capturerCached=%d candidates=%lu found=%d windows=%@",
                            g_lastScreenCapturer != nil, (unsigned long)windows.count,
                            found != nil, cand);

        if (found == nil) {
            // 预览窗被压制未创建：不做无依据的远程调用，避免点击注销。
            axs_xiaoyu_log(@"screenshot preview: no SSScreenshotsWindow; native preview suppressed");
            return;
        }
        UIWindow *win = (UIWindow *)found;
        // 预览窗原生层级约 1115，低于岛窗口 1e7 会被岛盖住；临时抬到岛之上。
        win.windowLevel = 10000002.0;
        // 原生流程被 hook 压制时，远程 VC 从未 prepare；先放行 capturer 的
        // screenshotWindowWillBeDisplayed 原 IMP（系统内部会准备并展示远程视图），再激活窗口。
        @try {
            if (g_lastScreenCapturer != nil && g_origShotWinFn != NULL) {
                SEL willDisplay = NSSelectorFromString(@"screenshotWindowWillBeDisplayed");
                if ([g_lastScreenCapturer respondsToSelector:willDisplay]) {
                    g_origShotWinFn(g_lastScreenCapturer, willDisplay);
                    axs_xiaoyu_log(@"screenshot preview: forwarded screenshotWindowWillBeDisplayed to capturer");
                }
            }
        } @catch (NSException *e) {
            axs_xiaoyu_log(@"screenshot preview willDisplay exception: %@", e.reason);
        }
        [win makeKeyAndVisible];
        SEL activate = NSSelectorFromString(@"activateRemoteViewControllerIfAppropriate");
        if ([found respondsToSelector:activate]) {
            ((void (*)(id, SEL))objc_msgSend)(found, activate);
            axs_xiaoyu_log(@"screenshot preview: activated SSScreenshotsWindow frame=%@",
                               NSStringFromCGRect(win.frame));
        }
        // 诊断：远程宿主 VC 是否存在 / 窗口层级 / 子视图数，供真机判定远程视图为何不显示。
        SEL hostSel = NSSelectorFromString(@"_hostViewControllerIfExists");
        id hostVC = nil;
        if ([found respondsToSelector:hostSel]) {
            hostVC = ((id (*)(id, SEL))objc_msgSend)(found, hostSel);
        }
        axs_xiaoyu_log(@"screenshot preview diag: hostVC=%@ level=%.1f hidden=%d alpha=%.2f subviews=%lu rootVC=%@",
                           hostVC ? NSStringFromClass([hostVC class]) : @"(nil)",
                           (double)win.windowLevel, win.isHidden, (double)win.alpha,
                           (unsigned long)win.subviews.count,
                           win.rootViewController ? NSStringFromClass([win.rootViewController class]) : @"(nil)");
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"screenshot preview activate exception: %@", e.reason);
    }
}

- (void)axs_publishEventWithIdentifier:(NSString *)ident
                                 symbol:(NSString *)symbol
                                  title:(NSString *)title
                               subtitle:(nullable NSString *)subtitle
                             expireAfter:(NSTimeInterval)expire {
    UIImage *icon = nil;
    if (symbol.length > 0) {
        icon = [UIImage systemImageNamed:symbol
            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16.0
                                  weight:UIImageSymbolWeightSemibold]];
        if (icon == nil) {
            icon = [UIImage systemImageNamed:@"circle.fill"
                withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16.0
                                      weight:UIImageSymbolWeightSemibold]];
        }
    }
    [self axs_publishEventWithIdentifier:ident image:icon title:title subtitle:subtitle expireAfter:expire];
}

- (void)axs_publishEventWithIdentifier:(NSString *)ident
                                  image:(nullable UIImage *)icon
                                  title:(NSString *)title
                               subtitle:(nullable NSString *)subtitle
                             expireAfter:(NSTimeInterval)expire {
    if (ident.length == 0) return;
    AxsXiaoyuActivity *activity = [[AxsXiaoyuActivity alloc] init];
    activity.identifier = ident;
    activity.kind = AxsXiaoyuActivityKindInfo;
    activity.title = title;
    activity.subtitle = subtitle;
    activity.icon = icon;
    [self.controller updateActivity:activity];

    // 瞬时事件：到点移除；持续事件 expire=0 不移除。
    [self axs_resetExpireTimerForIdentifier:ident expireAfter:expire];
}

- (void)axs_resetExpireTimerForIdentifier:(NSString *)ident expireAfter:(NSTimeInterval)expire {
    NSTimer *existing = self.expireTimers[ident];
    if (existing != nil) { [existing invalidate]; existing = nil; }
    if (expire <= 0) { [self.expireTimers removeObjectForKey:ident]; return; }

    __weak typeof(self) weakSelf = self;
    NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:expire repeats:NO
        block:^(NSTimer * _Nonnull t) {
        [weakSelf.controller removeActivityWithIdentifier:ident];
        [weakSelf.expireTimers removeObjectForKey:ident];
    }];
    self.expireTimers[ident] = timer;
}

// 主动查询当前活跃音量（AVSystemController）；接口不可用时返回 -1。
- (float)axs_queryActiveVolume {
    @try {
        Class avcClass = NSClassFromString(@"AVSystemController");
        if (avcClass == Nil) return -1.0f;
        SEL sharedSel = NSSelectorFromString(@"sharedAVSystemController");
        id avc = [avcClass respondsToSelector:sharedSel]
            ? ((id (*)(id, SEL))objc_msgSend)(avcClass, sharedSel) : nil;
        if (avc == nil) return -1.0f;
        SEL volSel = NSSelectorFromString(@"getActiveCategoryVolume:andName:");
        if (![avc respondsToSelector:volSel]) return -1.0f;
        float volume = 0.0f;
        NSString *category = nil;
        ((void (*)(id, SEL, float *, NSString **))objc_msgSend)(avc, volSel, &volume, &category);
        return volume;
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"volume query exception: %@", e.reason);
        return -1.0f;
    }
}

- (void)dealloc {
    [self.bioWatchTimer invalidate];
    for (NSTimer *t in self.expireTimers.allValues) { [t invalidate]; }
    [self.expireTimers removeAllObjects];
    CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                            (__bridge const void *)self);
}

@end
