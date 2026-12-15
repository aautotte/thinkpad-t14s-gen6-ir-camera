#!/bin/bash
# Capture N IR frames (Y8 640x600) from /dev/ir-camera into a raw file.
# usage: ir-capture.sh <out.raw> [count]      then: python3 -I tools/raw2png.py out.raw out.png
# The IR emitter turns on automatically while streaming (LED trigger vd55g0-stream).
set -euo pipefail
OUT=${1:?out file}; N=${2:-10}
"$(dirname "$0")/ir-pipeline.sh"
timeout 15 v4l2-ctl -d /dev/ir-camera --set-fmt-video=width=640,height=600,pixelformat=GREY \
	--stream-mmap --stream-count="$N" --stream-skip=5 --stream-to="$OUT"
echo
