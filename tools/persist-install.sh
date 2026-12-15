#!/bin/bash
# Install the T14s Gen 6 IR camera persistence (see FINDINGS.md section 9).
#   sudo tools/persist-install.sh
# Stock kernel, stock DTBs, /etc/default/grub and the stock GRUB entries are
# never modified. Undo everything with: sudo tools/persist-uninstall.sh
set -euo pipefail
cd "$(dirname "$0")/.."
P=$PWD/persist
LIB=/usr/local/lib/t14s-ir
DKV=1.0-t14s
step() { echo; echo "=== $*"; }

[[ $(id -u) -eq 0 ]] || { echo "run with sudo"; exit 1; }
tr '\0' '\n' </proc/device-tree/compatible | grep -qx 'lenovo,thinkpad-t14s' \
	|| { echo "not a ThinkPad T14s (X1E), abort"; exit 1; }
for f in driver/vd55g0.c driver/vd55g0_patches.h driver/Kbuild driver/LICENSE \
         persist/lib/t14s-ir.dtbo persist/grub/42_t14s_ir persist/dkms/dkms.conf; do
	[[ -f $f ]] || { echo "missing $f"; exit 1; }
done

step "1/8 packages (dkms)"
apt-get install -y dkms device-tree-compiler v4l-utils

step "2/8 DKMS module vd55g0/$DKV"
dkms remove vd55g0/$DKV --all 2>/dev/null || true
rm -rf /usr/src/vd55g0-$DKV
install -d /usr/src/vd55g0-$DKV
install -m 644 driver/vd55g0.c driver/vd55g0_patches.h driver/Kbuild driver/LICENSE \
	persist/dkms/Makefile persist/dkms/dkms.conf /usr/src/vd55g0-$DKV/
install -m 755 persist/dkms/dkms-post-install.sh /usr/src/vd55g0-$DKV/
dkms add vd55g0/$DKV
for k in /lib/modules/*/build; do
	v=$(basename "$(dirname "$k")")
	dkms install vd55g0/$DKV -k "$v" || echo "WARNING: DKMS build failed for $v"
done

step "3/8 helper scripts in $LIB"
install -d $LIB
install -m 755 persist/lib/t14s-ir-kernel persist/lib/t14s-ir-pipeline persist/lib/extract-linux.py $LIB/
install -m 644 persist/lib/t14s-ir.dtbo $LIB/

step "4/8 kernel hooks"
install -m 755 persist/kernel/postinst.d/zy-t14s-ir /etc/kernel/postinst.d/zy-t14s-ir
install -m 755 persist/kernel/postrm.d/zy-t14s-ir /etc/kernel/postrm.d/zy-t14s-ir

step "5/8 IR boot sets for installed kernels"
for img in /boot/vmlinuz-*; do
	v=${img#/boot/vmlinuz-}
	$LIB/t14s-ir-kernel "$v" || echo "WARNING: no IR boot set for $v"
done
[[ -d /boot/t14s-ir/$(uname -r) ]] || { echo "no IR boot set for the running kernel, abort before GRUB"; exit 1; }
# old flat test files (per-version layout replaces them)
rm -f /boot/t14s-ir/vmlinuz-*.linux /boot/t14s-ir/x1e78100-t14s-ir-*.dtb

step "6/8 udev rule (/dev/ir-camera + pipeline)"
install -m 644 persist/udev/90-t14s-ir.rules /etc/udev/rules.d/90-t14s-ir.rules
udevadm control --reload
udevadm trigger --action=add --subsystem-match=video4linux
udevadm settle

step "7/8 Howdy device -> /dev/ir-camera"
if [[ -f /etc/howdy/config.ini ]]; then
	sed -i 's|^device_path = .*|device_path = /dev/ir-camera|' /etc/howdy/config.ini
	grep '^device_path' /etc/howdy/config.ini
fi

step "7b/8 PAM sudo: reconfigure the IR pipeline before Howdy (libcamera resets links)"
PAMLINE='auth    optional    pam_exec.so quiet /usr/local/lib/t14s-ir/t14s-ir-pipeline'
if grep -q 'pam_howdy.so' /etc/pam.d/sudo && ! grep -q 't14s-ir-pipeline' /etc/pam.d/sudo; then
	sed -i "/pam_howdy.so/i $PAMLINE" /etc/pam.d/sudo
fi
grep -nE 'pam_exec|pam_howdy' /etc/pam.d/sudo || true

step "8/8 GRUB (default = Ubuntu (camera IR), menu shown 3 s)"
install -m 755 persist/grub/42_t14s_ir /etc/grub.d/42_t14s_ir
install -m 644 persist/grub/t14s-ir.cfg /etc/default/grub.d/t14s-ir.cfg
update-grub

step "summary"
dkms status vd55g0
ls -l /dev/ir-camera 2>&1 || true
grep -E "^(menuentry|submenu|\s+menuentry)" /boot/grub/grub.cfg | sed 's/ --class.*//; s/{$//'
echo; echo "Done. Reboot normally (no grub-reboot, no insmod), then: sudo -k && sudo true"
