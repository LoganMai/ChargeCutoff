include $(THEOS)/makefiles/common.mk

BUNDLE_NAME := ChargeCutoffPrefs

ChargeCutoffPrefs_FILES := CCRootListController.mm
ChargeCutoffPrefs_FRAMEWORKS := UIKit Foundation
ChargeCutoffPrefs_PRIVATE_FRAMEWORKS := Preferences
ChargeCutoffPrefs_INSTALL_PATH := /Library/PreferenceBundles
ChargeCutoffPrefs_CFLAGS := -fobjc-arc -I../common
ChargeCutoffPrefs_CCFLAGS := -std=c++17 -fobjc-arc -I../common

include $(THEOS_MAKE_PATH)/bundle.mk

after-stage::
	$(ECHO_NOTHING)mkdir -p "$(THEOS_STAGING_DIR)$(THEOS_PACKAGE_INSTALL_PREFIX)/Library/PreferenceLoader/Preferences"$(ECHO_END)
	$(ECHO_NOTHING)cp entry.plist "$(THEOS_STAGING_DIR)$(THEOS_PACKAGE_INSTALL_PREFIX)/Library/PreferenceLoader/Preferences/ChargeCutoffPrefs.plist"$(ECHO_END)
