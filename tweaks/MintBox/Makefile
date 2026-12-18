TARGET = iphone:clang:12.4:10.0
ARCHS = arm64 armv7

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = MintBoxHelper
MintBoxHelper_FILES = Tweak.m CocxaceLog.m
MintBoxHelper_FRAMEWORKS = Foundation UIKit
MintBoxHelper_CFLAGS = -fobjc-arc -fobjc-exceptions -O2 -Wno-deprecated-declarations

THEOS_PACKAGE_COMPRESSION = gzip
THEOS_PACKAGE_FORMAT = gnu

include $(THEOS_MAKE_PATH)/tweak.mk

# PreferenceLoader bundle
BUNDLE_NAME = MintBoxPrefs
MintBoxPrefs_FILES = prefs/RootListController.m
MintBoxPrefs_INSTALL_PATH = /Library/PreferenceBundles
MintBoxPrefs_FRAMEWORKS = UIKit
MintBoxPrefs_PRIVATE_FRAMEWORKS = Preferences
MintBoxPrefs_CFLAGS = -fobjc-arc
MintBoxPrefs_RESOURCE_FILES = prefs/Info.plist prefs/Root.plist

include $(THEOS_MAKE_PATH)/bundle.mk

# Standalone 90s Green Retro IPA Store App (/Applications/MintBox.app)
APPLICATION_NAME = MintBox
MintBox_FILES = app/MintBoxApp.m app/MintBoxCatalog.m app/MintBoxInstaller.m app/MintBoxArt.m CocxaceLog.m
MintBox_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore MobileCoreServices
MintBox_CFLAGS = -fobjc-arc -fobjc-exceptions -O2 -Wno-deprecated-declarations -Wno-arc-performSelector-leaks
MintBox_CODESIGN_FLAGS = -S$(CURDIR)/app/entitlements.plist
MintBox_RESOURCE_FILES = app/Info.plist app/Icon.png app/Icon@2x.png app/Icon@3x.png app/catalog.json \
                         app/art_discord.png app/art_legacytg.png app/art_chatgpt_retro.png \
                         app/art_chatgpt_legacy.png app/art_legacygram.png app/art_pojav.png \
                         app/art_delta.png app/art_ppsspp.png app/art_inds.png \
                         app/art_retroarch.png app/art_ish.png app/art_itorrent.png \
                         app/art_utm.png app/art_unc0ver.png

include $(THEOS_MAKE_PATH)/application.mk
