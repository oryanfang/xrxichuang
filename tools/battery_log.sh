#!/bin/sh
# 编译 battery_log，传到手机上跑，结果打印在这边：sh tools/battery_log.sh 秒数 间隔秒
set -e
cd "$(dirname "$0")/.."
HOST=$(sed -nE 's/.*THEOS_DEVICE_IP[ :?]*=[ ]*//p' local.mk | head -1)
mkdir -p .theos/battery
BIN=.theos/battery/xrxbattery
xcrun -sdk iphoneos clang -arch arm64 -miphoneos-version-min=16.0 -fobjc-arc -framework Foundation tools/battery_log.m -o $BIN
cat > .theos/battery/ent.plist <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict><key>platform-application</key><true/><key>com.apple.private.security.no-sandbox</key><true/></dict></plist>
P
LDID=$(command -v ldid || echo "$HOME/theos-roothide/toolchain/linux/iphone/bin/ldid")
"$LDID" -S.theos/battery/ent.plist $BIN
scp -q -o ConnectTimeout=8 $BIN root@$HOST:/usr/local/bin/xrxbattery 2>/dev/null || scp -q -o ConnectTimeout=8 $BIN root@$HOST:/usr/bin/xrxbattery
ssh -o ConnectTimeout=8 -o ServerAliveInterval=15 -o BatchMode=yes root@$HOST "export PATH=/usr/local/bin:/usr/bin:\$PATH; chmod 755 \$(command -v xrxbattery || echo /usr/local/bin/xrxbattery); xrxbattery ${1:-10} ${2:-1}; rm -f /usr/local/bin/xrxbattery /usr/bin/xrxbattery"
