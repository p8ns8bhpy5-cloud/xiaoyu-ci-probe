#pragma once

#import "AxsXiaoyuModule.h"

NS_ASSUME_NONNULL_BEGIN

/// 系统事件聚合模块（对照样本 DSSystemModule / DSExtrasModule / DSVolumeModule / DSTimerModule）。
/// 首版只走通知 / Darwin / 公开 API 与只读探针，不 hook 私有方法；
/// 每个事件到达先落探针日志，能稳定构造活动的上岛显示，私有接口待真机标定后再补 hook。
@interface AxsXiaoyuSystemModule : AxsXiaoyuModule

/// 点击录屏卡：探针枚举停止录屏候选接口并移除本地录屏卡；系统侧停止接口待真机标定。
- (void)axs_stopRecording;

/// 点击截图卡：定位现存系统截图预览窗口并激活其远程视图（编辑器），落诊断日志。
- (void)axs_activateScreenshotPreview;

@end

NS_ASSUME_NONNULL_END
