ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:14.0
INSTALL_TARGET_PROCESSES = cf

# 当成普通 dylib 编：产物 .theos/obj/arm64/CFMHack.dylib
LIBRARY_NAME = CFMHack
CFMHack_FILES = main.mm
CFMHack_FRAMEWORKS = Foundation UIKit QuartzCore CoreGraphics
CFMHack_CFLAGS = -fobjc-arc -O2
CFMHack_LDFLAGS = -undefined dynamic_lookup

# 想切"侦察/功能"两种模式：
#   make package                      -> RECON=1（侦察）
#   make package RECON=0              -> 功能版
ifeq ($(RECON),0)
CFMHack_CFLAGS += -DRECON=0
else
CFMHack_CFLAGS += -DRECON=1
endif

include $(THEOS)/makefiles/common.mk
include $(THEOS_MAKE_PATH)/library.mk
