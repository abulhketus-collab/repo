TARGET = iphone:clang:12.4:10.0
ARCHS = arm64 armv7
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Glint
Glint_FILES = Tweak.xm \
              GlintWindow.m \
              GlintState.m \
              GlintStateManager.m \
              GlintMediaObserver.m \
              GlintPowerObserver.m \
              GlintTorchObserver.m \
              GlintBannerObserver.m \
              GlintTimerModule.m \
              GlintPrefs.m CocxaceLog.m
Glint_FRAMEWORKS = UIKit CoreGraphics QuartzCore AudioToolbox IOKit AVFoundation
Glint_CFLAGS = -Wno-unused-variable -Wno-unused-function -fobjc-arc -fobjc-exceptions -Wno-deprecated-declarations -Wno-arc-performSelector-leaks
Glint_LIBRARIES = substrate
THEOS_PACKAGE_COMPRESSION = gzip
THEOS_PACKAGE_FORMAT = gnu

include $(THEOS_MAKE_PATH)/tweak.mk

BUNDLE_NAME = GlintPreferences
GlintPreferences_FILES = prefs/GlintRootListController.mm
GlintPreferences_INSTALL_PATH = /Library/PreferenceBundles
GlintPreferences_FRAMEWORKS = UIKit AudioToolbox
GlintPreferences_PRIVATE_FRAMEWORKS = Preferences
GlintPreferences_CFLAGS = -fobjc-arc

GlintPreferences_RESOURCE_FILES = prefs/Info.plist prefs/Root.plist

include $(THEOS_MAKE_PATH)/bundle.mk

# Home-screen settings app
APPLICATION_NAME = GlintSettings
GlintSettings_FILES = app/SettingsApp.m app/CocxaceSettingsController.m
GlintSettings_FRAMEWORKS = UIKit AudioToolbox
GlintSettings_CFLAGS = -fobjc-arc -fobjc-exceptions -Wno-deprecated-declarations -Wno-arc-performSelector-leaks
GlintSettings_RESOURCE_FILES = app/Info.plist app/Icon.png app/Icon@2x.png app/Icon@3x.png prefs/Root.plist

include $(THEOS_MAKE_PATH)/application.mk
