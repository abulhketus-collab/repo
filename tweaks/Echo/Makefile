TARGET = iphone:clang:12.4:10.0
ARCHS = arm64 armv7

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Echo
Echo_FILES = Tweak.m CocxaceLog.m
Echo_FRAMEWORKS = UIKit
Echo_CFLAGS = -fobjc-arc -fobjc-exceptions -Wno-deprecated-declarations -Wno-arc-performSelector-leaks

THEOS_PACKAGE_COMPRESSION = gzip
THEOS_PACKAGE_FORMAT = gnu

include $(THEOS_MAKE_PATH)/tweak.mk

# PreferenceLoader bundle
BUNDLE_NAME = Echoprefs
Echoprefs_FILES = prefs/RootListController.m
Echoprefs_INSTALL_PATH = /Library/PreferenceBundles
Echoprefs_FRAMEWORKS = UIKit
Echoprefs_PRIVATE_FRAMEWORKS = Preferences
Echoprefs_CFLAGS = -fobjc-arc

Echoprefs_RESOURCE_FILES = prefs/Info.plist prefs/Root.plist

include $(THEOS_MAKE_PATH)/bundle.mk

# Home-screen settings app
APPLICATION_NAME = EchoSettings
EchoSettings_FILES = app/SettingsApp.m app/CocxaceSettingsController.m
EchoSettings_FRAMEWORKS = UIKit AudioToolbox
EchoSettings_CFLAGS = -fobjc-arc -fobjc-exceptions -Wno-deprecated-declarations -Wno-arc-performSelector-leaks
EchoSettings_RESOURCE_FILES = app/Info.plist app/Icon.png app/Icon@2x.png app/Icon@3x.png prefs/Root.plist

include $(THEOS_MAKE_PATH)/application.mk
