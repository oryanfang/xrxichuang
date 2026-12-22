# 读 power_test.sh 的结果，比各天气的平均放电电流：python3 tools/power_report.py 输出目录
import csv, statistics as st, sys
d = sys.argv[1]
rows, seen = [], set()
for r in csv.DictReader(open(f'{d}/battery.csv')):
    if r['update'] in seen: continue            # 电池数据每 20 秒才更新一次，重复的不算
    seen.add(r['update']); rows.append(r)
segs = list(csv.DictReader(open(f'{d}/segments.csv')))
if any(r['external'] == '1' for r in rows): print('注意：中途插过电')
by = {}
for s in segs:
    if s['visible'] != '1': print('跳过（没停在桌面）：', s['state'], s['start']); continue
    skip = min(45, (float(s['end']) - float(s['start'])) * 0.25)   # 切换后的过渡和上一段的平均值不算
    v = [-float(r['instant_mA']) for r in rows if float(s['start']) + skip <= float(r['update']) <= float(s['end'])]
    if v: by.setdefault(s['state'], []).append(v)
base = st.mean(st.mean(v) for v in by['cloudy']) if 'cloudy' in by else None
for k, groups in by.items():
    means = [st.mean(g) for g in groups]; m = st.mean(means)
    print(f'{k:10s} {m:6.0f} mA' + (f'  比阴天 {m - base:+5.0f}' if base else '') + f'  各圈 {[round(x) for x in means]}  读数 {sum(map(len, groups))}')
