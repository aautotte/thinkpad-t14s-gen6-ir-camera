# ThinkPad T14s Gen 6 (Snapdragon X Elite, X1E78100) IR camera on Linux

Working Windows-Hello-style IR face unlock (Howdy) on Ubuntu 26.04 (kernel 7.0.0-48),
**without rebuilding the kernel** and without modifying the stock kernel or DTB.

> ⚠️ **Experimental, for this exact machine only.** It touches the boot chain (extra GRUB
> entry, extracted kernel, DT overlay), PAM, and drives an IR LED. Use at your own risk and
> keep the stock Ubuntu GRUB entry as a fallback. Face recognition is weaker than a password.

The detailed investigation log is in [FINDINGS.md](FINDINGS.md).

## Hardware findings
| Item | Value | Source |
|---|---|---|
| IR sensor | ST **VD55G0** (mono global shutter 644×604, Y8), I2C `0x10` on **CCI0 bus 0** | Windows AeoB dumps, I2C probe |
| CSI | CSIPHY0, 1 data lane, link 402 MHz; MCLK0 24 MHz (GPIO96), reset GPIO109 (active low) | AeoB `CAMI_RES`, `C1PD` |
| Supplies | VCORE `vreg_l1m_1p2`, VDDIO `vreg_l3m_1p8`, VANA `vreg_l5m_2p8` (pm8010, already in the stock DT) | AeoB + Linaro pm8010 patch |
| **IR emitter** | LED on the **PM8550 flash LED controller** (`pm8550_flash`, `led-controller@ee00`), **channels 1 and 4**, *not* the sensor strobe GPIOs | Windows `qccamflash_ext8380.inf` (`IrLedCurrentMilliampere=700`) + channel tests |
| Emitter current | 40 mA per channel in torch mode is enough (LED threshold between 25 and 40 mA) | current sweep |

## How it works
- **Driver**: ST's out-of-tree [vd55g0 driver](https://github.com/STMicroelectronics/vd55g0-linux-driver)
  (GPL-2.0) with local changes ([driver-t14s.patch](driver-t14s.patch)): Windows-like power
  sequence (VDDIO → VCORE → 1 ms → VANA, reset held), strobe duty-cycle cap, and a LED trigger
  `vd55g0-stream` that turns the emitter on only while streaming. Installed with DKMS.
- **Device tree**: overlay [dts/t14s-ir.dtso](dts/t14s-ir.dtso) (`IR_AUTO` variant) enables CCI0,
  CSIPHY0, the sensor node and `pm8550_flash` (one LED, `led-sources = <1>, <4>`, 80 mA total,
  `linux,default-trigger = "vd55g0-stream"`). No regulator voltage is defined or changed.
- **Boot**: Ubuntu's arm64 `vmlinuz` is a *stubble* PE wrapper whose embedded `.dtbauto` DTBs
  override GRUB's `devicetree`. The inner kernel (`.linux` PE section) is extracted and booted
  with the overlaid DTB from a dedicated GRUB entry. Kernel hooks rebuild this for every new
  kernel; GRUB keeps the stock entries.
- **Media pipeline**: `vd55g0 → csiphy0 → csid1 → vfe1_rdi0 → msm_vfe1_video0` (`/dev/ir-camera`).
  libcamera (PipeWire) uses `csid0/vfe0_rdi0` for the RGB camera **and resets all media links**
  whenever it configures it, so the IR pipeline is re-applied by udev and by `pam_exec` right
  before Howdy.
- **Howdy 3.0.2** (PPA `boltgolt/howdy`): `device_path=/dev/ir-camera`, `frame_width=640`,
  `frame_height=600`, **`pixel_format=GREY`** (required). Enabled for `sudo` and GNOME screen
  *unlock* only (a `pam_exec` gate skips it at first login so the keyring still unlocks).
  polkit is not supported: its agent helper runs in a strict systemd sandbox.

## Layout
| Path | Content |
|---|---|
| `driver/` | modified driver (`vd55g0.c`), original `vd55g0.c.orig` |
| `dts/` | overlay source and `build.sh` (test variants + `irauto`) |
| `persist/` | everything that gets installed: helper scripts, kernel hooks, GRUB script/config, udev rule, DKMS files |
| `tools/persist-install.sh` / `persist-uninstall.sh` | full install / removal |
| `tools/howdy-gnome-install.sh` | Howdy for the GNOME lock screen |
| `tools/ir-capture.sh`, `ir-pipeline.sh`, `opencv-test.py`, `raw2png.py` | capture and test helpers |
| `tools/old/` | research-phase scripts (reference only) |

## Install (summary)
Requirements: ThinkPad T14s Gen 6 X1E, Ubuntu 26.04 arm64 kernel 7.0, Secure Boot disabled,
`linux-headers` for your kernel.
1. Read the scripts. `sudo tools/persist-install.sh`, then reboot (default entry "Ubuntu (camera IR)").
2. Install Howdy, set the options above, `sudo howdy add`.
3. Add `auth optional pam_exec.so quiet /usr/local/lib/t14s-ir/t14s-ir-pipeline` and
   `auth sufficient /lib/security/howdy/pam_howdy.so` before `@include common-auth` in
   `/etc/pam.d/sudo` (keep a root shell open while testing).
4. Optional: `sudo tools/howdy-gnome-install.sh` for the lock screen.

Undo: `sudo tools/persist-uninstall.sh`.

## Credits
- STMicroelectronics vd55g0 driver (GPL-2.0).
- [qcom-aeob-dumps](https://github.com/alexVinarskis/qcom-aeob-dumps) (Windows ACPI/PEP resource dumps).
- Linaro "x1e/Hamoa camera DTSI" series (pm8010 camera regulators).
- [Howdy](https://github.com/boltgolt/howdy).

## License
GPL-2.0 (see [LICENSE](LICENSE)), same as the driver.
