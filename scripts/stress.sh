#!/bin/bash
# Puts the demo build under load on dummy data and prints what it cost. Takes about a minute.
# Needs scripts/clip.swift, which only ever touches the demo's private clipboard.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/tools
[[ .build/tools/clip -nt scripts/clip.swift ]] || swiftc -O scripts/clip.swift -o .build/tools/clip
CLIP=.build/tools/clip; SAY=scripts/demo-say.sh
FOLDER="$HOME/Library/Containers/io.github.arjinjoshi.CopyAttic.demo/Data"
db() { sqlite3 -readonly "$(find "$FOLDER" -name History.sqlite | head -1)" "$1"; }
crashes() { find "$HOME/Library/Logs/DiagnosticReports" -name 'CopyAttic*' 2>/dev/null | wc -l | tr -d ' '; }
memory() { footprint "$PID" 2>/dev/null | awk '/Footprint:/ {for (i = 1; i < NF; i++) if ($i == "Footprint:") print $(i+1), $(i+2)}' | head -1; }
cpu() { top -l 2 -s 3 -pid "$PID" -stats cpu | tail -1 | tr -d ' '; }

BEFORE=$(crashes)
scripts/run-demo.sh --fresh --skip-welcome --regular --stay-open --fill 10000 | tail -1
PID=$(pgrep -f "CopyAttic Demo.app/Contents/MacOS/CopyAttic" | tail -1)
sleep 2
for _ in $(seq 60); do [[ $(db "select count(*) from items" 2>/dev/null || echo 0) -ge 10015 ]] && break; sleep 0.5; done
sleep 1
echo "items: $(db 'select count(*) from items')   memory: $(memory)   idle CPU: $(cpu)%"

( for _ in $(seq 20); do $SAY full; sleep 0.45; $SAY close; sleep 0.45; done ) &
$CLIP burst "${COPIES:-120}" 0.3
wait
sleep 1
echo "rapid copies saved: $(db "select count(*) from items where title like 'Rapid copy %'") of ${COPIES:-120}   memory: $(memory)"

$SAY full; $CLIP big 10; sleep 1.5; $CLIP image "Panorama 6000" 6000 4000; sleep 4
echo "big text saved: $(db "select max(chars) from items") characters"
echo "big image: $(db "select width || ' x ' || height || ', words read: ' || image_text from items where kind = 'image' order by copied desc limit 1")"
echo "after both: memory $(memory)"
$SAY close; sleep 6
echo "settled: memory $(memory)   idle CPU: $(cpu)%"
kill -0 "$PID" && echo "still running, new crash reports: $(( $(crashes) - BEFORE ))"
