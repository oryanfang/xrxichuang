# 西窗 App：地点、开关、预览
include $(THEOS)/makefiles/common.mk
# 调试版也开优化，和正式版编得一样；Theos 默认 -O0 会让对象多活一会儿，把提前释放的问题盖住
DEBUG.CFLAGS = -DDEBUG -Os
DEBUG.SWIFTFLAGS = -DDEBUG -O -incremental
DEBUG.LDFLAGS = -Os

APPLICATION_NAME = XiChuang
XiChuang_FILES = main.m XRXHomeController.m XRXHomeWords.m XRXOutside.m XRXWallLight.m XRXPaper.m XRXPaneWindow.m XRXShutter.m XRXBestSlider.m XRXAbout.m XRXCities.m XRXLocator.m XRXCityController.m XRXSettingsController.m XRXPreviewController.m XRXPreviewPanel.m ../Shared/XRXWeatherState.m ../Shared/XRXAfterRain.m ../Shared/XRXNow.m ../Shared/XRXLang.m ../Shared/XRXFlash.m ../Shared/XRXPrefs.m ../Shared/XRXChristmas.m ../Shared/XRXSavedLocations.m ../Shared/XRXCondition.m ../Shared/XRXStorm.m ../Shared/XRXShadowMath.m ../Shared/XRXSunMoon.m ../Effects/XRXIconLightCore.m \
	../Effects/XRXRainCore.m ../Effects/XRXSnowCore.m ../Effects/XRXFogCore.m ../Effects/XRXDropCore.m ../Effects/XRXDropRender.m ../Effects/XRXDropSim.m ../Tweak/XRXDebug.m
XiChuang_FRAMEWORKS = UIKit CoreLocation QuartzCore CoreText Metal MetalPerformanceShaders
XiChuang_CFLAGS = -fobjc-arc -I../Shared -I../Effects -I../Tweak
# 调试版：「指定时间」的时区跟着 SpringBoard 那边的假地点走
ifneq ($(FINALPACKAGE),1)
XiChuang_CFLAGS += -DXRX_DEBUG=1
endif
XiChuang_CODESIGN_FLAGS = -Sentitlements.plist

include $(THEOS_MAKE_PATH)/application.mk
