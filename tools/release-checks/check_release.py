#!/usr/bin/env python3
"""LifeGood 發版前檢查（12/7 重建；原本的檢查工具放在雲端暫存區，換機器時不見了，這次改放 repo）。

用法：python3 tools/release-checks/check_release.py <上一次發版的 commit> [--allow 路徑 ...]

會檢查：
 1. 改到的檔案都在允許清單裡（預設：Changelog、版本號、電腦版小鎮 HTML、tools/；別的 Swift 要動時用 --allow 明講）
 2. project.pbxproj 只改版本號那幾行；build／版本跟 Changelog 最上面一筆一致
 3. Changelog 最上面一筆：格式、日期、build 比上一筆大；內文沒有 " \\ QI_TA 那兩個字、第三人稱代名詞、親屬稱謂、四個範例假名字、遊戲畫面不用的字
 4. Changelog.swift 去掉字串、註解後括號平衡
 5. 電腦版小鎮 HTML（有改到才查）：CSP、不連外部、沒有QI_TA 那兩個字面、自己的程式沒有 console、localStorage 不比上次多、three.js 授權在最後、電腦版覆寫層有組進去
 6. 所有新增的行：第三人稱代名詞（QI_TA 那兩個字除外）、親屬稱謂、上一次發版沒有的 life_*_vN／lifegood_*_vN 鍵、App Group（UserDefaults(suiteName:)）
 7. [12/7] 改到的每個 .swift：括號平衡（看得懂字串、多行字串、插值、註解）
 8. [12/7] 改到的 .swift 宣告的型別／全域常數，同一個 target 裡別的檔案沒有同名的（private、fileprivate 不算）
 9. [12/7] 只在 iOS target 的檔案新增的行不准 import AppKit；只在 Mac target 的不准 import UIKit
--pbx-files：這版有新增檔案，project.pbxproj 可以多「加檔案」那幾種行（PBXBuildFile、PBXFileReference、清單裡的一行），但不准刪別的行
--pbx-remove 檔名@target,檔名@target：這版有拿掉檔案（12/14 加），project.pbxproj 可以少同樣那幾種行；
   要寫明拿掉哪個 target 的哪個檔（例：PhoneTownPage.swift@LifeGood,BrickTown.html@LifeGood），拿掉的跟寫的要一模一樣（不會拿錯 target）；
   拿掉的編號在專案檔裡要完全不見（不留半套）；拿掉檔案參照的，檔案本身也要刪掉
另外不管有沒有旗標都會查：刪掉的檔案專案檔裡不能還留著；刪掉的 .swift 宣告的型別，同一個 target 別的檔案不能還在用；版本號那幾行不能少
--new-keys 鍵1,鍵2：這版刻意新增的 life_*_vN／lifegood_*_vN 鍵（只存這台、不同步的也要寫出來；12/10 加）。放在 --allow 前面
--new-sync-keys 鍵1,鍵2：這版刻意新增、要跟 iCloud 同步的 life_*_vN／lifegood_*_vN 鍵（12/15 加）。放在 --allow 前面。每一個都要：
   在 CloudSyncManager 的 syncKeys 裡（直接寫字，或寫成 型別.syncKey、那個型別宣告 static let syncKey = "鍵"）、
   在 LifeStore 的 ownedKeys 裡（同上；別台改了才會重讀）、型別有進 UnifiedExport.swift（完整備份、快照才帶得到）、
   新增的行裡真的有它；不能同時列在 --new-keys
"""
import os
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


# --pbx-files 時可以多的行：加一個檔案會出現的三種
PBX_ADD = [
    r'^\t\t[0-9A-F]{16,24} /\* [^*]+ in (Sources|Resources) \*/ = \{isa = PBXBuildFile; fileRef = [0-9A-F]{16,24} /\* [^*]+ \*/; \};$',
    r'^\t\t[0-9A-F]{16,24} /\* [^*]+ \*/ = \{isa = PBXFileReference; lastKnownFileType = (sourcecode\.swift|text\.html); path = [^;]+; sourceTree = "<group>"; \};$',
    r'^\t{4}[0-9A-F]{16,24} /\* [^*]+ \*/,$',
]
# [12/14] 只有型別（刪掉的檔案用：全域的 let／var 名字常跟區域變數同名，會誤報）
TYPE_DECL = r'^(?:@\w+(?:\([^)\n]*\))?\s+)*(?:(?:public|internal|open|final|indirect|nonisolated)\s+)*(?:struct|class|enum|protocol|actor|typealias)\s+([A-Za-z_]\w*)'
# 檔案最外層（行首）宣告的型別、全域常數；private／fileprivate 只在自己的檔案裡，不算
DECL = r'^(?:@\w+(?:\([^)\n]*\))?\s+)*(?:(?:public|internal|open|final|indirect|nonisolated)\s+)*(?:struct|class|enum|protocol|actor|typealias|let|var)\s+([A-Za-z_]\w*)'


# [12/15] 同步鍵相關的小工具（--new-keys、--new-sync-keys 共用）
def read_rel(rel):
    pth = f'{ROOT}/{rel}'
    return open(pth, encoding='utf-8').read() if os.path.exists(pth) else ''


def code_only(text):
    """註解裡寫到鍵、型別不算接好（只看程式）"""
    return re.sub(r'//[^\n]*', '', text)


def key_owner_types(k):
    """宣告 static let syncKey = "k" 的型別（往上找最近的 struct／class／enum／extension）；新檔還沒 add 也找得到"""
    out = set()
    for rel in git('ls-files', '--cached', '--others', '--exclude-standard', 'LifeGood').splitlines():
        if not rel.endswith('.swift'):
            continue
        lines = read_rel(rel).splitlines()
        for n, l in enumerate(lines):
            if re.search(r'static let syncKey\s*=\s*"' + re.escape(k) + '"', l):
                for back in range(n, -1, -1):
                    m = re.match(r'^\s*(?:@\w+\s+)*(?:(?:public|internal|private|fileprivate|final)\s+)*(?:struct|class|enum|extension)\s+(\w+)', lines[back])
                    if m:
                        out.add(m.group(1))
                        break
    return out


def key_mentioned(text, k, types):
    """text 裡有 "k"，或有 型別.syncKey（整個字比對：Status.syncKey 不會算到 EquipmentStatus.syncKey 頭上）"""
    if f'"{k}"' in text:
        return True
    return any(re.search(r'(?<![A-Za-z0-9_])' + re.escape(t) + r'\.syncKey\b', text) for t in types)


def func_body(text, name):
    """LifeStore 裡某一支函式的內容（從宣告那一行到下一個同層的 func／@objc／MARK；只拿來找字）"""
    m = re.search(r'\n    (?:@objc )?(?:private |fileprivate )?func ' + re.escape(name) + r'\(', text)
    if not m:
        return ''
    rest = text[m.end():]
    e = re.search(r'\n    (?:@objc |private |fileprivate |static |override |@discardableResult )*func |\n    // MARK', rest)
    return rest[:e.start()] if e else rest


def swift_brackets(src):
    """括號平衡：略過註解（含巢狀 /* */）、字串、多行字串、#"raw"#；字串插值 \\( ) 裡面照程式算"""
    pairs = {'(': ')', '[': ']', '{': '}'}
    st, ctx, i, n = [], ['code'], 0, len(src)
    while i < n:
        c, top = src[i], ctx[-1]
        if top in ('str', 'mstr'):
            if c == '\\':
                if i + 1 < n and src[i + 1] == '(':
                    ctx.append('code')
                    st.append('I')
                    i += 2
                    continue
                i += 2
                continue
            if top == 'str' and c == '"':
                ctx.pop()
            elif top == 'mstr' and src.startswith('"""', i):
                ctx.pop()
                i += 3
                continue
            elif top == 'str' and c == '\n':
                return False, f'line {src.count(chr(10), 0, i) + 1}: string not closed'
            i += 1
            continue
        if src.startswith('//', i):
            j = src.find('\n', i)
            i = n if j < 0 else j
            continue
        if src.startswith('/*', i):
            depth, i = 1, i + 2
            while i < n and depth:
                if src.startswith('/*', i):
                    depth, i = depth + 1, i + 2
                elif src.startswith('*/', i):
                    depth, i = depth - 1, i + 2
                else:
                    i += 1
            continue
        m = re.match(r'(#+)"', src[i:i + 12])
        if m:
            end = src.find('"' + m.group(1), i + len(m.group(0)))
            if end < 0:
                return False, f'line {src.count(chr(10), 0, i) + 1}: raw string not closed'
            i = end + 1 + len(m.group(1))
            continue
        if src.startswith('"""', i):
            ctx.append('mstr')
            i += 3
            continue
        if c == '"':
            ctx.append('str')
        elif c in pairs:
            st.append(pairs[c])
        elif c in ')]}':
            if not st:
                return False, f'line {src.count(chr(10), 0, i) + 1}: extra {c}'
            e = st.pop()
            if e == 'I':
                if c != ')':
                    return False, f'line {src.count(chr(10), 0, i) + 1}: {c} inside interpolation'
                ctx.pop()
            elif e != c:
                return False, f'line {src.count(chr(10), 0, i) + 1}: expected {e}, got {c}'
        i += 1
    if st or ctx != ['code']:
        return False, f'end of file: {len(st)} not closed'
    return True, ''


def pbx_targets(pbx):
    """target 名稱 → Sources 裡的檔名"""
    phase_files = {}
    for m in re.finditer(r'\t\t([0-9A-F]+) /\* Sources \*/ = \{\n\t\t\tisa = PBXSourcesBuildPhase;.*?files = \((.*?)\);', pbx, flags=re.S):
        phase_files[m.group(1)] = set(re.findall(r'/\* (.+?) in Sources \*/', m.group(2)))
    out = {}
    for m in re.finditer(r'\t\t[0-9A-F]+ /\* [^*]+ \*/ = \{\n\t\t\tisa = PBXNativeTarget;(.*?)\n\t\t\};', pbx, flags=re.S):
        body = m.group(1)
        nm = re.search(r'\n\t\t\tname = "?([^";]+)"?;', body)
        if not nm:
            continue
        files = set()
        for pid in re.findall(r'([0-9A-F]+) /\* Sources \*/', body):
            files |= phase_files.get(pid, set())
        out[nm.group(1)] = files
    return out


def pbx_build_owner(pbx):
    """build file 編號 → target 名稱（它在哪個 target 的哪個 build phase 裡）"""
    phase_files = {}
    for m in re.finditer(r'\t\t([0-9A-F]+) /\* [^*]+ \*/ = \{\n\t\t\tisa = PBX\w+BuildPhase;.*?files = \((.*?)\);', pbx, flags=re.S):
        phase_files[m.group(1)] = re.findall(r'([0-9A-F]{16,24}) /\*', m.group(2))
    out = {}
    for m in re.finditer(r'\t\t[0-9A-F]+ /\* [^*]+ \*/ = \{\n\t\t\tisa = PBXNativeTarget;(.*?)\n\t\t\};', pbx, flags=re.S):
        body = m.group(1)
        nm = re.search(r'\n\t\t\tname = "?([^";]+)"?;', body)
        bp = re.search(r'buildPhases = \((.*?)\);', body, flags=re.S)
        if not nm or not bp:
            continue
        for pid in re.findall(r'([0-9A-F]{16,24}) /\*', bp.group(1)):
            for fid in phase_files.get(pid, []):
                out[fid] = nm.group(1)
    return out


def main():
    args = sys.argv[1:]
    if not args:
        print(__doc__)
        sys.exit(2)
    base = args[0]
    pbx_files = '--pbx-files' in args
    args = [a for a in args if a != '--pbx-files']
    pbx_remove, remove_want = False, set()
    if '--pbx-remove' in args:
        i = args.index('--pbx-remove')
        vals = args[i + 1] if i + 1 < len(args) and not args[i + 1].startswith('--') else ''
        pbx_remove = True
        remove_want = {v.strip() for v in vals.split(',') if v.strip()}
        args = args[:i] + args[i + (2 if vals else 1):]
    new_keys_ok = set()
    if '--new-keys' in args:
        i = args.index('--new-keys')
        # 後面沒有值、或後面直接接另一個 --旗標：當成沒列（不吃掉那個旗標）
        vals = args[i + 1] if i + 1 < len(args) and not args[i + 1].startswith('--') else ''
        new_keys_ok = {k.strip() for k in vals.split(',') if k.strip()}
        args = args[:i] + args[i + (2 if vals else 1):]
    new_sync_ok = set()
    if '--new-sync-keys' in args:
        i = args.index('--new-sync-keys')
        vals = args[i + 1] if i + 1 < len(args) and not args[i + 1].startswith('--') else ''
        new_sync_ok = {k.strip() for k in vals.split(',') if k.strip()}
        args = args[:i] + args[i + (2 if vals else 1):]
    extra = set(args[args.index('--allow') + 1:]) if '--allow' in args else set()

    # 1. 改到的檔案
    changed = set(filter(None, git('diff', '--name-only', base).splitlines())) | set(filter(None, git('ls-files', '--others', '--exclude-standard').splitlines()))
    bad = sorted(f for f in changed if f not in ALLOWED and f not in extra and not f.startswith(ALLOWED_PREFIX))
    check('1 changed files are all allowed', not bad, bad)

    # 2. pbxproj 只改版本號
    pdiff = [l for l in git('diff', '-U0', base, '--', PBX).splitlines() if l[:1] in '+-' and not l.startswith(('+++', '---'))]
    odd = [l for l in pdiff if not re.match(r'^[+-]\s*(CURRENT_PROJECT_VERSION|MARKETING_VERSION) = [0-9.]+;$', l)]
    if pbx_files:
        odd = [l for l in odd if not (l.startswith('+') and any(re.match(p, l[1:]) for p in PBX_ADD))]
    removed_ids, gone = set(), []
    if pbx_remove:
        gone = [l for l in odd if l.startswith('-') and any(re.match(p, l[1:]) for p in PBX_ADD)]
        removed_ids = {re.match(r'^-\s*([0-9A-F]{16,24}) ', l).group(1) for l in gone}
        odd = [l for l in odd if l not in gone]
    if pbx_files or pbx_remove:
        check('2 project.pbxproj: only version lines + added / removed file lines (--pbx-files / --pbx-remove)', not odd, odd[:5])
    else:
        check('2 project.pbxproj: only version lines changed', not odd, odd)
    pbx = open(f'{ROOT}/{PBX}', encoding='utf-8').read()
    pbx_base = git('show', f'{base}:{PBX}')
    deleted = [f for f in git('diff', '--name-only', '--diff-filter=D', base).splitlines() if f]
    on_disk = set()
    for dp, dn, fn in os.walk(ROOT):
        dn[:] = [d for d in dn if d not in ('.git', 'node_modules', 'build', 'DerivedData')]
        on_disk |= set(fn)
    if pbx_remove:
        # 拿掉的那幾行，行首的編號在新的專案檔裡一個都不能留（清單裡還指著、定義卻沒了＝Xcode 打不開）
        left = sorted(i for i in removed_ids if i in pbx)
        check('2 project.pbxproj: removed file ids are gone everywhere (--pbx-remove)', removed_ids and not left, (sorted(removed_ids), left))
        # 拿掉的是哪個 target 的哪個檔：跟 --pbx-remove 後面寫的要一模一樣（12/14 審查：Mac 跟 iPhone 那兩行只差編號，拿錯也會過）
        owner = pbx_build_owner(pbx_base)
        got = set()
        for l in gone:
            m = re.match(r'^-\s*([0-9A-F]{16,24}) /\* (.+?) in (?:Sources|Resources) \*/ = \{isa = PBXBuildFile;', l)
            if m:
                got.add(f'{m.group(2)}@{owner.get(m.group(1), "?")}')
        print('INFO removed from project: ' + (', '.join(sorted(got)) or '(none)'))
        check('2 project.pbxproj: removed build files are exactly the --pbx-remove list (name@target)', bool(remove_want) and got == remove_want,
              {'listed but not removed': sorted(remove_want - got), 'removed but not listed': sorted(got - remove_want)})
        # 拿掉檔案參照的：那個檔案這一版也要刪掉（還在、還有人用卻從專案拿掉＝編不過）
        del_names = {os.path.basename(f) for f in deleted}
        refs = [re.search(r'path = "?([^";]+)"?;', l).group(1) for l in gone if 'isa = PBXFileReference;' in l]
        kept = [r for r in refs if os.path.basename(r) not in del_names]
        check('2 project.pbxproj: every removed file reference was also deleted from disk (--pbx-remove)', not kept, kept)
    # 刪掉的檔案（不管有沒有旗標）：專案檔裡不能還留著（Sources 還列著＝Build input file cannot be found；檔案參照還在＝導覽列紅字）
    stale = [f for f in deleted if os.path.basename(f) not in on_disk and
             re.search(r'isa = PBXFileReference;[^}]*path = "?' + re.escape(os.path.basename(f)) + r'"?;', pbx)]
    check('2 project.pbxproj: deleted files are not still in the project', not stale, stale)
    # 版本號那幾行：數量跟上一版一樣（少一行＝Release／Archive 沒有 build 號）
    vcount = lambda t: (t.count('CURRENT_PROJECT_VERSION = '), t.count('MARKETING_VERSION = '))
    check('2 project.pbxproj: same number of version lines as the last release', vcount(pbx) == vcount(pbx_base), (vcount(pbx_base), '→', vcount(pbx)))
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
    keys = sorted({(f, m) for f, l in added for m in re.findall(r'(?:lifegood|life)_[a-z0-9_]+_v\d+', l)})
    new_keys = [(f, m) for f, m in keys if m not in new_keys_ok and m not in new_sync_ok
                and subprocess.run(['git', 'grep', '-q', '-F', m, base, '--', '.'], cwd=ROOT).returncode != 0]
    check('6 added lines: no storage / sync keys the last release did not have', not new_keys, new_keys[:5])
    if new_keys_ok:
        # --new-keys 列的鍵一定要只存這台：不能出現在 CloudSyncManager 的 syncKeys／scalarKeys，也不能落在 managedPrefixes 底下
        cs_path = f'{ROOT}/LifeGood/Models/CloudSyncManager.swift'
        cs = open(cs_path, encoding='utf-8').read() if os.path.exists(cs_path) else ''
        lists = ' '.join(re.findall(r'static let (?:syncKeys|scalarKeys): \[String\] = \[(.*?)\n\s*\]', cs, re.S))
        pm = re.search(r'static let managedPrefixes = \[(.*?)\]', cs)
        prefixes = tuple(re.findall(r'"([^"]+)"', pm.group(1))) if pm else ()
        # [12/15] 寫成 型別.syncKey 放進清單的也算有同步（以前只認直接寫字的）
        lists = code_only(lists)
        synced = sorted(k for k in new_keys_ok
                        if key_mentioned(lists, k, key_owner_types(k)) or (prefixes and k.startswith(prefixes)))
        check('6 --new-keys are local-only (not in syncKeys / scalarKeys / managedPrefixes)', not synced, synced)
        unused = sorted(new_keys_ok - {m for _, m in keys})
        check('6 --new-keys all appear in added lines', not unused, unused)
    if new_sync_ok:
        # [12/15] --new-sync-keys：要同步的新鍵一定要接好：同步清單、LifeStore 存、讀、收到 iCloud 更新時合併、完整備份帶得到
        both = sorted(new_sync_ok & new_keys_ok)
        check('6 --new-sync-keys are not also --new-keys', not both, both)
        cs_text = read_rel('LifeGood/Models/CloudSyncManager.swift')
        sync_list = code_only(' '.join(re.findall(r'static let syncKeys: \[String\] = \[(.*?)\n\s*\]', cs_text, re.S)))
        ls_text = code_only(read_rel('LifeGood/Models/LifeStore.swift'))
        owned = ' '.join(re.findall(r'static let ownedKeys: Set<String> = \[(.*?)\n\s*\]', ls_text, re.S))
        bodies = {n: func_body(ls_text, n) for n in ('save', 'load', 'reloadFromCloud')}
        ue_text = code_only(read_rel('LifeGood/Models/UnifiedExport.swift'))
        bundle = re.search(r'struct LifeBundle: Codable \{(.*?)\n    \}', ue_text, re.S)
        bundle_text = bundle.group(1) if bundle else ''
        not_synced, not_owned, not_stored, not_backed = [], [], [], []
        for k in sorted(new_sync_ok):
            types = key_owner_types(k)
            if not key_mentioned(sync_list, k, types):
                not_synced.append(k)
            if not key_mentioned(owned, k, types):
                not_owned.append(k)
            missing = [n for n, b in bodies.items() if not key_mentioned(b, k, types)]
            if missing:
                not_stored.append((k, missing))
            # 完整備份：LifeBundle 有一個欄位是這個型別，build 有帶（欄位: ...），取代匯入、合併匯入都有讀（payload.life.欄位 兩次以上）
            props = [m.group(1) for t in types
                     for m in re.finditer(r'var (\w+): \[?' + re.escape(t) + r'\]?\?', bundle_text)]
            ok = any(re.search(r'(?<!var )\b' + re.escape(pr) + r':\s', ue_text)   # build 那一行（宣告那一行不算）
                     and len(re.findall(r'payload\.life\.' + re.escape(pr) + r'\b', ue_text)) >= 2 for pr in props)
            if not ok:
                not_backed.append(k)
        check('6 --new-sync-keys are in CloudSyncManager.syncKeys', not not_synced, not_synced)
        check('6 --new-sync-keys are in LifeStore.ownedKeys', not not_owned, not_owned)
        check('6 --new-sync-keys are saved, loaded and merged in LifeStore (save / load / reloadFromCloud)', not not_stored, not_stored)
        check('6 --new-sync-keys go into full backups (LifeBundle field, build, replace and merge import)', not not_backed, not_backed)
        unused_sync = sorted(new_sync_ok - {m for _, m in keys})
        check('6 --new-sync-keys all appear in added lines', not unused_sync, unused_sync)
    suite = [(f, l.strip()[:80]) for f, l in added if f.endswith('.swift') and 'UserDefaults(suiteName' in l]
    check('6 added lines: no App Group UserDefaults', not suite, suite[:5])

    # 7-9. Swift
    swift = sorted(f for f in changed if f.endswith('.swift') and os.path.exists(f'{ROOT}/{f}'))
    bad7 = []
    for f in swift:
        ok, why = swift_brackets(open(f'{ROOT}/{f}', encoding='utf-8').read())
        if not ok:
            bad7.append((f, why))
    check('7 changed .swift files: brackets balance', not bad7, bad7[:5])
    targets = pbx_targets(open(f'{ROOT}/{PBX}', encoding='utf-8').read())
    where = {}
    for dp, dn, fn in os.walk(ROOT):
        dn[:] = [d for d in dn if d not in ('.git', 'tools', 'node_modules', 'build', 'DerivedData')]
        for n in fn:
            if n.endswith('.swift'):
                where.setdefault(n, []).append(os.path.join(dp, n))
    decl_cache = {}

    def decls_of(path):
        if path not in decl_cache:
            decl_cache[path] = set(re.findall(DECL, open(path, encoding='utf-8').read(), flags=re.M))
        return decl_cache[path]
    dups = []
    for f in swift:
        base_name = os.path.basename(f)
        mine = decls_of(f'{ROOT}/{f}')
        for t, files in targets.items():
            if base_name not in files:
                continue
            for other in files:
                if other == base_name:
                    continue
                for path in where.get(other, []):
                    same = mine & decls_of(path)
                    if same:
                        dups.append((t, f, os.path.relpath(path, ROOT), sorted(same)[:3]))
    check('8 changed .swift files: no type / global declared twice in one target', not dups, dups[:5])
    # 8b [12/14] 刪掉的 .swift 宣告的型別：同一個 target 剩下的檔案不能還在用（這裡沒有編譯器，用了就是編不過）
    base_targets = pbx_targets(pbx_base)
    strip_comments = lambda src: re.sub(r'//[^\n]*', '', re.sub(r'/\*.*?\*/', '', src, flags=re.S))
    still = []
    for f in deleted:
        if not f.endswith('.swift'):
            continue
        names = set(re.findall(TYPE_DECL, git('show', f'{base}:{f}'), flags=re.M))
        if not names:
            continue
        pat = re.compile(r'\b(' + '|'.join(sorted(map(re.escape, names))) + r')\b')
        for t, files in base_targets.items():
            if os.path.basename(f) not in files:
                continue
            for other in targets.get(t, set()):
                for path in where.get(other, []):
                    hit = pat.search(strip_comments(open(path, encoding='utf-8').read()))
                    if hit:
                        still.append((t, os.path.relpath(path, ROOT), hit.group(1)))
    check('8b deleted .swift files: their types are not used any more in the same target', not still, still[:5])
    ios_only = {n for n in targets.get('LifeGood', set()) if n not in targets.get('LifeGoodMac', set())}
    mac_only = {n for n in targets.get('LifeGoodMac', set()) if n not in targets.get('LifeGood', set())}
    plat = [(f, l.strip()) for f, l in added if f.endswith('.swift') and (
        (os.path.basename(f) in ios_only and re.match(r'^\+\s*import\s+AppKit\b', l)) or
        (os.path.basename(f) in mac_only and re.match(r'^\+\s*import\s+UIKit\b', l)))]
    check('9 added imports match the platform (no AppKit in iOS-only files, no UIKit in Mac-only files)', not plat, plat[:5])

    print('\n' + ('ALL PASS' if not fails else f'{len(fails)} FAILED: ' + ', '.join(fails)))
    sys.exit(1 if fails else 0)


main()
