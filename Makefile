TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e

# 装完之后重启这些进程（这里是目标 App 自己，通常写 SpringBoard 或具体包名）
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ZeroHook

ZeroHook_FILES = Tweak.x
ZeroHook_CFLAGS = -fobjc-arc

include $(THEOS)/makefiles/tweak.mk
