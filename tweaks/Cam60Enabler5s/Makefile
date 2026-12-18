TARGET = iphone:clang:12.4:10.0
ARCHS = arm64 armv7
INSTALL_TARGET_PROCESSES = Camera

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Cam60Enabler5s

Cam60Enabler5s_FILES = Tweak.m CocxaceLog.m
Cam60Enabler5s_FRAMEWORKS = UIKit AVFoundation CoreMedia CoreVideo Foundation
Cam60Enabler5s_PRIVATE_FRAMEWORKS = CameraUI
Cam60Enabler5s_CFLAGS = -Wno-unused-function -Wno-unused-variable -fobjc-arc -fobjc-exceptions -O2 -Wno-deprecated-declarations -Wno-arc-performSelector-leaks

THEOS_PACKAGE_COMPRESSION = gzip
THEOS_PACKAGE_FORMAT = gnu

include $(THEOS_MAKE_PATH)/tweak.mk

# PreferenceLoader bundle
BUNDLE_NAME = Cam60Prefs
Cam60Prefs_FILES = prefs/RootListController.m
Cam60Prefs_INSTALL_PATH = /Library/PreferenceBundles
Cam60Prefs_FRAMEWORKS = UIKit
Cam60Prefs_PRIVATE_FRAMEWORKS = Preferences
Cam60Prefs_CFLAGS = -fobjc-arc

Cam60Prefs_RESOURCE_FILES = prefs/Info.plist prefs/Root.plist

include $(THEOS_MAKE_PATH)/bundle.mk

# Camera app (AVCaptureSession, 60 FPS format when available)
APPLICATION_NAME = Cam60Camera
Cam60Camera_FILES = app/CameraApp.m CocxaceLog.m
Cam60Camera_FRAMEWORKS = UIKit AVFoundation Photos CoreMedia
Cam60Camera_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-arc-performSelector-leaks
Cam60Camera_RESOURCE_FILES = app/Info.plist app/Icon.png app/Icon@2x.png app/Icon@3x.png

include $(THEOS_MAKE_PATH)/application.mk
