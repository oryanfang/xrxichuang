# 查漏翻：App 和 XRXNow 里每一句界面中文，对照表都要有；占位符两边要一致。python3 tools/check_lang.py
import glob, re, sys
from fontTools.ttLib import TTFont
lit = r'@"((?:[^"\\]|\\.)*)"'
table = dict(re.findall(lit + ': ' + lit, open('Shared/XRXLang.m').read()))
bad, used = [], set()
for f in glob.glob('App/*.m') + ['Shared/XRXNow.m']:
    for n, l in enumerate(open(f), 1):
        if l.strip().startswith('//') or 'DebugLog' in l or 'NSAssert' in l or '夜雨寄北' in l or '预览 Dock' in l: continue
        for s in re.findall(lit, l.split(' // ')[0]):
            if not re.search('[\u4e00-\u9fff]', s) or s in ('西\\n窗', '小中大', '中文'): continue
            used.add(s)
            if s not in table: bad.append(f'{f}:{n} 没翻 {s}')
            elif f.startswith('App/') and 'HomeWords' not in f and f'XRXT(@"{s}")' not in l and not re.match(r'\s*(\{|if|else|NSString \*note)', l): bad.append(f'{f}:{n} 没接 XRXT {s}')
for k, v in table.items():
    if re.findall(r'%[@\w.]*\w?%?', k) != re.findall(r'%[@\w.]*\w?%?', v): bad.append(f'占位符不一致 {k}')
cmap = TTFont('App/Resources/XiChuangSerif.otf').getBestCmap()
print('英文里字体缺的字：', {c for v in table.values() for c in v if ord(c) not in cmap and c != '\\'} or '无', '；没用到的：', set(table) - used - set('小中大') or '无')
print('\n'.join(bad) or f'对照表 {len(table)} 句，没有漏翻')
sys.exit(bool(bad))
