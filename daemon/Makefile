include $(THEOS)/makefiles/common.mk

TOOL_NAME := loganpred

loganpred_FILES := main.m LPPowerController.m
loganpred_CFLAGS := -fobjc-arc -I../common
loganpred_FRAMEWORKS := Foundation IOKit CoreFoundation
loganpred_CODESIGN_FLAGS := -Sentitlements.plist
loganpred_INSTALL_PATH := /usr/libexec

include $(THEOS_MAKE_PATH)/tool.mk
