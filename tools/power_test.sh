#!/bin/bash
# 耗电快测：几种天气轮流放，同时读电池，最后比平均电流。
# 用法：bash tools/power_test.sh 输出目录 [每段秒数=240] [圈数=3]
# 手机要拔线、亮屏停在主屏幕不碰。跑完或中断都会把假天气停掉。
set -u
OUT=$1; SEG=${2:-240}; ROUNDS=${3:-3}
cd "$(dirname "$0")/.."
mkdir -p "$OUT"
HOST=$(sed -nE 's/.*THEOS_DEVICE_IP[ :?]*=[ ]*//p' local.mk | head -1)
P=/rootfs/var/mobile/Library/Caches/com.xyrith.xrxichuang
s() { ssh -n -o ConnectTimeout=8 -o BatchMode=yes root@"$HOST" "$1"; }
# 阴天没有任何动画，当作比较的基准
STATES=(${XRX_STATES:-cloudy midrain heavyrain thunder snow fog})   # 可用环境变量 XRX_STATES="cloudy rain" 换
if s "ls $P.fake-weather $P.fake-snow 2>/dev/null | grep -q ." ; then echo "已经有假天气开着，先停掉再测"; exit 1; fi
cleanup() { s "rm -f $P.fake-weather $P.fake-snow"; echo "假天气已停"; }
trap cleanup EXIT
trap 'exit 130' INT TERM
TOTAL=$((SEG * ROUNDS * ${#STATES[@]}))
sh tools/battery_log.sh $((TOTAL + 40)) 5 > "$OUT/battery.csv" &
LOGGER=$!
sleep 8
echo "start,end,state,visible" > "$OUT/segments.csv"
for ((r = 0; r < ROUNDS; r++)); do
  for ((i = 0; i < ${#STATES[@]}; i++)); do
    k=$i; ((r % 2)) && k=$((${#STATES[@]} - 1 - i))   # 一圈正着一圈倒着，抵消电量和温度的慢变化
    st=${STATES[$k]}
    # 雪直接从积了 4pt 开始，加速度计才会开；内容每圈不同才会重读
    s "printf 'start=4.$r' > $P.fake-snow; printf '$st' > $P.fake-weather; chmod 644 $P.fake-weather $P.fake-snow"
    a=$(date +%s); sleep "$SEG"; b=$(date +%s)
    # 这一段里有没有一直看着桌面：熄屏、进 App 都会在日志里留一行 visible=0
    v=$(s "grep -F '[Sched]' $P.log | tail -1 | grep -c 'visible=1'")
    echo "$a,$b,$st,$v" | tee -a "$OUT/segments.csv"
  done
done
wait $LOGGER
