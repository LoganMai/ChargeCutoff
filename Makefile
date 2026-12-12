export TARGET ?= iphone:clang:16.5:14.0
export ARCHS := arm64 arm64e
export THEOS_PACKAGE_SCHEME := rootless

# Build Rootless (Dopamine / palera1n rootless):
#   make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless

include $(THEOS)/makefiles/common.mk

SUBPROJECTS += daemon tweak helper prefs

include $(THEOS_MAKE_PATH)/aggregate.mk

after-stage::
	$(ECHO_NOTHING)mkdir -p "$(THEOS_STAGING_DIR)/Library/LaunchDaemons"$(ECHO_END)
	$(ECHO_NOTHING)sed 's|@PREFIX@|$(THEOS_PACKAGE_INSTALL_PREFIX)|g' \
		layout/Library/LaunchDaemons/com.loganmai.loganpred.plist \
		> "$(THEOS_STAGING_DIR)/Library/LaunchDaemons/com.loganmai.loganpred.plist"$(ECHO_END)
	$(ECHO_NOTHING)chmod 0644 "$(THEOS_STAGING_DIR)/Library/LaunchDaemons/com.loganmai.loganpred.plist"$(ECHO_END)
