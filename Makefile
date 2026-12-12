export TARGET := iphone:clang:latest:14.0
export ARCHS := arm64 arm64e

# Build Rootless (Dopamine / palera1n rootless, iOS 15-16+):
#   make package THEOS_PACKAGE_SCHEME=rootless
# Build Rootful (unc0ver / Taurine / checkra1n / palera1n rootful, iOS 12-16):
#   make package

include $(THEOS)/makefiles/common.mk

SUBPROJECTS += daemon tweak prefs

include $(THEOS_MAKE_PATH)/aggregate.mk

after-stage::
	$(ECHO_NOTHING)mkdir -p "$(THEOS_STAGING_DIR)$(THEOS_PACKAGE_INSTALL_PREFIX)/Library/LaunchDaemons"$(ECHO_END)
	$(ECHO_NOTHING)sed 's|@PREFIX@|$(THEOS_PACKAGE_INSTALL_PREFIX)|g' \
		layout/Library/LaunchDaemons/com.local.chargecutoffd.plist \
		> "$(THEOS_STAGING_DIR)$(THEOS_PACKAGE_INSTALL_PREFIX)/Library/LaunchDaemons/com.local.chargecutoffd.plist"$(ECHO_END)
	$(ECHO_NOTHING)chmod 0644 "$(THEOS_STAGING_DIR)$(THEOS_PACKAGE_INSTALL_PREFIX)/Library/LaunchDaemons/com.local.chargecutoffd.plist"$(ECHO_END)
	$(ECHO_NOTHING)chmod 0755 "$(THEOS_STAGING_DIR)/DEBIAN/postinst" "$(THEOS_STAGING_DIR)/DEBIAN/prerm"$(ECHO_END)
