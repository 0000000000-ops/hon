TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = XHSKit
XHSKit_FILES = Entry.m $(filter-out Sources/XCAExecutionDisabled.m,$(wildcard Sources/*.m Sources/*.mm Sources/*.c))
XHSKit_CFLAGS = -fobjc-arc -fblocks -Wno-deprecated-declarations \
    -Wno-nullability-completeness -Wno-unguarded-availability-new \
    -Wno-incomplete-implementation -Wno-unused-variable -Wno-unused-but-set-variable
XHSKit_FRAMEWORKS = UIKit Foundation CoreFoundation QuartzCore UserNotifications AVFoundation MediaPlayer
XHSKit_LIBRARIES = sqlite3

include $(THEOS_MAKE_PATH)/tweak.mk