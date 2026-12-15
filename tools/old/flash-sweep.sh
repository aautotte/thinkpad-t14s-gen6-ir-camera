#!/bin/bash
# Current sweep of the IR emitter (PM8550 flash ch1 + ch4 together).
# Run as root on the "pmflash" boot, after insmod vd55g0.ko, facing the laptop:
#   sudo tools/flash-sweep.sh
# DTB torch cap = 100 mA per channel; brightness b -> b*100/255 mA per channel.
# LEDs are on only during each capture (~1-2 s), 2 s off between levels,
# and are forced off on exit.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $(id -u) -eq 0 ]] || { echo "run with sudo"; exit 1; }
modprobe leds-qcom-flash 2>/dev/null || true
LEDS=(/sys/class/leds/t14s-flash-ch1 /sys/class/leds/t14s-flash-ch4)
for l in "${LEDS[@]}"; do [[ -d $l ]] || { echo "missing $l"; exit 1; }; done
set_all() { for l in "${LEDS[@]}"; do echo "$1" > "$l/brightness"; done; }
trap 'set_all 0' EXIT
set_all 0
U=${SUDO_USER:-root}
N=40   # frames per level (+5 skipped): lets the sensor auto-exposure settle

{
	echo "== off"
	tools/ir-capture.sh captures/sweep-off.raw $N 0 >/dev/null 2>&1 || echo "capture failed"
	python3 -I tools/raw2png.py captures/sweep-off.raw captures/sweep-off.png | tail -2
	for b in 64 102 153 204 255; do
		ma=$(( b * 100 / 255 ))
		echo "== ch1+ch4 brightness=$b (~$ma mA each)"
		set_all "$b"
		tools/ir-capture.sh captures/sweep-$ma.raw $N 0 >/dev/null 2>&1 || echo "capture failed"
		set_all 0
		python3 -I tools/raw2png.py captures/sweep-$ma.raw captures/sweep-$ma.png | tail -2
		sleep 2
	done
} 2>&1 | tee captures/sweep.txt
chown "$U": captures/sweep*
