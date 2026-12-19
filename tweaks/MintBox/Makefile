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

# Setuid-root native IPA installer helper (/Applications/MintBox.app/MintBoxInst)
TOOL_NAME = MintBoxInst
MintBoxInst_FILES = inst/MintBoxInst.m
MintBoxInst_INSTALL_PATH = /Applications/MintBox.app
MintBoxInst_FRAMEWORKS = Foundation MobileCoreServices
MintBoxInst_LIBRARIES = z
MintBoxInst_CFLAGS = -fobjc-arc -fobjc-exceptions -O2 -Wno-deprecated-declarations
MintBoxInst_CODESIGN_FLAGS = -S$(CURDIR)/app/entitlements.plist

include $(THEOS_MAKE_PATH)/tool.mk

# Standalone White-Green 90s IPA Store App (/Applications/MintBox.app)
APPLICATION_NAME = MintBox
MintBox_FILES = app/MintBoxApp.m app/MintBoxCatalog.m app/MintBoxInstaller.m app/MintBoxArt.m app/MintBoxTLS.m CocxaceLog.m
MintBox_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore MobileCoreServices
MintBox_LIBRARIES = z
MintBox_CFLAGS = -fobjc-arc -fobjc-exceptions -O2 -Wno-deprecated-declarations -Wno-arc-performSelector-leaks
MintBox_CODESIGN_FLAGS = -S$(CURDIR)/app/entitlements.plist
MintBox_RESOURCE_FILES = app/Info.plist app/Icon.png app/Icon@2x.png app/Icon@3x.png app/catalog.json \
                         app/art_tiktokmod95.png \
                         app/art_tube95.png \
                         app/art_deepseek95.png \
                         app/art_gemini95.png \
                         app/art_chatgpt95.png \
                         app/art_claude95.png \
                         app/art_chrome95.png \
                         app/art_google95.png \
                         app/art_perplexity95.png \
                         app/art_translate95.png \
                         app/art_maps95.png \
                         app/art_vk95.png \
                         app/art_tgweb95.png \
                         app/art_calc95.png \
                         app/art_aipocket.png \
                         app/art_weather95.png \
                         app/art_wiki95.png \
                         app/art_radio95.png \
                         app/art_flappy95.png \
                         app/art_tetrix95.png \
                         app/art_game2048.png \
                         app/art_snake97.png \
                         app/art_mines95.png \
                         app/art_arkanoid95.png \
                         app/art_raydoom95.png \
                         app/art_space95.png \
                         app/art_pong95.png \
                         app/art_paint95.png \
                         app/art_files95.png \
                         app/art_discord.png \
                         app/art_legacytg.png \
                         app/art_legacygram.png \
                         app/art_onegram.png \
                         app/art_reflectogram.png \
                         app/art_chatgpt_retro.png \
                         app/art_chatgpt_legacy.png \
                         app/art_exteria.png \
                         app/art_bagxml.png \
                         app/art_inds.png \
                         app/art_itorrent.png \
                         app/art_meridian.png \
                         app/art_pojav.png \
                         app/art_delta.png \
                         app/art_ppsspp.png \
                         app/art_retroarch.png \
                         app/art_ish.png \
                         app/art_utm.png

include $(THEOS_MAKE_PATH)/application.mk
