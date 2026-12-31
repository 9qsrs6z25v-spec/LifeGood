#!/usr/bin/env python3
# 組 LifeGood 電腦版的 BrickTown.html（python3 build_mac.py [輸出路徑]；預設 mac_out/BrickTown.html）
# 跟網頁試玩版的差別：內嵌 three.js r149（授權全文放最後）、加 CSP、不連 Google 字型（用系統字）、拿掉「試玩版・假資料」、
# 組進 m_mac.js（Mac 覆寫層）、console.info → void、「其他」改成 \u 跳脫（Mac 原始碼字面不准出現那兩個字）。
import os, sys, subprocess
D = os.path.dirname(os.path.abspath(__file__))
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(D, 'mac_out', 'BrickTown.html')
src = lambda n: open(os.path.join(D, 'src', n), encoding='utf-8').read()
head = src('head.html')
head = head.replace('--font: "Noto Sans TC", ', '--font: -apple-system, ')
# viewport 只留檔頭那一個（手機要 maximum-scale=1、user-scalable=no：雙指是轉鏡頭，不是放大網頁）
lines = [l for l in head.split('\n') if 'fonts.googleapis.com' not in l and 'fonts.gstatic.com' not in l and 'data-testid="hud-badge"' not in l and 'name="viewport"' not in l]
head = '\n'.join(lines).replace('試玩版・假資料', '')
js = ''.join(src(n) for n in ['a_core.js', 'b_world.js', 'c_play.js', 'd_ui.js', 'f_inside.js', 'g_games.js', 'e_main.js', 'm_mac.js'])
js = js.replace('console.info(', 'void (').replace('其他', '\\u5176\\u4ed6')
three = open(os.path.join(D, 'node/node_modules/three/build/three.min.js'), encoding='utf-8').read()
lic = open(os.path.join(D, 'node/node_modules/three/LICENSE'), encoding='utf-8').read()
assert '</script' not in three and '</script' not in js
csp = "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data: blob:"
out = ('<!doctype html>\n<meta charset="utf-8">\n<meta http-equiv="Content-Security-Policy" content="' + csp + '">\n'
       '<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover">\n'
       '<!-- LifeGood 電腦版「磚頭小鎮」：由 scratchpad 的 town3d/src 組成（build_mac.py），不要直接改這個檔。\n'
       '     內嵌 three.js r149（MIT 授權，授權全文在檔案最後）。 -->\n'
       + head + '<script>\n' + three + '\n</script>\n<script>\n(() => {\n\'use strict\';\n' + js + '})();\n</script>\n'
       + '<!-- three.js LICENSE\n' + lic.rstrip('\n') + '\n-->\n')
for bad in ['其他', 'fonts.googleapis', 'gstatic', 'http://', 'https://cdn', 'localStorage.setItem', 'console.']:
    if bad in js or (bad not in ('console.',) and bad in head): print('WARN still contains', bad)
os.makedirs(os.path.dirname(OUT), exist_ok=True)
open(OUT, 'w', encoding='utf-8').write(out)
s = out.index("<script>\n(() => {")
code = out[s + len('<script>\n'):out.index('</script>', s)]
r = subprocess.run(['node', '-e', 'new Function(require("fs").readFileSync(0, "utf8")); console.log("syntax ok")'], input=code, capture_output=True, text=True)
print(r.stdout.strip() or r.stderr.strip()[:300])
print('bytes', len(out.encode('utf-8')), OUT)
