TARGET = iphone:clang:12.4:10.0
ARCHS = arm64 armv7

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Aura
Aura_FILES = Tweak.m CocxaceLog.m AuraHUDView.m AuraPrefs.m
Aura_FRAMEWORKS = UIKit CoreGraphics QuartzCore AudioToolbox AVFoundation
Aura_CFLAGS = -fobjc-arc -fobjc-exceptions -Wno-deprecated-declarations -Wno-arc-performSelector-leaks

THEOS_PACKAGE_COMPRESSION = gzip
THEOS_PACKAGE_FORMAT = gnu

include $(THEOS_MAKE_PATH)/tweak.mk

# PreferenceLoader bundle
BUNDLE_NAME = Auraprefs
Auraprefs_FILES = prefs/RootListController.m
Auraprefs_INSTALL_PATH = /Library/PreferenceBundles
Auraprefs_FRAMEWORKS = UIKit
Auraprefs_PRIVATE_FRAMEWORKS = Preferences
Auraprefs_CFLAGS = -fobjc-arc

Auraprefs_RESOURCE_FILES = prefs/Info.plist prefs/Root.plist

include $(THEOS_MAKE_PATH)/bundle.mk

# Home-screen settings app
APPLICATION_NAME = AuraSettings
AuraSettings_FILES = app/SettingsApp.m app/CocxaceSettingsController.m
AuraSettings_FRAMEWORKS = UIKit AudioToolbox
AuraSettings_CFLAGS = -fobjc-arc -fobjc-exceptions -Wno-deprecated-declarations -Wno-arc-performSelector-leaks
AuraSettings_RESOURCE_FILES = app/Info.plist app/Icon.png app/Icon@2x.png app/Icon@3x.png prefs/Root.plist

include $(THEOS_MAKE_PATH)/application.mk
