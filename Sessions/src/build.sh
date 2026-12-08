#!/bin/bash
# 生成“焦虑缓解”这套 healing 文件：先写曲谱，再和各阶段的频率、光、歌单一起打包。
# 用法：Sessions/src/build.sh        （需要 a-music 的 agb，用来量各分轨的响度）
set -e
cd "$(dirname "$0")/../.."
B="${TMPDIR:-/tmp}/healing-anxiety-build"
rm -rf "$B"; mkdir -p "$B"
MUSIC_WORK="$B/work" python3 Sessions/src/anxiety_songs.py "$B"
rm -rf Music/__pycache__
cp Sessions/src/make_anxiety.swift "$B/main.swift"      # 顶层代码要放在名为 main.swift 的文件里
swiftc -O Sources/Healing/Models.swift "$B/main.swift" -o "$B/make_anxiety"
"$B/make_anxiety" "$B" Sessions
