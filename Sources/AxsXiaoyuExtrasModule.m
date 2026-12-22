#import "AxsXiaoyuExtrasModule.h"
#import "AxsXiaoyuController.h"
#import "AxsXiaoyuActivity.h"
#import "AxsXiaoyuConfig.h"
#import "AxsXiaoyuLog.h"
#import <AVFoundation/AVFoundation.h>
#import <CallKit/CallKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <notify.h>

// 对应样本中独立的活动模块：通话 / 计时 / 手电筒 / App 安装 / 镜像 / 绿点 / Wi‑Fi / 飞行 / 热点 /
// 旋转锁 / 低电量模式 / 剪贴板 / 解锁问候 / 特殊日 / Shazam / 系统弹窗进刘海。
// 数据源按 SPEC.md 反汇编结论实现；标注【待核】的点样本本身也未能从二进制完全确认。

@class AxsXiaoyuExtrasModule;
static void AxsXyExtrasDarwinHandler(CFNotificationCenterRef center, void *observer,
                                     CFStringRef name, const void *object, CFDictionaryRef userInfo);

typedef void (*AxsXyOrigRotationFn)(id, SEL, id);

@interface AxsXiaoyuExtrasModule () <CXCallObserverDelegate>
@property (nonatomic, strong) CXCallObserver *callObserver;
@property (nonatomic, assign) NSInteger lastTorch;
@property (nonatomic, assign) NSInteger lastPasteboardCount;
@property (nonatomic, strong) NSString *callPeer;
@property (nonatomic, strong) NSDate *callStart;
@property (nonatomic, assign) BOOL callMuted;
@property (nonatomic, assign) BOOL lastRotationLocked;
@property (nonatomic, assign) BOOL lastLocked;
- (void)axs_handleDarwin:(NSString *)note;
@end

static void AxsXyExtrasDarwinHandler(CFNotificationCenterRef center, void *observer,
                                     CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    AxsXiaoyuExtrasModule *module = (__bridge AxsXiaoyuExtrasModule *)observer;
    NSString *note = (__bridge NSString *)name;
    dispatch_async(dispatch_get_main_queue(), ^{ [module axs_handleDarwin:note]; });
}

@implementation AxsXiaoyuExtrasModule {
    CFNotificationCenterRef _darwinCenter;
    int _lockStateToken;
}

- (void)start {
    _darwinCenter = CFNotificationCenterGetDarwinNotifyCenter();
    [self axs_registerCallHooks];
    [self axs_registerRotationLockHook];
    [self axs_registerAlertBridge];
    [self axs_registerMirroring];
    [self axs_registerAppInstalls];
    [self axs_registerLowPower];
    [self axs_registerClipboard];
    [self axs_registerDarwinObservers];
    [self axs_registerLockStateNotify];
    self.lastLocked = [self axs_isLocked];
    if (self.lastLocked) [self axs_publishLockStateCard];
    [self axs_registerPolling];
}

// SpringBoard 的 lockstate 是 notify(3) 通知（样本用 notify_register_dispatch），Darwin 中心收不到。
- (void)axs_registerLockStateNotify {
    __weak typeof(self) weakSelf = self;
    int status = notify_register_dispatch("com.apple.springboard.lockstate", &_lockStateToken,
        dispatch_get_main_queue(), ^(int token) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (strongSelf != nil) [strongSelf axs_lockStateChanged];
        });
    if (status != NOTIFY_STATUS_OK) {
        _lockStateToken = -1;
        axs_xiaoyu_log(@"extras lockstate notify register failed: %u", status);
    } else {
        axs_xiaoyu_log(@"extras lockstate notify registered");
    }
}

- (void)prefsDidChange {
    NSArray *pairs = @[@"calls", @"flashlight", @"appInstalls", @"mirroring", @"wifi", @"airplane",
                        @"rotationLock", @"unlock", @"timer", @"expClipboard", @"expShazam",
                        @"expAlertNotch", @"sensorDot", @"lowPower", @"greeting", @"specialDays"];
    for (NSString *key in pairs) {
        if ([self axs_on:key]) continue;
        [self.controller removeActivityWithIdentifier:[self axs_ident:key]];
        if ([key isEqualToString:@"unlock"]) [self.controller removeActivityWithIdentifier:[self axs_ident:@"lockstate"]];
    }
}

- (void)dealloc {
    if (_lockStateToken > 0) notify_cancel(_lockStateToken);
    if (_darwinCenter != NULL) {
        CFNotificationCenterRemoveEveryObserver(_darwinCenter, (__bridge const void *)self);
    }
}

#pragma mark - 工具

- (BOOL)axs_on:(NSString *)key {
    return [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:key defaultValue:YES];
}

- (NSString *)axs_ident:(NSString *)key {
    return [@"axs.x." stringByAppendingString:key];
}

- (AxsXiaoyuActivity *)axs_activity:(NSString *)key symbol:(NSString *)symbol title:(NSString *)title {
    AxsXiaoyuActivity *a = [[AxsXiaoyuActivity alloc] init];
    a.identifier = [self axs_ident:key];
    a.kind = AxsXiaoyuActivityKindCompact;
    a.icon = [UIImage systemImageNamed:symbol];
    a.text = title;
    a.priority = 10;
    return a;
}

- (void)axs_publish:(AxsXiaoyuActivity *)activity {
    if (activity == nil) return;
    [self.controller updateActivity:activity];
}

- (void)axs_handleDarwin:(NSString *)note {
    if ([note isEqualToString:@"com.apple.system.config.network_change"]) [self axs_wifiChanged];
    else if ([note isEqualToString:@"com.apple.springboard.lockstate"]) [self axs_lockStateChanged];
    else if ([note isEqualToString:@"com.axs.xiaoyu.hotspot"]) [self axs_hotspotChanged];
    else if ([note isEqualToString:@"com.axs.xiaoyu.shazam"]) [self axs_shazamChanged];
    else if ([note hasPrefix:@"com.axs.xiaoyu.hold."]) [self axs_holdAction:[note substringFromIndex:@"com.axs.xiaoyu.hold.".length]];
}

// 长按动作中交给附加模块处理的部分（样本：剪贴板显示当前内容）。
- (void)axs_holdAction:(NSString *)what {
    if ([what isEqualToString:@"clipboard"]) [self axs_showClipboard];
}

- (void)axs_showClipboard {
    UIPasteboard *pb = [UIPasteboard generalPasteboard];
    self.lastPasteboardCount = pb.changeCount;
    NSString *string = pb.string;
    if (string.length == 0) string = @"剪贴板为空";
    AxsXiaoyuActivity *a = [self axs_activity:@"expClipboard" symbol:@"clipboard" title:@"剪贴板"];
    a.text = string.length > 40 ? [[string substringToIndex:40] stringByAppendingString:@"…"] : string;
    a.subtitle = @"剪贴板";
    a.duration = 4.0;
    [self axs_publish:a];
}

#pragma mark - 通话（TUCallCenter + CXCallObserver）

- (void)axs_registerCallHooks {
    if (![self axs_on:@"calls"]) return;
    self.callObserver = [[CXCallObserver alloc] init];
    [self.callObserver setDelegate:self queue:nil];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    for (NSString *name in @[@"TUCallCenterCallIncoming", @"TUCallCenterCallDidUpdate", @"kTUCallCenterCallIncoming"]) {
        [nc addObserver:self selector:@selector(axs_tuCallNote:) name:name object:nil];
    }
}

- (void)callObserver:(CXCallObserver *)observer callChanged:(CXCall *)call {
    if (![self axs_on:@"calls"]) return;
    if (call.hasEnded) {
        [self.controller removeActivityWithIdentifier:[self axs_ident:@"calls"]];
        if ([self axs_on:@"missedCalls"] && !call.hasConnected && !call.isOutgoing) {
            AxsXiaoyuActivity *missed = [self axs_activity:@"calls" symbol:@"call.missed" title:(self.callPeer ?: @"未接来电")];
            missed.text = @"未接来电";
            missed.title = self.callPeer ?: @"未接来电";
            missed.duration = 4.0;
            [self axs_publish:missed];
        }
        self.callStart = nil;
        return;
    }
    [self axs_publishCall:call];
}

- (void)axs_tuCallNote:(NSNotification *)note {
    if (![self axs_on:@"calls"]) return;
    id info = note.userInfo;
    if (![info isKindOfClass:[NSDictionary class]]) return;
    NSString *name = info[@"callerName"] ?: info[@"name"];
    if ([name isKindOfClass:[NSString class]] && name.length > 0) self.callPeer = name;
}

- (void)axs_publishCall:(CXCall *)call {
    if (call.hasConnected && self.callStart == nil) self.callStart = [NSDate date];
    if (!call.hasConnected) self.callStart = nil;
    AxsXiaoyuActivity *a = [[AxsXiaoyuActivity alloc] init];
    a.identifier = [self axs_ident:@"calls"];
    a.kind = AxsXiaoyuActivityKindCall;
    a.callPhase = call.hasConnected ? @"Joined" : @"Incoming";
    a.icon = [UIImage systemImageNamed:(call.hasConnected ? @"person.fill" : @"phone.arrow.down.left")];
    NSString *peer = self.callPeer ?: @"通话";
    a.text = peer;
    a.title = peer;
    a.subtitle = call.hasConnected ? @"通话中" : @"来电";
    a.clockDate = self.callStart ?: [NSDate date];
    a.clockTotalDuration = 0;
    a.callCanMute = YES;
    a.callMuted = self.callMuted;
    a.tintColor = [UIColor systemGreenColor];
    a.staysUntilDismissed = YES;
    a.priority = 500;
    __weak typeof(self) weakSelf = self;
    a.primaryAction = ^{ [weakSelf axs_hangUp]; };
    a.buttons = @[
        @{@"symbol": @"phone.down.fill", @"action": [weakSelf axs_hangUpBlock]},
        @{@"symbol": @"mic.slash.fill", @"action": [weakSelf axs_muteBlock]},
    ];
    [self axs_publish:a];
}

- (void (^)(void))axs_hangUpBlock {
    __weak typeof(self) weakSelf = self;
    return ^{ [weakSelf axs_hangUp]; };
}

- (void (^)(void))axs_muteBlock {
    __weak typeof(self) weakSelf = self;
    return ^{
        weakSelf.callMuted = !weakSelf.callMuted;
        [weakSelf axs_publishMuteState];
    };
}

- (void)axs_publishMuteState {
    AxsXiaoyuActivity *current = [self.controller activityWithIdentifier:[self axs_ident:@"calls"]];
    if (current != nil) {
        current.callMuted = self.callMuted;
        [self.controller updateActivity:current];
    }
}

- (void)axs_hangUp {
    @try {
        Class cls = NSClassFromString(@"TUCallCenter");
        id center = [cls performSelector:NSSelectorFromString(@"sharedInstance")];
        NSArray *calls = [center valueForKey:@"calls"];
        for (id call in calls) {
            SEL end = NSSelectorFromString(@"endCall");
            if ([call respondsToSelector:end]) ((void (*)(id, SEL))objc_msgSend)(call, end);
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"hangup failed: %@", e.reason);
    }
    [self.controller removeActivityWithIdentifier:[self axs_ident:@"calls"]];
}

#pragma mark - 计时器 / 秒表（MTTimerManager 轮询）

- (void)axs_registerPolling {
    if ([self axs_on:@"timer"] || [self axs_on:@"sensorDot"] || [self axs_on:@"flashlight"]) {
        [NSTimer scheduledTimerWithTimeInterval:1.0 target:self selector:@selector(axs_tick)
                                       userInfo:nil repeats:YES];
    }
    [self axs_pollTorch];
}

- (void)axs_tick {
    if ([self axs_on:@"timer"]) [self axs_pollTimers];
    if ([self axs_on:@"sensorDot"]) [self axs_pollSensorDot];
    if ([self axs_on:@"flashlight"]) [self axs_pollTorch];
}

- (void)axs_pollTimers {
    @try {
        Class cls = NSClassFromString(@"MTTimerManager");
        if (cls == Nil) return;
        id mgr = [cls performSelector:NSSelectorFromString(@"sharedManager")];
        NSArray *timers = [mgr valueForKey:@"timers"];
        id active = nil;
        for (id timer in timers) {
            if ([[timer valueForKey:@"enabled"] boolValue] && [timer valueForKey:@"fireDate"] != nil) { active = timer; break; }
        }
        if (active == nil) {
            [self.controller removeActivityWithIdentifier:[self axs_ident:@"timer"]];
            return;
        }
        AxsXiaoyuActivity *a = [self axs_activity:@"timer" symbol:@"timer" title:@"计时器"];
        a.kind = AxsXiaoyuActivityKindInfo;
        a.clockDate = [active valueForKey:@"fireDate"];
        a.clockCountsDown = YES;
        a.leadingText = @"计时器";
        a.staysUntilDismissed = YES;
        [self axs_publish:a];
    } @catch (NSException *e) {}
}

#pragma mark - 手电筒（SBUIFlashlightController 行为：torchMode + level）

- (void)axs_pollTorch {
    if (![self axs_on:@"flashlight"]) return;
    @try {
        AVCaptureDevice *device = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
        NSInteger mode = (NSInteger)device.torchMode;
        if (mode == self.lastTorch) return;
        self.lastTorch = mode;
        if (mode == AVCaptureTorchModeOff) {
            [self.controller removeActivityWithIdentifier:[self axs_ident:@"flashlight"]];
            return;
        }
        AxsXiaoyuActivity *a = [[AxsXiaoyuActivity alloc] init];
        a.identifier = [self axs_ident:@"flashlight"];
        a.kind = [self axs_flashlightKind];
        a.icon = [UIImage systemImageNamed:@"flashlight.on.fill"];
        a.text = @"手电筒";
        a.title = @"手电筒";
        a.subtitle = @"开";
        a.level = device.torchLevel;
        a.tintColor = [UIColor systemYellowColor];
        a.staysUntilDismissed = YES;
        __weak typeof(self) weakSelf = self;
        a.quickAction = ^{ [weakSelf axs_setTorchLevel:1.0]; };
        a.lightModeAction = ^(NSInteger modeIndex) { [weakSelf axs_setLightMode:modeIndex]; };
        a.primaryAction = ^{ [weakSelf axs_toggleTorch]; };
        [self axs_publish:a];
    } @catch (NSException *e) {}
}

- (AxsXiaoyuActivityKind)axs_flashlightKind {
    if ([self axs_on:@"expFlashlightBeam"]) return AxsXiaoyuActivityKindFlashlightBeam;
    if ([self axs_on:@"expFlashlightModern"]) return AxsXiaoyuActivityKindFlashlightModern;
    return AxsXiaoyuActivityKindFlashlight;
}

- (void)axs_setLightMode:(NSInteger)modeIndex {
    AxsXiaoyuActivity *current = [self.controller activityWithIdentifier:[self axs_ident:@"flashlight"]];
    if (current != nil) {
        current.lightMode = modeIndex;
        [self.controller updateActivity:current];
    }
}

- (void)axs_setTorchLevel:(CGFloat)level {
    @try {
        AVCaptureDevice *device = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
        if (device == nil || !device.hasTorch) return;
        [device lockForConfiguration:nil];
        device.torchMode = AVCaptureTorchModeOn;
        CGFloat lvl = (level >= 0.99) ? AVCaptureMaxAvailableTorchLevel : MAX(0.01, MIN(1.0, level));
        ((BOOL (*)(id, SEL, float, NSError **))objc_msgSend)(device, NSSelectorFromString(@"setTorchModeWithLevel:error:"), (float)lvl, nil);
        [device unlockForConfiguration];
    } @catch (NSException *e) {}
    self.lastTorch = -1;
    [self axs_pollTorch];
}

- (void)axs_toggleTorch {
    @try {
        AVCaptureDevice *device = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
        if (device == nil || !device.hasTorch) {
            [self axs_alert:@"手电筒" message:@"此设备没有手电筒" buttons:@[@"好"]];
            return;
        }
        [device lockForConfiguration:nil];
        device.torchMode = (device.torchMode == AVCaptureTorchModeOn) ? AVCaptureTorchModeOff : AVCaptureTorchModeOn;
        [device unlockForConfiguration];
    } @catch (NSException *e) {}
    self.lastTorch = -1;
    [self axs_pollTorch];
}

- (void)axs_alert:(NSString *)title message:(NSString *)message buttons:(NSArray<NSString *> *)buttons {
    if ([self.controller respondsToSelector:@selector(presentAlertWithTitle:message:buttons:preferred:choice:)]) {
        [self.controller presentAlertWithTitle:title message:message buttons:buttons preferred:0 choice:nil];
    }
}

#pragma mark - App 安装 / 更新（LSApplicationWorkspace 观察器）

- (void)axs_registerAppInstalls {
    if (![self axs_on:@"appInstalls"]) return;
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    for (NSString *name in @[@"LSApplicationWorkspaceInstallsDidStartNotification",
                              @"LSApplicationWorkspaceDidInstallNotification",
                              @"LSApplicationWorkspaceDidFailToInstallNotification",
                              @"LSApplicationWorkspaceDidCancelInstallNotification"]) {
        [nc addObserver:self selector:@selector(axs_installNote:) name:name object:nil];
    }
}

- (void)axs_installNote:(NSNotification *)note {
    if (![self axs_on:@"appInstalls"]) return;
    NSString *bundle = nil;
    @try {
        id app = note.userInfo[@"app"];
        if ([app respondsToSelector:NSSelectorFromString(@"bundleIdentifier")]) {
            bundle = [app performSelector:NSSelectorFromString(@"bundleIdentifier")];
        }
    } @catch (NSException *e) {}
    NSString *title = @"已取消";
    NSString *symbol = @"arrow.down.app.fill";
    if ([note.name containsString:@"DidStart"]) title = @"正在安装";
    else if ([note.name containsString:@"DidInstall"]) title = @"已完成";
    else if ([note.name containsString:@"Fail"]) { title = @"失败"; symbol = @"exclamationmark.circle.fill"; }
    AxsXiaoyuActivity *a = [self axs_activity:@"appInstalls" symbol:symbol title:title];
    if (bundle != nil) {
        a.launchBundleIdentifier = bundle;
        a.owningBundleIdentifiers = @[bundle];
        UIImage *icon = [self axs_iconForBundle:bundle];
        if (icon != nil) a.icon = icon;
    }
    a.duration = ([note.name containsString:@"DidStart"]) ? 0 : 3.0;
    [self axs_publish:a];
}

- (UIImage *)axs_iconForBundle:(NSString *)bundle {
    @try {
        Class cls = NSClassFromString(@"LSApplicationWorkspace");
        id ws = [cls performSelector:NSSelectorFromString(@"defaultWorkspace")];
        id app = nil;
        SEL forId = NSSelectorFromString(@"applicationForIdentifier:");
        if ([ws respondsToSelector:forId]) app = [ws performSelector:forId withObject:bundle];
        if (app == nil) return nil;
        SEL icon = NSSelectorFromString(@"icon");
        if (![app respondsToSelector:icon]) return nil;
        return [app performSelector:icon];
    } @catch (NSException *e) {
        return nil;
    }
}

#pragma mark - 屏幕镜像（UIScreen 外接 / 镜像）

- (void)axs_registerMirroring {
    if (![self axs_on:@"mirroring"]) return;
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(axs_mirroringChanged) name:@"UIScreenDidConnectNotification" object:nil];
    [nc addObserver:self selector:@selector(axs_mirroringChanged) name:@"UIScreenDidDisconnectNotification" object:nil];
}

- (void)axs_mirroringChanged {
    if (![self axs_on:@"mirroring"]) return;
    @try {
        BOOL mirrored = ([UIScreen mainScreen].mirroredScreen != nil) || ([UIScreen screens].count > 1);
        if (!mirrored) {
            [self.controller removeActivityWithIdentifier:[self axs_ident:@"mirroring"]];
            return;
        }
        AxsXiaoyuActivity *a = [self axs_activity:@"mirroring" symbol:@"airplayvideo" title:@"屏幕镜像"];
        a.subtitle = @"正在共享屏幕";
        a.staysUntilDismissed = YES;
        [self axs_publish:a];
    } @catch (NSException *e) {}
}

#pragma mark - 麦克风 / 相机绿点（SBSensorActivityDataProvider 轮询）【待核】

- (void)axs_pollSensorDot {
    @try {
        Class cls = NSClassFromString(@"SBSensorActivityDataProvider");
        if (cls == Nil) return;
        id provider = [cls performSelector:NSSelectorFromString(@"sharedInstance")];
        if (provider == nil) return;
        SEL stateSel = NSSelectorFromString(@"sensorActivityState");
        if (![provider respondsToSelector:stateSel]) return;
        NSInteger state = (NSInteger)((NSInteger (*)(id, SEL))objc_msgSend)(provider, stateSel);
        if (state == 0) {
            [self.controller removeActivityWithIdentifier:[self axs_ident:@"sensorDot"]];
            return;
        }
        BOOL camera = (state & 2) != 0;
        AxsXiaoyuActivity *a = [self axs_activity:@"sensorDot" symbol:(camera ? @"camera.fill" : @"mic.fill")
                                            title:(camera ? @"相机" : @"麦克风")];
        a.tintColor = camera ? [UIColor systemGreenColor] : [UIColor systemOrangeColor];
        a.staysUntilDismissed = YES;
        [self axs_publish:a];
    } @catch (NSException *e) {}
}

#pragma mark - Wi‑Fi（network_change + SBWiFiManager）

- (void)axs_wifiChanged {
    if (![self axs_on:@"wifi"]) return;
    @try {
        Class cls = NSClassFromString(@"SBWiFiManager");
        id mgr = [cls performSelector:NSSelectorFromString(@"sharedInstance")];
        NSString *ssid = nil;
        for (NSString *selName in @[@"currentNetworkName", @"currentSSID"]) {
            SEL sel = NSSelectorFromString(selName);
            if ([mgr respondsToSelector:sel]) {
                id v = [mgr performSelector:sel];
                if ([v isKindOfClass:[NSString class]] && [(NSString *)v length] > 0) { ssid = v; break; }
            }
        }
        BOOL offline = (ssid.length == 0);
        if (offline) ssid = @"未连接";
        AxsXiaoyuActivity *a = [self axs_activity:@"wifi" symbol:(offline ? @"wifi.exclamationmark" : @"wifi") title:ssid];
        a.duration = 3.0;
        [self axs_publish:a];
    } @catch (NSException *e) {}
}

#pragma mark - 飞行模式（RadiosPreferences）

- (void)axs_registerDarwinObservers {
    const char *names[] = {"com.apple.system.config.network_change", "com.apple.springboard.lockstate",
                            "com.axs.xiaoyu.hotspot", "com.axs.xiaoyu.shazam"};
    for (int i = 0; i < 4; i++) {
        CFNotificationCenterAddObserver(_darwinCenter, (__bridge const void *)self, AxsXyExtrasDarwinHandler,
            CFStringCreateWithCString(NULL, names[i], kCFStringEncodingUTF8), NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately);
    }
    if ([self axs_on:@"airplane"]) {
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(axs_airplaneChanged)
            name:@"AirplaneModeChanged" object:nil];
    }
}

- (void)axs_airplaneChanged {
    if (![self axs_on:@"airplane"]) return;
    BOOL on = [self axs_airplaneOn];
    AxsXiaoyuActivity *a = [self axs_activity:@"airplane" symbol:(on ? @"airplane" : @"airplane.circle")
                                        title:(on ? @"飞行模式" : @"飞行模式已关闭")];
    a.duration = 3.0;
    [self axs_publish:a];
}

- (BOOL)axs_airplaneOn {
    @try {
        dlopen("/System/Library/PrivateFrameworks/RadiosPreferences.framework/RadiosPreferences", RTLD_LAZY);
        Class cls = NSClassFromString(@"RadiosPreferences");
        id prefs = [cls performSelector:NSSelectorFromString(@"preferences")];
        return [[prefs valueForKey:@"airplaneMode"] boolValue];
    } @catch (NSException *e) {
        return NO;
    }
}

#pragma mark - 热点（自定义 Darwin，userInfo 不可带，读 preferences）

- (void)axs_hotspotChanged {
    if (![self axs_on:@"expHotspot"]) return;
    @try {
        id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("hotspotDevices"), CFSTR("com.axs.xiaoyu")));
        NSInteger devices = [v integerValue];
        AxsXiaoyuActivity *a = [self axs_activity:@"expHotspot" symbol:@"antenna.radiowaves.left.and.right"
                                        title:[NSString stringWithFormat:@"热点 · %ld", (long)devices]];
        a.duration = 3.0;
        [self axs_publish:a];
    } @catch (NSException *e) {}
}

#pragma mark - 低电量模式（NSProcessInfo）

- (void)axs_registerLowPower {
    if (![self axs_on:@"lowPower"]) return;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(axs_lowPowerChanged)
        name:NSProcessInfoPowerStateDidChangeNotification object:nil];
}

- (void)axs_lowPowerChanged {
    if (![self axs_on:@"lowPower"]) return;
    BOOL on = [NSProcessInfo processInfo].isLowPowerModeEnabled;
    AxsXiaoyuActivity *a = [self axs_activity:@"lowPower" symbol:(on ? @"battery.25" : @"battery.100")
                                        title:(on ? @"低电量模式已开启" : @"低电量模式已关闭")];
    a.duration = 3.0;
    [self axs_publish:a];
}

#pragma mark - 剪贴板（_UIPasteboardChangedNotification）

- (void)axs_registerClipboard {
    if (![self axs_on:@"expClipboard"]) return;
    self.lastPasteboardCount = [UIPasteboard generalPasteboard].changeCount;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(axs_pasteboardChanged)
        name:UIPasteboardChangedNotification object:nil];
}

- (void)axs_pasteboardChanged {
    if (![self axs_on:@"expClipboard"]) return;
    NSInteger count = [UIPasteboard generalPasteboard].changeCount;
    if (count == self.lastPasteboardCount) return;
    self.lastPasteboardCount = count;
    if ([UIPasteboard generalPasteboard].string.length == 0) return;
    AxsXiaoyuActivity *a = [self axs_activity:@"expClipboard" symbol:@"clipboard.copied" title:@"已复制"];
    a.duration = 2.0;
    [self axs_publish:a];
}

#pragma mark - 解锁 / 问候 / 特殊日

// 锁屏锁头卡：样本锁定态持续显示 lock.fill（无文字），解锁后变为 lock.open.fill「已解锁」。
- (void)axs_publishLockStateCard {
    if (![self axs_on:@"unlock"]) return;
    AxsXiaoyuActivity *a = [self axs_activity:@"lockstate" symbol:@"lock.fill" title:@""];
    a.priority = 5;
    a.staysUntilDismissed = YES;
    a.duration = 0;
    [self axs_publish:a];
}

- (void)axs_lockStateChanged {
    BOOL locked = [self axs_isLocked];
    BOOL wasLocked = self.lastLocked;
    self.lastLocked = locked;
    axs_xiaoyu_log(@"lockstate changed: locked=%d wasLocked=%d", locked, wasLocked);
    NSString *bioIdent = @"axs.sys.biometric";
    if (locked) {
        // 真正重新锁屏（从已解锁变回锁定）才清掉面容/解锁卡；Face ID 成功时 isUILocked 仍为 YES，
        // 不能误删刚发布的成功卡，也不再塞入新的锁头卡抢当前内容。
        if (!wasLocked) {
            [self.controller removeActivityWithIdentifier:bioIdent];
            [self.controller removeActivityWithIdentifier:[self axs_ident:@"unlock"]];
            [self axs_publishLockStateCard];
        } else {
            AxsXiaoyuActivity *cur = [self.controller activityWithIdentifier:bioIdent];
            if (cur.biometricState != 1 && cur.biometricState != 2) [self axs_publishLockStateCard];
        }
        return;
    }
    [self.controller removeActivityWithIdentifier:[self axs_ident:@"lockstate"]];
    if ([self axs_on:@"unlock"]) {
        // 与面容识别/成功/失败共用同一 identifier，原地切换为解锁成功图，不重建岛、不收起弹出。
        AxsXiaoyuActivity *a = [self axs_activity:@"unlock" symbol:@"lock.open.fill" title:@"已解锁"];
        a.identifier = bioIdent;
        a.kind = AxsXiaoyuActivityKindBiometric;
        a.biometricState = 1;
        a.priority = 20;
        a.tintColor = [UIColor colorWithRed:0.20 green:0.79 blue:0.36 alpha:1.0];
        a.duration = 1.5;
        [self axs_publish:a];
    }
    if (wasLocked) {
        [self axs_maybeGreet];
        [self axs_maybeCelebrate];
    }
}

- (BOOL)axs_isLocked {
    @try {
        Class cls = NSClassFromString(@"SBLockScreenManager");
        id mgr = [cls performSelector:NSSelectorFromString(@"sharedInstance")];
        SEL sel = NSSelectorFromString(@"isUILocked");
        return [mgr respondsToSelector:sel] ? [mgr performSelector:sel] : NO;
    } @catch (NSException *e) {
        return NO;
    }
}

- (NSString *)axs_todayKey {
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.dateFormat = @"yyyy-MM-dd";
    return [fmt stringFromDate:[NSDate date]];
}

- (void)axs_maybeGreet {
    if (![self axs_on:@"greeting"]) return;
    BOOL everyUnlock = [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"greetingEveryUnlock" defaultValue:NO];
    NSString *today = [self axs_todayKey];
    NSString *last = [[NSUserDefaults standardUserDefaults] stringForKey:@"lastGreetingDay"];
    if (!everyUnlock && [today isEqualToString:last]) return;
    [[NSUserDefaults standardUserDefaults] setObject:today forKey:@"lastGreetingDay"];
    NSDate *now = [NSDate date];
    NSCalendar *cal = [NSCalendar currentCalendar];
    NSInteger hour = [[cal components:NSCalendarUnitHour fromDate:now] hour];
    NSString *text, *symbol;
    if (hour < 12) { text = @"早上好"; symbol = @"sun.haze.fill"; }
    else if (hour < 18) { text = @"下午好"; symbol = @"sun.max"; }
    else if (hour < 22) { text = @"晚上好"; symbol = @"sun.max.fill"; }
    else { text = @"晚安"; symbol = @"moon.zzz.fill"; }
    AxsXiaoyuActivity *a = [self axs_activity:@"greeting" symbol:symbol title:text];
    a.duration = 3.0;
    [self axs_publish:a];
}

- (void)axs_maybeCelebrate {
    if (![self axs_on:@"specialDays"]) return;
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.dateFormat = @"MM-dd";
    NSString *today = [fmt stringFromDate:[NSDate date]];
    NSDictionary *days = @{
        @"01-01": @[@"新年快乐！", @"party.popper.fill"],
        @"02-14": @[@"情人节快乐", @"heart.fill"],
        @"04-01": @[@"愚人节快乐", @"theatermasks.fill"],
        @"10-31": @[@"万圣节快乐", @"moon.stars.fill"],
        @"12-24": @[@"平安夜快乐", @"gift.fill"],
        @"12-25": @[@"圣诞快乐", @"gift.fill"],
        @"12-31": @[@"今年的最后一天", @"chevron.right"],
    };
    NSArray *entry = days[today];
    if (entry == nil) return;
    AxsXiaoyuActivity *a = [self axs_activity:@"specialDays" symbol:entry[1] title:entry[0]];
    a.duration = 6.0;
    [self axs_publish:a];
}

#pragma mark - Shazam（Darwin com.axs.xiaoyu.shazam，状态存 preferences）

- (void)axs_shazamChanged {
    if (![self axs_on:@"expShazam"]) return;
    NSString *state = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("shazamState"), CFSTR("com.axs.xiaoyu")));
    if (![state isKindOfClass:[NSString class]] || state.length == 0) {
        [self.controller removeActivityWithIdentifier:[self axs_ident:@"expShazam"]];
        return;
    }
    BOOL listening = [state isEqualToString:@"listening"];
    AxsXiaoyuActivity *a = [self axs_activity:@"expShazam" symbol:(listening ? @"waveform" : @"music.note")
                                        title:(listening ? @"正在识别" : state)];
    a.duration = listening ? 0 : 4.0;
    a.staysUntilDismissed = listening;
    [self axs_publish:a];
}

#pragma mark - 系统弹窗进刘海（expAlertNotch，hook SBAlertItemsController）

- (void)axs_registerAlertBridge {
    if (![self axs_on:@"expAlertNotch"]) return;
    Class cls = NSClassFromString(@"SBAlertItemsController");
    SEL sel = NSSelectorFromString(@"activateAlertItem:");
    if (cls == Nil) return;
    Method m = class_getInstanceMethod(cls, sel);
    if (m == NULL) return;
    // 纯 runtime：先走原 IMP，再把弹窗内容送进岛（不阻断系统行为）。
    IMP orig = method_getImplementation(m);
    IMP hook = imp_implementationWithBlock(^(id slf, id item) {
        ((void (*)(id, SEL, id))orig)(slf, sel, item);
        dispatch_async(dispatch_get_main_queue(), ^{ [self axs_bridgeAlert:item]; });
    });
    method_setImplementation(m, hook);
}

- (void)axs_bridgeAlert:(id)item {
    @try {
        if (![self axs_on:@"expAlertNotch"] || item == nil) return;
        NSString *title = nil, *message = nil;
        if ([item respondsToSelector:NSSelectorFromString(@"title")]) title = [item performSelector:NSSelectorFromString(@"title")];
        if ([item respondsToSelector:NSSelectorFromString(@"subtitle")]) message = [item performSelector:NSSelectorFromString(@"subtitle")];
        if (title.length == 0) return;
        NSMutableArray *titles = [NSMutableArray array];
        id actions = nil;
        if ([item respondsToSelector:NSSelectorFromString(@"actions")]) actions = [item performSelector:NSSelectorFromString(@"actions")];
        NSArray *actionList = [actions isKindOfClass:[NSArray class]] ? actions : @[];
        for (id action in actionList) {
            if ([action respondsToSelector:NSSelectorFromString(@"title")]) {
                NSString *t = [action performSelector:NSSelectorFromString(@"title")];
                if ([t isKindOfClass:[NSString class]]) [titles addObject:t];
            }
        }
        if (titles.count == 0) [titles addObject:@"好"];
        if ([self.controller respondsToSelector:@selector(presentAlertWithTitle:message:buttons:preferred:choice:)]) {
            [self.controller presentAlertWithTitle:title message:(message ?: @"") buttons:titles preferred:(NSInteger)titles.count - 1 choice:nil];
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"alert bridge exception: %@", e.reason);
    }
}

#pragma mark - 旋转锁（hook SBOrientationLockManager lock/unlock）

- (void)axs_registerRotationLockHook {
    if (![self axs_on:@"rotationLock"]) return;
    Class cls = NSClassFromString(@"SBOrientationLockManager");
    if (cls == Nil) return;
    __weak typeof(self) weakSelf = self;
    for (NSString *name in @[@"lock", @"unlock"]) {
        SEL sel = NSSelectorFromString(name);
        Method m = class_getInstanceMethod(cls, sel);
        if (m == NULL) continue;
        IMP orig = method_getImplementation(m);
        IMP hook = imp_implementationWithBlock(^(id slf) {
            ((void (*)(id, SEL))orig)(slf, sel);
            dispatch_async(dispatch_get_main_queue(), ^{
                AxsXiaoyuExtrasModule *me = weakSelf;
                if (me == nil) return;
                BOOL locked = [name isEqualToString:@"lock"];
                AxsXiaoyuActivity *a = [me axs_activity:@"rotationLock" symbol:(locked ? @"lock.rotation" : @"lock.open.rotation")
                                                    title:(locked ? @"旋转已锁定" : @"旋转已解锁")];
                a.duration = 2.0;
                [me axs_publish:a];
            });
        });
        method_setImplementation(m, hook);
    }
}

@end
