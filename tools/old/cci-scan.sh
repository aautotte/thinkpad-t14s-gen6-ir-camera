#!/bin/bash
# Read-only scan of the IR sensor's CCI bus while the sensor is streaming
# (so its rails/MCLK are on and any device sharing those rails is powered).
# Run as root: sudo tools/cci-scan.sh
# - Never touches 0x10 (the VD55G0 sensor).
# - Uses i2cdetect -r (read byte probes only, no writes).
# - Output: captures/cci-scan-i2c<BUS>[-control].txt
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=captures/cci-scan-i2c${BUS:-0}${CONTROL:+-control}.txt
BUS=${BUS:-0}   # i2c-0 = CCI0/bus0 (IR sensor), i2c-1 = CCI0/bus1, i2c-2 = CCI1/bus0, i2c-3 = CCI1/bus1 (RGB)

[[ $(id -u) -eq 0 ]] || { echo "run with sudo"; exit 1; }
command -v i2cdetect >/dev/null || { echo "i2c-tools missing"; exit 1; }
grep -qE 'ac1[56]000.cci' <(readlink -f /sys/bus/i2c/devices/i2c-$BUS/device) \
	|| { echo "i2c-$BUS is not a CCI bus, abort"; exit 1; }

M=/dev/media0
SENSOR=$(media-ctl -d $M -p | sed -n 's/^- entity [0-9]*: \(vd55g0 [0-9-]*\) .*/\1/p')
[[ -n $SENSOR ]] || { echo "vd55g0 not bound (insmod first)"; exit 1; }
SUBDEV=$(media-ctl -d $M -e "$SENSOR")
VIDEO=$(media-ctl -d $M -e msm_vfe0_video0)
media-ctl -d $M -l '"msm_csiphy0":1 -> "msm_csid0":0 [1]'
media-ctl -d $M -l '"msm_csid0":1 -> "msm_vfe0_rdi0":0 [1]'
for e in "\"$SENSOR\":0" '"msm_csiphy0":0' '"msm_csiphy0":1' '"msm_csid0":0' \
         '"msm_csid0":1' '"msm_vfe0_rdi0":0' '"msm_vfe0_rdi0":1'; do
	media-ctl -d $M -V "$e [fmt:Y8_1X8/640x600 field:none]"
done
v4l2-ctl -d "$SUBDEV" -c led_mode=0   # emitter strobe off during scan

# ~45 fps -> 2700 frames ~ 60 s, stopped as soon as the scan is done
v4l2-ctl -d "$VIDEO" --set-fmt-video=width=640,height=600,pixelformat=GREY \
	--stream-mmap --stream-count=2700 --stream-to=/dev/null >/dev/null 2>&1 &
STREAM=$!
trap 'kill $STREAM 2>/dev/null; wait $STREAM 2>/dev/null || true' EXIT

for i in $(seq 20); do
	[[ $(cat /sys/bus/i2c/devices/0-0010/power/runtime_status) == active ]] && break
	sleep 0.5
done
{
	echo "# $(date -Is)  bus=i2c-$BUS  sensor=$(cat /sys/bus/i2c/devices/0-0010/power/runtime_status)"
	for r in vreg_l1m_1p2 vreg_l3m_1p8 vreg_l5m_2p8; do
		d=$(dirname "$(grep -l "^$r$" /sys/class/regulator/*/name)")
		echo "# $r $(cat $d/state)"
	done
	if [[ ${CONTROL:-0} == 1 ]]; then
		# positive control: adapter capabilities (no bus traffic) and a
		# single read-byte probe of the streaming sensor at 0x10
		echo "## adapter functionality"
		i2cdetect -F "$BUS"
		# i2cdetect would only print UU (address owned by a driver) without
		# touching the bus: force one SMBus receive-byte with i2cget -f
		echo "## control: real read-byte at 0x10 (VD55G0): a value = bus probing works"
		i2cget -f -y "$BUS" 0x10 || echo "no answer from 0x10"
	else
		echo "## 0x08-0x0f"
		i2cdetect -y -r "$BUS" 0x08 0x0f
		echo "## 0x11-0x77"
		i2cdetect -y -r "$BUS" 0x11 0x77
	fi
	echo "# stream still running: $(kill -0 $STREAM 2>/dev/null && echo yes || echo no)"
} 2>&1 | tee "$OUT"
chown "${SUDO_USER:-root}": "$OUT"
