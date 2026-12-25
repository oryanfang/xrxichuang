# ---- 构建环境（roothide, iOS 17）----
# 环境变量里的 ~/theos 没有 roothide 支持，这里强制指向 ~/theos-roothide
export THEOS := $(HOME)/theos-roothide
export THEOS_PACKAGE_SCHEME = roothide
export TARGET := iphone:clang:16.5:16.0
export ARCHS = arm64 arm64e
# 装机用的手机地址写在 local.mk（不进仓库），例如：THEOS_DEVICE_IP = iphone.local
-include local.mk
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk
# 调试版也开优化，和正式版编得一样；Theos 默认 -O0 会让对象多活一会儿，把提前释放的问题盖住
DEBUG.CFLAGS = -DDEBUG -Os
DEBUG.SWIFTFLAGS = -DDEBUG -O -incremental
DEBUG.LDFLAGS = -Os

TWEAK_NAME = xrxichuang
xrxichuang_FILES = $(filter-out Tweak/Probe%,$(wildcard Tweak/*.x Tweak/*.m)) Tweak/XRXWeatherKit.swift $(wildcard Shared/*.m) $(wildcard Effects/*.m)
xrxichuang_CFLAGS = -fobjc-arc -ITweak -IShared -IEffects
xrxichuang_FRAMEWORKS = UIKit QuartzCore CoreLocation WeatherKit CoreMotion Metal MetalPerformanceShaders
ifneq ($(FINALPACKAGE),1)
xrxichuang_CFLAGS += -DXRX_DEBUG=1
endif
-include probes.mk

include $(THEOS_MAKE_PATH)/tweak.mk

# 西窗 App（地点、开关、预览）
SUBPROJECTS += App
include $(THEOS_MAKE_PATH)/aggregate.mk

# Mac 上跑 Shared 的单元测试
test:
	@sh tests/run.sh
