#import "AxsXiaoyuMediaModule.h"
#import "AxsXiaoyuController.h"
#import "AxsXiaoyuActivity.h"
#import "AxsXiaoyuConfig.h"
#import "AxsXiaoyuLog.h"
#import <dlfcn.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <math.h>
#import <QuartzCore/QuartzCore.h>

typedef void (*MRRegisterNotificationsFn)(dispatch_queue_t queue);
typedef void (*MRGetInfoFn)(dispatch_queue_t queue, void (^handler)(NSDictionary * _Nullable info, NSError * _Nullable error));
typedef void (*MRGetPlayingFn)(dispatch_queue_t queue, void (^handler)(BOOL playing, NSError * _Nullable error));
typedef void (*MRGetPIDFn)(dispatch_queue_t queue, void (^handler)(int pid, NSError * _Nullable error));
typedef int (*MRSendCommandFn)(int command, NSDictionary * _Nullable options);

// 从二进制（protobuf/封装 data）中抽取可读 UTF-8 片段，标定歌名/歌词是否藏在 data 内。
static NSString *axs_strings_from_data(NSData *data) {
    if (data == nil || data.length == 0) return nil;
    const unsigned char *bytes = data.bytes;
    NSUInteger n = data.length;
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    NSUInteger start = 0;
    for (NSUInteger i = 0; i <= n; i++) {
        BOOL printable = (i < n) && ((bytes[i] >= 0x20 && bytes[i] < 0x7f) || bytes[i] >= 0x80);
        if (i == n || !printable) {
            if (i - start >= 2) {
                NSData *seg = [data subdataWithRange:NSMakeRange(start, i - start)];
                NSString *s = [[NSString alloc] initWithData:seg encoding:NSUTF8StringEncoding];
                if (s.length > 0) [parts addObject:s];
            }
            start = i + 1;
        }
    }
    return parts.count > 0 ? [parts componentsJoinedByString:@" | "] : nil;
}

@interface AxsXiaoyuMediaModule ()
@property (nonatomic, assign) void *mrHandle;
@property (nonatomic, assign) MRRegisterNotificationsFn registerFn;
@property (nonatomic, assign) MRGetInfoFn getInfoFn;
@property (nonatomic, assign) MRGetPlayingFn getPlayingFn;
@property (nonatomic, assign) MRGetPIDFn getPIDFn;
@property (nonatomic, assign) MRSendCommandFn sendCmdFn;

@property (nonatomic, assign) int currentPID;
@property (nonatomic, copy, nullable) NSDictionary *lastInfo;
@property (nonatomic, assign) BOOL lastPlaying;
@property (nonatomic, assign) BOOL infoProbeLogged;
@property (nonatomic, copy, nullable) NSString *infoSignature;
@property (nonatomic, copy, nullable) NSString *cachedSongTitle;
@property (nonatomic, copy, nullable) NSString *lastArtistSignature;

@property (nonatomic, copy, nullable) NSString *keyTitle;
@property (nonatomic, copy, nullable) NSString *keyArtist;
@property (nonatomic, copy, nullable) NSString *keyAlbum;
@property (nonatomic, copy, nullable) NSString *keyArtwork;
@property (nonatomic, copy, nullable) NSString *keyDuration;
@property (nonatomic, copy, nullable) NSString *keyElapsed;
@property (nonatomic, copy, nullable) NSString *keyRate;
@property (nonatomic, copy, nullable) NSString *keyTimestamp;

@property (nonatomic, copy, nullable) NSString *noteInfoDidChange;
@property (nonatomic, copy, nullable) NSString *notePlayingDidChange;
@property (nonatomic, copy, nullable) NSString *noteAppDidChange;
@end

@implementation AxsXiaoyuMediaModule

- (void)dealloc {
    [self unregisterObservers];
    if (self.mrHandle != NULL) {
        dlclose(self.mrHandle);
        self.mrHandle = NULL;
    }
}

- (BOOL)wanted {
    AxsXiaoyuConfig *config = [AxsXiaoyuConfig axs_xiaoyu_shared];
    return [config axs_xiaoyu_isEnabled] && [config axs_xiaoyu_boolForKey:@"media" defaultValue:YES];
}

- (void)start {
    if (![self wanted]) return;
    [self loadMediaRemote];
    [self registerObservers];
    [self refresh];
}

#pragma mark - 符号加载

static NSString *axs_mr_const(void *handle, const char *name) {
    if (handle == NULL || name == NULL) return nil;
    void *sym = dlsym(handle, name);
    if (sym == NULL) return nil;
    NSString * __strong *value = (NSString * __strong *)sym;
    return *value;
}

- (void)loadMediaRemote {
    @try {
        self.mrHandle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW | RTLD_LAZY);
        if (self.mrHandle == NULL) {
            axs_xiaoyu_log(@"MediaRemote dlopen failed: %s", dlerror());
            return;
        }
        self.registerFn = (MRRegisterNotificationsFn)dlsym(self.mrHandle, "MRMediaRemoteRegisterForNowPlayingNotifications");
        self.getInfoFn = (MRGetInfoFn)dlsym(self.mrHandle, "MRMediaRemoteGetNowPlayingInfo");
        self.getPlayingFn = (MRGetPlayingFn)dlsym(self.mrHandle, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
        self.getPIDFn = (MRGetPIDFn)dlsym(self.mrHandle, "MRMediaRemoteGetNowPlayingApplicationPID");
        self.sendCmdFn = (MRSendCommandFn)dlsym(self.mrHandle, "MRMediaRemoteSendCommand");

        self.keyTitle = axs_mr_const(self.mrHandle, "kMRMediaRemoteNowPlayingInfoTitle");
        self.keyArtist = axs_mr_const(self.mrHandle, "kMRMediaRemoteNowPlayingInfoArtist");
        self.keyAlbum = axs_mr_const(self.mrHandle, "kMRMediaRemoteNowPlayingInfoAlbum");
        self.keyArtwork = axs_mr_const(self.mrHandle, "kMRMediaRemoteNowPlayingInfoArtworkData");
        self.keyDuration = axs_mr_const(self.mrHandle, "kMRMediaRemoteNowPlayingInfoDuration");
        self.keyElapsed = axs_mr_const(self.mrHandle, "kMRMediaRemoteNowPlayingInfoElapsedTime");
        self.keyRate = axs_mr_const(self.mrHandle, "kMRMediaRemoteNowPlayingInfoPlaybackRate");
        self.keyTimestamp = axs_mr_const(self.mrHandle, "kMRMediaRemoteNowPlayingInfoTimestamp");

        self.noteInfoDidChange = axs_mr_const(self.mrHandle, "kMRMediaRemoteNowPlayingInfoDidChangeNotification");
        self.notePlayingDidChange = axs_mr_const(self.mrHandle, "kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification");
        self.noteAppDidChange = axs_mr_const(self.mrHandle, "kMRMediaRemoteNowPlayingApplicationDidChangeNotification");

        if (self.registerFn != NULL) {
            self.registerFn(dispatch_get_main_queue());
        }
        axs_xiaoyu_log(@"MediaRemote loaded, getInfo=%d getPlaying=%d", self.getInfoFn != NULL, self.getPlayingFn != NULL);
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"MediaRemote load exception: %@", e.reason);
    }
}

#pragma mark - 通知

- (void)registerObservers {
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    if (self.noteInfoDidChange.length > 0) {
        [center addObserver:self selector:@selector(nowPlayingNotification:) name:self.noteInfoDidChange object:nil];
    }
    if (self.notePlayingDidChange.length > 0) {
        [center addObserver:self selector:@selector(nowPlayingNotification:) name:self.notePlayingDidChange object:nil];
    }
    if (self.noteAppDidChange.length > 0) {
        [center addObserver:self selector:@selector(nowPlayingNotification:) name:self.noteAppDidChange object:nil];
    }
}

- (void)unregisterObservers {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)nowPlayingNotification:(NSNotification *)notification {
    [self refresh];
}

- (void)prefsDidChange {
    if (![self wanted]) {
        [self clear];
        return;
    }
    [self refresh];
}

#pragma mark - 快照与投递

- (void)refresh {
    if (self.getInfoFn == NULL) return;
    @try {
        __weak typeof(self) weakSelf = self;
        self.getInfoFn(dispatch_get_main_queue(), ^(NSDictionary *info, NSError *error) {
            typeof(weakSelf) strongSelf = weakSelf;
            if (strongSelf == nil) return;
            if (strongSelf.getPlayingFn == NULL) {
                [strongSelf applyInfo:info playing:NO];
                return;
            }
            strongSelf.getPlayingFn(dispatch_get_main_queue(), ^(BOOL playing, NSError *e) {
                if (strongSelf.getPIDFn != NULL) {
                    strongSelf.getPIDFn(dispatch_get_main_queue(), ^(int pid, NSError *pe) {
                        strongSelf.currentPID = pid;
                        [strongSelf applyInfo:info playing:playing];
                    });
                } else {
                    [strongSelf applyInfo:info playing:playing];
                }
            });
        });
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"media refresh exception: %@", e.reason);
    }
}

// 判断标题是否为词曲署名 / 贡献者行（作词/作曲/编曲/演唱等），这类不作为歌词显示。
static BOOL axs_isLyricCredit(NSString *text) {
    if (text.length == 0) return NO;
    NSArray *prefixes = @[@"作词：", @"作曲：", @"编曲：", @"演唱：", @"制作人：", @"监制：",
        @"混音：", @"吉他：", @"和声：", @"录音：", @"混缩：", @"词：", @"曲：",
        @"作词:", @"作曲:", @"编曲:", @"演唱:", @"词:", @"曲:",
        @"歌词贡献者", @"滚动歌词贡献者"];
    for (NSString *p in prefixes) {
        if ([text hasPrefix:p]) return YES;
    }
    return NO;
}

// Artist 常为“歌名 · 艺术家”两段且顺序不稳；两段中较长的非署名段即歌名兜底。
static NSString *axs_fallbackSongFromArtist(NSString *artist) {
    if (artist.length == 0) return nil;
    NSArray<NSString *> *parts = [artist componentsSeparatedByString:@" · "];
    NSString *best = nil;
    for (NSString *p in parts) {
        NSString *trim = [p stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (trim.length == 0 || axs_isLyricCredit(trim)) continue;
        if (best == nil || trim.length > best.length) best = trim;
    }
    return best;
}

static BOOL axs_stringEquals(NSString *a, NSString *b) {
    if (a.length == 0 || b.length == 0) return NO;
    return [a localizedCaseInsensitiveCompare:b] == NSOrderedSame;
}

// MediaRemote 的 Title 在播放后常被当前歌词行覆盖；排除歌名/艺人/专辑/署名行后，剩余文本即歌词。
static NSString *axs_lyricFromTitle(NSString *title, NSString *song, NSString *artist, NSString *album) {
    NSString *lyric = [title stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (lyric.length == 0 || axs_isLyricCredit(lyric)) return nil;
    if (axs_stringEquals(lyric, song) || axs_stringEquals(lyric, artist) || axs_stringEquals(lyric, album)) return nil;
    if ([lyric containsString:@"暂无歌词"] || [lyric containsString:@"lyrics"]) return nil;
    return lyric;
}

- (void)applyInfo:(NSDictionary *)info playing:(BOOL)playing {
    // 探针：持续标定 Title/Artist/Album 真实值（值变化才打），区分歌名与歌词。
    NSString *probeTitle = [info[self.keyTitle] isKindOfClass:[NSString class]] ? info[self.keyTitle] : nil;
    NSString *probeArtist = [info[self.keyArtist] isKindOfClass:[NSString class]] ? info[self.keyArtist] : nil;
    NSString *probeAlbum = [info[self.keyAlbum] isKindOfClass:[NSString class]] ? info[self.keyAlbum] : nil;
    NSString *sig = [NSString stringWithFormat:@"%@|%@|%@", probeTitle ?: @"", probeArtist ?: @"", probeAlbum ?: @""];
    if (![sig isEqualToString:self.infoSignature]) {
        self.infoSignature = sig;
        axs_xiaoyu_log(@"music fields: title=%@ | artist=%@ | album=%@", probeTitle, probeArtist, probeAlbum);
        if (!self.infoProbeLogged && info.count > 0) {
            self.infoProbeLogged = YES;
            for (NSString *key in [info.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
                id value = info[key];
                if ([value isKindOfClass:[NSString class]]) {
                    axs_xiaoyu_log(@"info key: %@ = %@", key, value);
                } else if ([value isKindOfClass:[NSNumber class]]) {
                    axs_xiaoyu_log(@"info key: %@ = (%@) %@", key, NSStringFromClass([value class]), value);
                } else if ([value isKindOfClass:[NSData class]]) {
                    NSString *strings = axs_strings_from_data((NSData *)value);
                    axs_xiaoyu_log(@"info key: %@ = <NSData %lu> strings=%@", key, (unsigned long)[(NSData *)value length], strings);
                } else {
                    axs_xiaoyu_log(@"info key: %@ = (%@)", key, value ? NSStringFromClass([value class]) : @"nil");
                }
            }
        }
    }

    // 歌名取值：该 App 初始把歌名放进 Title，播放后 Title 被词曲/歌词覆盖；Artist 恒定为“歌名 · 艺术家”。
    // 以 Artist 两段集合归一化作为“是否换歌”的判据；歌名优先取 Artist 两段中的长段，
    // Title 仅在与 Artist 某段一致时才采纳，避免把滚动歌词误存为歌名。
    NSString *artistSignature = @"";
    if (probeArtist.length > 0) {
        NSArray<NSString *> *parts = [probeArtist componentsSeparatedByString:@" · "];
        NSArray *sorted = [parts sortedArrayUsingSelector:@selector(compare:)];
        artistSignature = [sorted componentsJoinedByString:@"|"];
    }
    NSString *artistLong = axs_fallbackSongFromArtist(probeArtist);
    // 换歌时缓存歌名作为歌词缺失/署名行时的兜底。
    if (![artistSignature isEqualToString:self.lastArtistSignature]) {
        self.lastArtistSignature = artistSignature;
        self.cachedSongTitle = artistLong;
    }
    // 固定显示歌名：Artist 两段中的长段为歌名，署名行/缓存兜底，Album 再兜底；
    // 不再跟随滚动歌词行（Title 播放后会被词曲/歌词覆盖）。
    NSString *songTitle = artistLong.length > 0 ? artistLong
        : (self.cachedSongTitle.length > 0 ? self.cachedSongTitle : probeAlbum);
    NSString *title = songTitle;
    NSString *lyric = axs_lyricFromTitle(probeTitle, title, probeArtist, probeAlbum);
    // 无 now-playing info（title 空）清卡。
    if (title.length == 0) {
        [self clear];
        return;
    }

    // 暂停保留由 pausedMedia 开关控制：关闭时暂停即清卡；开启时保留在岛上。
    if (!playing && ![[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_boolForKey:@"pausedMedia" defaultValue:YES]) {
        [self clear];
        return;
    }

    NSData *artworkData = [info[self.keyArtwork] isKindOfClass:[NSData class]] ? info[self.keyArtwork] : nil;
    UIImage *artwork = nil;
    if (artworkData != nil) {
        artwork = [UIImage imageWithData:artworkData];
    }

    NSNumber *duration = [info[self.keyDuration] isKindOfClass:[NSNumber class]] ? info[self.keyDuration] : nil;
    NSNumber *elapsed = [info[self.keyElapsed] isKindOfClass:[NSNumber class]] ? info[self.keyElapsed] : nil;
    NSNumber *rate = [info[self.keyRate] isKindOfClass:[NSNumber class]] ? info[self.keyRate] : nil;
    NSNumber *timestamp = [info[self.keyTimestamp] isKindOfClass:[NSNumber class]] ? info[self.keyTimestamp] : nil;

    self.lastInfo = info;
    self.lastPlaying = playing;
    AxsXiaoyuActivity *activity = [[AxsXiaoyuActivity alloc] init];
    activity.identifier = @"media";
    activity.kind = AxsXiaoyuActivityKindMedia;
    activity.title = title;
    activity.lyric = lyric;
    activity.artwork = artwork;
    activity.playing = playing;
    activity.followsMusic = YES;
    activity.audioLevels = nil;
    activity.launchPID = self.currentPID;
    activity.launchBundleIdentifier = [self axs_currentMediaBundleID];
    activity.mediaDuration = duration.doubleValue;
    activity.mediaElapsed = elapsed.doubleValue;
    activity.mediaRate = rate != nil ? rate.doubleValue : 1.0;
    activity.mediaTimestamp = timestamp.doubleValue;
    // 样本 DSMediaActivity：副标题 = 艺人；波形条颜色取封面主色；三键动作。
    NSString *artist = [info[self.keyArtist] isKindOfClass:[NSString class]] ? info[self.keyArtist] : nil;
    activity.subtitle = artist ?: @"";
    __weak typeof(self) weakSelf = self;
    activity.primaryAction = ^{ [weakSelf axs_togglePlayPause]; };
    activity.nextAction = ^{ [weakSelf axs_nextTrack]; };
    activity.previousAction = ^{ [weakSelf axs_previousTrack]; };
    activity.seekAction = ^(NSTimeInterval elapsed) { [weakSelf axs_seekToElapsed:elapsed]; };
    UIColor *dominant = [self axs_dominantColorFromImage:artwork];
    NSMutableArray *bars = [NSMutableArray array];
    for (NSInteger i = 0; i < 7; i++) {
        CGFloat t = (CGFloat)i / 6.0;
        UIColor *c = [dominant ?: [UIColor whiteColor] colorWithAlphaComponent:1.0];
        [bars addObject:[self axs_mixColor:c withWhite:t]];
    }
    activity.barColors = bars;
    if (dominant != nil) activity.tintColor = dominant;

    dispatch_async(dispatch_get_main_queue(), ^{
        [self.controller updateActivity:activity];
    });
}

- (void)clear {
    self.lastInfo = nil;
    self.lastPlaying = NO;
    self.cachedSongTitle = nil;
    self.lastArtistSignature = nil;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.controller removeActivityWithIdentifier:@"media"];
    });
}

#pragma mark - 播放控制

// 经 MRMediaRemoteSendCommand 下发命令（AMS 映射：2=播放/暂停, 3=下一首, 4=上一首）。
- (void)axs_sendMRCommand:(int)command {
    if (self.sendCmdFn == NULL) {
        axs_xiaoyu_log(@"sendCommand unavailable");
        return;
    }
    axs_xiaoyu_log(@"sendCommand request: cmd=%d", command);
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            int ok = self.sendCmdFn(command, nil);
            axs_xiaoyu_log(@"sendCommand result: cmd=%d ok=%d", command, ok);
        } @catch (NSException *e) {
            axs_xiaoyu_log(@"sendCommand exception: cmd=%d reason=%@", command, e.reason);
        }
    });
}

- (void)axs_togglePlayPause { [self axs_sendMRCommand:2]; }
// 枚举对齐 MediaRemote 头 MRMediaRemoteCommand：Stop=3, NextTrack=4, PreviousTrack=5。
- (void)axs_nextTrack { [self axs_sendMRCommand:4]; }
- (void)axs_previousTrack { [self axs_sendMRCommand:5]; }

// 从应用代理/应用对象上取 bundleID；私有对象类型在不同 iOS 版本间会变，逐项校验返回类型。
- (NSString *)axs_bundleStringFromProxy:(id)proxy {
    if (proxy == nil) return nil;
    NSArray<NSString *> *selectors = @[@"bundleIdentifier", @"bundleID", @"applicationBundleIdentifier"];
    for (NSString *name in selectors) {
        SEL sel = NSSelectorFromString(name);
        if (![proxy respondsToSelector:sel]) continue;
        id value = ((id (*)(id, SEL))objc_msgSend)(proxy, sel);
        if ([value isKindOfClass:[NSString class]] && [(NSString *)value length] > 0) {
            return (NSString *)value;
        }
    }
    return nil;
}

// MR PID 兜底：LSApplicationWorkspace / SBApplicationController 都可能暴露 PID 查询。
- (NSString *)axs_bundleStringFromPID:(int)pid {
    if (pid <= 0) return nil;
    @try {
        Class wsClass = NSClassFromString(@"LSApplicationWorkspace");
        if (wsClass != Nil) {
            SEL sharedSel = NSSelectorFromString(@"defaultWorkspace");
            if ([wsClass respondsToSelector:sharedSel]) {
                id ws = ((id (*)(id, SEL))objc_msgSend)(wsClass, sharedSel);
                if (ws != nil) {
                    for (NSString *name in @[@"applicationWithPid:", @"applicationForPID:"]) {
                        SEL sel = NSSelectorFromString(name);
                        if (![ws respondsToSelector:sel]) continue;
                        id proxy = ((id (*)(id, SEL, int))objc_msgSend)(ws, sel, pid);
                        NSString *bid = [self axs_bundleStringFromProxy:proxy];
                        if (bid.length > 0) return bid;
                    }
                }
            }
        }
        Class sbClass = NSClassFromString(@"SBApplicationController");
        if (sbClass != Nil) {
            SEL sharedSel = NSSelectorFromString(@"sharedInstance");
            if ([sbClass respondsToSelector:sharedSel]) {
                id ctrl = ((id (*)(id, SEL))objc_msgSend)(sbClass, sharedSel);
                if (ctrl != nil) {
                    for (NSString *name in @[@"applicationWithPID:", @"applicationForPID:", @"applicationWithPid:"]) {
                        SEL sel = NSSelectorFromString(name);
                        if (![ctrl respondsToSelector:sel]) continue;
                        id app = ((id (*)(id, SEL, int))objc_msgSend)(ctrl, sel, pid);
                        NSString *bid = [self axs_bundleStringFromProxy:app];
                        if (bid.length > 0) return bid;
                    }
                }
            }
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"media bundle PID probe exception: %@", e.reason);
    }
    return nil;
}

// 经 SBMediaController 取当前播放 App 的 bundleID；失败时按 MR PID 兜底，供长按拉起音乐 App 用。
- (NSString *)axs_currentMediaBundleID {
    @try {
        Class mc = NSClassFromString(@"SBMediaController");
        if (mc != Nil) {
            SEL sharedSel = NSSelectorFromString(@"sharedInstance");
            if ([mc respondsToSelector:sharedSel]) {
                id ctrl = ((id (*)(id, SEL))objc_msgSend)(mc, sharedSel);
                if (ctrl != nil) {
                    SEL appSel = NSSelectorFromString(@"nowPlayingApplication");
                    if ([ctrl respondsToSelector:appSel]) {
                        id app = ((id (*)(id, SEL))objc_msgSend)(ctrl, appSel);
                        NSString *bid = [self axs_bundleStringFromProxy:app];
                        if (bid.length > 0) {
                            axs_xiaoyu_log(@"media bundle via SBMediaController: %@", bid);
                            return bid;
                        }
                    }
                }
            }
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"media bundle probe exception: %@", e.reason);
    }
    NSString *bid = [self axs_bundleStringFromPID:self.currentPID];
    if (bid.length > 0) axs_xiaoyu_log(@"media bundle via PID %d: %@", self.currentPID, bid);
    return bid;
}

#pragma mark - 样本对齐辅助

// 拖动进度：通过 MediaRemote 设置播放位置（样本 seekToElapsed）。
- (void)axs_seekToElapsed:(NSTimeInterval)elapsed {
    @try {
        Class cls = NSClassFromString(@"MRMediaRemoteAdapter");
        id adapter = [cls performSelector:NSSelectorFromString(@"sharedAudioDeviceAdapter")];
        if (adapter == nil) return;
        id now = [adapter performSelector:NSSelectorFromString(@"nowPlayingInfo")];
        if (now == nil) return;
        id rate = [now objectForKey:@"kMRMediaRemoteNowPlayingInfoPlaybackRate"];
        NSMutableDictionary *info = [now mutableCopy];
        [info setObject:[NSNumber numberWithDouble:0.0] forKey:@"kMRMediaRemoteNowPlayingInfoPlaybackRate"];
        ((void (*)(id, SEL, id))objc_msgSend)(adapter, NSSelectorFromString(@"setNowPlayingInfo:"), info);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            NSMutableDictionary *back = [info mutableCopy];
            [back setObject:rate ?: @(1.0) forKey:@"kMRMediaRemoteNowPlayingInfoPlaybackRate"];
            ((void (*)(id, SEL, id))objc_msgSend)(adapter, NSSelectorFromString(@"setNowPlayingInfo:"), back);
        });
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"seek failed: %@", e.reason);
    }
}

// 封面主色（缩小到 4x4 后取饱和度最高像素，样本主色提取）。
- (UIColor *)axs_dominantColorFromImage:(UIImage *)image {
    if (image == nil) return nil;
    @try {
        CGSize size = CGSizeMake(4.0, 4.0);
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
        UIImage *tiny = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [image drawInRect:CGRectMake(0, 0, size.width, size.height)];
        }];
        CGImageRef cg = tiny.CGImage;
        if (cg == nil) return nil;
        CFDataRef data = CGDataProviderCopyData(CGImageGetDataProvider(cg));
        if (data == nil) return nil;
        const UInt8 *bytes = CFDataGetBytePtr(data);
        NSUInteger len = CFDataGetLength(data);
        UIColor *best = nil;
        CGFloat bestSat = 0.0;
        for (NSUInteger i = 0; i + 3 < len; i += 4) {
            UIColor *c = [UIColor colorWithRed:bytes[i + 2] / 255.0 green:bytes[i + 1] / 255.0 blue:bytes[i] / 255.0 alpha:1.0];
            CGFloat h = 0, s = 0, b = 0, a = 0;
            [c getHue:&h saturation:&s brightness:&b alpha:&a];
            if (s * b > bestSat) { bestSat = s * b; best = c; }
        }
        CFRelease(data);
        return best;
    } @catch (NSException *e) {
        return nil;
    }
}

- (UIColor *)axs_mixColor:(UIColor *)color withWhite:(CGFloat)t {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [color getRed:&r green:&g blue:&b alpha:&a];
    CGFloat w = 0.35 * t;
    return [UIColor colorWithRed:MIN(1.0, r + w) green:MIN(1.0, g + w) blue:MIN(1.0, b + w) alpha:1.0];
}

@end
