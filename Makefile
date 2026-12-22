DEBUG = 0
FINALPACKAGE = 1

ARCHS = arm64 arm64e

# Share the SDK and deployment targets with the PreferenceBundle.
include AxsXiaoyuBuild.mk
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AxsXiaoyu
AxsXiaoyu_FILES = $(wildcard Hooks/*.xm Sources/*.m)
AxsXiaoyu_CFLAGS = -fno-modules -fobjc-arc -I./Headers -I./Sources -Wno-arc-performSelector-leaks -Wno-unused-variable -Wno-unused-function -Wno-unused-parameter -Wno-deprecated-declarations
AxsXiaoyu_FRAMEWORKS = UIKit Foundation CoreFoundation QuartzCore CoreGraphics AVFoundation CallKit
# Logos internal generator：%hook 走 method_setImplementation 纯 runtime 替换，不生成 MSHookMessageEx。
AxsXiaoyu_LOGOS_DEFAULT_GENERATOR = internal
# NathanLR + ElleKit 进程内只有 libellekit，没有 CydiaSubstrate.framework：
# 纯 runtime，不链 substrate；-undefined dynamic_lookup 让私有系统符号运行时解析。
AxsXiaoyu_LDFLAGS = -undefined dynamic_lookup

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += AxsXiaoyuPrefs
include $(THEOS_MAKE_PATH)/aggregate.mk
