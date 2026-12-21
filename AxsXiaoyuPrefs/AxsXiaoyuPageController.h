#pragma once

#import <Preferences/PSListController.h>

/// 设置页基类（对应样本 DSPageController）：按 xyPlist 加载面板 plist，负责彩色图标、
/// 位掩码开关（xyBit）与按钮动作分发。
@interface AxsXiaoyuPageController : PSListController
@end
