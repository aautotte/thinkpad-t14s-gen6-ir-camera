#!/bin/bash
# Dry run of the persistence scripts, writing ONLY into ./persist-test/.
# Needs root only to read /boot/vmlinuz-* (mode 0600). Installs nothing.
#   sudo tools/persist-dryrun.sh
set -uo pipefail
cd "$(dirname "$0")/.."
[[ $(id -u) -eq 0 ]] || { echo "run with sudo"; exit 1; }
T=persist-test
rm -rf $T/boot $T/modules $T/log $T/grub.txt
mkdir -p $T
for v in 7.0.0-30-generic 7.0.0-48-generic; do
	persist/lib/t14s-ir-kernel $v --dest $T/boot --log $T/log --lib persist/lib
	mkdir -p $T/modules/$v/updates/dkms && touch $T/modules/$v/updates/dkms/vd55g0.ko.zst
done
echo "== inner kernel 48 vs the one validated tonight"
sha256sum $T/boot/7.0.0-48-generic/vmlinuz.linux /boot/t14s-ir/vmlinuz-7.0.0-48-generic.linux | cut -c1-16
echo "== grub script output"
(
	. /etc/default/grub
	for f in /etc/default/grub.d/*.cfg; do . "$f"; done
	. persist/grub/t14s-ir.cfg
	export GRUB_CMDLINE_LINUX GRUB_CMDLINE_LINUX_DEFAULT GRUB_DISABLE_LINUX_UUID
	export GRUB_DEVICE=$(grub-probe --target=device /)
	export GRUB_DEVICE_UUID=$(grub-probe --device "$GRUB_DEVICE" --target=fs_uuid)
	export GRUB_DEVICE_BOOT=$(grub-probe --target=device /boot)
	export T14S_IR_DIR=$PWD/$T/boot T14S_IR_MODDIR=$PWD/$T/modules
	sh persist/grub/42_t14s_ir
) > $T/grub.txt 2> $T/grub-stderr.txt
echo "exit $?"; cat $T/grub-stderr.txt
chown -R "${SUDO_USER:-root}": $T
