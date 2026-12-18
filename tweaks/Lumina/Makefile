TARGET = iphone:clang:12.4:10.0
ARCHS = arm64 armv7

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Lumina
Lumina_FILES = Tweak.m CocxaceLog.m LuminaPrefs.m
Lumina_FRAMEWORKS = UIKit CoreGraphics QuartzCore
Lumina_CFLAGS = -fobjc-arc -fobjc-exceptions -Wno-deprecated-declarations -Wno-arc-performSelector-leaks

THEOS_PACKAGE_COMPRESSION = gzip
THEOS_PACKAGE_FORMAT = gnu

include $(THEOS_MAKE_PATH)/tweak.mk

# PreferenceLoader bundle
BUNDLE_NAME = Luminaprefs
Luminaprefs_FILES = prefs/RootListController.m
Luminaprefs_INSTALL_PATH = /Library/PreferenceBundles
Luminaprefs_FRAMEWORKS = UIKit
Luminaprefs_PRIVATE_FRAMEWORKS = Preferences
Luminaprefs_CFLAGS = -fobjc-arc

Luminaprefs_RESOURCE_FILES = prefs/Info.plist prefs/Root.plist

include $(THEOS_MAKE_PATH)/bundle.mk

# Home-screen settings app
APPLICATION_NAME = LuminaSettings
LuminaSettings_FILES = app/SettingsApp.m app/CocxaceSettingsController.m
LuminaSettings_FRAMEWORKS = UIKit AudioToolbox
LuminaSettings_CFLAGS = -fobjc-arc -fobjc-exceptions -Wno-deprecated-declarations -Wno-arc-performSelector-leaks
LuminaSettings_RESOURCE_FILES = app/Info.plist app/Icon.png app/Icon@2x.png app/Icon@3x.png prefs/Root.plist

include $(THEOS_MAKE_PATH)/application.mk
