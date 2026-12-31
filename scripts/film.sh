#!/bin/bash
# Films one scene of the demo app: scripts/film.sh <scene> <seconds> <wide|tall|mac> <folder>
set -euo pipefail
cd "$(dirname "$0")/.."
SCENE=$1; SECONDS_LONG=$2; SHAPE=$3; OUT=$4/$1.mov
[[ .build/tools/record -nt scripts/record.swift ]] || swiftc -O scripts/record.swift -o .build/tools/record
case $SHAPE in tall) SIZE="540 960";; mac) SIZE="960 620";; *) SIZE="1440 810";; esac
rm -f "$OUT"
scripts/demo-say.sh stage "$SHAPE"; sleep 0.4
# FRONT=1 brings the demo to the front, so switches in ordinary windows have their full color.
[[ -z "${FRONT:-}" ]] || open -b io.github.arjinjoshi.CopyAttic.demo
.build/tools/record "$OUT" "$SECONDS_LONG" $SIZE & sleep 0.6
scripts/demo-say.sh play "$SCENE"
wait
scripts/demo-say.sh close; scripts/demo-say.sh unstage
