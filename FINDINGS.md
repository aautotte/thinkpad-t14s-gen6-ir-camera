# ThinkPad T14s Gen 6 (X1E78100) IR camera on Ubuntu 26.04: investigation log

_Chronological log. Phase 1 (sections 0–6) was read-only analysis, started 2026-12-13; later entries record each experiment and its result._

## 0. Summary (phase 1)

| Item | Value | Confidence | Source |
|---|---|---|---|
| IR sensor | **ST VD55G0** (mono global shutter, 644×604) | High | `SCFG_AUX_QRD.json` (`com.qti.sensormodule.st_vd55g0.bin`). ID `0x3047` @ `0x0000` matches the driver's model-id `0x53354730` ("S5G0") |
| I2C address | **0x10** (7-bit; 0x20 in 8-bit) | High | `SCFG_AUX_QRD.json` (`0x00150020`), ST binding ("fixed to 0x10") |
| CSI PHY | **CSIPHY0** | High | `C1PD.json`: only two components, `csiphy0` and `csiphy4` (RGB is on CSIPHY4) |
| CSI lanes | **1** data lane (to be confirmed) | Medium | VD55G family (mainline binding: "only 1 data lane"). Exact wiring not in the dumps |
| CCI bus | **unknown**: CCI0/bus0 (GPIO101/102), CCI0/bus1 (GPIO103/104) or CCI1/bus0 (GPIO105/106) | **Low** | `CAMP_RES_QRD.json` enables GPIO 101–106. `CAMP_PCFG_QRD` cannot be decoded reliably |
| MCLK | `CAM_CC_MCLK0_CLK` (id 71) at **24 MHz**, pin GPIO96 (`cam_mclk`) | High | `CAMI_RES_QRD.json` (`cam_cc_mclk0_clk`, `0x16E3600`) |
| Reset (XSHUTDOWN) | **GPIO109**, active low | High | `CAMI_RES_QRD.json` (TLMM `0x6D`: 0 then 1 after rails and MCLK) |
| VCORE | **LDO1_M** (`vreg_l1m_1p2`) | High | Dump and Linaro patch ("l1m @ 1v2 IR sensor") |
| VDDIO | **LDO3_M** (`vreg_l3m_1p8`), 1.8 V | High | Dump (`0x1B7740`) and Linaro patch |
| VANA | **LDO5_M** (`vreg_l5m_2p8`), 2.8 V | High | Dump (`0x2AB980`) and Linaro patch |
| IR emitter | Assumed driven by a **sensor strobe output** (internal GPIO 0–3, `st,leds` property); no dedicated SoC GPIO. **Later proven wrong**: it is on the PM8550 flash LED controller (see below) | Medium (at the time) | No extra GPIO or regulator in `CAMI`; ACPI node `FLSH` empty |
| Driver | **Not in kernel 7.0** (`vd55g1.ko` only knows `st,vd55g1` and `st,vd65g4`) | Certain | `modinfo vd55g1` |

**Conclusion.** Two things are needed, neither requires rebuilding the kernel:
1. an **out-of-tree module** for the VD55G0 (ST's GPL driver, built against the installed headers; Secure Boot is disabled);
2. a **derived .dtb** (overlay applied offline with `fdtoverlay`), loaded from a separate GRUB entry.

## 1. System inventory

- Kernel: `7.0.0-48-generic` (aarch64), Ubuntu 26.04.1 LTS.
- DT model: `Lenovo ThinkPad T14s Gen 6 (LCD)`, compatible `lenovo,thinkpad-t14s-lcd`, `qcom,x1e78100`.
- Cmdline: `clk_ignore_unused pd_ignore_unused cma=128M efi=noruntime …`
- DTB loaded by GRUB (`/etc/grub.d/10_linux` → `devicetree /dtb-7.0.0-48-generic`):
  `/boot/dtb-7.0.0-48-generic` → `dtbs/7.0.0-48-generic/qcom/x1e78100-lenovo-thinkpad-t14s.dtb`
  - sha256 `3a4015da…148b`, **identical** to `…dtb.bak` and to `/lib/firmware/7.0.0-48-generic/device-tree/qcom/…t14s.dtb`. The stock DTB is intact.
  - The DTB contains `__symbols__` (built with `-@`), so `fdtoverlay` can be used.
- `flash-kernel` is installed and `/etc/default/grub.d/ubuntu-x1e-settings.cfg` exists. **Caution**: flash-kernel or kernel hooks may rewrite `/boot/dtb*` on updates, so our DTB must live **elsewhere**.
- Secure Boot: **disabled** (`mokutil --sb-state`). `linux-headers-7.0.0-48-generic` installed.
- Tools: `dtc`, `fdtget`, `fdtdump` available.

### Current camera nodes (live DT, via `dtc -I fs /proc/device-tree`)

- `cci@ac15000` (**cci0**): `status = "disabled"`. Pins: bus0 = GPIO101/102 (`cci_i2c`), bus1 = GPIO103/104.
- `cci@ac16000` (**cci1**): `okay`. Bus0 = GPIO105/106 (`cci_i2c`), bus1 = GPIO235/236 (`aon_cci`).
  - `i2c-bus@1/camera@36`: **ov02c10** (RGB). Reset GPIO237, MCLK4 (GPIO100 `cam_aon`) at 19.2 MHz, avdd=`l7m`, dvdd=`l2m`, dovdd=`l4m`, 2 lanes, 400 MHz, privacy LED GPIO110.
- `isp@acb7000` (**camss**, `qcom,x1e80100-camss`): `okay`. Binding generation shipped in the Ubuntu kernel: `phys`/`phy-names` in camss, port@0..3 mapping to csiphy0/1/2/4, `vdda-0p8-supply`, 0-based `data-lanes` on the camss side. This **differs from Linaro v6**: the overlay must follow the installed kernel's binding.
  - `phy@ace4000` (**csiphy0**): `disabled`, no supplies.
  - `phy@acec000` (csiphy4): `okay`, `vdda-0p8 = vreg_l2c_0p8` (0.88 V), `vdda-1p2 = vreg_l1c_1p2`.
- **pm8010** (`regulators-8`, `qcom,pmic-id = "m"`) **already present** in the Ubuntu DTB, identical to the Linaro patch:

| Rail | Name | min–max (µV) | Use (Linaro patch) |
|---|---|---|---|
| ldo1 | vreg_l1m_1p2 | 1 200 000–1 260 000 | **IR** |
| ldo2 | vreg_l2m_1p2 | 1 200 000–1 260 000 | RGB |
| ldo3 | vreg_l3m_1p8 | 1 800 000–1 900 000 | **IR** |
| ldo4 | vreg_l4m_1p8 | 1 800 000–1 900 000 | RGB |
| ldo5 | vreg_l5m_2p8 | 2 800 000–3 072 000 | **IR** |
| ldo7 | vreg_l7m_2p8 | 2 800 000–3 072 000 | RGB |

  ldo1, ldo3 and ldo5 are defined but have **no consumer**.
- Free, unreserved GPIOs: GPIO96 and GPIO109 are unused (`gpio-reserved-ranges` = 34-35, 44-47, 72-73, 238).
- Pinctrl: functions `cam_mclk`, `cam_aon`, `cci_i2c` and `aon_cci` exist in `pinctrl-x1e80100.ko`.

### Modules

- Loaded: `qcom_camss`, `i2c_qcom_cci`, `ov02c10`, `v4l2_cci`…
- Sensor drivers in `/lib/modules/7.0.0-48-generic/kernel/drivers/media/i2c/` include `vd55g1`, `og0ve1b`, `og01a1b`, `ov02c10`…
  **No** `vd55g0` or `og0va1b` driver.

## 2. AeoB dump analysis (`qcom-aeob-dumps/lenovo-thinkpad-t14s-g6`)

The Windows package contains "QRD" and "MTP" configurations (Qualcomm reference platforms). The T14s uses the **QRD** set, confirmed by the RGB camera: `CAMF_RES_QRD` exactly matches the current DT (LDO7_M/LDO4_M/LDO2_M, MCLK4 at 19.2 MHz, GPIO235/236/237).

- `SCFG_FRONT_QRD`: `ov02c10`, `0x0015006C` (8-bit address 0x6C = 0x36), `0x5602300A` (chip-id 0x5602 @ 0x300A). This validates the format decoding.
- `SCFG_AUX_QRD`: `st_vd55g0`, `0x00150020` (0x20 = **0x10** 7-bit), `0x30470000` (id `0x3047` @ `0x0000`).
  The MTP variants (`og0va1b`) are the Qualcomm development board, not the T14s.
- `CAMI_RES_QRD` (`\_SB.CAMI`, IR). Power-on sequence (D0):
  1. LDO3_M → 1 800 000 µV
  2. LDO1_M → **1 150 000 µV** ⚠️
  3. 1 ms delay
  4. LDO5_M → 2 800 000 µV
  5. GPIO109 = 0; `cam_cc_mclk0_clk` = 24 000 000 Hz; GPIO109 = 1; 1 ms delay
  - D3: reverse order.
- `C1PD` (CSIPHY): two components, **csiphy0** and **csiphy4**, supplied by L1C 1.2 V, L2C 0.88 V, L3J 0.88 V and L2J 1.2 V. Linux uses `vreg_l2c_0p8` and `vreg_l1c_1p2` for csiphy4; **the same rails apply to csiphy0.**
- `CAMP_RES_QRD`: enables both CCI controllers (`cam_cc_cci_0_clk`, `cci_1_clk`) and GPIO 101–106. Does not identify the IR bus.
- `CAMP_PCFG_QRD`: 2 entries (`0x02330010`, `0x02130010`). Undocumented format, not used.

### ⚠️ VCORE (LDO1_M) voltage discrepancy

- Windows dump: **1.15 V**.
- Linaro patch (already in the DTB): range **1.2–1.26 V**, nominal 1.2 V.
- ST VD55G0 binding: "VCORE… **Must be 1.2 volts**".

→ **Decision**: change **nothing** in the regulators. Keep the 1.2–1.26 V range already in the DTB, confirmed by both the Linaro patch and the ST specification. 1.15 V is **not** used.

## 3. Linaro series "arm64: dts: qcom: Add x1e/Hamoa camera DTSI" (Bryan O'Donoghue)

- v6 (2026-09-06, 13 patches). Patch "T14s: Add PM8010" adds `regulators-8` with exactly the values above. Patch comment: "l1m @ 1v2 IR sensor, l3m @ 1v8 IR sensor, l5m @ 2v8 IR sensor".
- The next patch enables only the **ov02c10 on CSIPHY4**. **No node for the IR sensor.**
- Ubuntu 7.0.0-48 already carries an earlier version of this series (pm8010 and ov02c10 present, older CSIPHY binding).

## 4. VD55G0 driver

| Option | Status | Notes |
|---|---|---|
| **A. `STMicroelectronics/vd55g0-linux-driver`** (GPL-2.0, commit `a05627b`, Jul 2026) | Standalone out-of-tree module | **cut1 and cut2 firmware patches embedded** (`vd55g0_patches.h`). Supplies `VCORE`/`VDDIO`/`VANA` (upper case). `st,leds`. 1 or 2 lanes. `link-frequencies` 402 MHz. xclk 6–27 MHz (24 MHz OK). **Chosen.** |
| B. Series "media: i2c: st-vd55g1: Genericize driver and add VD55G0 support" (Peter Marshall, Sep 2026, v1 under review) | Not merged | Replaces `vd55g1`. VD55G0 **requires** `vd55g0-cut1.bin` or `cut2.bin`, not in linux-firmware. Includes a duty-cycle limit for the illuminator (over-current protection), worth porting. |

**IR emitter safety**: driver B caps exposure at 50 % in flash mode to avoid tripping the emitter's over-current protection. Driver A lacks this; it was ported (see below).

## 5. Open questions (to be answered experimentally)

1. **CCI bus**: 3 candidates. A wrong bus is **harmless**: I2C NACKs and probe fails cleanly. Order: CCI0/bus0, CCI1/bus0, CCI0/bus1.
2. **Lane count/mapping** on CSIPHY0: start with `data-lanes = <1>`, try 2 if no frames.
3. **Sensor strobe GPIO** to the emitter: start **without** `st,leds`, check the image, then test GPIO1, then 0, 2, 3.
4. Exact pinctrl group of GPIO96 (`cam_mclk`): confirm via `/sys/kernel/debug/pinctrl`.

## 6. Phase 2 plan

No changes to `/boot/dtbs/…`, `/boot/dtb*`, the kernel or `/lib/firmware`.

**Step 1. Module.** Build `vd55g0.ko` from the ST repository against `/lib/modules/7.0.0-48-generic/build`, adapting to the 7.0 API if needed.

**Step 2. Overlay.** `t14s-ir.dtso`, compiled with `dtc -@`, applied **offline**:
`fdtoverlay -i <stock dtb> -o t14s-ir.dtb t14s-ir.dtbo`

Planned content:
- `&tlmm`: `cam-ir-default` state (GPIO96 `cam_mclk`, drive 16 mA, bias-disable; GPIO109 `gpio`, drive 2 mA, bias-disable), copying the existing `cam-rgb-default` values.
- `&cci0 { status = "okay"; }` (if on CCI0).
- `&cciX_i2cY { camera@10 { compatible = "st,vd55g0"; reg = <0x10>; clocks = <&camcc 71>; assigned-clocks = <&camcc 71>; assigned-clock-rates = <24000000>; VCORE-supply = <&vreg_l1m_1p2>; VDDIO-supply = <&vreg_l3m_1p8>; VANA-supply = <&vreg_l5m_2p8>; reset-gpios = <&tlmm 109 GPIO_ACTIVE_LOW>; port { endpoint { data-lanes = <1>; link-frequencies = /bits/ 64 <402000000>; remote-endpoint = <&camss port@0>; }; }; }; }`
- `&csiphy0 { vdda-0p8-supply = <&vreg_l2c_0p8>; vdda-1p2-supply = <&vreg_l1c_1p2>; status = "okay"; }`
- `camss/ports/port@0/endpoint`: `data-lanes`, `remote-endpoint`.
- **No** new voltage values; only references to existing regulators.

Check: `dtc -I dtb` on the result and `diff` against the original; the diff must be limited to the nodes above.

**Step 3. Install.** Copy the DTB to `/boot/t14s-ir/` (separate folder, untouched by flash-kernel). Add a GRUB entry in `/etc/grub.d/40_custom` copying the default one with `devicetree /t14s-ir/…dtb`. Keep the default entry unchanged at first.

**Step 4. Tests.** Boot the IR entry, check the RGB camera still works, read `dmesg` and `/sys/kernel/debug/regulator`. `insmod vd55g0.ko` by hand; check ID and cut1/cut2 revision. On NACK, try another CCI bus. Then `media-ctl` links `vd55g0 → csiphy0 → csid → rdi` and capture GREY/Y10 with `v4l2-ctl`. Only then: the emitter.

**Step 5. Howdy.** media-ctl pipeline to a `/dev/videoN` node in GREY; DKMS for the module.

**Rollback**: pick the normal GRUB entry (unchanged). No original file is modified.

## Sources

- Dumps: https://github.com/alexVinarskis/qcom-aeob-dumps (`lenovo-thinkpad-t14s-g6/`)
- Linaro series v6: https://ratatoskr.run/linux-media/2026/09/17520854/t ; T14s pm8010 patch: https://ratatoskr.run/linux-media/2026/09/17520864 ; v1: https://lkml.org/lkml/2026/2/26/1238
- VD55G0 series (Peter Marshall): https://ratatoskr.run/linux-media/2026/09/17500801/t
- ST driver: https://github.com/STMicroelectronics/vd55g0-linux-driver
- Lenovo, T14s Gen 6 Linux User Guide ("IR function is currently limited in Linux"): https://download.lenovo.com/pccbbs/mobiles_pdf/t14s_gen6_c24_linux_ug_en.pdf

## 7. Experiment log

**Driver modified to follow the Windows sequence** (`driver-t14s.patch`, original kept as `driver/vd55g0.c.orig`):
- Power-on: reset held asserted, then VDDIO, VCORE, 1 ms, VANA, then MCLK, then reset released.
- Power-off, including the error path: reset asserted, 1 ms, MCLK off, then VANA, 1 ms, VCORE, VDDIO. Previously reset stayed released at 1.8 V during power-down.
- Reset GPIO lookup errors are now checked: probe fails instead of running with an un-held sensor.
- No voltage changed. Builds without warnings.

**First IR boot (2026-12-13): DTB ignored.** `/boot/vmlinuz-7.0.0-48-generic` is a **stubble** image: 32 `.dtbauto` sections, one `.hwids`, and the kernel in `.linux`. Stubble picks a DTB by SMBIOS ID and **overrides** the one GRUB loaded with `devicetree`. `stubble.dtb_override` is parsed but has no effect upstream.
→ Extract `.linux` (offset `0x609800`, size `0x10c1200`, an EFI zboot image with zstd), copy it to `/boot/t14s-ir/` and boot it directly from our GRUB entries. The default entry and `/boot/vmlinuz*` are unchanged.

**First success (2026-12-13 23:40).** Booted `T14s IR - cci0_i2c0` with the extracted kernel. `insmod driver/vd55g0.ko`: probe succeeds (ID, patch, boot).
- **CCI bus confirmed: CCI0/bus0** (GPIO101/102). One data lane (`data-lanes = <1>` sensor side, `<0>` camss side) works.
- Media graph: `vd55g0 0-0010 → msm_csiphy0`. RGB `ov02c10 3-0036 → msm_csiphy4` still linked.
- Pipeline: `media-ctl -l` **one link per call** (with two `-l` in the same call, the first was not applied): `csiphy0:1→csid0:0`, `csid0:1→vfe0_rdi0:0`. Format `Y8_1X8/640x600` everywhere, then `/dev/video0` in GREY.
- Capture: 5 frames 640×600 Y8, mean ≈ 40, range 3–136. Real image, emitter off (ambient IR, noisy).
- A WARN `v4l2-subdev.c:484 call_s_stream` (subdevice already started) appeared after a first ENOLINK attempt. Harmless.

**Emitter preparation (2026-12-13).**
- Driver: duty-cycle limit ported from Peter Marshall's series. With `led_mode=flash`, max exposure is halved and written to `EXPOSURE_MAX_COARSE` (`0x096c`), which also bounds the internal AE. Written at stream start, **before** strobe enable. Enabling flash: lower the cap first, then enable the strobe; disabling: the reverse. Recomputed on `vblank` changes. All local changes are in `driver-t14s.patch`.
- DTB variants: `cci0_i2c0` (no `st,leds`, validated), plus `cci0_i2c0-led0` … `led3` (`st,leds = <N>`), one output at a time.

**Emitter test, strobe output 1 (2026-12-13 23:50): negative.**
- Limit verified via controls: `exposure` max = 1796 without flash, 898 with `led_mode=flash`.
- Emitter off: mean ≈ 40, max ≈ 135. With `led_mode=flash`: mean ≈ 28, max ≈ 80. Uniformly darker image, no frontal lighting: the effect of the lower exposure cap, no added light.
- → Sensor GPIO1 does not drive the emitter.
- `cci master 0 queue 0 timeout` messages come from `v4l2-ctl -l` reading the temperature (volatile control) while the sensor is in standby. Harmless.

**Strobe output 0 (23:54): negative.** Same signature (off: mean ≈ 40; flash: ≈ 28, uniformly darker).

**Strobe output 2 (23:56): negative.** Same signature.

**Strobe output 3 (23:58): negative.** Same signature. → **None of the 4 strobe outputs alone turns the emitter on.**

**Analysis after 4 negative tests.**
- The ST driver and the upstream series encode the strobe identically: `0x02` in `GPIO_n_CTRL` (`0x0467 + n`), context 0. The sensor side looks right.
- The AeoB dumps declare a `\_SB.FLSH` device in `CAMP_RES_*`, without any PEP resource (no GPIO, no regulator). This suggests a separate emitter driver circuit described only in the **DSDT**.
- In DT mode, `/sys/firmware/acpi/tables` does not exist. `/dev/i2c-0..3` are the CCI adapters (`i2c-0` = CCI0/bus0, the sensor's).
- Leads: (1) read-only I2C scan of CCI0 during streaming; (2) extract the DSDT from Windows.

**I2C scan of CCI0/bus0 (2026-12-14 00:02).** During streaming, IR rails on, emitter off. Read-only, `0x08`–`0x77` except `0x10`: **nothing**. Positive control: `i2cget -f 0 0x10` → `0x00`, and the adapter supports SMBus Read Byte (`captures/cci-scan-full.txt`, `captures/cci-scan-control.txt`).

**Scan of CCI0/bus1 (`i2c-1`) and CCI1/bus0 (`i2c-2`) (00:04): empty.** → No emitter driver on the free camera buses.

**Windows DSDT (2026-12-14, 370 043 bytes, LENOVO SDM8380, rev. 3).**
- `\_SB.FLSH` (QCOM0C27, depends on CAMP): `_CRS` = **empty buffer** (EndTag only), no other resources. Generic Qualcomm template.
- `\_SB.CAMP` (QCOM0C32) `_CRS`: MMIO 0x0ac13000, 0x0ac19000, 0x0ac15000 (CCI0), 0x0ac16000 (CCI1); IRQ 0x1ec, 0x12f, 0x1eb; GpioIo **99** (pull-up, shared, effectively an input) and GpioIo **110** (RGB privacy LED).
- No other GpioIo/GpioInt touches the camera. **No SoC-side emitter control is described in ACPI.**

**All 4 strobe outputs together (`st,leds = <0 1 2 3>`, 2026-12-14 21:00): negative.** Dark room in IR (evening; the T14s has no ThinkShutter). Off: pure noise, mean 16, max 32. Flash: pure noise, mean 16, max 33. An active emitter would light a face at ~50 cm: **the sensor strobe alone does not drive the emitter.**

**Windows camera drivers (2026-12-14).** Key point:
- `qccamflash_ext8380.inf` targets `ACPI\VEN_QCOM&DEV_0C27` (= `\_SB.FLSH`, SUBSYS_233817AA) and sets **`IrLedCurrentMilliampere = 700`**. `qccamflash8380.sys` contains `CameraWhiteLEDFlashPMIC_SetTargetCurrent`, `..._SetSafetyTimer`, `..._Fire`, `CameraWhiteLEDSetSWStrobe`, `IRLED_CCI_Trigger_Callback` and "Failed to set IR LED current in White LED driver".
  → **The IR emitter is an LED wired to a PMIC flash LED module.** In the DT the only such controller is `pm8550_flash` (`pmic@1/led-controller@ee00`, `qcom,pm8550-flash-led`), disabled in the stock DTB. The Linux `leds-qcom-flash` driver is available as a module.
- A small white light is visible under Windows Hello.
- `qccamauxsensor_extension8380` also contains `com.qti.sensormodule.st_vd55g0.bin` and `st_vd55g0_ha/pw` tuning (not analysed).

**`pmflash` variant.** No `st,leds`. `&pm8550_flash` okay, 4 LED nodes (channels 1–4), torch capped at 100 mA per channel, no flash mode. No regulator touched.

**`pmflash` test (2026-12-14): negative at 25 mA.** `leds-qcom-flash` probed, 4 channels (4ch subtype). Torch brightness 64 per channel: image unchanged (mean 16, noise), no visible glow. Next: brightness 255 (100 mA, DTB cap), 3 s per channel.

**✅ EMITTER FOUND (2026-12-14): PM8550 flash, channels 1 and 4.** Torch at 100 mA (brightness 255): channel 1 → mean 112, channel 4 → mean 112; channels 2 and 3 → 16 (unchanged). A red glow is visible on ch1 and ch4; the face is lit (saturated) and the room visible in IR. At 25 mA: no measurable effect.
The "small white light" seen under Windows Hello is most likely the privacy LED (GPIO 110, `CAMP`), not the emitter.

**Current sweep, ch1+ch4 together (2026-12-14, `captures/sweep.txt`, 40 frames per level).** Means: off 16, 25 mA 16 (**threshold between 25 and 40 mA**), 40 mA 85, 60 mA 87, 80 mA 92, 100 mA 93 (auto-exposure compensates). Visually, **40 mA gives the best face**: eyes, nose, beard detailed, skin barely saturated. At 100 mA forehead and cheeks are blown out.
→ Chosen value: **40 mA per channel**.

**Automatic emitter (2026-12-14).**
- Driver: LED trigger `vd55g0-stream` (`led_trigger_register_simple`), `LED_FULL` when streaming starts, `LED_OFF` on every stop request (even if the sensor stop fails) and on module removal. Full diff: `driver-t14s.patch`.
- DTB `cci0_i2c0-irauto`: `&pm8550_flash` okay, single LED node `t14s-ir-emitter`, `led-sources = <1>, <4>`, `led-max-microamp = <80000>` (40 mA per channel, also hardware-capped by the torch clamp), `linux,default-trigger = "vd55g0-stream"`.

**✅ Automatic emitter validated (2026-12-14, `irauto` boot).** LED `t14s-ir-emitter` is attached to `[vd55g0-stream]`. Brightness: 0 idle → 255 while streaming → 0 on stop. Plain capture without any LED command: mean 84.6, sharp face, same as the 40 mA sweep.

**OpenCV (2026-12-14, python3-opencv 4.10, `tools/ir-pipeline.sh` then `tools/opencv-test.py`).** `cv2.VideoCapture('/dev/video0', CAP_V4L2)` in GREY: 45/45 frames, ~30 fps, delivered as BGR 600×640×3. Emitter 0 → 255 while streaming → 0 after release.
- **640×600 must be requested**: with OpenCV's default (640×480) every read fails (format mismatch with the pipeline). Howdy needs `frame_width=640`, `frame_height=600`.
- Auto-exposure settles in ~2 s (60 frames): saturated face pixels drop from 58 % to 30 %, then stable. Compatible with Howdy, which reads several seconds of frames.

## 8. Howdy

Source: boltgolt/howdy tag **v3.0.2**. PPA `ppa:boltgolt/howdy` publishes **howdy 3.0.2 for resolute/arm64**, and howdy-gtk 1.0.1.
What the package does (`debian/postinst`):
- downloads dlib 19.24.9 from GitHub and builds it with `pip` into the system Python (`PIP_BREAK_SYSTEM_PACKAGES=1`);
- downloads dlib models into `/etc/howdy/dlib-data`;
- runs `pam-auth-update --package`. The `Default: yes` profile adds `[success=end default=ignore] pam_howdy.so` to **common-auth** (falls back to password on failure).
Steps: add PPA and install; immediately remove Howdy from common-auth (`pam-auth-update --disable howdy`); configure; `howdy test`; `howdy add`; enable Howdy for `sudo` only, with a root shell open during the change.

**Howdy 3.0.2 installed (2026-12-14).** dlib 19.24.9 built (no CUDA). Removed from common-auth: nothing in `/etc/pam.d`. The dlib models were not downloaded by postinst; fetched with `sudo /etc/howdy/dlib-data/install.sh`.
Config (`/etc/howdy/config.ini`, original saved as `config.ini.orig`): `device_path = /dev/video0`, `frame_width = 640`, `frame_height = 600`, **`pixel_format = GREY`** (essential: without it OpenCV reads no frames). `dark_threshold = 60` unchanged.
`sudo howdy test`: face detected, recognition in 67 ms, 13 fps, emitter on automatically.
Pitfall: Ctrl+Z suspends `howdy test` without closing the camera, leaving the emitter on and the device busy. Kill the Python process.

**✅ HOWDY WORKS WITH SUDO (2026-12-14 ~22:00).** Model `/etc/howdy/models/<user>.dat`. In `/etc/pam.d/sudo` (original in `sudo.orig`), `auth sufficient /lib/security/howdy/pam_howdy.so` is placed before `@include common-auth`. `sudo -k && sudo echo` → "Identified face as <user>", no password.
At this point only on the `irauto` test entry, after a manual `insmod` and `tools/ir-pipeline.sh`.

## 9. Persistence

Findings:
- The stock DTB is packaged in `/usr/lib/firmware/<ver>/device-tree/qcom/x1e78100-lenovo-thinkpad-t14s.dtb` (linux-modules-<ver>), identical to `/boot/dtbs/...`.
- Kernel hooks present: `postinst.d/{dracut,…,zz-flash-kernel,zz-shim,zz-update-grub}`, `postrm.d/{dracut,…,zz-update-grub}`. initrd built by dracut.
- `linux-headers-generic-hwe-26.04` is installed, so each new kernel comes with headers and DKMS can build the module.
- GRUB: `GRUB_DEFAULT=0`, hidden menu (`TIMEOUT_STYLE=hidden`, `TIMEOUT=0`). x1e cmdline in `/etc/default/grub.d/ubuntu-x1e-settings.cfg`.

Components:
1. **DKMS**: `/usr/src/vd55g0-1.0-t14s/` (patched vd55g0.c, vd55g0_patches.h, Kbuild, dkms.conf). Autoloaded via the `of:…st,vd55g0` alias.
2. **`/usr/local/lib/t14s-ir/`**:
   - `t14s-ir.dtbo`, the precompiled `irauto` overlay, independent of the kernel version;
   - `extract-linux.py`, extracts the `.linux` section of vmlinuz by reading the PE section table (no hard-coded offsets);
   - `t14s-ir-pipeline`, the media-ctl configuration;
   - `t14s-ir-kernel <ver>`, produces `/boot/t14s-ir/<ver>/{vmlinuz.linux,t14s-ir.dtb}`. Checks the extracted kernel format (MZ/zimg), that `fdtoverlay` succeeds, and that `camera@10` is present. On failure it installs nothing and logs to `/var/log/t14s-ir.log`.
3. **Hooks**: `/etc/kernel/postinst.d/zy-t14s-ir` (before `zz-update-grub`) and `/etc/kernel/postrm.d/zy-t14s-ir` (removes `/boot/t14s-ir/<ver>`).
4. **GRUB**:
   - `/etc/grub.d/42_t14s_ir` is dynamic: main entry "Ubuntu (camera IR)", id `t14s-ir-latest`, for the newest kernel with a complete set (extracted kernel, DTB, DKMS module). Other versions in a submenu. Cmdline taken from `GRUB_CMDLINE_LINUX(_DEFAULT)`.
   - `/etc/default/grub.d/t14s-ir.cfg`: `GRUB_DEFAULT=t14s-ir-latest`, menu shown 3 s. If the id does not exist, GRUB boots the first entry (stock Ubuntu).
   - Test entries (led0..3, led0123, pmflash) removed.
5. **udev**: `/etc/udev/rules.d/90-t14s-ir.rules` creates `/dev/ir-camera` and runs `t14s-ir-pipeline`. Howdy uses `device_path = /dev/ir-camera`.
6. **Uninstall**: `tools/persist-uninstall.sh` undoes everything (DKMS, files, hooks, GRUB, udev, PAM lines).

**Dry run passed (2026-12-14 22:08).**
- `t14s-ir-kernel`: OK for 7.0.0-30 and 7.0.0-48. The 7.0.0-48 inner kernel is identical (sha256 3c28a96a…) to the one validated earlier. PE-table extraction: 17486336 bytes for -30, 17568256 for -48.
- The 7.0.0-48 DTB is identical to the validated `irauto` DTB. On both versions VCORE/VDDIO/VANA point to ldo1 `vreg_l1m_1p2`, ldo3 `vreg_l3m_1p8` and ldo5 `vreg_l5m_2p8`, with the original voltage ranges unchanged. Phandles differ between versions and are resolved through labels.
  (A first grep-based check printed wrong names: an artefact of the method, corrected by a proper node-by-node parse.)
- `42_t14s_ir` generates "Ubuntu (camera IR) - 7.0.0-48-generic" (id `t14s-ir-latest`) and a submenu with 7.0.0-30.

**First persistent boot (2026-12-14 22:11).** Default "camera IR" entry OK, DKMS module loaded, `/dev/ir-camera` created, emitter present.
**Problem: libcamera (PipeWire) reconfigures the whole media graph** at boot and every time the RGB camera is used, disabling the IR links. It also uses `csiphy4 → csid0 → vfe0_rdi0 → /dev/video0` for RGB, the same path initially chosen for IR.
Fixes:
- **dedicated IR path `csiphy0 → csid1 → vfe1_rdi0 → msm_vfe1_video0`** (tested: 45/45 frames, ~38 fps, emitter OK);
- **`pam_exec` in `/etc/pam.d/sudo`** before Howdy, re-running `t14s-ir-pipeline` on each authentication. "RGB camera (`cam -c 2`) → pipeline → OpenCV" passed 3/3.
One isolated hang: 45 reads timing out (~10 s each in OpenCV) once, not reproduced. In Howdy this would mean one failed attempt, then password fallback.

**✅ Fix installed and validated (2026-12-14).** `/dev/ir-camera -> msm_vfe1_video0`. Worst case, RGB camera (`cam -c 2`) then `sudo -k && sudo echo`: "Identified face as <user>".

**✅✅ VALIDATED AFTER A FULL REBOOT (2026-12-14).** Default boot, no manual action: `sudo -k && sudo echo` → "Identified face as <user>". **Setup complete and permanent.**

## 10. Howdy for GNOME (lock screen only)

- `gdm-password` is used both for login and for unlocking. To restrict Howdy to unlocking, `persist/lib/has-session`, called via `pam_exec`, succeeds only if `$PAM_USER` already has a graphical session of class `user` (wayland/x11) that is not closing. Tested: logged-in user → 0; gdm, root, nobody, empty → 1. `auth [success=ignore default=2]` skips the pipeline and Howdy lines at first login, so the password still unlocks the GNOME keyring.
- Script: `tools/howdy-gnome-install.sh` (backup `gdm-password.orig`). Undone by `tools/persist-uninstall.sh`. Recovery: console login (Ctrl+Alt+F3, `/etc/pam.d/login` untouched).
- **polkit abandoned (2026-12-14, `pkexec true` test).** `polkit-agent-helper-1` runs in `polkit-agent-helper@.service`, heavily sandboxed (`PrivateDevices=yes`, `DevicePolicy=strict`, `DeviceAllow=/dev/null`, `MemoryDenyWriteExecute`, `ProtectSystem=strict`, `SystemCallFilter`…). As a result the pipeline cannot find `vd55g0` (no `/dev/media*`), Howdy reports "not possible to open camera", and gnome-shell rejects its message ("Unknown line … from helper"). The agent then respawns the helper in a loop and the dialog never appears. Making it work would require weakening polkit's sandbox: rejected.
- **✅ Lock screen validated (2026-12-14).** Super+L, wake the screen, look at the camera: unlocked by face.
- **✅ Login after reboot validated (2026-12-14).** The login screen asks for the password (Howdy skipped by `has-session`) and the GNOME keyring unlocks.
