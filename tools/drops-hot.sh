#!/bin/sh
# 把水珠引擎单独编成 dylib 推到手机上换掉，不用注销。只对调试版有效
set -e
cd "$(dirname "$0")/.."
HOST=root@$(sed -n 's/^THEOS_DEVICE_IP *= *//p' local.mk)
N=$(date +%H%M%S)
OUT=.theos/drops-$N.dylib
SDK=$(ls -d ~/theos-roothide/sdks/iPhoneOS16.5.sdk)
# 类名带上编号：旧引擎的类还在进程里，不能重名
xcrun clang -dynamiclib -isysroot "$SDK" -target arm64e-apple-ios16.0 -fobjc-arc -O2 -DXRX_DEBUG=1 \
  -DXRXDropRender=XRXDropRender$N -DXRXDropTicker=XRXDropTicker$N -DXRXDropHud=XRXDropHud$N -include Foundation/Foundation.h \
  -IEffects -IShared -ITweak -framework UIKit -framework QuartzCore -framework Metal -framework MetalPerformanceShaders -framework CoreGraphics -framework Foundation \
  Effects/XRXDropCore.m Effects/XRXDropRender.m Effects/XRXDropSim.m Tweak/XRXDebug.m ${EXTRA:-} -Wl,-U,_XRXPrefDouble -install_name drops-$N.dylib -o "$OUT"
ldid -S "$OUT"
DIR=$(ssh -o ConnectTimeout=8 "$HOST" 'd=$(jbroot /usr/lib/xrxichuang-dev); mkdir -p "$d"; find "$d" -name "drops-*.dylib" -delete; echo "$d"')
scp -q "$OUT" "$HOST:$DIR/drops-$N.dylib"
ssh "$HOST" "chmod 755 $DIR/drops-$N.dylib; echo $DIR/drops-$N.dylib > /rootfs/var/mobile/Library/Caches/com.xyrith.xrxichuang.drops-engine; sleep 4; grep -a '引擎' /rootfs/var/mobile/Library/Caches/com.xyrith.xrxichuang.log | tail -2"
