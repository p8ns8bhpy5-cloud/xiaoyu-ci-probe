include ../AxsXiaoyuBuild.mk
include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = AxsXiaoyuPrefs
AxsXiaoyuPrefs_FILES = $(wildcard *.m)
AxsXiaoyuPrefs_CFLAGS = -fobjc-arc -I../Sources -I. -Wno-arc-performSelector-leaks -Wno-objc-missing-super-calls -Wno-deprecated-declarations
AxsXiaoyuPrefs_FRAMEWORKS = UIKit Foundation CoreFoundation CoreGraphics
AxsXiaoyuPrefs_PRIVATE_FRAMEWORKS = Preferences
AxsXiaoyuPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
