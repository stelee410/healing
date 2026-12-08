#!/usr/bin/env python3
"""把界面源码里含中文的字符串字面量包进 L(...)，并列出所有需要翻译的句子（键）。
键的写法：字面量原文，其中每个 \\(…) 插值依次换成 {1} {2} …
用法：scripts/l10n_wrap.py wrap   （改源码，只需做一次；已包过的不会再包）
      scripts/l10n_wrap.py keys   （打印所有键，JSON）"""
import re, sys, json
VIEW = ["ContentView", "SimpleView", "AppState", "App", "Controls", "Skin"]
DATA = ["Models"]
CJK = re.compile(r"[一-鿿]")

def scan(src, i):
    """src[i] 是开引号；返回 (结束位置, 键, 是否含嵌套中文字面量)"""
    j = i + 1; key = ""; n = 0; nested = False
    while j < len(src):
        c = src[j]
        if c == "\\" and src[j + 1] == "(":
            depth = 1; k = j + 2
            while depth:
                if src[k] == '"':
                    e, kk, _ = scan(src, k)
                    if CJK.search(kk): nested = True
                    k = e; continue
                if src[k] == "(": depth += 1
                if src[k] == ")": depth -= 1
                k += 1
            n += 1; key += "{%d}" % n; j = k; continue
        if c == "\\": key += src[j:j + 2]; j += 2; continue
        if c == '"': return j + 1, key, nested
        key += c; j += 1
    raise SystemExit("未闭合的字符串")

def literals(src):
    out = []; i = 0
    while i < len(src):
        if src.startswith("//", i):
            i = src.find("\n", i); i = len(src) if i < 0 else i; continue
        if src.startswith('"""', i):
            e = src.find('"""', i + 3) + 3; out.append((i, e, src[i + 3:e - 3], False, True)); i = e; continue
        if src[i] == '"':
            e, key, nested = scan(src, i); out.append((i, e, key, nested, False)); i = e; continue
        i += 1
    return out

def unescape(k): return k.replace('\\n', '\n').replace('\\"', '"').replace('\\\\', '\\')

mode = sys.argv[1]
keys = {}
for name in VIEW + DATA:
    path = f"Sources/Healing/{name}.swift"; src = open(path).read(); res = []; last = 0
    for (a, b, key, nested, multi) in literals(src):
        if not CJK.search(key): continue
        ls = src.rfind("\n", 0, a) + 1; line = src[ls:src.find("\n", a)]
        if "print(" in line or "dateFormat" in line: continue
        if multi:
            body = "\n".join(l.strip() for l in key.strip("\n").split("\n")); keys[body] = name; continue
        keys[unescape(key)] = name
        if name in DATA or mode != "wrap": continue
        if src[max(0, a - 2):a] == "L(": continue
        if nested: print("嵌套中文字面量，需手工处理：", path, line.strip()[:120], file=sys.stderr)
        res.append(src[last:a] + "L(" + src[a:b] + ")"); last = b
    if mode == "wrap" and res:
        open(path, "w").write("".join(res) + src[last:])
if mode == "keys": print(json.dumps(sorted(keys), ensure_ascii=False, indent=0))
