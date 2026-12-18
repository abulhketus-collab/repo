TARGET = iphone:clang:12.4:10.0
ARCHS = arm64 armv7

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = Weather95
Weather95_FILES = main.m
Weather95_FRAMEWORKS = UIKit Foundation
Weather95_CFLAGS = -fobjc-arc -fobjc-exceptions -O2 -Wno-deprecated-declarations -Wno-unused-variable
Weather95_RESOURCE_FILES = Info.plist Icon.png Icon@2x.png Icon@3x.png

include $(THEOS_MAKE_PATH)/application.mk
