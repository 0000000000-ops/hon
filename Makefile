ARCHS = arm64
TARGET = iphone:clang:16.5:12.0

include $(THEOS)/makefiles/common.mk

LIBRARY_NAME = XHSKit
XHSKit_FILES = Sources/XCAStore.m Sources/XCADurableInboxV33.m Sources/XCAClassificationV11.m Sources/XCACandidateQueue.m Sources/XCANavigation.m Sources/XCANoteResolver.m Sources/XCANativeCapture.m Sources/XCARouteCapture.m Sources/XCADependencyProbe.m Sources/XCACardCalibration.m Sources/XCASingleVerification.m Sources/XCAFreshFollowStateV33.m Sources/XCANativeTestQueueV33.m Sources/XCAArrivalIdentityV20.m Sources/XCASystemNotificationV21.m Sources/XCANetworkObservationV33.m Sources/XCAWorkflowV11.m Sources/XCAProbe.m Sources/XCAPayloadV9.m Sources/XCARuntime.m Sources/XCAUI.m Entry.m
XHSKit_FILES += Sources/XKCommon.m Sources/XKStore.m Sources/XKSender.m Sources/XKProbe.m Sources/XKSheet.m Sources/XKQuickSheet.m Sources/XKHub.m Sources/XKBlock.m Sources/XKBlockSheet.m Sources/XKHook.m
XHSKit_CFLAGS = -fobjc-arc -fblocks -Os -g0 -fvisibility=hidden -fstack-protector-strong \
    -Wno-deprecated-declarations -Wno-nullability-completeness -Wno-unguarded-availability-new
XHSKit_FRAMEWORKS = UIKit Foundation CoreFoundation QuartzCore UserNotifications AVFoundation MediaPlayer
XHSKit_FILES += Sources/XCANativeChatPreparationV36.m Sources/XCAExecutionLedgerV36.m Sources/XCAProductionMentionsV36.m
XHSKit_FILES += Sources/XCAActionSchedulerV41.m
XHSKit_FILES += Sources/XCAReaderGuardV47.m
XHSKit_FILES += Sources/XCAFullAuditV47.m
XHSKit_FILES += Sources/XCATimingSettingsV48.m
XHSKit_FILES += Sources/XKProspect.m
XHSKit_LIBRARIES = sqlite3
XHSKit_INSTALL_PATH = /usr/local/lib
XHSKit_CODESIGN_FLAGS = -S
XHSKit_LDFLAGS += -Wl,-dead_strip -Wl,-x

include $(THEOS_MAKE_PATH)/library.mk
