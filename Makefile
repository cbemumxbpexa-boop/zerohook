TARGET := iphone:clang:latest:15.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME := rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = RegionBypass

RegionBypass_FILES = Tweak.x
RegionBypass_CFLAGS = -fobjc-arc
RegionBypass_FRAMEWORKS = Foundation

include $(THEOS_MAKE_PATH)/tweak.mk
