#!/bin/sh
# DKMS POST_INSTALL: refresh grub.cfg so 42_t14s_ir sees the new module.
[ -x /etc/grub.d/42_t14s_ir ] && command -v update-grub >/dev/null && update-grub >/dev/null 2>&1
exit 0
