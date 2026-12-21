#pragma once

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 强制落盘日志（生命周期 / hook 安装 / 异常）。高频事件按需另开调试开关。
void axs_xiaoyu_log(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);

/// 日志文件路径（rootless 移动用户偏好目录下）。
NSString *axs_xiaoyu_logPath(void);

#ifdef __cplusplus
}
#endif
