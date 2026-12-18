TARGET = iphone:clang:12.4:10.0
ARCHS = arm64 armv7

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ActionButton12
ActionButton12_FILES = Tweak.xm AB12Manager.m AB12HUDView.m AB12Prefs.m CocxaceLog.m
ActionButton12_FRAMEWORKS = UIKit CoreGraphics QuartzCore AudioToolbox AVFoundation
ActionButton12_CFLAGS = -fobjc-arc -fobjc-exceptions -Wno-deprecated-declarations -Wno-arc-performSelector-leaks
ActionButton12_LIBRARIES = substrate

THEOS_PACKAGE_COMPRESSION = gzip
THEOS_PACKAGE_FORMAT = gnu

include $(THEOS_MAKE_PATH)/tweak.mk

# PreferenceLoader bundle
BUNDLE_NAME = ActionButton12Prefs
ActionButton12Prefs_FILES = prefs/AB12RootListController.mm
ActionButton12Prefs_INSTALL_PATH = /Library/PreferenceBundles
ActionButton12Prefs_FRAMEWORKS = UIKit
ActionButton12Prefs_PRIVATE_FRAMEWORKS = Preferences
ActionButton12Prefs_CFLAGS = -fobjc-arc

ActionButton12Prefs_RESOURCE_FILES = prefs/Info.plist prefs/Root.plist $(wildcard prefs/Resources/*.png)

include $(THEOS_MAKE_PATH)/bundle.mk

# Home-screen settings app
APPLICATION_NAME = ActionButton12Settings
ActionButton12Settings_FILES = app/SettingsApp.m app/CocxaceSettingsController.m
ActionButton12Settings_FRAMEWORKS = UIKit AudioToolbox
ActionButton12Settings_CFLAGS = -fobjc-arc -fobjc-exceptions -Wno-deprecated-declarations -Wno-arc-performSelector-leaks
ActionButton12Settings_RESOURCE_FILES = app/Info.plist app/Icon.png app/Icon@2x.png app/Icon@3x.png prefs/Root.plist

include $(THEOS_MAKE_PATH)/application.mk
