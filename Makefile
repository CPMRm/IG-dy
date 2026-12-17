TARGET := iphone:clang:latest:15.0
ARCHS = arm64

include $(THEOS)/makefiles/common.mk

# 與原框架一致：純 dylib，不連結 Substrate，install name 為 @executable_path/RMTweak.dylib
LIBRARY_NAME = RMTweak
RMTweak_FILES = RMTweak.m RMHooks.m RMDownload.m
RMTweak_CFLAGS = -fobjc-arc
RMTweak_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore AVFoundation
RMTweak_LDFLAGS = -Wl,-install_name,@executable_path/RMTweak.dylib

include $(THEOS_MAKE_PATH)/library.mk
