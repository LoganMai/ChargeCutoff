include $(THEOS)/makefiles/common.mk

TOOL_NAME := chargecutoffd

chargecutoffd_FILES := main.m CCPowerController.m
chargecutoffd_CFLAGS := -fobjc-arc -I../common
chargecutoffd_FRAMEWORKS := Foundation IOKit CoreFoundation
chargecutoffd_CODESIGN_FLAGS := -Sentitlements.plist
chargecutoffd_INSTALL_PATH := /usr/libexec

include $(THEOS_MAKE_PATH)/tool.mk
