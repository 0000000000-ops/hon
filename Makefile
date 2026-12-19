TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = XHSKit
XHSKit_FILES = Entry.m $(filter-out Sources/XCAExecutionDisabled.m,$(wildcard Sources/*.m Sources/*.mm Sources/*.c))
XHSKit_CFLAGS = -fobjc-arc
XHSKit_FRAMEWORKS = UIKit Foundation

include $(THEOS_MAKE_PATH)/tweak.mk