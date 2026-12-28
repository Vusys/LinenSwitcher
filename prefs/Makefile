TARGET = iphone:6.1:6.0
ARCHS = armv7

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = LinenSwitcherPrefs

LinenSwitcherPrefs_FILES = LSPrefsController.m
LinenSwitcherPrefs_CFLAGS = -fobjc-arc
LinenSwitcherPrefs_FRAMEWORKS = UIKit
LinenSwitcherPrefs_PRIVATE_FRAMEWORKS = Preferences
LinenSwitcherPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
