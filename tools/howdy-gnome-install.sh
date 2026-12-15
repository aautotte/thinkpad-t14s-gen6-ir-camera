#!/bin/bash
# Enable Howdy for the GNOME lock screen (unlock only). polkit: see below (not possible).
#   sudo tools/howdy-gnome-install.sh
# Backup: /etc/pam.d/gdm-password.orig
# Recovery: TTY login (Ctrl+Alt+F3) uses /etc/pam.d/login, which is untouched.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $(id -u) -eq 0 ]] || { echo "run with sudo"; exit 1; }
[[ -f /lib/security/howdy/pam_howdy.so ]] || { echo "Howdy not installed"; exit 1; }
[[ -x /usr/local/lib/t14s-ir/t14s-ir-pipeline ]] || { echo "persistence not installed"; exit 1; }

install -m 755 persist/lib/has-session /usr/local/lib/t14s-ir/has-session

G=/etc/pam.d/gdm-password
if ! grep -q t14s-ir $G; then
	[[ -f $G.orig ]] || cp -a $G $G.orig
	grep -q 'pam_succeed_if.so user != root' $G || { echo "unexpected $G layout, abort"; exit 1; }
	sed -i '/pam_succeed_if.so user != root/a # t14s-ir: Howdy only to UNLOCK (open graphical session); first login asks the password\nauth    [success=ignore default=2]    pam_exec.so quiet /usr/local/lib/t14s-ir/has-session\nauth    optional    pam_exec.so quiet /usr/local/lib/t14s-ir/t14s-ir-pipeline\nauth    sufficient    /lib/security/howdy/pam_howdy.so' $G
fi

# polkit is NOT handled: on Ubuntu 26.04 polkit-agent-helper-1 runs as a strictly
# sandboxed systemd unit (PrivateDevices, DevicePolicy=strict, MemoryDenyWriteExecute,
# ProtectSystem=strict...) so Howdy cannot open the camera, and gnome-shell does
# not understand Howdy's messages ("Unknown line from helper"): the agent then
# respawns the helper in a loop and the dialog never shows (tested 2026-12-14).
P=/etc/pam.d/polkit-1
if head -1 $P 2>/dev/null | grep -q '^# t14s-ir: override copy'; then rm -f $P; echo "removed old polkit override"; fi

for f in $G; do echo "=== $f"; grep -vE '^\s*(#[^ ]|$)|^# (SELinux|lingering|that|starts|intended|pam_selinux|SELinux|call)' $f | sed -n '1,12p'; done
