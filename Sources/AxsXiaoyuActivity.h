#pragma once

#import <UIKit/UIKit.h>

// 紧凑态 / 展开态内容选型（对应样本 contentClassForActivityYeet:expanded:）。
typedef NS_ENUM(NSInteger, AxsXiaoyuActivityKind) {
    AxsXiaoyuActivityKindCompact = 0,
    AxsXiaoyuActivityKindMedia  = 1,
    AxsXiaoyuActivityKindCall   = 2,
    AxsXiaoyuActivityKindInfo   = 3,
    AxsXiaoyuActivityKindFlashlight = 4,
    AxsXiaoyuActivityKindFlashlightBeam = 5,
    AxsXiaoyuActivityKindFlashlightModern = 6,
    AxsXiaoyuActivityKindLive   = 7,
    AxsXiaoyuActivityKindBiometric = 8,
    AxsXiaoyuActivityKindAlert  = 9,
};

NS_ASSUME_NONNULL_BEGIN

// 统一活动卡片数据模型（对应样本 DSActivity）。模块只构造并上交控制器，不直接碰 UI 层级。
@interface AxsXiaoyuActivity : NSObject

// 标识与归属
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, assign) NSInteger priority;
@property (nonatomic, assign) NSTimeInterval duration;
@property (nonatomic, assign) BOOL staysUntilDismissed;
@property (nonatomic, copy) NSArray<NSString *> *owningBundleIdentifiers;
@property (nonatomic, copy) NSString *launchBundleIdentifier;
@property (nonatomic, assign) int launchPID;
@property (nonatomic, copy) NSString *announceKey;

// 外观与文本
@property (nonatomic, assign) AxsXiaoyuActivityKind kind;
@property (nonatomic, strong, nullable) UIImage *icon;
@property (nonatomic, strong, nullable) UIImage *artwork;
@property (nonatomic, strong, nullable) UIColor *tintColor;
@property (nonatomic, strong, nullable) UIColor *textColor;
@property (nonatomic, strong, nullable) NSArray<UIColor *> *barColors;
@property (nonatomic, copy, nullable) NSString *text;
@property (nonatomic, copy, nullable) NSString *shortText;
@property (nonatomic, copy, nullable) NSString *leadingText;
@property (nonatomic, copy, nullable) NSString *title;
@property (nonatomic, copy, nullable) NSString *subtitle;
@property (nonatomic, copy, nullable) NSString *lyric;
@property (nonatomic, copy, nullable) NSString *titleTime;

// 播放态 / 进度
@property (nonatomic, assign) BOOL playing;
@property (nonatomic, assign) BOOL followsMusic;
@property (nonatomic, copy, nullable) NSArray<NSNumber *> *audioLevels;
@property (nonatomic, assign) CGFloat ringProgress;
@property (nonatomic, assign) BOOL pulsesIcon;
@property (nonatomic, assign) BOOL centersGlyph;
@property (nonatomic, assign) NSTimeInterval mediaDuration;
@property (nonatomic, assign) NSTimeInterval mediaElapsed;
@property (nonatomic, assign) NSTimeInterval mediaTimestamp;
@property (nonatomic, assign) CGFloat mediaRate;

// 时钟
@property (nonatomic, strong, nullable) NSDate *clockDate;
@property (nonatomic, assign) BOOL clockCountsDown;
@property (nonatomic, assign) NSTimeInterval clockTotalDuration;

// 电平填充（音量 / 亮度 0..1）与文案（如 "Volume 40%"）；铃声/系统音量区分。
@property (nonatomic, assign) CGFloat level;
@property (nonatomic, copy, nullable) NSString *levelLabel;
@property (nonatomic, assign) BOOL levelIsRinger;

// 截图 / 通话头像 / 实时活动宿主名。
@property (nonatomic, strong, nullable) UIImage *screenshot;
@property (nonatomic, strong, nullable) UIImage *avatar;
@property (nonatomic, copy, nullable) NSString *hostName;

// 展开态按钮：@{title, symbol, action(block)}；弹窗按钮与首选索引。
@property (nonatomic, copy, nullable) NSArray<NSDictionary *> *buttons;
@property (nonatomic, copy, nullable) NSArray<NSString *> *alertButtons;
@property (nonatomic, assign) NSInteger alertPreferredIndex;
@property (nonatomic, copy, nullable) void (^alertChoice)(NSInteger index);

// 手电筒光模式（0 手电 / 1 琥珀 / 2 其他）。
@property (nonatomic, assign) NSInteger lightMode;
@property (nonatomic, copy, nullable) void (^lightModeAction)(NSInteger mode);

// 电池卡（电量 0..1，是否充电；图标按电量自绘内嵌电量电池）
@property (nonatomic, assign) CGFloat batteryPercent;
@property (nonatomic, assign) BOOL batteryCharging;

// 音量条（0..1 填充比例）；静音卡是否处于静音开启态。
@property (nonatomic, assign) BOOL mutedOn;

// 展开态
@property (nonatomic, assign) NSInteger expandedStyle;
@property (nonatomic, assign) BOOL prefersExpanded;
@property (nonatomic, assign) BOOL pinsExpanded;
@property (nonatomic, strong, nullable) UIViewController *hostedViewController;
@property (nonatomic, assign) CGSize hostedContentSize;

// 通话 / 生物
@property (nonatomic, copy, nullable) NSString *callPhase;
@property (nonatomic, assign) BOOL callMuted;
@property (nonatomic, assign) BOOL callCanMute;
@property (nonatomic, assign) NSInteger biometricState;
@property (nonatomic, assign) BOOL biometricTouchID;

// 动作（首版按需赋值，未用到的保持 nil）
@property (nonatomic, copy, nullable) void (^primaryAction)(void);
@property (nonatomic, copy, nullable) void (^nextAction)(void);
@property (nonatomic, copy, nullable) void (^previousAction)(void);
@property (nonatomic, copy, nullable) void (^seekAction)(NSTimeInterval elapsed);
@property (nonatomic, copy, nullable) void (^quickAction)(void);

@end

NS_ASSUME_NONNULL_END
