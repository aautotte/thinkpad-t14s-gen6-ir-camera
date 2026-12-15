#!/bin/bash
# Configure the IR media pipeline by hand (same script as udev / PAM use).
# Path: vd55g0 -> csiphy0 -> csid1 -> vfe1_rdi0 -> msm_vfe1_video0 (/dev/ir-camera)
exec "$(dirname "$0")/../persist/lib/t14s-ir-pipeline" "$@"
