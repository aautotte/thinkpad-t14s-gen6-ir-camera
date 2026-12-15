#!/bin/bash
# Torch-test each PM8550 flash channel while capturing IR frames.
# Run as root on the "pmflash" boot, after insmod vd55g0.ko:
#   sudo [HOLD=seconds] tools/flash-test.sh [brightness 1..255, default 64]
# HOLD: extra time each channel stays on after its capture (visual check), max 5.
# Torch cap is 100 mA per channel in the DTB; brightness 64 ~ 25 mA.
# Each channel is on only during its ~1 s capture, then forced back to 0.
set -euo pipefail
cd "$(dirname "$0")/.."
B=${1:-64}
HOLD=${HOLD:-0}
[[ $HOLD =~ ^[0-5]$ ]] || { echo "HOLD 0..5"; exit 1; }
[[ $(id -u) -eq 0 ]] || { echo "run with sudo"; exit 1; }
(( B >= 1 && B <= 255 )) || { echo "brightness 1..255"; exit 1; }
modprobe leds-qcom-flash 2>/dev/null || true
ls -d /sys/class/leds/t14s-flash-ch* >/dev/null 2>&1 || { echo "no flash LEDs (check dmesg | grep -i flash)"; exit 1; }
all_off() { for l in /sys/class/leds/t14s-flash-ch*; do echo 0 > "$l/brightness"; done; }
trap all_off EXIT
all_off
U=${SUDO_USER:-root}
{
	for l in /sys/class/leds/t14s-flash-ch*; do
		echo "# $(basename $l): max_brightness=$(cat $l/max_brightness)"
	done
	echo "== baseline (all off)"
	tools/ir-capture.sh captures/pmflash-off.raw 10 0 >/dev/null 2>&1
	python3 -I tools/raw2png.py captures/pmflash-off.raw captures/pmflash-off.png --stretch | tail -2
	for l in /sys/class/leds/t14s-flash-ch*; do
		ch=${l##*-}
		echo "== $ch brightness=$B"
		echo "$B" > "$l/brightness"
		tools/ir-capture.sh captures/pmflash-$ch.raw 10 0 >/dev/null 2>&1 || echo "capture failed"
		sleep "$HOLD"
		echo 0 > "$l/brightness"
		python3 -I tools/raw2png.py captures/pmflash-$ch.raw captures/pmflash-$ch.png --stretch | tail -2
		sleep 2
	done
} 2>&1 | tee captures/pmflash-test.txt
chown "$U": captures/pmflash-* 
