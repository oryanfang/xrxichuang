#!/bin/sh
# 用法：sh tools/home/live_icon.sh <输出目录>，得到 live-0..9.png
cd "$(dirname "$0")/../.." && SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target arm64-apple-ios16.0-macabi -isysroot $SDK -iframework $SDK/System/iOSSupport/System/Library/Frameworks -fobjc-arc -O1 -Wall -IShared -IEffects \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation \
    tools/home/live_icon.m Effects/XRXLiveIcon.m Shared/XRXLiveIconMath.m Shared/XRXShadowMath.m Shared/XRXSunMoon.m Shared/XRXCondition.m -o "$1/live_icon" && "$1/live_icon" "$1"
