#pragma once

#import "AxsXiaoyuModule.h"

NS_ASSUME_NONNULL_BEGIN

/// 音乐 NowPlaying 模块：MediaRemote C API + 三条 NowPlaying 通知，构造音乐活动上交控制器。
@interface AxsXiaoyuMediaModule : AxsXiaoyuModule

/// 播放控制：暂停/播放、下一首、上一首（经 MRMediaRemoteSendCommand 下发）。
- (void)axs_togglePlayPause;
- (void)axs_nextTrack;
- (void)axs_previousTrack;

@end

NS_ASSUME_NONNULL_END
