#!/usr/bin/env python3
"""LifeGood 發版前檢查（12/7 重建；原本的檢查工具放在雲端暫存區，換機器時不見了，這次改放 repo）。

用法：python3 tools/release-checks/check_release.py <上一次發版的 commit> [--allow 路徑 ...]

會檢查：
 1. 改到的檔案都在允許清單裡（預設：Changelog、版本號、電腦版小鎮 HTML、tools/；別的 Swift 要動時用 --allow 明講）
 2. project.pbxproj 只改版本號那幾行；build／版本跟 Changelog 最上面一筆一致
 3. Changelog 最上面一筆：格式、日期、build 比上一筆大；內文沒有 " \\ QI_TA 那兩個字、第三人稱代名詞、親屬稱謂、四個範例假名字、遊戲畫面不用的字
 4. Changelog.swift 去掉字串、註解後括號平衡
 5. 電腦版小鎮 HTML（有改到才查）：CSP、不連外部、沒有QI_TA 那兩個字面、自己的程式沒有 console、localStorage 不比上次多、three.js 授權在最後、電腦版覆寫層有組進去
 6. 所有新增的行：第三人稱代名詞（QI_TA 那兩個字除外）、親屬稱謂、新的 life_*_vN 存檔鍵
"""
import re
import subprocess
import sys

ROOT = subprocess.run(['git', 'rev-parse', '--show-toplevel'], capture_output=True, text=True, check=True).stdout.strip()
CHANGELOG = 'LifeGood/Models/Changelog.swift'
PBX = 'LifeGood.xcodeproj/project.pbxproj'
TOWN = 'LifeGoodMac/BrickTown.html'
ALLOWED = {CHANGELOG, PBX, TOWN}
ALLOWED_PREFIX = ('tools/',)
QI_TA = '\u5176\u4ed6'   # 分類「其餘」的那兩個字（寫成跳脫碼，這個檔案自己不出現）
KIN = ['\u7238', '\u5abd', '\u8001\u5a46', '\u8001\u516c', '\u592a\u592a', '\u5148\u751f', '\u5152\u5b50', '\u5973\u5152', '\u59bb\u5b50', '\u4e08\u592b']   # 親屬稱謂（寫成跳脫碼，這個檔案自己不出現）
FAKE = ['\u738b\u5c0f\u660e', '\u9673\u6021\u541b', '\u6797\u5fd7\u8c6a', '\u5f35\u5bb6\u744b']   # 四個不准再用的範例名字
GAME_WORDS = ['失敗', '斷了', '可惜', '扣分', '降級', '落後', '排名', '贏過', '解鎖', '限時', '購買', '升級方案', '還沒做到', '比去年', '最好的一年', '升級']
CSP = '<meta http-equiv="Content-Security-Policy" content="default-src \'none\'; script-src \'unsafe-inline\'; style-src \'unsafe-inline\'; img-src data: blob:">'

fails = []


def git(*a):
    return subprocess.run(['git', *a], cwd=ROOT, capture_output=True, text=True, check=True).stdout


def check(name, ok, detail=''):
    print(('PASS ' if ok else 'FAIL ') + name + ('' if ok or not detail else ' :: ' + str(detail)[:600]))
    if not ok:
        fails.append(name)


HE, SHE, QI = '\u4ed6', '\u5979', '\u5176'   # 第三人稱代名詞（男、女）和「其」


def pronoun_hits(text):
    return [m.start() for m in re.finditer(HE, text) if not (m.start() > 0 and text[m.start() - 1] == QI)] + [m.start() for m in re.finditer(SHE, text)]


def main():
    args = sys.argv[1:]
    if not args:
        print(__doc__)
        sys.exit(2)
    base = args[0]
    extra = set(args[args.index('--allow') + 1:]) if '--allow' in args else set()

    # 1. 改到的檔案
    changed = set(filter(None, git('diff', '--name-only', base).splitlines())) | set(filter(None, git('ls-files', '--others', '--exclude-standard').splitlines()))
    bad = sorted(f for f in changed if f not in ALLOWED and f not in extra and not f.startswith(ALLOWED_PREFIX))
    check('1 changed files are all allowed', not bad, bad)

    # 2. pbxproj 只改版本號
    pdiff = [l for l in git('diff', '-U0', base, '--', PBX).splitlines() if l[:1] in '+-' and not l.startswith(('+++', '---'))]
    odd = [l for l in pdiff if not re.match(r'^[+-]\s*(CURRENT_PROJECT_VERSION|MARKETING_VERSION) = [0-9.]+;$', l)]
    check('2 project.pbxproj: only version lines changed', not odd, odd)
    pbx = open(f'{ROOT}/{PBX}', encoding='utf-8').read()
    builds = set(re.findall(r'CURRENT_PROJECT_VERSION = (\d+);', pbx))
    versions = set(re.findall(r'MARKETING_VERSION = ([0-9.]+);', pbx))
    check('2 project.pbxproj: one build number, one version', len(builds) == 1 and len(versions) == 1, (builds, versions))

    # 3. Changelog 最上面一筆
    cl = open(f'{ROOT}/{CHANGELOG}', encoding='utf-8').read()
    heads = list(re.finditer(r'ChangelogEntry\(version: "([0-9.]+)", build: (\d+), date: "(\d{4}/\d{2}/\d{2})", notes: \[\n', cl))
    check('3 changelog: has at least two entries', len(heads) >= 2)
    if len(heads) >= 2:
        v, b, d = heads[0].group(1), int(heads[0].group(2)), heads[0].group(3)
        v0, b0, d0 = heads[1].group(1), int(heads[1].group(2)), heads[1].group(3)
        check('3 changelog: top entry matches pbxproj', builds == {str(b)} and versions == {v}, (v, b, builds, versions))
        check('3 changelog: build and version go up, date not earlier', b == b0 + 1 and float(v) > float(v0) and d >= d0, (v0, b0, d0, '→', v, b, d))
        body = cl[heads[0].end():heads[1].start()]
        lines = [l for l in body.splitlines() if l.strip() and l.strip() not in ('),', ']),')]
        notes = []
        shape_ok = True
        for l in lines:
            m = re.match(r'^\s{12}"([^"\\]*)",$', l)
            if m:
                notes.append(m.group(1))
            else:
                shape_ok = False
        check('3 changelog: each note is one line "…", with no inner " or \\', shape_ok and notes, [l for l in lines if not re.match(r'^\s{12}"([^"\\]*)",$', l)][:3])
        text = '\n'.join(notes)
        check('3 changelog: no QI-TA, no third-person pronouns', QI_TA not in text and not pronoun_hits(text), [text[max(0, i - 10):i + 10] for i in pronoun_hits(text)][:3])
        check('3 changelog: no kinship words, no sample fake names', not [w for w in KIN + FAKE if w in text], [w for w in KIN + FAKE if w in text])
        check('3 changelog: no words the game screens avoid', not [w for w in GAME_WORDS if w in text], [w for w in GAME_WORDS if w in text])

    # 4. Changelog.swift 括號平衡（去掉字串、註解）
    src = re.sub(r'//[^\n]*', '', re.sub(r'"(?:[^"\\\n]|\\.)*"', '""', cl))
    src = re.sub(r'/\*.*?\*/', '', src, flags=re.S)
    pairs = {'(': ')', '[': ']', '{': '}'}
    stack, ok = [], True
    for ch in src:
        if ch in pairs:
            stack.append(pairs[ch])
        elif ch in pairs.values():
            if not stack or stack.pop() != ch:
                ok = False
                break
    check('4 Changelog.swift brackets balance', ok and not stack)

    # 5. 電腦版小鎮 HTML
    if TOWN in changed:
        html = open(f'{ROOT}/{TOWN}', encoding='utf-8').read()
        k = html.rfind('<script>\n(() => {')
        code = html[k:html.index('</script>', k)] if k >= 0 else ''
        check('5 town html: CSP meta', CSP in html)
        check('5 town html: our script found, no http(s) URLs in it', bool(code) and 'http://' not in code and 'https://' not in code)
        check('5 town html: no QI-TA literal anywhere', QI_TA not in html)
        try:   # 網頁試玩那層本來就有 3 處 localStorage（電腦版覆寫掉不用），只要不比上一次發版多
            old = git('show', f'{base}:{TOWN}')
            ko = old.rfind('<script>\n(() => {')
            old_ls = old[ko:old.index('</script>', ko)].count('localStorage') if ko >= 0 else 0
        except Exception:
            old_ls = 0
        check('5 town html: our script has no console, no new localStorage', 'console.' not in code and code.count('localStorage') <= old_ls, (code.count('console.'), code.count('localStorage'), old_ls))
        check('5 town html: three.js license comment at the end', html.rstrip().endswith('-->') and '<!-- three.js LICENSE' in html[-1500:])
        check('5 town html: Mac layer + shop interiors + mini games built in', all(s in code for s in ['window.lgTown', 'function enterShop', 'function startMini', 'function poolOpen', 'function ktvOpen']))
        check('5 town html: size under 2 MB', len(html.encode('utf-8')) < 2_000_000, len(html.encode('utf-8')))

    # 6. 所有新增的行
    added = []
    for f in sorted(changed):
        if f.endswith(('.png', '.jpg')):
            continue
        try:
            dd = git('diff', '-U0', base, '--', f) if f in set(git('ls-files').splitlines()) else open(f'{ROOT}/{f}', encoding='utf-8').read()
        except Exception:
            continue
        for l in dd.splitlines():
            if (l.startswith('+') and not l.startswith('+++')) or f not in set(git('ls-files').splitlines()):
                added.append((f, l))
    pro = [(f, l.strip()[:80]) for f, l in added if pronoun_hits(l)]
    check('6 added lines: no third-person pronouns (QI-TA aside)', not pro, pro[:5])
    kin = [(f, w) for f, l in added for w in KIN if w in l]
    check('6 added lines: no kinship words', not kin, kin[:5])
    keys = [(f, m) for f, l in added for m in re.findall(r'life_[a-z0-9_]+_v\d+', l)]
    check('6 added lines: no new life_*_vN storage keys', not keys, keys[:5])

    print('\n' + ('ALL PASS' if not fails else f'{len(fails)} FAILED: ' + ', '.join(fails)))
    sys.exit(1 if fails else 0)


main()
