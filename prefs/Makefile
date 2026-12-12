include $(THEOS)/makefiles/common.mk

BUNDLE_NAME := LoganPrePrefs

LoganPrePrefs_FILES := LPBaseListController.m LPRootListController.m LPBatteryListController.m LPClipboardListController.m LPClipboardHistoryController.m LPPasteboardStoreBridge.m
LoganPrePrefs_FRAMEWORKS := UIKit Foundation QuartzCore
LoganPrePrefs_PRIVATE_FRAMEWORKS := Preferences
LoganPrePrefs_INSTALL_PATH := /Library/PreferenceBundles
LoganPrePrefs_CFLAGS := -fobjc-arc -Wno-nullability-completeness -I../common

include $(THEOS_MAKE_PATH)/bundle.mk
