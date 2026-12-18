TARGET = iphone:clang:12.4:10.0
ARCHS = arm64 armv7

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Volt
Volt_FILES = Tweak.m CocxaceLog.m VoltPrefs.m
Volt_FRAMEWORKS = UIKit CoreGraphics
Volt_CFLAGS = -fobjc-arc -fobjc-exceptions -Wno-deprecated-declarations -Wno-arc-performSelector-leaks

THEOS_PACKAGE_COMPRESSION = gzip
THEOS_PACKAGE_FORMAT = gnu

include $(THEOS_MAKE_PATH)/tweak.mk

# PreferenceLoader bundle
BUNDLE_NAME = Voltprefs
Voltprefs_FILES = prefs/RootListController.m
Voltprefs_INSTALL_PATH = /Library/PreferenceBundles
Voltprefs_FRAMEWORKS = UIKit
Voltprefs_PRIVATE_FRAMEWORKS = Preferences
Voltprefs_CFLAGS = -fobjc-arc

Voltprefs_RESOURCE_FILES = prefs/Info.plist prefs/Root.plist

include $(THEOS_MAKE_PATH)/bundle.mk

# Home-screen settings app
APPLICATION_NAME = VoltSettings
VoltSettings_FILES = app/SettingsApp.m app/CocxaceSettingsController.m
VoltSettings_FRAMEWORKS = UIKit AudioToolbox
VoltSettings_CFLAGS = -fobjc-arc -fobjc-exceptions -Wno-deprecated-declarations -Wno-arc-performSelector-leaks
VoltSettings_RESOURCE_FILES = app/Info.plist app/Icon.png app/Icon@2x.png app/Icon@3x.png prefs/Root.plist

include $(THEOS_MAKE_PATH)/application.mk
