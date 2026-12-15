#!/bin/bash
# Builds IR DTB variants from the stock DTB. Writes only to ./build. No sudo.
#  - x1e78100-t14s-ir-cci0_i2c0-<KVER>.dtb        : no st,leds (emitter never strobed)
#  - x1e78100-t14s-ir-cci0_i2c0-ledN-<KVER>.dtb   : st,leds = <N>, N = 0..3
#  - x1e78100-t14s-ir-cci0_i2c0-led0123-<KVER>.dtb : st,leds = <0 1 2 3> (all strobe)
#  - x1e78100-t14s-ir-cci0_i2c0-pmflash-<KVER>.dtb : no st,leds, PM8550 flash LED controller on (4 channels, 100 mA torch cap)
#  - x1e78100-t14s-ir-cci0_i2c0-irauto-<KVER>.dtb  : IR emitter ch1+ch4, 40 mA each, LED trigger "vd55g0-stream"
set -euo pipefail
cd "$(dirname "$0")"

KVER=${KVER:-7.0.0-48-generic}
BASE=/boot/dtbs/$KVER/qcom/x1e78100-lenovo-thinkpad-t14s.dtb
INC=/usr/src/linux-headers-$KVER/include
OUT=build
BUS=cci0_i2c0   # confirmed 2026-12-13
mkdir -p "$OUT"
cp "$BASE" "$OUT/stock-$KVER.dtb"
sha256sum "$OUT/stock-$KVER.dtb"

for led in none 0 1 2 3 "0 1 2 3" pmflash irauto; do
	defs=(-DCCI_BUS="$BUS" -DCCI_ENABLE_CCI0)
	tag=$BUS
	if [[ $led == pmflash ]]; then defs+=(-DPMIC_FLASH); tag=$BUS-pmflash
	elif [[ $led == irauto ]]; then defs+=(-DIR_AUTO); tag=$BUS-irauto
	elif [[ $led != none ]]; then defs+=(-DLED_GPIO="$led"); tag=$BUS-led${led// /}; fi
	cpp -nostdinc -undef -x assembler-with-cpp -P -I "$INC" "${defs[@]}" \
		t14s-ir.dtso -o "$OUT/t14s-ir-$tag.pp.dtso"
	dtc -@ -q -I dts -O dtb -o "$OUT/t14s-ir-$tag.dtbo" "$OUT/t14s-ir-$tag.pp.dtso"
	fdtoverlay -i "$OUT/stock-$KVER.dtb" -o "$OUT/x1e78100-t14s-ir-$tag-$KVER.dtb" \
		"$OUT/t14s-ir-$tag.dtbo"
	echo "built $OUT/x1e78100-t14s-ir-$tag-$KVER.dtb"
done
