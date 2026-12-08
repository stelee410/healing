#!/usr/bin/env python3
"""
生成声光疗愈的音乐素材：十首原创曲（house / techno / ambient）。
每首有四个内容不同的段落（a 主题、b 副题、c 间奏、d 高潮），每段 8 条分轨、可无缝循环。

曲子用 a-music 项目的 .agbsong 格式写成，由它的引擎（agb）离线渲染成分轨，
再转成 AAC 放进 Music/<曲>/<段>/，应用运行时按曲式把段落接起来、把分轨一层层加进来。

用法：python3 Music/make_music.py [曲目 id …]   （需要 ~/Dev/a-music/target/release/agb）
"""
import json, os, random, shutil, subprocess, sys, wave, math
from array import array
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = HERE
_NEW = os.path.expanduser("~/Dev/a-music-healing-engine/target/release/agb")      # 为本应用扩展过的引擎，有就用它
AGB = os.environ.get("AGB", _NEW if os.path.exists(_NEW) else os.path.expanduser("~/Dev/a-music/target/release/agb"))
WORK = os.environ.get("MUSIC_WORK", os.path.join(HERE, ".work"))

PPQ, STEP, BAR = 960, 240, 3840
SECTIONS = ["a", "b", "c", "d"]
LEVEL = {"a": 1, "b": 2, "c": 0, "d": 3}   # 鼓的密度
STEMS = ["kick", "hats", "clap", "bass", "chords", "pad", "lead", "tex"]
SR = 48000


def P(preset, mod=None, **params):
    """音色：预置 + 改动的参数（下划线写成点：amp_attackMs → amp.attackMs）+ 调制矩阵"""
    d = {"preset": f"preset:{preset}@v1.0"}
    if params:
        d["params"] = {k.replace("_", "."): v for k, v in params.items()}
    if mod:
        d["modulation"] = mod
    return d


class Track:
    """一条分轨：按小节写音符。step 是小节内的十六分位置（可以是小数）。"""

    def __init__(self, swing=0, seed=1):
        self.notes, self.swing, self.rng = [], swing, random.Random(seed)

    def add(self, bar, step, pitch, dur=1.0, vel=0.8, human=0.0, expr=None):
        tick = bar * BAR + int(round(step * STEP))
        if self.swing and int(step) == step and int(step) % 2 == 1:
            tick += self.swing
        v = max(0.05, min(1.0, vel + self.rng.uniform(-human, human)))
        n = {"tick": tick, "pitch": midi(pitch), "durTicks": max(20, int(dur * STEP) - 10), "velocity": round(v, 3)}
        if expr:
            n["expression"] = expr(n["durTicks"])      # 逐音符表情（MPE 语义）：expr(时值) → {"pressure": [[tick, 值], …], …}
        self.notes.append(n)

    def chord(self, bar, step, pitches, dur=1.0, vel=0.7, human=0.0, expr=None):
        for p in pitches:
            self.add(bar, step, p, dur, vel, human, expr)


def rev(mix, decay=2.5, size=0.7, damping=0.5):
    return [{"id": "verb", "type": "reverb", "params": {"size": size, "decaySec": decay, "damping": damping, "mix": mix}}]


def sweep(lo, hi, bars, bars_per_cycle=8, target="patch.filter.cutoffHz", reps=2):
    pts = []
    for rep in range(reps):  # 预渲染时内容整体重复两遍
        for c in range(max(1, bars // bars_per_cycle)):
            t0 = (rep * bars + c * bars_per_cycle) * BAR
            pts += [[t0, lo], [t0 + bars_per_cycle * BAR // 2, hi]]
    pts.append([reps * bars * BAR, lo])
    return [{"target": target, "points": pts}]


# ---------------------------------------------------------------- 乐理工具

NOTE = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}
QUAL = {"": [0, 4, 7], "m": [0, 3, 7], "5": [0, 7], "sus2": [0, 2, 7], "sus4": [0, 5, 7], "6": [0, 4, 7, 9], "m6": [0, 3, 7, 9],
        "7": [0, 4, 7, 10], "m7": [0, 3, 7, 10], "maj7": [0, 4, 7, 11], "69": [0, 4, 7, 9, 14], "9": [0, 4, 7, 10, 14],
        "m9": [0, 3, 7, 10, 14], "maj9": [0, 4, 7, 11, 14], "add9": [0, 4, 7, 14], "madd9": [0, 3, 7, 14]}


def midi(p):
    if isinstance(p, int):
        return p
    n, rest = NOTE[p[0]], p[1:]
    while rest[0] in "#b":
        n += 1 if rest[0] == "#" else -1
        rest = rest[1:]
    return n + 12 * (int(rest) + 1)


def parse(name):
    """和弦名 → (根音音级, 音程表)"""
    pc, rest = NOTE[name[0]], name[1:]
    while rest[:1] in ("#", "b"):
        pc += 1 if rest[0] == "#" else -1
        rest = rest[1:]
    return pc % 12, QUAL[rest]


def place(pc, lo):
    """不低于 lo 的、音级为 pc 的最低音"""
    return lo + (pc - lo) % 12


def stab_v(name, lo=55):
    """密集排列（四个音以上时省去根音），所有音落在 lo 起的一个八度内 → 和弦之间自然平滑连接"""
    pc, iv = parse(name)
    tones = iv[1:] if len(iv) >= 4 else iv
    return sorted(place((pc + i) % 12, lo) for i in tones[:4])


def pad_v(name, lo=43):
    pc, iv = parse(name)
    r = place(pc, lo)
    v = [r, r + iv[min(2, len(iv) - 1)], place((pc + iv[1]) % 12, r + 12)]
    if len(iv) > 3:
        v.append(place((pc + iv[3]) % 12, r + 12))
    return v


def bass_off(name, off):
    """贝斯音型里的音程：数字是半音；"3"/"5"/"7" 取当前和弦的三音/五音/七音（没有七音就用八度）"""
    if not isinstance(off, str):
        return off
    iv = parse(name)[1]
    return {"3": iv[1], "5": iv[min(2, len(iv) - 1)], "7": iv[3] if len(iv) > 3 else 12}[off]


# ---------------------------------------------------------------- 鼓

# open/shaker/ride：达到这个密度等级才出现（9 = 不用）
DRUMS = {
    "house":   dict(kick=(0, 4, 8, 12), kv=0.95, hat="off", open=3, shaker=2, ride=9, clap=(4, 12), cp=39, cv=0.76, perc=[]),
    "dub":     dict(kick=(0, 4, 8, 12), kv=0.90, hat="dub", open=3, shaker=2, ride=9, clap=(12,), cp=39, cv=0.42, perc=[(7, 37, 0.3)]),
    "tech":    dict(kick=(0, 4, 8, 12), kv=0.96, hat="16", open=1, shaker=2, ride=9, clap=(4, 12), cp=39, cv=0.78,
                    perc=[(3, 63, 0.42), (9, 62, 0.36), (14, 63, 0.46)]),
    "techno":  dict(kick=(0, 4, 8, 12), kv=1.00, hat="16", open=1, shaker=9, ride=2, clap=(4, 12), cp=39, cv=0.72, perc=[]),
    "melodic": dict(kick=(0, 4, 8, 12), kv=0.96, hat="off", open=2, shaker=1, ride=3, clap=(4, 12), cp=39, cv=0.66, perc=[]),
    "minimal": dict(kick=(0, 4, 8, 12), kv=0.94, hat="16", open=3, shaker=9, ride=9, clap=(12,), cp=39, cv=0.5,
                    perc=[(3, 37, 0.4), (10, 37, 0.34), (13, 37, 0.3)]),
    "soft":    dict(kick=(0, 4, 8, 12), kv=0.82, hat="8", open=9, shaker=9, ride=9, clap=(4, 12), cp=37, cv=0.44, perc=[]),
    "lofi":    dict(kick=(0, 4, 8, 12), kv=0.86, hat="off", open=3, shaker=2, ride=9, clap=(4, 12), cp=39, cv=0.6, perc=[(15, 37, 0.3)]),
    "ambient": dict(kick=(0, 8), kv=0.7, hat="8", open=9, shaker=9, ride=9, clap=(12,), cp=37, cv=0.32, perc=[]),
}


def drums(t, style, lvl, b):
    D, k, h, c = DRUMS[style], t["kick"], t["hats"], t["clap"]
    for s in D["kick"]:
        k.add(b, s, 36, 1, D["kv"])
    for s in range(16):
        off = s % 4 == 2
        if D["hat"] == "16":
            h.add(b, s, 42, 1, 0.5 if off else 0.25, 0.05)
        elif D["hat"] == "off":
            if off:
                h.add(b, s, 42, 1, 0.6, 0.05)
            elif s % 2 == 1 and lvl >= 1:
                h.add(b, s, 42, 1, 0.22, 0.05)
        elif D["hat"] == "dub":
            if off:
                h.add(b, s, 42, 1, 0.46, 0.05)
            elif s % 2 == 1 and b % 2 == 1 and lvl >= 1:
                h.add(b, s, 42, 1, 0.15, 0.04)
        elif D["hat"] == "8" and s % 2 == 0:
            h.add(b, s, 70, 1, 0.3 if off else 0.18, 0.04)
        if lvl >= D["open"] and off:
            h.add(b, s, 46, 1.5, 0.42, 0.04)
        if lvl >= D["shaker"]:
            h.add(b, s, 70, 1, 0.28 if off else 0.16, 0.04)
        if lvl >= D["ride"] and s % 4 == 0:
            h.add(b, s, 51, 1, 0.3, 0.04)
    if b % 4 == 3 and lvl < D["open"] and D["open"] < 9:
        h.add(b, 14, 46, 2, 0.45)
    for s in D["clap"]:
        c.add(b, s, D["cp"], 1, D["cv"])
    if lvl >= 1:
        for s, p, v in D["perc"]:
            c.add(b, s, p, 1, v, 0.05)
        if b % 8 == 7 and style != "ambient":           # 每八小节一个小过门
            for s in (13, 14, 15):
                c.add(b, s, 38, 1, 0.34 + 0.08 * (s - 13))
    if lvl == 3 and b % 4 == 1:
        c.add(b, 15, 37, 1, 0.4)


# ---------------------------------------------------------------- 写一段

def arp(steps, order, dur=1.4, vel=0.5, oct=12):
    return {"arp": steps, "order": order, "dur": dur, "vel": vel, "oct": oct}


def per_bar(spec, b):
    """音型可以是一个小节的列表，也可以是按小节轮换的多个列表"""
    if spec and isinstance(spec[0], list):
        return spec[b % len(spec)]
    return spec


def compose(S, sec):
    bars = S.get("bars", 16)
    t = {s: Track(swing=S.get("swing", 0), seed=S["seed"] + i + 100 * SECTIONS.index(sec)) for i, s in enumerate(STEMS)}
    prog = S["prog"][sec]
    span = bars // len(prog)
    lvl = LEVEL[sec]
    acount = {"chords": 0, "lead": 0}
    X = S.get("expr", {})                                     # 各分轨的逐音符表情

    def play(stem, spec, name, b):
        voic = stab_v(name, S.get("stab_lo", 55))
        if isinstance(spec, dict) and "arp" in spec:          # 跟着和弦走的琶音
            for s in spec["arp"]:
                p = voic[spec["order"][acount[stem] % len(spec["order"])] % len(voic)] + spec["oct"]
                acount[stem] += 1
                t[stem].add(b, s, p, spec["dur"], spec["vel"] + (0.08 if s % 4 == 2 else 0), 0.05, X.get(stem))
        elif isinstance(spec, dict):                          # 写好的旋律
            m = spec["motif"]
            up = 12 if spec.get("up") and b % 8 >= 4 else 0
            for n in m[b % len(m)]:
                t[stem].add(b, n[0], midi(n[1]) + up, n[2], n[3] if len(n) > 3 else spec.get("vel", 0.55), 0.05, X.get(stem))
        else:                                                 # 和弦节奏
            for s, d, v in per_bar(spec, b):
                t[stem].chord(b, s, voic, d, v, 0.04, X.get(stem))

    for b in range(bars):
        name = prog[b // span]
        drums(t, S["drums"], lvl, b)
        root = place(parse(name)[0], S.get("bass_lo", 29))
        for s, d, v, off in per_bar(S["bass"][sec], b):
            t["bass"].add(b, s, root + bass_off(name, off), d, v, 0.04, X.get("bass"))
        play("chords", S["chords"][sec], name, b)
        play("lead", S["lead"][sec], name, b)
        if b % span == 0:
            t["pad"].chord(b, 0, pad_v(name, S.get("pad_lo", 43)), span * 16 - 1, 0.5, 0.0, X.get("pad"))
        if b % 4 == 0:
            t["tex"].add(b, 0, S["tex"], min(4, bars) * 16 - 1, 0.42)
    return t


ROLL = [(s, 0.8, (0.6, 0.75, 0.9)[s % 4 - 1], 0) for s in range(16) if s % 4]            # 滚动的十六分贝斯（让开底鼓）
ROLL8 = [(s, 0.8, (0.6, 0.75, 0.9)[s % 4 - 1], 12 if s in (7, 15) else 0) for s in range(16) if s % 4]
OFF8 = [(2, 1.6, 0.8, 0), (6, 1.6, 0.75, 0), (10, 1.6, 0.8, 0), (14, 1.6, 0.75, 0)]      # 反拍八分
HOLD = [(0, 14, 0.45)]
S16 = list(range(16))
S8 = [0, 2, 4, 6, 8, 10, 12, 14]
DOT = [0, 3, 6, 8, 11, 14]


def K(preset, **kw):
    return P("drum.analog808style:drums:" + preset, **kw)


# ---------------------------------------------------------------- 十首曲子

def songs():
    L = []

    # 1 暖流：deep house，A 小调
    m_a = [[(0, "E5", 2), (3, "D5", 1), (6, "C5", 3), (12, "A4", 3)], [(2, "C5", 2), (6, "D5", 2), (10, "E5", 4)],
           [(0, "G5", 2), (3, "E5", 1), (6, "D5", 3), (12, "C5", 2)], [(4, "A4", 3), (10, "C5", 2), (14, "D5", 2)]]
    m_b = [[(0, "A4", 3), (4, "C5", 2), (8, "E5", 4)], [(0, "D5", 2), (3, "B4", 1), (6, "G4", 4), (12, "A4", 2)],
           [(2, "G5", 2), (6, "E5", 2), (10, "D5", 3)], [(0, "C5", 3), (6, "B4", 2), (10, "A4", 5)]]
    L.append(dict(
        id="deep-house", delay={"lead": (0.75, 0.35, 0.25)}, name="暖流", style="Deep House", bpm=120, key="A", scale="minor", rootHz=110.0, swing=28, seed=11,
        drums="house", tex="A4",
        prog={"a": ["Am9", "Fmaj9", "Dm9", "Em7"] * 2, "b": ["Fmaj9", "G6", "Em7", "Am9", "Fmaj9", "G6", "Cmaj9", "Em7"],
              "c": ["Dm9", "Am9", "Fmaj9", "Em7"], "d": ["Am9", "Fmaj9", "Dm9", "Em7", "Am9", "Fmaj9", "G6", "Em7"]},
        bass={"a": [(2, 1.5, 0.85, 0), (6, 1, 0.7, 0), (10, 2, 0.85, 12), (13, 1, 0.6, 0), (15, 1, 0.7, 0)],
              "b": [(0, 2, 0.85, 0), (3, 1, 0.6, 0), (6, 1.5, 0.75, 7), (10, 2, 0.8, 0), (14, 1, 0.65, 12)],
              "c": [(0, 6, 0.8, 0), (10, 4, 0.6, 0)],
              "d": [(2, 1, 0.85, 0), (3, 1, 0.6, 12), (6, 1, 0.75, 0), (7, 1, 0.6, 0), (10, 2, 0.85, 12), (13, 1, 0.65, 7), (15, 1, 0.7, 0)]},
        chords={"a": [(3, 2, 0.62), (6, 2, 0.5), (11, 2, 0.66)], "b": [(0, 3, 0.6), (7, 2, 0.5), (10, 2, 0.6)], "c": HOLD,
                "d": [(3, 2, 0.62), (6, 2, 0.5), (11, 2, 0.66), (14, 1, 0.45)]},
        lead={"a": {"motif": m_a}, "b": {"motif": m_b}, "c": arp(DOT, [0, 1, 2, 3, 2, 1], 2, 0.42), "d": {"motif": m_a, "up": True}},
        patches={"kick": K("classic_kit", bd_decayMs=320, bd_click=0.35), "hats": K("classic_kit"), "clap": K("classic_kit"),
                 "bass": P("synth.subtractive:bass:sub_round"), "chords": P("synth.subtractive:keys:ep_keys"),
                 "pad": P("synth.subtractive:pad:warm_pad"), "lead": P("synth.subtractive:pluck:mallet"),
                 "tex": P("synth.subtractive:pad:noise_air")},
        fx={"clap": rev(0.18, 1.2), "chords": rev(0.25, 2.2), "pad": rev(0.35, 4), "lead": rev(0.4, 3.5)},
        auto={"tex": (500, 2600, 16)}))

    # 2 深水：dub techno，D 小调
    bells = [[] for _ in range(16)]
    for b, n in {1: [(4, "A5", 6)], 3: [(10, "F5", 6)], 5: [(4, "D6", 6)], 7: [(0, "C6", 4), (8, "A5", 8)], 9: [(4, "D6", 6)],
                 11: [(10, "Bb5", 6)], 13: [(4, "G5", 6)], 15: [(0, "E5", 4), (8, "A5", 8)]}.items():
        bells[b] = n
    bells_b = [[], [(4, "G5", 6)], [], [(10, "Bb5", 6)], [], [(4, "D6", 6)], [], [(0, "A5", 4), (8, "F5", 8)]]
    bells_d = [[(4, "A5", 6)], [(10, "F5", 6)], [(4, "D6", 6)], [(0, "C6", 4), (8, "A5", 8)],
               [(4, "D6", 6)], [(10, "A5", 6)], [(4, "F5", 6)], [(0, "E5", 4), (8, "A5", 8)]]
    dub = [(2, 1.5, 0.72), (5, 1.5, 0.4), (11, 1.5, 0.62), (14, 1.5, 0.34)]
    L.append(dict(
        id="dub-techno", delay={"chords": (0.75, 0.55, 0.4), "lead": (1.5, 0.45, 0.35)}, name="深水", style="Dub Techno", bpm=118, key="D", scale="minor", rootHz=146.83, swing=14, seed=31,
        drums="dub", tex="D4",
        prog={"a": ["Dm9", "Dm9", "Bbmaj7", "C69"], "b": ["Gm9", "Dm9", "Gm9", "Am7"], "c": ["Bbmaj7", "Dm9"],
              "d": ["Dm9", "Bbmaj7", "Gm9", "C69"]},
        bass={"a": [(0, 3, 0.85, 0), (7, 1, 0.6, 0), (10, 2, 0.75, 0)], "b": [(0, 2, 0.85, 0), (6, 1, 0.6, 0), (8, 2, 0.75, 0), (14, 1, 0.55, 7)],
              "c": [(0, 8, 0.8, 0)], "d": [(0, 3, 0.85, 0), (7, 1, 0.6, 0), (10, 2, 0.75, 0), (14, 1, 0.6, 12)]},
        chords={"a": dub, "b": [(3, 1.5, 0.7), (6, 1.5, 0.4), (10, 1.5, 0.6)], "c": [(2, 1.5, 0.6), (10, 1.5, 0.35)],
                "d": dub + [(8, 1, 0.3)]},
        lead={"a": {"motif": bells, "vel": 0.5}, "b": {"motif": bells_b, "vel": 0.5}, "c": arp([0, 6, 12], [3, 1, 2, 0], 5, 0.4, 24),
              "d": {"motif": bells_d, "vel": 0.5}},
        patches={"kick": K("deep_kit", bd_decayMs=420), "hats": K("deep_kit"), "clap": K("deep_kit"),
                 "bass": P("synth.moogish:bass:sub_ladder"), "chords": P("synth.subtractive:keys:chord_stab", amp_releaseMs=380),
                 "pad": P("synth.subtractive:pad:dark_pad"), "lead": P("synth.fm:bell:glass_bell"),
                 "tex": P("synth.subtractive:pad:noise_air")},
        fx={"clap": rev(0.4, 3), "chords": rev(0.45, 5, 0.85), "pad": rev(0.4, 5), "lead": rev(0.5, 5)},
        auto={"chords": (520, 2800, 16), "tex": (400, 2200, 8)}))

    # 3 定焦：tech house，F 小调
    bounce = [(2, 0.9, 0.8, 0), (3, 0.9, 0.6, 0), (6, 0.9, 0.75, "3"), (7, 0.9, 0.6, 0), (10, 0.9, 0.8, 0), (11, 0.9, 0.65, "7"),
              (14, 0.9, 0.75, 7), (15, 0.9, 0.65, "7")]
    L.append(dict(
        id="tech-house", delay={"lead": (0.75, 0.3, 0.2)}, name="定焦", style="Tech House", bpm=124, key="F", scale="minor", rootHz=174.61, swing=18, seed=51,
        drums="tech", tex="F4", bass_lo=36,
        prog={"a": ["Fm7", "Fm7", "Fm7", "Dbmaj7"], "b": ["Bbm7", "Fm7", "Bbm7", "Cm7"], "c": ["Dbmaj7", "Ebsus4", "Fm7", "Fm7"],
              "d": ["Fm7", "Abmaj7", "Bbm7", "Dbmaj7"]},
        bass={"a": bounce, "b": [(2, 0.9, 0.8, 0), (5, 0.9, 0.6, 0), (6, 0.9, 0.75, 12), (10, 0.9, 0.8, 0), (13, 0.9, 0.65, 7), (14, 0.9, 0.7, "7")],
              "c": [(2, 2, 0.75, 0), (10, 2, 0.7, 0)], "d": bounce + [(13, 0.9, 0.55, 12)]},
        chords={"a": [[(10, 1.2, 0.62)], [(3, 1.2, 0.5), (10, 1.2, 0.62)]], "b": [(2, 1.2, 0.6), (11, 1.2, 0.55)], "c": [(0, 12, 0.45)],
                "d": [(3, 1.2, 0.55), (6, 1.2, 0.45), (10, 1.2, 0.62)]},
        lead={"a": arp(DOT, [0, 1, 2, 0, 3, 2], 1.4, 0.55), "b": arp([0, 2, 5, 8, 10, 13], [2, 0, 1, 3, 1, 0], 1.4, 0.55),
              "c": arp([0, 6, 12], [0, 2, 1], 3, 0.42), "d": arp([0, 3, 6, 8, 11, 13, 14], [0, 1, 2, 3, 2, 1, 3], 1.2, 0.58)},
        patches={"kick": K("tight_kit"), "hats": K("tight_kit"), "clap": K("tight_kit"), "bass": P("synth.subtractive:bass:pluck_bass"),
                 "chords": P("synth.subtractive:keys:chord_stab"), "pad": P("synth.waveform:pad:soft_tri_pad"),
                 "lead": P("synth.moogish:pluck:ladder_pluck"), "tex": P("synth.subtractive:pad:noise_air")},
        fx={"clap": rev(0.15, 1.0), "chords": rev(0.3, 2.2), "pad": rev(0.3, 4), "lead": rev(0.3, 2.5)},
        auto={"lead": (700, 3200, 8), "tex": (500, 2500, 16)}))

    # 4 引擎：techno，E 弗里几亚
    A = 0.85
    acid_a = [(0, "E2", A), (1, "E3", A), (2, "E2", A, 0.7), (3, "G2", A), (5, "E2", A), (6, "E3", 1.7, 0.7), (8, "B2", A), (10, "E2", A, 0.7),
              (11, "D3", A), (12, "E2", A), (14, "E3", A, 0.7), (15, "E2", A)]
    acid_b = [(0, "E2", A), (1, "E3", A), (2, "F2", A, 0.7), (3, "E2", A), (5, "G2", A), (6, "E3", 1.7, 0.7), (8, "F2", A), (10, "E2", A, 0.7),
              (11, "B2", A), (12, "D3", A), (14, "E3", A, 0.7), (15, "F3", A)]
    acid_c = [(0, "E2", A), (2, "E2", A, 0.7), (3, "E3", A), (4, "D3", A), (6, "E2", A, 0.7), (7, "G2", A), (8, "E3", 1.7), (11, "E2", A),
              (12, "A2", A), (14, "E2", A, 0.7), (15, "B2", A)]
    acid_d = [(0, "E2", A), (1, "F2", A), (3, "E2", A), (4, "E3", A), (6, "D3", A, 0.7), (8, "E2", A), (9, "G2", A), (11, "A2", A),
              (12, "E3", A), (14, "D3", A, 0.7), (15, "C3", A)]
    L.append(dict(
        id="peak-techno", delay={"chords": (0.75, 0.4, 0.3)}, name="引擎", style="Techno", bpm=132, key="E", scale="phrygian", rootHz=164.81, seed=71,
        drums="techno", tex="E4", bass_lo=28, pad_lo=40,
        prog={"a": ["Em", "Em", "Em", "F"] * 2, "b": ["Em", "Dm", "Em", "F", "Em", "Dm", "Am", "F"], "c": ["Am", "F", "Em", "Em"],
              "d": ["Em", "Em", "Em", "F", "Em", "Em", "Dm", "F"]},
        bass={"a": ROLL, "b": ROLL8, "c": [(2, 1, 0.7, 0), (6, 1, 0.7, 0), (10, 1, 0.7, 0), (14, 1, 0.7, 0)], "d": ROLL8},
        chords={"a": [[], [(3, 1, 0.6), (10, 1, 0.66)]], "b": [(3, 1, 0.6), (10, 1, 0.66)], "c": [(0, 8, 0.4)],
                "d": [(3, 1, 0.6), (6, 1, 0.45), (10, 1, 0.66)]},
        lead={"a": {"motif": [acid_a, acid_b]}, "b": {"motif": [acid_c, acid_d]},
              "c": {"motif": [[(0, "E2", 2), (8, "E3", 2)], [(0, "E2", 2), (6, "G2", 1), (12, "F2", 2)]]},
              "d": {"motif": [acid_a, acid_b, acid_a, acid_d], "up": True}},
        patches={"kick": K("punchy_kit"), "hats": K("tight_kit"), "clap": K("tight_kit"),
                 "bass": P("synth.moogish:bass:ladder_bass", amp_releaseMs=40), "chords": P("synth.subtractive:keys:chord_stab"),
                 "pad": P("synth.subtractive:pad:dark_pad"), "lead": P("synth.moogish:bass:acid_ladder"),
                 "tex": P("synth.subtractive:pad:noise_air")},
        fx={"clap": rev(0.2, 1.4), "chords": rev(0.35, 3), "pad": rev(0.35, 5)},
        auto={"lead": (320, 3600, 8), "tex": (600, 4000, 8)}))

    # 5 晚潮：ambient house，G 大调
    m_a = [[(0, "B4", 4), (8, "D5", 6)], [(4, "E5", 4), (12, "D5", 4)], [(0, "G5", 6), (10, "E5", 4)], [(6, "D5", 3), (12, "B4", 4)],
           [(0, "A4", 4), (8, "B4", 6)], [(4, "D5", 4), (12, "E5", 4)], [(0, "G5", 6), (10, "D5", 4)], [(8, "B4", 8)]]
    m_b = [[(0, "E5", 4), (8, "G5", 6)], [(4, "E5", 4), (12, "D5", 4)], [(0, "A5", 6), (10, "F#5", 4)], [(6, "E5", 3), (12, "D5", 4)],
           [(0, "D5", 4), (8, "F#5", 6)], [(4, "B4", 8)], [(0, "G5", 6), (10, "B4", 4)], [(8, "E5", 8)]]
    L.append(dict(
        id="ambient-house", delay={"lead": (1.5, 0.4, 0.3)}, name="晚潮", style="Ambient House", bpm=110, key="G", scale="major", rootHz=98.0, swing=20, seed=91,
        drums="soft", tex="G4", bass_lo=36,
        prog={"a": ["Gmaj9", "Em9", "Cmaj9", "D69"] * 2, "b": ["Cmaj9", "D69", "Bm7", "Em9", "Cmaj9", "D69", "Gmaj9", "Gmaj9"],
              "c": ["Em9", "Cmaj9"], "d": ["Gmaj9", "Bm7", "Cmaj9", "D69", "Em9", "Bm7", "Cmaj9", "D69"]},
        bass={"a": [(0, 6, 0.8, 0), (10, 4, 0.65, 0)], "b": [(0, 4, 0.8, 0), (6, 2, 0.6, 7), (10, 4, 0.65, 0)], "c": [(0, 12, 0.7, 0)],
              "d": [(0, 3, 0.8, 0), (4, 2, 0.6, 12), (8, 2, 0.7, 0), (10, 4, 0.65, 7)]},
        chords={"a": [(0, 6, 0.52), (10, 3, 0.42)], "b": [(0, 4, 0.5), (6, 3, 0.4), (12, 3, 0.42)], "c": HOLD,
                "d": [(0, 3, 0.52), (4, 3, 0.4), (10, 3, 0.45)]},
        lead={"a": {"motif": m_a, "vel": 0.5}, "b": {"motif": m_b, "vel": 0.5}, "c": arp([0, 4, 8, 12], [0, 2, 1, 3], 3, 0.4),
              "d": {"motif": m_a, "vel": 0.5, "up": True}},
        patches={"kick": K("deep_kit", bd_decayMs=380), "hats": K("lofi_kit"), "clap": K("lofi_kit"),
                 "bass": P("synth.subtractive:bass:sub_round"), "chords": P("synth.subtractive:keys:ep_keys"),
                 "pad": P("synth.subtractive:pad:glass_pad"), "lead": P("synth.subtractive:pluck:mallet"),
                 "tex": P("synth.subtractive:pad:noise_air")},
        fx={"clap": rev(0.35, 2.5), "chords": rev(0.35, 3.5), "pad": rev(0.45, 6), "lead": rev(0.5, 5)},
        auto={"tex": (450, 2000, 16)}, mix={"kick": -2, "clap": -2}))

    # 6 星尘：melodic techno，C 小调
    m_a = [[(0, "G5", 6), (8, "Eb5", 6)], [(0, "D5", 10)], [(0, "G5", 6), (8, "Bb5", 4), (12, "G5", 4)], [(0, "C5", 12)],
           [(0, "Ab5", 6), (8, "Eb5", 6)], [(0, "C5", 10)], [(0, "Ab5", 6), (8, "C6", 4), (12, "Bb5", 4)], [(0, "G5", 12)],
           [(0, "G5", 6), (8, "Bb5", 6)], [(0, "Eb5", 10)], [(0, "D5", 6), (8, "Eb5", 4), (12, "G5", 4)], [(0, "Bb4", 12)],
           [(0, "F5", 6), (8, "D5", 6)], [(0, "Bb4", 10)], [(0, "D5", 6), (8, "F5", 4), (12, "Bb5", 4)], [(0, "G5", 12)]]
    L.append(dict(
        id="melodic-techno", delay={"lead": (0.75, 0.4, 0.3), "chords": (0.5, 0.25, 0.15)}, name="星尘", style="Melodic Techno", bpm=122, key="C", scale="minor", rootHz=130.81, seed=111,
        drums="melodic", tex="C4", bass_lo=31,
        prog={"a": ["Cm", "Abmaj7", "Ebmaj7", "Bb"], "b": ["Fm7", "Abmaj7", "Cm", "Gm7"], "c": ["Abmaj7", "Bb", "Cm", "Cm"],
              "d": ["Cm", "Abmaj7", "Ebmaj7", "Gm7"]},
        bass={"a": [(2, 1.5, 0.8, 0), (6, 1.5, 0.75, 0), (10, 1.5, 0.8, 0), (14, 1.5, 0.75, 0)],
              "b": [(2, 1, 0.8, 0), (3, 1, 0.55, 0), (6, 1.5, 0.75, 0), (10, 1, 0.8, 0), (11, 1, 0.55, 12), (14, 1.5, 0.75, 0)],
              "c": [(0, 14, 0.7, 0)], "d": ROLL8},
        chords={"a": arp(S16, [0, 1, 2, 1], 0.9, 0.45, 0), "b": arp(DOT, [0, 2, 1, 2], 1.4, 0.5, 0), "c": HOLD,
                "d": arp(S16, [0, 1, 2, 1, 2, 1], 0.9, 0.48, 0)},
        lead={"a": {"motif": m_a, "vel": 0.5}, "b": arp([0, 6, 12], [2, 1, 0, 1], 5, 0.45), "c": arp(DOT, [0, 1, 2], 2, 0.4),
              "d": {"motif": m_a, "vel": 0.55}},
        patches={"kick": K("punchy_kit"), "hats": K("tight_kit"), "clap": K("tight_kit"), "bass": P("synth.moogish:bass:fat_ladder_bass"),
                 "chords": P("synth.subtractive:arp:arp_saw"), "pad": P("synth.moogish:pad:ladder_pad"),
                 "lead": P("synth.subtractive:lead:soft_lead"), "tex": P("synth.subtractive:pad:noise_air")},
        fx={"clap": rev(0.25, 1.8), "chords": rev(0.35, 3), "pad": rev(0.4, 5), "lead": rev(0.45, 4.5)},
        auto={"chords": (600, 3800, 16), "tex": (500, 3000, 8)}))

    # 7 远山：progressive house，B 小调
    m_a = [[(0, "F#5", 8), (8, "D5", 8)], [(0, "B4", 12)], [(0, "G5", 8), (8, "F#5", 8)], [(0, "D5", 12)],
           [(0, "A5", 8), (8, "F#5", 8)], [(0, "D5", 12)], [(0, "E5", 8), (8, "C#5", 8)], [(0, "A4", 8), (8, "C#5", 6)],
           [(0, "F#5", 8), (8, "D5", 8)], [(0, "B4", 12)], [(0, "G5", 8), (8, "B5", 8)], [(0, "F#5", 12)],
           [(0, "G5", 8), (8, "E5", 8)], [(0, "B4", 12)], [(0, "A5", 8), (8, "F#5", 8)], [(0, "C#5", 12)]]
    L.append(dict(
        id="progressive-house", delay={"lead": (0.75, 0.4, 0.3), "chords": (0.75, 0.3, 0.2)}, name="远山", style="Progressive House", bpm=124, key="B", scale="minor", rootHz=123.47, seed=131,
        drums="house", tex="B3", bass_lo=31,
        prog={"a": ["Bm7", "Gmaj7", "D", "A", "Bm7", "Gmaj7", "Em7", "F#m7"], "b": ["Gmaj7", "A", "Bm7", "D", "Gmaj7", "A", "F#m7", "Bm7"],
              "c": ["Em7", "Gmaj7", "Bm7", "A"], "d": ["Bm7", "Gmaj7", "D", "A", "Bm7", "Gmaj7", "Em7", "F#m7"]},
        bass={"a": OFF8, "b": [(0, 1, 0.7, 0)] + OFF8[:3] + [(14, 1, 0.7, 7)], "c": [(0, 8, 0.7, 0), (8, 6, 0.6, 0)],
              "d": [(2, 1, 0.8, 0), (3, 1, 0.6, 12), (6, 1.6, 0.75, 0), (10, 1, 0.8, 0), (11, 1, 0.6, 12), (14, 1.6, 0.75, 0)]},
        chords={"a": arp([0, 3, 6, 9, 12, 14], [0, 1, 2, 3, 2, 1], 1.5, 0.5, 0), "b": arp(S8, [0, 2, 1, 3], 1.4, 0.48, 0), "c": HOLD,
                "d": arp(S16, [0, 1, 2, 3], 0.9, 0.46, 0)},
        lead={"a": {"motif": m_a, "vel": 0.5}, "b": arp([0, 6, 12], [3, 2, 1, 2], 5, 0.42), "c": arp([0, 4, 8, 12], [0, 1, 2, 3], 3, 0.4),
              "d": {"motif": m_a, "vel": 0.55}},
        patches={"kick": K("classic_kit"), "hats": K("bright_kit"), "clap": K("bright_kit"), "bass": P("synth.subtractive:bass:synthwave_bass"),
                 "chords": P("synth.subtractive:pluck:bright_pluck"), "pad": P("synth.subtractive:pad:warm_pad"),
                 "lead": P("synth.subtractive:lead:saw_lead"), "tex": P("synth.subtractive:pad:noise_air")},
        fx={"clap": rev(0.22, 1.6), "chords": rev(0.4, 3.5), "pad": rev(0.4, 5), "lead": rev(0.45, 4)},
        auto={"lead": (900, 3000, 16), "tex": (500, 2800, 16)}))

    # 8 脉冲：minimal techno，G 小调
    L.append(dict(
        id="minimal-techno", delay={"lead": (0.75, 0.45, 0.35), "chords": (1.5, 0.4, 0.3)}, name="脉冲", style="Minimal Techno", bpm=126, key="G", scale="minor", rootHz=98.0, swing=10, seed=151,
        drums="minimal", tex="G4", bass_lo=31,
        prog={"a": ["Gm7", "Gm7", "Gm7", "Ebmaj7"], "b": ["Gm7", "Cm7", "Gm7", "Dm7"], "c": ["Ebmaj7", "Cm7"],
              "d": ["Gm7", "Ebmaj7", "Cm7", "Dm7"]},
        bass={"a": [(3, 1, 0.8, 0), (6, 1, 0.6, 0), (11, 1, 0.8, 0), (14, 1, 0.65, 12)],
              "b": [(2, 1, 0.75, 0), (3, 1, 0.8, 0), (8, 1, 0.6, 0), (11, 1, 0.8, 0), (13, 1, 0.6, 7)],
              "c": [(0, 4, 0.7, 0), (11, 1, 0.6, 0)],
              "d": [(2, 1, 0.7, 0), (3, 1, 0.8, 0), (6, 1, 0.6, 0), (7, 1, 0.6, 12), (11, 1, 0.8, 0), (14, 1, 0.65, 12), (15, 1, 0.6, 0)]},
        chords={"a": [[(7, 1, 0.55)], [(7, 1, 0.55), (14, 1, 0.4)]], "b": [(2, 1, 0.5), (7, 1, 0.55), (13, 1, 0.4)], "c": [(0, 10, 0.4)],
                "d": [(2, 1, 0.5), (7, 1, 0.55), (10, 1, 0.4), (14, 1, 0.45)]},
        lead={"a": arp([0, 3, 6, 10, 13], [0, 2, 1], 1.2, 0.5), "b": arp([0, 2, 5, 8, 10, 13], [2, 0, 1, 3], 1.2, 0.5),
              "c": arp([0, 8], [0, 3], 4, 0.4), "d": arp(DOT, [0, 2, 1, 3], 1.2, 0.55)},
        patches={"kick": K("tight_kit"), "hats": K("tight_kit"), "clap": K("tight_kit"), "bass": P("synth.waveform:bass:square_sub"),
                 "chords": P("synth.waveform:keys:sine_keys"), "pad": P("synth.subtractive:pad:dark_pad"),
                 "lead": P("synth.waveform:pluck:saw_pluck"), "tex": P("synth.subtractive:pad:noise_air")},
        fx={"clap": rev(0.3, 2), "chords": rev(0.4, 3), "pad": rev(0.35, 5), "lead": rev(0.4, 3)},
        auto={"tex": (500, 3200, 8)}))

    # 9 旧磁带：lo-fi house，降 E 大调
    m_a = [[(0, "G5", 3), (4, "Bb5", 2), (8, "G5", 4)], [(2, "F5", 2), (6, "Eb5", 6)], [(0, "Eb5", 3), (4, "G5", 2), (8, "D5", 4)],
           [(2, "C5", 2), (6, "Eb5", 6)], [(0, "C5", 3), (4, "Eb5", 2), (8, "G5", 4)], [(2, "F5", 2), (6, "Eb5", 6)],
           [(0, "D5", 3), (4, "F5", 2), (8, "Bb5", 4)], [(2, "G5", 2), (6, "F5", 6)]]
    L.append(dict(
        id="lofi-house", delay={"lead": (0.75, 0.3, 0.22)}, name="旧磁带", style="Lo-fi House", bpm=112, key="Eb", scale="major", rootHz=155.56, swing=34, seed=171,
        drums="lofi", tex="Eb4", bass_lo=31,
        prog={"a": ["Ebmaj9", "Cm9", "Abmaj9", "Bb69"] * 2, "b": ["Abmaj9", "Gm7", "Cm9", "Bb69", "Abmaj9", "Gm7", "Fm9", "Bb69"],
              "c": ["Fm9", "Cm9"], "d": ["Ebmaj9", "Gm7", "Abmaj9", "Bb69", "Cm9", "Gm7", "Abmaj9", "Bb69"]},
        bass={"a": [(0, 3, 0.8, 0), (6, 1, 0.6, 0), (8, 2, 0.75, 0), (13, 1, 0.55, 12)],
              "b": [(0, 2, 0.8, 0), (3, 1, 0.6, 7), (8, 3, 0.75, 0), (14, 1, 0.6, 0)], "c": [(0, 10, 0.7, 0)],
              "d": [(0, 2, 0.8, 0), (3, 1, 0.6, 12), (6, 1, 0.65, 0), (8, 2, 0.75, 0), (11, 1, 0.55, 7), (13, 1, 0.6, 12)]},
        chords={"a": [(0, 5, 0.55), (6, 3, 0.4), (11, 4, 0.5)], "b": [(0, 3, 0.5), (3, 3, 0.45), (8, 5, 0.5)], "c": HOLD,
                "d": [(0, 2, 0.55), (3, 2, 0.45), (6, 3, 0.4), (11, 4, 0.5)]},
        lead={"a": {"motif": m_a, "vel": 0.5}, "b": arp([0, 4, 7, 11], [3, 1, 2, 0], 3, 0.45), "c": arp([0, 8], [2, 0], 6, 0.4),
              "d": {"motif": m_a, "vel": 0.5, "up": True}},
        patches={"kick": K("lofi_kit"), "hats": K("lofi_kit"), "clap": K("lofi_kit"), "bass": P("synth.subtractive:bass:sub_round"),
                 "chords": P("synth.fm:keys:tine_piano"), "pad": P("synth.subtractive:pad:glass_pad"),
                 "lead": P("synth.subtractive:lead:soft_lead"), "tex": P("synth.subtractive:pad:noise_air")},
        fx={"clap": rev(0.3, 2), "chords": rev(0.35, 3), "pad": rev(0.45, 6), "lead": rev(0.45, 4)},
        auto={"tex": (400, 1800, 16)}, mix={"kick": -1}))

    # 10 眠：ambient，D 大调，60 BPM，每段 8 小节
    m_a = [[(4, "F#5", 8)], [(0, "A5", 10)], [(4, "D5", 8)], [(0, "F#5", 10)], [(4, "B5", 8)], [(0, "G5", 10)], [(4, "E5", 8)],
           [(0, "C#5", 6), (8, "E5", 8)]]
    L.append(dict(
        id="ambient", delay={"lead": (1.5, 0.5, 0.4), "chords": (3, 0.3, 0.2)}, name="眠", style="Ambient", bpm=60, key="D", scale="major", rootHz=146.83, seed=191, bars=8,
        drums="ambient", tex="D4", bass_lo=31,
        prog={"a": ["Dmaj9", "Bm7", "Gmaj9", "A69"], "b": ["Gmaj9", "Dmaj9", "Em9", "A69"], "c": ["Bm7", "Gmaj9"],
              "d": ["Dmaj9", "F#m7", "Gmaj9", "A69"]},
        bass={"a": [(0, 14, 0.75, 0)], "b": [(0, 8, 0.75, 0), (8, 6, 0.6, 7)], "c": [(0, 15, 0.7, 0)], "d": [(0, 8, 0.75, 0), (10, 4, 0.6, 0)]},
        chords={"a": [(0, 10, 0.45)], "b": [(0, 6, 0.45), (8, 6, 0.38)], "c": HOLD, "d": [(0, 4, 0.45), (6, 4, 0.38), (12, 3, 0.38)]},
        lead={"a": {"motif": m_a, "vel": 0.45}, "b": arp([0, 8], [3, 1, 2, 0], 6, 0.4), "c": arp([4], [2, 0, 3, 1], 10, 0.38),
              "d": {"motif": m_a, "vel": 0.45}},
        patches={"kick": K("deep_kit", bd_decayMs=420), "hats": K("lofi_kit"), "clap": K("lofi_kit"),
                 "bass": P("synth.subtractive:bass:sub_round"), "chords": P("synth.subtractive:keys:ep_keys"),
                 "pad": P("synth.subtractive:pad:warm_pad"), "lead": P("synth.fm:bell:glass_bell"),
                 "tex": P("synth.subtractive:pad:noise_air")},
        fx={"clap": rev(0.45, 4), "chords": rev(0.45, 5), "pad": rev(0.5, 7), "lead": rev(0.55, 7)},
        auto={"tex": (350, 1500, 8)}, mix={"kick": -5, "hats": -4, "clap": -3}))

    # ---- techno 一组（用户偏好以 techno 为主）：从很静到很推，覆盖各个程序需要的唤醒度 ----
    air = {"clap": rev(0.4, 3), "chords": rev(0.5, 6, 0.85), "pad": rev(0.45, 6), "lead": rev(0.5, 6)}
    dubk = {"kick": K("deep_kit", bd_decayMs=420), "hats": K("deep_kit"), "clap": K("deep_kit")}
    tight = {"kick": K("tight_kit"), "hats": K("tight_kit"), "clap": K("tight_kit")}

    # 11 雾港：ambient techno，A 小调，108。鼓很轻，和弦是带回声的短音
    fog = [[], [(4, "E5", 6)], [], [(10, "C5", 6)], [], [(4, "A5", 6)], [], [(0, "G5", 4), (8, "E5", 8)]]
    fog_b = [[(4, "D5", 6)], [], [(10, "F5", 6)], [], [(4, "A5", 6)], [], [(0, "E5", 4), (8, "C5", 8)], []]
    L.append(dict(
        id="ambient-techno", delay={"chords": (0.75, 0.6, 0.45), "lead": (1.5, 0.5, 0.4)}, name="雾港", style="Ambient Techno", bpm=108,
        key="A", scale="minor", rootHz=110.0, swing=10, seed=211, drums="dub", tex="A4",
        prog={"a": ["Am9", "Am9", "Fmaj7", "G69"], "b": ["Dm9", "Am9", "Fmaj7", "Em7"], "c": ["Fmaj7", "Am9"], "d": ["Am9", "Fmaj7", "Dm9", "G69"]},
        bass={"a": [(0, 4, 0.8, 0), (10, 2, 0.6, 0)], "b": [(0, 3, 0.8, 0), (8, 2, 0.6, 0), (14, 1, 0.5, 7)], "c": [(0, 10, 0.75, 0)],
              "d": [(0, 4, 0.8, 0), (7, 1, 0.55, 0), (10, 2, 0.7, 0)]},
        chords={"a": [[(2, 1.5, 0.6), (11, 1.5, 0.45)], [(6, 1.5, 0.5)]], "b": [(3, 1.5, 0.6), (10, 1.5, 0.5)], "c": [(2, 1.5, 0.5)],
                "d": [(2, 1.5, 0.62), (5, 1.5, 0.36), (11, 1.5, 0.52)]},
        lead={"a": {"motif": fog, "vel": 0.45}, "b": {"motif": fog_b, "vel": 0.45}, "c": arp([0, 8], [2, 0, 1], 6, 0.35, 24),
              "d": {"motif": fog, "vel": 0.5, "up": True}},
        patches={**dubk, "bass": P("synth.moogish:bass:sub_ladder"), "chords": P("synth.subtractive:keys:chord_stab", amp_releaseMs=420),
                 "pad": P("synth.subtractive:pad:warm_pad"), "lead": P("synth.fm:bell:glass_bell"), "tex": P("synth.subtractive:pad:noise_air")},
        fx=air, auto={"chords": (450, 2200, 16), "tex": (350, 1800, 8)}, mix={"kick": -3, "hats": -3, "clap": -3}))

    # 12 回声室：dub techno，G 小调，116
    L.append(dict(
        id="dub-chamber", delay={"chords": (0.75, 0.62, 0.5), "lead": (0.5, 0.45, 0.3)}, name="回声室", style="Dub Techno", bpm=116,
        key="G", scale="minor", rootHz=98.0, swing=16, seed=231, drums="dub", tex="G4", bass_lo=31,
        prog={"a": ["Gm9", "Gm9", "Ebmaj7", "Dm7"], "b": ["Cm9", "Gm9", "Cm9", "Dm7"], "c": ["Ebmaj7", "Gm9"], "d": ["Gm9", "Ebmaj7", "Cm9", "Dm7"]},
        bass={"a": [(0, 3, 0.85, 0), (6, 1, 0.6, 0), (11, 2, 0.75, 0)], "b": [(0, 2, 0.85, 0), (7, 1, 0.6, 0), (10, 2, 0.75, 0), (14, 1, 0.55, 12)],
              "c": [(0, 8, 0.8, 0)], "d": [(0, 3, 0.85, 0), (6, 1, 0.6, 0), (11, 2, 0.75, 0), (14, 1, 0.6, 7)]},
        chords={"a": dub, "b": [(3, 1.5, 0.7), (6, 1.5, 0.4), (11, 1.5, 0.6)], "c": [(2, 1.5, 0.55), (10, 1.5, 0.3)], "d": dub + [(8, 1, 0.3)]},
        lead={"a": arp([3, 11], [0, 2, 1, 3], 3, 0.4, 24), "b": arp([3, 7, 11], [2, 0, 3, 1], 3, 0.42, 24), "c": arp([0], [1, 3], 8, 0.35, 24),
              "d": arp([3, 7, 11, 14], [0, 2, 1, 3], 2.5, 0.45, 24)},
        patches={**dubk, "bass": P("synth.moogish:bass:sub_ladder"), "chords": P("synth.subtractive:keys:chord_stab", amp_releaseMs=340),
                 "pad": P("synth.subtractive:pad:dark_pad"), "lead": P("synth.waveform:keys:sine_keys"), "tex": P("synth.subtractive:pad:noise_air")},
        fx=air, auto={"chords": (480, 3000, 16), "tex": (400, 2400, 8)}))

    # 13 地下河：deep techno，E 小调，122
    L.append(dict(
        id="deep-techno", delay={"lead": (0.75, 0.45, 0.32), "chords": (1.5, 0.4, 0.3)}, name="地下河", style="Deep Techno", bpm=122,
        key="E", scale="minor", rootHz=164.81, swing=8, seed=251, drums="minimal", tex="E4", bass_lo=28,
        prog={"a": ["Em9", "Em9", "Cmaj7", "Em9"], "b": ["Am9", "Em9", "Cmaj7", "Bm7"], "c": ["Cmaj7", "Am9"], "d": ["Em9", "Cmaj7", "Am9", "Bm7"]},
        bass={"a": OFF8, "b": [(2, 1.6, 0.8, 0), (6, 1.6, 0.75, 0), (10, 1.6, 0.8, 0), (14, 0.9, 0.7, 12)], "c": [(0, 6, 0.7, 0), (10, 1.6, 0.6, 0)],
              "d": [(2, 1.6, 0.8, 0), (6, 1.6, 0.75, 0), (10, 1.6, 0.8, 0), (13, 0.9, 0.6, 7), (14, 0.9, 0.7, 0)]},
        chords={"a": [[(7, 1, 0.5)], [(7, 1, 0.5), (13, 1, 0.38)]], "b": [(3, 1, 0.5), (7, 1, 0.52), (13, 1, 0.4)], "c": HOLD,
                "d": [(3, 1, 0.5), (7, 1, 0.55), (10, 1, 0.4), (13, 1, 0.45)]},
        lead={"a": arp([0, 6, 11], [0, 2, 1], 1.6, 0.42), "b": arp([0, 3, 6, 11, 14], [2, 0, 1, 3], 1.4, 0.45), "c": arp([0, 8], [0, 3], 4, 0.36),
              "d": arp(DOT, [0, 2, 1, 3], 1.3, 0.5)},
        patches={**tight, "bass": P("synth.moogish:bass:sub_ladder"), "chords": P("synth.subtractive:keys:chord_stab", amp_releaseMs=260),
                 "pad": P("synth.subtractive:pad:dark_pad"), "lead": P("synth.waveform:pluck:saw_pluck"), "tex": P("synth.subtractive:pad:noise_air")},
        fx={"clap": rev(0.3, 2), "chords": rev(0.4, 4), "pad": rev(0.4, 6), "lead": rev(0.45, 4)}, auto={"lead": (500, 2600, 16), "tex": (500, 3000, 8)}))

    # 14 回路：hypnotic techno，C 小调，128。几乎不换和弦，靠滤波器慢慢开合
    L.append(dict(
        id="hypnotic-techno", delay={"lead": (0.75, 0.5, 0.35)}, name="回路", style="Hypnotic Techno", bpm=128,
        key="C", scale="minor", rootHz=130.81, seed=271, drums="techno", tex="C4", bass_lo=36, pad_lo=43,
        prog={"a": ["Cm7", "Cm7", "Cm7", "Cm7"], "b": ["Cm7", "Cm7", "Abmaj7", "Cm7"], "c": ["Abmaj7", "Fm7"], "d": ["Cm7", "Abmaj7", "Fm7", "Gm7"]},
        bass={"a": ROLL, "b": ROLL8, "c": [(2, 1, 0.7, 0), (6, 1, 0.7, 0), (10, 1, 0.7, 0), (14, 1, 0.7, 0)], "d": ROLL8},
        chords={"a": [[], [(10, 1, 0.5)]], "b": [(3, 1, 0.5), (10, 1, 0.55)], "c": [(0, 8, 0.4)], "d": [(3, 1, 0.55), (6, 1, 0.4), (10, 1, 0.6)]},
        lead={"a": arp([0, 3, 6, 9, 12, 15], [0, 1, 0, 2], 1.0, 0.45), "b": arp([0, 3, 6, 9, 12, 15], [0, 2, 1, 3], 1.0, 0.48),
              "c": arp([0, 6, 12], [0, 3], 2, 0.38), "d": arp(S8 + [3, 11], [0, 2, 1, 3, 2], 1.0, 0.52)},
        patches={"kick": K("punchy_kit"), "hats": K("tight_kit"), "clap": K("tight_kit"), "bass": P("synth.moogish:bass:ladder_bass", amp_releaseMs=40),
                 "chords": P("synth.subtractive:keys:chord_stab"), "pad": P("synth.subtractive:pad:dark_pad"),
                 "lead": P("synth.waveform:pluck:saw_pluck"), "tex": P("synth.subtractive:pad:noise_air")},
        fx={"clap": rev(0.2, 1.4), "chords": rev(0.35, 3), "pad": rev(0.35, 5), "lead": rev(0.35, 3)},
        auto={"lead": (380, 3800, 16), "tex": (600, 4000, 8)}))

    # 15 末班电车：Detroit 风格的 techno，D 小调，126。和弦短音推着走，旋律在上面
    tram_a = [[(0, "A5", 3), (6, "F5", 3), (12, "D5", 4)], [(4, "E5", 4), (10, "F5", 4)], [(0, "A5", 3), (6, "C6", 3), (12, "A5", 4)], [(2, "G5", 10)]]
    tram_b = [[(0, "D6", 4), (8, "C6", 4)], [(2, "A5", 6), (12, "F5", 4)], [(0, "G5", 4), (8, "A5", 4)], [(2, "E5", 10)]]
    L.append(dict(
        id="detroit-techno", delay={"lead": (0.75, 0.4, 0.28), "chords": (0.75, 0.35, 0.22)}, name="末班电车", style="Detroit Techno", bpm=126,
        key="D", scale="minor", rootHz=146.83, swing=6, seed=291, drums="melodic", tex="D4", bass_lo=26,
        prog={"a": ["Dm9", "Bbmaj7", "Gm9", "Am7"], "b": ["Gm9", "Dm9", "Bbmaj7", "C69"], "c": ["Bbmaj7", "Gm9"], "d": ["Dm9", "Bbmaj7", "Gm9", "C69"]},
        bass={"a": ROLL8, "b": ROLL, "c": [(0, 4, 0.7, 0), (10, 1.6, 0.6, 0)], "d": ROLL8},
        chords={"a": [(2, 1, 0.6), (5, 1, 0.42), (10, 1, 0.6), (13, 1, 0.42)], "b": [(2, 1, 0.6), (7, 1, 0.5), (10, 1, 0.6), (15, 1, 0.4)],
                "c": HOLD, "d": [(2, 1, 0.62), (5, 1, 0.45), (8, 1, 0.4), (10, 1, 0.62), (13, 1, 0.45)]},
        lead={"a": {"motif": tram_a, "vel": 0.5}, "b": {"motif": tram_b, "vel": 0.5}, "c": arp([0, 6, 12], [3, 1, 2, 0], 4, 0.4, 24),
              "d": {"motif": tram_a, "vel": 0.55, "up": True}},
        patches={"kick": K("punchy_kit"), "hats": K("tight_kit"), "clap": K("tight_kit"), "bass": P("synth.moogish:bass:ladder_bass", amp_releaseMs=60),
                 "chords": P("synth.subtractive:keys:chord_stab", amp_releaseMs=220), "pad": P("synth.subtractive:pad:warm_pad"),
                 "lead": P("synth.fm:bell:glass_bell"), "tex": P("synth.subtractive:pad:noise_air")},
        fx={"clap": rev(0.25, 1.8), "chords": rev(0.4, 3.5), "pad": rev(0.4, 6), "lead": rev(0.45, 4)},
        auto={"chords": (600, 3400, 16), "tex": (500, 3500, 8)}))
    return L


# ---------------------------------------------------------------- 渲染

# 各分轨的目标响度（均方根，dBFS）。渲染出来多响就量多响，再算出增益交给应用去乘：我自己定的平衡，未经试听。
TARGET = {"kick": -22, "hats": -32, "clap": -30, "bass": -22, "chords": -27, "pad": -28, "lead": -28, "tex": -36}


def build_song(S, sec, once=False, gains=None):
    """once=False：内容重复两遍，供预渲染取第二遍；once=True：只写一遍，是随 healing 文件发布的曲谱（引擎的 --loop 负责首尾衔接）。
    gains：各分轨的线性增益（balance() 量出来的），写进 gainDb，曲谱自带混音。"""
    reps = 1 if once else 2
    bars = S.get("bars", 16)
    length = bars * BAR
    t = compose(S, sec)
    tracks = []
    for stem in STEMS:
        gdb = -6 + (20 * math.log10(gains[STEMS.index(stem)]) if gains else 0)
        tr = {"id": stem, "name": stem, "role": stem, "patch": stem, "gainDb": round(max(-60, min(12, gdb)), 2),
              "clips": [{"atTick": 0, "lengthTicks": length, "repeat": reps, "notes": sorted(t[stem].notes, key=lambda n: n["tick"])}]}
        if stem in S.get("pan", {}):
            tr["pan"] = S["pan"][stem]
        if stem in ("kick", "hats", "clap"):
            tr["transposable"] = False
        if stem in S["fx"]:
            tr["fx"] = S["fx"][stem]
        if stem in S["auto"]:
            lo, hi, per = S["auto"][stem]
            tr["automation"] = sweep(lo, hi, bars, min(per, bars), reps=reps)
        tracks.append(tr)
    uses = sorted({"fx"} | ({"automation"} if S["auto"] else set()) | ({"expression"} if S.get("expr") else set()))
    return {"format": "agbsong", "formatVersion": "0.1.0", "uses": uses,
            "meta": {"title": f'{S["name"]} ({S["style"]}) · {sec}', "description": "声光疗愈的曲谱（一段，循环播放）。" if once else "声光疗愈的素材：内容重复两遍，取第二遍作为无缝循环。",
                     "license": "CC-BY-4.0"},
            "time": {"ppqn": PPQ, "bpm": S["bpm"], "meter": [4, 4], "stepsPerQuarter": 4, "lengthTicks": reps * length},
            "tuning": {"a4Hz": 440, "key": S["key"], "scale": S["scale"]}, "seed": 7,
            "patches": S["patches"], "tracks": tracks, "master": {"gainDb": -5, "limiter": "soft"}}


def delay(x, d, fb, mix, damp=0.35):
    """节拍同步的反馈延迟，回声逐次变暗。a-music 的离线渲染器只有混响（和吉他音箱），延迟在这里后期加。"""
    n = len(x)
    w = [0.0] * n          # 湿信号
    lp = [0.0] * n         # 湿信号过一阶低通，用作反馈
    out = array("h", x)
    f = 0.0
    for i in range(d, n):
        v = x[i - d] + fb * lp[i - d]
        f += damp * (v - f)
        w[i] = v; lp[i] = f
        o = x[i] + mix * v
        out[i] = 32767 if o > 32767 else -32767 if o < -32767 else int(o)
    return out


def read_wav(path):
    with wave.open(path) as w:
        assert w.getnchannels() == 1 and w.getsampwidth() == 2 and w.getframerate() == SR, path
        a = array("h"); a.frombytes(w.readframes(w.getnframes()))
        return a


def render_section(S, sec):
    src = os.path.join(WORK, f'{S["id"]}-{sec}.src')
    os.makedirs(src)
    with open(os.path.join(src, "mimetype"), "w") as f:
        f.write("application/vnd.agbsong+zip")
    with open(os.path.join(src, "song.json"), "w") as f:
        json.dump(build_song(S, sec), f, ensure_ascii=False)
    rdir = os.path.join(WORK, f'{S["id"]}-{sec}.render')
    r = subprocess.run([AGB, "song", "render", src, "--out-dir", rdir, "--stems", "--tail-ms", "0"], capture_output=True, text=True)
    if r.returncode != 0:
        raise SystemExit(f'{S["id"]}/{sec} 渲染失败：\n{r.stdout}\n{r.stderr}')
    info = json.loads(r.stdout)
    if info.get("skipped"):
        codes = sorted({k.get("code", "?") for k in info["skipped"]})
        print(f'  引擎没渲染的特性（{S["id"]}/{sec}）：{", ".join(codes)}', flush=True)
    frames = round(S.get("bars", 16) * 4 * 60 / S["bpm"] * SR)
    out = {}
    for stem in STEMS:
        x = read_wav(os.path.join(rdir, "stems", stem + ".wav"))
        if len(x) < 2 * frames:
            x.extend([0] * (2 * frames - len(x)))
        if stem in S.get("delay", {}):          # 对整整两遍做延迟，循环点上回声才接得上
            beats, fb, mix = S["delay"][stem]
            x = delay(x, round(beats * 60 / S["bpm"] * SR), fb, mix)
        loop = x[frames:2 * frames]          # 第二遍：开头带着上一遍结尾的混响尾巴
        fade = int(0.03 * SR)                # 末尾 30 毫秒与“第一遍的结尾”交叉淡化，循环回到开头时接得上
        for i in range(fade):
            w = (i + 1) / fade
            loop[frames - fade + i] = int(round(loop[frames - fade + i] * (1 - w) + x[frames - fade + i] * w))
        out[stem] = loop
    shutil.rmtree(rdir, ignore_errors=True)
    return frames, out, info.get("noteOnCount")


def encode(args):
    loop, path, tag = args
    tmp = os.path.join(WORK, tag + ".wav")
    with wave.open(tmp, "w") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes(loop.tobytes())
    subprocess.run(["afconvert", "-f", "m4af", "-d", "aac", "-b", "64000", tmp, path], check=True)
    os.remove(tmp)


def balance(S):
    """渲染全部段落，量出把各分轨配到 TARGET 响度所需的增益。返回 (增益表, 报告, 各段渲染结果)。"""
    res = [render_section(S, sec) for sec in SECTIONS]
    gains, report = [], []
    for stem in STEMS:
        sq, n, peak = 0, 0, 1
        for _, out, _ in res:
            a = out[stem]
            sub = a[::16]
            sq += sum(v * v for v in sub); n += len(sub)
            peak = max(peak, max(a), -min(a))
        rms = math.sqrt(sq / max(1, n)) / 32768
        want = 10 ** ((TARGET[stem] + S.get("mix", {}).get(stem, 0)) / 20)
        g = min(want / max(rms, 1e-5), 0.7 * 32768 / peak, 8.0)
        gains.append(round(g, 4))
        report.append(f"{stem} {20 * math.log10(max(rms, 1e-6)):.0f}→{20 * math.log10(max(rms * g, 1e-6)):.0f}")
    return gains, report, res


def write_score(S, out_dir):
    """把一首曲子写成随 healing 文件发布的曲谱：out_dir/<id>/<段>/song.json。返回清单条目。"""
    gains, report, _ = balance(S)
    for sec in SECTIONS:
        d = os.path.join(out_dir, S["id"], sec)
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, "mimetype"), "w") as f:
            f.write("application/vnd.agbsong+zip")
        with open(os.path.join(d, "song.json"), "w") as f:
            json.dump(build_song(S, sec, once=True, gains=gains), f, ensure_ascii=False)
    entry = {"id": S["id"], "name": S["name"], "style": S["style"], "bpm": S["bpm"], "key": S["key"], "scale": S["scale"],
             "rootHz": S["rootHz"], "sections": SECTIONS}
    for k in ("thresholds", "calm"):            # 曲子自己规定的编排：各角色出现所需的能量、是否用舒缓曲式
        if k in S:
            entry[k] = S[k]
    return entry, report


def main():
    if not os.path.exists(AGB):
        sys.exit(f"找不到 agb：{AGB}（先在 a-music 里 cargo build --release）")
    only = set(sys.argv[1:])
    shutil.rmtree(WORK, ignore_errors=True)
    os.makedirs(WORK)
    idx_path = os.path.join(OUT, "tracks.json")
    old = {t["id"]: t for t in json.load(open(idx_path))} if only and os.path.exists(idx_path) else {}
    index = []
    pool = ThreadPoolExecutor(6)
    for S in songs():
        if only and S["id"] not in only:
            if S["id"] in old:
                index.append(old[S["id"]])
            continue
        res = list(pool.map(lambda sec: render_section(S, sec), SECTIONS))
        frames = res[0][0]
        tdir = os.path.join(OUT, S["id"])
        shutil.rmtree(tdir, ignore_errors=True)
        gains, report, jobs = [], [], []
        for stem in STEMS:
            sq, n, peak = 0, 0, 1
            for _, out, _ in res:
                a = out[stem]
                sub = a[::16]
                sq += sum(v * v for v in sub); n += len(sub)
                peak = max(peak, max(a), -min(a))
            rms = math.sqrt(sq / max(1, n)) / 32768
            want = 10 ** ((TARGET[stem] + S.get("mix", {}).get(stem, 0)) / 20)
            g = min(want / max(rms, 1e-5), 0.7 * 32768 / peak, 8.0)     # 峰值不超过 0.7；几乎无声的分轨不硬拉
            gains.append(round(g, 4))
            report.append(f"{stem} {20 * math.log10(max(rms, 1e-6)):.0f}→{20 * math.log10(max(rms * g, 1e-6)):.0f}")
        for sec, (_, out, _) in zip(SECTIONS, res):
            os.makedirs(os.path.join(tdir, sec))
            jobs += [(out[stem], os.path.join(tdir, sec, stem + ".m4a"), f'{S["id"]}-{sec}-{stem}') for stem in STEMS]
        list(pool.map(encode, jobs))
        index.append({"id": S["id"], "name": S["name"], "style": S["style"], "bpm": S["bpm"], "key": S["key"], "scale": S["scale"],
                      "rootHz": S["rootHz"], "bars": S.get("bars", 16), "frames": frames, "sampleRate": SR, "stems": STEMS,
                      "sections": SECTIONS, "gains": gains})
        print(f'{S["id"]:18s} {S["bpm"]} BPM  每段 {frames / SR:.1f}s  音符 {[r[2] for r in res]}', flush=True)
        print("   " + "  ".join(report) + "   (均方根 dB：原始→目标)", flush=True)
    with open(idx_path, "w") as f:
        json.dump(index, f, ensure_ascii=False, indent=1)
    print("完成 →", os.path.normpath(OUT))


if __name__ == "__main__":
    main()
