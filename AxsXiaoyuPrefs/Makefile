include ../AxsXiaoyuBuild.mk
include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = AxsXiaoyuPrefs
AxsXiaoyuPrefs_FILES = $(wildcard *.m)
AxsXiaoyuPrefs_CFLAGS = -fobjc-arc -I../Sources
AxsXiaoyuPrefs_FRAMEWORKS = UIKit Foundation CoreFoundation
AxsXiaoyuPrefs_PRIVATE_FRAMEWORKS = Preferences
AxsXiaoyuPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
