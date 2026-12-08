#!/usr/bin/env python3
"""
“焦虑缓解”这套 healing 文件自带的六首曲子。全部是曲谱（.agbsong）：音符、音色参数、效果器、逐音符表情都写在里面，
装载时由应用内置的合成器引擎渲染。慢速、没有推进感的鼓、长音为主——这些取向是我自己定的，未经试听。

用法：python3 Sessions/src/anxiety_songs.py <输出目录>     → <输出目录>/songs/<id>/<段>/song.json 和 <输出目录>/songs.json
"""
import json, os, shutil, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "..", "Music"))
import make_music as m
from make_music import P, K, arp, rev, HOLD, DOT, S8


def fx(kind, **params):
    return {"id": kind, "type": kind, "params": params}


def swell(lo=0.15, hi=0.9):
    """压力先升后落：配合音色里 pressure → 滤波器的调制，长音会慢慢打开再合上"""
    return lambda dur: {"pressure": [[0, lo], [dur // 2, hi], [dur, lo + 0.1]]}


def scoop(depth=-0.25, ticks=140, timbre=True):
    """从略低的音高滑到位；音色里有 timbre → 滤波器的调制时，再让音色随时间变亮"""
    def f(dur):
        e = {"bend": [[0, depth], [min(ticks, dur), 0]]}
        if timbre:
            e["timbre"] = [[0, 0.3], [dur, 0.7]]
        return e
    return f


FEEL = {
    "still": dict(
        bass={"a": [(0, 14, 0.75, 0)], "b": [(0, 8, 0.75, 0), (8, 6, 0.6, 7)], "c": [(0, 15, 0.7, 0)], "d": [(0, 8, 0.75, 0), (10, 4, 0.6, 0)]},
        chords={"a": [(0, 10, 0.45)], "b": [(0, 6, 0.45), (8, 6, 0.38)], "c": HOLD, "d": [(0, 4, 0.45), (6, 4, 0.38), (12, 3, 0.38)]}),
    "sway": dict(
        bass={"a": [(0, 6, 0.8, 0), (10, 4, 0.65, 0)], "b": [(0, 4, 0.8, 0), (6, 2, 0.6, 7), (10, 4, 0.65, 0)], "c": [(0, 12, 0.7, 0)],
              "d": [(0, 3, 0.8, 0), (4, 2, 0.6, 12), (8, 2, 0.7, 0), (10, 4, 0.65, 7)]},
        chords={"a": [(0, 6, 0.52), (10, 3, 0.42)], "b": [(0, 4, 0.5), (6, 3, 0.4), (12, 3, 0.42)], "c": HOLD,
                "d": [(0, 3, 0.52), (4, 3, 0.4), (10, 3, 0.45)]}),
    "pulse": dict(
        bass={"a": [(0, 3, 0.8, 0), (6, 1, 0.6, 0), (8, 2, 0.75, 0), (13, 1, 0.55, 12)], "b": [(0, 2, 0.8, 0), (3, 1, 0.6, 7), (8, 3, 0.75, 0), (14, 1, 0.6, 0)],
              "c": [(0, 10, 0.7, 0)], "d": [(0, 2, 0.8, 0), (3, 1, 0.6, 12), (6, 1, 0.65, 0), (8, 2, 0.75, 0), (11, 1, 0.55, 7)]},
        chords={"a": arp(DOT, [0, 1, 2, 1], 1.6, 0.42, 0), "b": arp(S8, [0, 2, 1, 3], 1.4, 0.4, 0), "c": HOLD,
                "d": arp(DOT, [0, 2, 1, 3], 1.6, 0.44, 0)}),
}

PAD_MOD = [{"source": "pressure", "param": "filter.cutoffHz", "amount": 1600}]
LEAD_MOD = [{"source": "timbre", "param": "filter.cutoffHz", "amount": 1200}]


def song(id, name, style, bpm, key, scale, root_hz, seed, bars, feel, drums, prog, motif, lead_patch, lead_oct, kit,
         keys="synth.subtractive:keys:ep_keys", pad="synth.subtractive:pad:warm_pad", delay_beats=1.5, mix=None):
    f = FEEL[feel]
    return dict(
        id=id, name=name, style=style, bpm=bpm, key=key, scale=scale, rootHz=root_hz, seed=seed, bars=bars, swing=12 if feel == "pulse" else 0,
        drums=drums, tex=key + "4", bass_lo=31, prog=prog, bass=f["bass"], chords=f["chords"],
        lead={"a": {"motif": motif, "vel": 0.5}, "b": arp([0, 8], [3, 1, 2, 0], 6, 0.42, lead_oct),
              "c": arp([4], [2, 0, 3, 1], 10, 0.38, lead_oct), "d": {"motif": motif, "vel": 0.5}},
        patches={
            "kick": K(kit, bd_decayMs=420), "hats": K(kit), "clap": K(kit),
            "bass": P("synth.subtractive:bass:sub_round", filter_cutoffHz=260, amp_releaseMs=220),
            "chords": P(keys),
            # 铺垫：起音放慢到 1.4 秒、滤波器收暗，再由逐音符的压力把它慢慢打开
            "pad": P(pad, mod=PAD_MOD, amp_attackMs=1400, amp_releaseMs=2600, filter_cutoffHz=700, osc2_detuneCents=8),
            "lead": lead_patch,
            "tex": P("synth.subtractive:pad:noise_air"),
        },
        expr={"pad": swell(), "lead": scoop(timbre="modulation" in lead_patch)},
        fx={
            "kick": [fx("filter", mode="lp", cutoffHz=1800, resonance=0.1)],
            "clap": rev(0.4, 3),
            "bass": [fx("eq", lowGainDb=1.5, midGainDb=-2, midFreqHz=400, highGainDb=-6)],
            "chords": [fx("chorus", rateHz=0.25, depth=0.35, mix=0.3)] + rev(0.4, 4.5),
            "pad": [fx("eq", lowGainDb=-4, midGainDb=0, midFreqHz=900, highGainDb=-2), fx("chorus", rateHz=0.15, depth=0.5, mix=0.4)] + rev(0.5, 7),
            "lead": [fx("delay", timeBeats=delay_beats, feedback=0.45, mix=0.35)] + rev(0.5, 6),
            "tex": [fx("filter", mode="hp", cutoffHz=500, resonance=0.1)],
        },
        pan={"hats": 0.25, "clap": -0.15, "chords": -0.3, "lead": 0.3},
        # 这些曲子的身份在主奏和和弦上，所以它们一直在；能量只决定贝斯和鼓进不进来
        calm=True, thresholds={"pad": 0, "tex": 0, "chords": 0, "lead": 0, "bass": 0.15, "hats": 0.4, "kick": 0.6, "clap": 0.7},
        auto={"tex": (350, 1500, 8)}, mix=mix or {"kick": -5, "hats": -4, "clap": -3})


def songs():
    L = []
    bowl = P("synth.modal:bowl:singing_bowl", decay=1.4, beat=1.2, brightness=0.45)
    deep = P("synth.modal:bowl:deep_bowl", decay=1.6, brightness=0.4)
    bell = P("synth.fm:bell:glass_bell")
    mallet = P("synth.subtractive:pluck:mallet", mod=LEAD_MOD, amp_releaseMs=900)
    tine = P("synth.fm:keys:tine_piano")

    L.append(song("anx-xi", "一呼一吸", "Ambient · 颂钵", 60, "F", "major", 174.61, 301, 8, "still", "ambient",
                  {"a": ["Fmaj9", "Dm9", "Bbmaj9", "C69"], "b": ["Bbmaj9", "Fmaj9", "Gm9", "C69"], "c": ["Dm9", "Bbmaj9"], "d": ["Fmaj9", "Am7", "Bbmaj9", "C69"]},
                  [[(4, "A4", 8)], [(0, "C5", 10)], [(4, "F4", 8)], [(0, "A4", 10)], [(4, "D4", 8)], [(0, "F4", 10)], [(4, "G4", 8)], [(0, "E4", 6), (8, "G4", 8)]],
                  bowl, 0, "deep_kit"))
    L.append(song("anx-an", "慢慢靠岸", "Downtempo", 66, "C", "major", 130.81, 321, 8, "sway", "soft",
                  {"a": ["Cmaj9", "Am9", "Fmaj9", "G69"], "b": ["Fmaj9", "Em7", "Am9", "G69"], "c": ["Am9", "Fmaj9"], "d": ["Cmaj9", "Em7", "Fmaj9", "G69"]},
                  [[(0, "E5", 4), (8, "G5", 6)], [(4, "D5", 8)], [(0, "C5", 4), (8, "E5", 6)], [(4, "B4", 8)], [(0, "A4", 4), (8, "C5", 6)], [(4, "E5", 8)],
                   [(0, "D5", 4), (8, "B4", 6)], [(4, "G4", 10)]],
                  mallet, 12, "lofi_kit", mix={"kick": -4, "hats": -3, "clap": -3}))
    L.append(song("anx-gui", "归途的钟声", "Ambient · 钟", 60, "G", "major", 98.0, 341, 8, "still", "ambient",
                  {"a": ["Gmaj9", "Em9", "Cmaj9", "D69"], "b": ["Cmaj9", "Gmaj9", "Am9", "D69"], "c": ["Em9", "Cmaj9"], "d": ["Gmaj9", "Bm7", "Cmaj9", "D69"]},
                  [[(4, "B4", 8)], [(0, "D5", 10)], [(4, "G4", 8)], [(0, "B4", 10)], [(4, "E5", 8)], [(0, "C5", 10)], [(4, "A4", 8)], [(0, "F#4", 6), (8, "A4", 8)]],
                  bell, 12, "deep_kit", pad="synth.subtractive:pad:glass_pad"))
    L.append(song("anx-huan", "慢下来", "Lo-fi Downtempo", 84, "A", "minor", 110.0, 361, 12, "pulse", "lofi",
                  {"a": ["Am9", "Fmaj9", "Cmaj9", "G6"], "b": ["Dm9", "Am9", "Fmaj9", "Em7"], "c": ["Fmaj9", "G6"], "d": ["Am9", "Fmaj9", "Dm9", "Em7"]},
                  [[(0, "E5", 6), (8, "C5", 6)], [(0, "A4", 10)], [], [(0, "C5", 6), (8, "A4", 6)], [(0, "F4", 10)], [], [(0, "E5", 6), (8, "G5", 6)], [(0, "E5", 10)], [],
                   [(0, "D5", 6), (8, "B4", 6)], [(0, "G4", 10)], [(8, "B4", 6)]],
                  tine, 12, "lofi_kit", keys="synth.fm:keys:tine_piano", delay_beats=0.75, mix={"kick": -3, "hats": -2, "clap": -2}))
    L.append(song("anx-cheng", "水清见底", "Downtempo", 90, "D", "major", 146.83, 381, 12, "pulse", "soft",
                  {"a": ["Dmaj9", "Bm7", "Gmaj9", "A69"], "b": ["Gmaj9", "F#m7", "Em9", "A69"], "c": ["Bm7", "Gmaj9"], "d": ["Dmaj9", "F#m7", "Gmaj9", "A69"]},
                  [[(0, "F#5", 6), (8, "A5", 6)], [(0, "F#5", 10)], [], [(0, "D5", 6), (8, "F#5", 6)], [(0, "B4", 10)], [], [(0, "B4", 6), (8, "D5", 6)], [(0, "G5", 10)], [],
                   [(0, "E5", 6), (8, "C#5", 6)], [(0, "A4", 10)], [(8, "C#5", 6)]],
                  mallet, 12, "lofi_kit", pad="synth.subtractive:pad:glass_pad", delay_beats=0.75, mix={"kick": -3, "hats": -2, "clap": -2}))
    L.append(song("anx-chen", "沉入深处", "Dub Ambient · 深钵", 72, "D", "minor", 146.83, 401, 8, "sway", "dub",
                  {"a": ["Dm9", "Dm9", "Bbmaj7", "C69"], "b": ["Gm9", "Dm9", "Gm9", "Am7"], "c": ["Bbmaj7", "Dm9"], "d": ["Dm9", "Bbmaj7", "Gm9", "C69"]},
                  [[(4, "A4", 8)], [], [(4, "F4", 8)], [(0, "D4", 10)], [(4, "D4", 8)], [], [(4, "E4", 8)], [(0, "G4", 8)]],
                  deep, 0, "deep_kit", pad="synth.subtractive:pad:dark_pad"))
    L.append(song("anx-mianchao", "眠潮", "Ambient · 颂钵", 60, "Eb", "major", 155.56, 421, 8, "still", "ambient",
                  {"a": ["Ebmaj9", "Cm9", "Abmaj9", "Bb69"], "b": ["Abmaj9", "Ebmaj9", "Fm9", "Bb69"], "c": ["Cm9", "Abmaj9"], "d": ["Ebmaj9", "Gm7", "Abmaj9", "Bb69"]},
                  [[(4, "G4", 8)], [(0, "Bb4", 10)], [(4, "Eb4", 8)], [(0, "G4", 10)], [(4, "C5", 8)], [(0, "Ab4", 10)], [(4, "F4", 8)], [(0, "D4", 6), (8, "F4", 8)]],
                  bowl, 0, "deep_kit", pad="synth.subtractive:pad:glass_pad"))
    L.append(song("anx-yehang", "夜航", "Downtempo · 电钢琴", 66, "A", "minor", 110.0, 441, 8, "sway", "soft",
                  {"a": ["Am9", "Fmaj9", "Dm9", "Em7"], "b": ["Fmaj9", "Cmaj9", "Dm9", "Em7"], "c": ["Dm9", "Am9"], "d": ["Am9", "Cmaj9", "Fmaj9", "Em7"]},
                  [[(0, "C5", 4), (8, "E5", 6)], [(4, "A4", 8)], [(0, "A4", 4), (8, "C5", 6)], [(4, "E5", 8)], [(0, "F5", 4), (8, "D5", 6)], [(4, "A4", 8)],
                   [(0, "G4", 4), (8, "B4", 6)], [(4, "D5", 10)]],
                  tine, 12, "lofi_kit", pad="synth.subtractive:pad:dark_pad", mix={"kick": -4, "hats": -3, "clap": -3}))
    L.append(song("anx-di", "海底的光", "Ambient · 深钵", 54, "C", "major", 130.81, 461, 8, "still", "ambient",
                  {"a": ["Cmaj9", "Am9", "Fmaj9", "G69"], "b": ["Fmaj9", "Cmaj9", "Dm9", "G69"], "c": ["Am9", "Fmaj9"], "d": ["Cmaj9", "Em7", "Fmaj9", "G69"]},
                  [[(4, "E4", 8)], [(0, "G4", 10)], [(4, "C4", 8)], [(0, "E4", 10)], [(4, "A4", 8)], [(0, "F4", 10)], [(4, "D4", 8)], [(0, "B3", 6), (8, "D4", 8)]],
                  deep, 0, "deep_kit", pad="synth.subtractive:pad:dark_pad"))
    L.append(song("anx-haizai", "我还在这里", "Downtempo · 电钢琴", 72, "F", "major", 174.61, 481, 8, "sway", "soft",
                  {"a": ["Fmaj9", "Dm9", "Bbmaj9", "C69"], "b": ["Bbmaj9", "Am7", "Dm9", "C69"], "c": ["Gm9", "Bbmaj9"], "d": ["Fmaj9", "Am7", "Bbmaj9", "C69"]},
                  [[(0, "A4", 4), (8, "C5", 6)], [(4, "F5", 8)], [(0, "F5", 4), (8, "E5", 6)], [(4, "D5", 8)], [(0, "D5", 4), (8, "F5", 6)], [(4, "A4", 8)],
                   [(0, "G4", 4), (8, "A4", 6)], [(4, "E5", 10)]],
                  tine, 12, "lofi_kit", mix={"kick": -4, "hats": -3, "clap": -3}))
    L.append(song("anx-mingtian", "明天会来", "Downtempo · 上行", 96, "G", "major", 98.0, 501, 12, "pulse", "soft",
                  {"a": ["Gmaj9", "Em9", "Cmaj9", "D69"], "b": ["Cmaj9", "D69", "Em9", "Bm7"], "c": ["Em9", "Cmaj9"], "d": ["Gmaj9", "Bm7", "Cmaj9", "D69"]},
                  [[(0, "B4", 6), (8, "D5", 6)], [(0, "G5", 10)], [], [(0, "G4", 6), (8, "B4", 6)], [(0, "E5", 10)], [], [(0, "E5", 6), (8, "G5", 6)], [(0, "C5", 10)], [],
                   [(0, "F#5", 6), (8, "A5", 6)], [(0, "B5", 10)], [(8, "A5", 6)]],
                  mallet, 12, "lofi_kit", pad="synth.subtractive:pad:glass_pad", delay_beats=0.75, mix={"kick": -3, "hats": -2, "clap": -2}))
    return L


if __name__ == "__main__":
    out = sys.argv[1]
    shutil.rmtree(os.path.join(out, "songs"), ignore_errors=True)
    shutil.rmtree(m.WORK, ignore_errors=True); os.makedirs(m.WORK)
    manifest = []
    for S in songs():
        entry, report = m.write_score(S, os.path.join(out, "songs"))
        manifest.append(entry)
        print(f'{S["name"]} ({S["id"]}) {S["bpm"]} BPM  ' + "  ".join(report), flush=True)
    with open(os.path.join(out, "songs.json"), "w") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=1)
    print("引擎：", m.AGB)
