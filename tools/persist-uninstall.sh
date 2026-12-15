#!/bin/bash
# Remove the T14s IR camera persistence installed by persist-install.sh.
#   sudo tools/persist-uninstall.sh
# Howdy itself, its face models and /etc/pam.d/sudo are left as they are
# (restore PAM with: cp /etc/pam.d/sudo.orig /etc/pam.d/sudo).
set -uo pipefail
[[ $(id -u) -eq 0 ]] || { echo "run with sudo"; exit 1; }
rm -f /etc/default/grub.d/t14s-ir.cfg /etc/grub.d/42_t14s_ir
update-grub
rm -f /etc/udev/rules.d/90-t14s-ir.rules && udevadm control --reload
rm -f /etc/kernel/postinst.d/zy-t14s-ir /etc/kernel/postrm.d/zy-t14s-ir
sed -i '/t14s-ir-pipeline/d' /etc/pam.d/sudo
# GNOME lock screen / polkit (tools/howdy-gnome-install.sh)
[[ -f /etc/pam.d/gdm-password.orig ]] && cp -a /etc/pam.d/gdm-password.orig /etc/pam.d/gdm-password
head -1 /etc/pam.d/polkit-1 2>/dev/null | grep -q '^# t14s-ir: override copy' && rm -f /etc/pam.d/polkit-1
rm -rf /usr/local/lib/t14s-ir /boot/t14s-ir
dkms remove vd55g0/1.0-t14s --all 2>/dev/null; rm -rf /usr/src/vd55g0-1.0-t14s
[[ -f /etc/howdy/config.ini ]] && sed -i 's|^device_path = /dev/ir-camera|device_path = /dev/video0|' /etc/howdy/config.ini
echo "Removed. Next boot uses the stock Ubuntu entry."
