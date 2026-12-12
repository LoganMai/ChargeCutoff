include $(THEOS)/makefiles/common.mk

TWEAK_NAME := LoganPreSB

LoganPreSB_FILES := Tweak.x LPClipboardOverlayWindow.m LPPasteboardStoreBridge.m
LoganPreSB_CFLAGS := -fobjc-arc -Wno-nullability-completeness -I../common
LoganPreSB_FRAMEWORKS := UIKit Foundation QuartzCore

include $(THEOS_MAKE_PATH)/tweak.mk
