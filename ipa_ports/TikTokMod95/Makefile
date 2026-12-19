TARGET = iphone:clang:12.4:10.0
ARCHS = arm64 armv7

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = TikTokMod95
TikTokMod95_FILES = main.m
TikTokMod95_FRAMEWORKS = UIKit Foundation AVFoundation CoreMedia QuartzCore WebKit
TikTokMod95_CFLAGS = -fobjc-arc -fobjc-exceptions -O2 -Wno-deprecated-declarations -Wno-unused-variable
TikTokMod95_RESOURCE_FILES = Info.plist Icon.png Icon@2x.png Icon@3x.png

include $(THEOS_MAKE_PATH)/application.mk
