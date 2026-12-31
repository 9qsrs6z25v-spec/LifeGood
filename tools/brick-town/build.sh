#!/bin/bash
# 把 src/ 的分段組成單一頁面 town.html（網頁試玩版；同時輸出 brick-town.html，內容一樣）
set -e
D="$(cd "$(dirname "$0")" && pwd)"
{
  cat "$D/src/head.html"
  echo '<script src="https://cdn.jsdelivr.net/npm/three@0.149.0/build/three.min.js"></script>'
  echo '<script>'
  echo "(() => {"
  echo "'use strict';"
  for f in a_core b_world c_play d_ui f_inside g_games e_main; do cat "$D/src/$f.js"; done
  echo "})();"
  echo '</script>'
} > "$D/town.html"
cp "$D/town.html" "$D/brick-town.html"
node -e "
const fs=require('fs');const s=fs.readFileSync('$D/town.html','utf8');
const m=s.match(/<script>\n([\s\S]*)<\/script>\n$/);
new Function(m[1]); console.log('syntax ok');
console.log('bytes', s.length);
"
