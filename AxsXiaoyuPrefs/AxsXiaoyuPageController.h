#pragma once

#import <Preferences/PSListController.h>

/// 设置页基类（对应样本 DSPageController）：按 xyPlist 加载面板 plist，负责彩色图标、
/// 位掩码开关（xyBit）与按钮动作分发。
@interface AxsXiaoyuPageController : PSListController
// 共享工具：彩色 SF Symbol 图标、偏好读写（供其它面板控制器使用）。
+ (UIImage *)axs_iconWithSymbol:(NSString *)symbol colorHex:(NSString *)hex;
+ (id)axs_readInt:(NSString *)key defaultValue:(NSInteger)def;
+ (void)axs_writeInt:(NSString *)key value:(NSInteger)value;
+ (void)axs_writeDouble:(NSString *)key value:(double)value;

@end
