# FPGA Polyphonic Synthesizer (ECE 385 — Urbana Board)

Hardware and embedded MicroBlaze software repository for the Spartan-7 (`xc7s50csga324-1`) Urbana Board using **AMD Vivado & Vitis 2022.2**.

---

## Current Project State

The current implementation is an eight-voice hardware MIDI synthesizer with an 88-key (A0-C8) piano renderer and real-time HDMI display on the 640x480 display.

### Implemented Features

- Eight hardware synthesizer voices running in the `hdmi_text_controller` custom IP, using a 100 MHz MicroBlaze/AXI4-Lite control system and 2nd-order Sigma-Delta DAC output.
- Hardware MIDI event FIFO with 64 entries.
- Hardware tuning and key highlighting cover MIDI `21..108` (A0-C8); out-of-range MIDI notes are octave-folded into that range.
- Idle/release/active voice allocation and oldest-active voice stealing across all eight voices.
- Sine, sawtooth, square, and multi-harmonic acoustic piano waveforms with hardware velocity scaling, registered fractional-step ADSR decay/release, and Piano-only bass-to-treble pitch key-tracking. Piano partials are processed over a four-cycle registered path.
- The eight-voice mixer uses fixed quarter-scale per-voice gain followed by half-scale post-mix attenuation, with a final signed DAC clamp at +/-26000. The spectrum display applies separate single-note calibration and chord-sensitive gain, saturates at 63, and stretches full-scale bars to the spectrum box's inner top edge.
- MIDI CC 64 sustain pedal with 3x natural damper bleed, silent-voice reclamation, a 1.1-second maximum hold, and damper-aware voice stealing; 4096-sample 16-bit echo buffer (about 335 ms at its decimated rate; two BRAM36 tiles).
- HDMI highlighting derived directly from the active hardware voice keys.
- A rising 128-frame note-history waterfall aligned to the 88-key keyboard, plus a low-to-high, left-to-right eight-band shift-add audio spectrum analyzer beside the live oscilloscope.
- Live master volume starts at 184/255 (~72%) with the VOL HUD initialized consistently; F11/F12 still span 0..255. Hardware arpeggiator (Up, Down, Up-Down) controls, Urbana 7-segment highest-note/mode display, and dual audio-reactive RGB LEDs.
- USB boot-keyboard support with six simultaneous HID key slots.
- HDMI oscilloscope trace, waveform and polyphony indicators, ADSR bars, and firmware octave/looper status HUD.
- Full 88-key USB and UART MIDI support. USB octave shifting reaches `OCT C0` while safely ignoring notes below MIDI 21 (A0); the upper range reaches MIDI 108 (C8).
- USB waveform presets, live ADSR stage/value adjustment, volume, echo, sustain, arpeggiator, looper, and panic controls, plus UART MIDI CC support.
- Startup master volume is 184/255 to preserve calibrated DAC headroom; the polyphonic output remains signed-clamped to [-26000, 26000] before the second-order Sigma-Delta DAC.
- A PC-side Python MIDI bridge for USB MIDI controllers and MIDI files.
- Mono synth audio is duplicated to `audio_l` and `audio_r` on `B13`/`B14`.

### HDMI Visualizer Layout

- HUD remains at y=0..63.
- The oscilloscope occupies x=24..407, y=72..223; the eight-band spectrum analyzer is beside it at x=424..615, y=72..223.
- The 128-row note-history waterfall fills x=8..631, y=232..359 and scrolls upward by one row per frame. Active ribbons keep a constant preset color, inactive lanes use a solid dark background, and white-key trails continue beneath inactive black-key positions.
- The spectrum analyzer uses segmented cyan/green-to-yellow bars left-to-right from low to high frequency and suppresses peak caps when the live band level is zero; single notes peak near mid-box while loud chords reach the upper yellow region.
- The A0-C8 keyboard is at x=8..631, y=364..459, with black keys ending at y=421.

### USB Keyboard Controls

| Key | Function |
|---|---|
| `A` through `'` | Piano notes in the selected octave |
| `[` / `]` | Shift the USB piano octave down/up, with the lowest setting `OCT C0` |
| `` ` `` | Cycle the selected ADSR stage Attack -> Decay -> Sustain -> Release |
| `-` / `=` | Decrease / increase the selected ADSR stage |
| `F11` / `F12` | Decrease / increase master volume |
| `1` / `2` / `3` | Select sine / sawtooth / square and restore that preset's factory ADSR profile |
| `4` | Select Acoustic Piano and restore its 400 ms Release / 0 Sustain / 1.8 s Decay / 11 ms Attack preset |
| `5` | Toggle echo |
| `6` | Toggle the virtual sustain pedal (MIDI CC 64) |
| `Tab` | Cycle the hardware arpeggiator Off / Up / Down / Up-Down |
| `F9` / `F10` | Start/stop live MIDI recording / toggle loop playback |
| `Backspace` | Panic: silence all voices |

The USB keyboard starts at octave C4 (`MIDI 60`). At the lowest octave setting, `base_midi` is C0 (`12`); signed note calculation then filters notes below A0 (`MIDI 21`) instead of wrapping them. HID `ErrorRollOver`/`POSTFail` reports are ignored.

### Hardware Register Map

| Offset | Register | Purpose |
|---|---|---|
| `0x00` | `slv_reg0` | Software active-key mask bits `31..0` |
| `0x04` | `slv_reg1` | Software active-key mask bits `63..32` |
| `0x08..0x24` | `slv_reg2..slv_reg9` | Eight voice phase increments, one per voice |
| `0x28` | `slv_reg10` | Waveform `[9:8]`, software override `[10]`, echo enable `[11]` |
| `0x2C` | `slv_reg11` | Packed MIDI packet `{status, data1, data2}` |
| `0x30` | `slv_reg12` | ADSR `[31:24]=release/10 ms`, `[23:16]=sustain`, `[15:8]=decay/10 ms`, `[7:0]=attack/ms`; default is `0x14991204`, Piano is `0x2800B40B` |
| `0x34` | `slv_reg13` | Firmware HUD state: mode `[4:3]`, octave index `[2:0]`; C0 is octave index 0 |
| `0x38` | `slv_reg14` | Master volume `[7:0]`, arpeggiator mode `[9:8]`, arpeggiator rate `[23:16]` |

The hardware engine combines its own gated voice mask with the software mask for the HDMI piano display. The scope sample is 8-bit unsigned offset-binary; each packed spectrum band is 6 bits (`band[k]` at `[k*6 +: 6]`). These are core readback ports, not additional AXI registers.

### Validation Status

- The latest Vivado 2022.2 `hdmi_text_controller_v2_0` OOC timing report meets 100 MHz setup with WNS **+0.121 ns** and TNS **0.000 ns**.
- The full-design routed rebuild after these refactors meets 100 MHz timing with setup WNS **+0.439 ns**, TNS **0.000 ns**, hold WHS **+0.021 ns**, and THS **0.000 ns**.
- Standalone RTL/XSim regressions cover Piano and HUD rendering, constant-color waterfall ribbons, silent spectrum caps, volume tap isolation, UP/DOWN arpeggiation, C4/F#5/idle 7-segment decode, and RGB PWM.
- The spectrum pixel regression feeds C2 and C7 tones through the filter bank and verifies bass pixels at the leftmost bar and treble pixels at the rightmost bar.
- A clean MicroBlaze `synth_app.elf` build from current firmware sources succeeds using the generated MicroBlaze compile/link flags.
- Standalone smoke tests cover MIDI A0/C8 mapping, bottom-octave USB note filtering, key highlighting, and scope-trace rendering. Board-level audio and display behavior still requires hardware testing.

### MIDI UART Bridge

Install the PC-side dependencies and run `midi_bridge.py`:

MIDI-file playback selects Acoustic Piano before the first event and ignores file
program changes by default; pass `--allow-program-change` to forward them.

```bash
pip install mido pyserial
python scripts/midi_bridge.py --list
python scripts/midi_bridge.py --port COM8
python scripts/midi_bridge.py --port COM8 --midi song.mid
```

The bridge forwards raw MIDI data at `115200` baud. It skips General MIDI Channel 10 percussion unless `--include-drums` is supplied and octave-folds Note On/Note Off messages into `21..108`.
MIDI-file playback sends sustain-off and all-notes-off messages on completion or interruption.

Supported live MIDI controls include CC 64 (sustain), CC 123/120 (all-notes-off/panic),
CC 7 (master volume), CC 14 (arpeggiator mode), CC 73 (Attack), CC 75 (Decay),
CC 79 (Sustain), and CC 72 (Release). All ADSR CC values use the 0..127 MIDI range
and are scaled into the live 8-bit ADSR register bytes.

---

## Repository & File Overview

```text
FPGA-polyphonic-synthesizer/
├── hw/design/
│   ├── mb_usb_hdmi_top.sv             # Board-level MicroBlaze/USB/HDMI top integration
│   ├── piano_mapper.sv                # Board design's legacy HUD/scope/spectrum/piano renderer
│   └── poly_synth_core.sv             # Mirrored eight-voice audio core (kept byte-identical to IP copy)
├── ip_repo/hdmi_text_controller_1_1/src/
│   ├── hdmi_text_controller_v2_0.sv   # AXI peripheral wrapper and pixel pipeline integration
│   ├── hdmi_text_controller_v2_0_AXI.sv # AXI4-Lite registers, palette RAM, and VGA readback
│   ├── piano_mapper.sv                # Packaged HUD, oscilloscope, spectrum, waterfall, and piano renderer
│   ├── poly_synth_core.sv             # Eight-voice wavetable, ADSR, mixer, echo, and Sigma-Delta audio
│   ├── midi_synth_engine.sv           # MIDI FIFO, voice allocation, and note/control handling
│   ├── VGA_controller.sv              # VGA timing and pixel coordinates
│   ├── Color_Mapper.sv                # Text/palette pixel color selection
│   ├── font_rom.sv                    # On-screen character glyph data
│   └── hdmi_text_controller_v2_0_tb.sv # AXI peripheral simulation testbench
├── ip_repo/hdmi_text_controller_1_1/drivers/hdmi_text_controller_v1_0/src/
│   ├── hdmi_text_controller.c         # Generated-style standalone peripheral driver
│   └── hdmi_text_controller.h         # Peripheral driver declarations
├── sw/
│   ├── src/
│   │   ├── main.c                     # C runtime entry point
│   │   ├── synth_controller.c         # USB keyboard, UART MIDI, HUD, preset, ADSR, and looper control
│   │   ├── synth_hw.h                 # Shared AXI, MIDI, ADSR, preset, and USB HID definitions
│   │   ├── midi_engine.c              # AXI register writes and MIDI event helpers
│   │   ├── midi_engine.h              # MIDI engine API and ADSR presets
│   │   └── lw_usb/
│   │       ├── HID.c                  # Boot-keyboard reports and HID device handling
│   │       ├── MAX3421E.c             # MAX3421E USB host controller driver
│   │       └── transfer.c             # USB host transfer primitives
│   └── workspace/                     # [IGNORED] Local Vitis workspace, BSPs, and .elf binaries
├── tests/
│   ├── audio_profile_regression_tb.sv # Waveform, ADSR, and output level regression
│   ├── mixer_attack_regression_tb.sv  # Polyphonic mixer and attack accent regression
│   ├── rtl_visual_regression_tb.sv    # HUD, waterfall, envelope, and analyzer regression
│   ├── spectrum_orientation_tb.sv     # Bass-to-treble spectrum ordering regression
│   └── rtl_board_io_tb.sv             # Board-facing audio/display I/O regression
├── scripts/                            # Vivado/Vitis rebuild, program, and MIDI bridge scripts
├── export/                             # [IGNORED] Generated .xsa handoff (with bitstream)
└── build/                              # [IGNORED] Generated Vivado project and implementation reports
```

---

## Core Git Rules (Cross-Platform Compatibility)

1. **Never commit `build/`, `export/`, or `sw/workspace/`.** All three directories are generated locally via `scripts/`.
2. **Never commit `.xpr`, `.bd`, or `.xsa` files.** Opening a project on UIUC EWS (Vivado 2023.1+) upgrades project metadata and breaks compatibility with Vivado 2022.2.
3. **Only export `recreate.tcl` and custom IP packages (`ip_repo/`) from Vivado 2022.2** (Windows or ECEB lab workstations).
4. **Always edit human-written code inside `hw/`, `ip_repo/`, and `sw/src/`.** Never edit files inside `build/`.
5. **Run all scripts from the repository root (`FPGA-polyphonic-synthesizer/`).**

---

## Hardware Workflow (Vivado 2022.2)

> **First-Time Clone Note:** Because `export/*.xsa` is not tracked in Git, run `build_hw.tcl` once after cloning the repository to generate your local `export/*.xsa` before running any Vitis software scripts.

### 1. Hardware Automation Scripts
* **Full Build from Scratch (`build_hw.tcl`):** Wipes `build/`, recreates the Vivado project inside `build/FPGA-polyphonic-synthesizer/` from `scripts/recreate.tcl`, generates Block Design output products, runs synthesis/implementation, checks setup/hold timing slack (`WNS`/`WHS`), and exports `export/*.xsa` locally.
  ```bash
  vivado -mode batch -source scripts/build_hw.tcl
  ```
* **Fast Incremental RTL Build (`rebuild_hw.tcl`):** Opens the existing `.xpr` inside `build/*/*.xpr`, keeps cached Block Design IPs intact, re-runs synthesis/bitstream generation after RTL edits in `hw/`, checks timing slack, and updates `export/*.xsa` locally.
  ```bash
  vivado -mode batch -source scripts/rebuild_hw.tcl
  ```

### 2. Opening the Project in the Vivado GUI
* **If `build/` already exists:** Double-click `build/FPGA-polyphonic-synthesizer/FPGA-polyphonic-synthesizer.xpr`.
* **If `build/` does not exist yet (Windows Vivado 2022.2 Tcl Shell):**
  ```tcl
  cd C:/path/to/FPGA-polyphonic-synthesizer
  file mkdir build
  cd build
  source ../scripts/recreate.tcl
  start_gui
  ```
* **Testing Synthesis/Implementation on UIUC EWS (SSH):**
  ```bash
  cd ~/FPGA-polyphonic-synthesizer
  module load xilinx/2023.1
  vivado -mode batch -source scripts/build_hw.tcl
  ```
  *(Note: Never run `write_project_tcl` from EWS 2023.1+.)*

### 3. Saving Block Design or Project Changes (Vivado 2022.2 Only)
Whenever you add/remove files in `hw/`, modify the Block Design, or repackage a custom IP in `ip_repo/`:
1. When adding new files in Vivado, ensure they live in `hw/` first and **uncheck "Copy sources into project"**.
2. Keep **Incremental Synthesis disabled** in Vivado Settings so `recreate.tcl` never references local `.dcp` checkpoints.
3. In the Vivado Tcl Console (navigate to `build/` via `cd ..` if currently inside `build/FPGA-polyphonic-synthesizer`), run:
   ```tcl
   write_project_tcl -force ../scripts/recreate.tcl
   ```
4. Commit and push `hw/`, `ip_repo/`, and `scripts/recreate.tcl`. Your partner pulls the changes and runs `build_hw.tcl` (or `rebuild_hw.tcl`) locally to generate their own `.xsa`.

---

## Software Workflow (Vitis 2022.2 & XSCT)

> **Important:** Close any open Vitis GUI windows before running XSCT scripts so `.metadata/.lock` is not held. Ensure you have run `build_hw.tcl` or `rebuild_hw.tcl` at least once so `export/*.xsa` exists locally.

### 1. Software Automation Scripts
* **Full Build & Flash (`run.tcl`):** Runs `build_sw.tcl` followed immediately by `program_board.tcl`—rebuilding the platform/app from your local `export/*.xsa` and flashing the Urbana Board in one step:
  ```bash
  xsct scripts/run.tcl
  ```
* **Full Platform & App Build Only (`build_sw.tcl`):** Wipes `sw/workspace/`, creates `urbana_platform` and `synth_app` from your local `export/*.xsa`, soft-links `sw/src/`, and compiles `synth_app.elf` without flashing:
  ```bash
  xsct scripts/build_sw.tcl
  ```
* **Fast Incremental Edit & Flash (`rebuild_app.tcl`):** Recompiles `synth_app.elf` (~3 seconds) after editing existing `.c`/`.h` files in `sw/src/` and immediately flashes the Urbana Board:
  ```bash
  xsct scripts/rebuild_app.tcl
  ```
* **Flash Board Only (`program_board.tcl`):** Programs the Spartan-7 (`xc7s50`) with the `.bit` file and downloads/runs `synth_app.elf` on `MicroBlaze #0`:
  ```bash
  xsct scripts/program_board.tcl
  ```

### 2. Using the Vitis GUI
* Launch **Vitis 2022.2** and set the workspace to `<repo_root>/sw/workspace` (or run `exec cmd /c start vitis -workspace ./sw/workspace` followed by `exit` in XSCT).
* Files inside `sw/src/` are soft-linked into `synth_app/src`—edits saved in Vitis or VS Code modify `sw/src/` directly for Git.

### 3. Troubleshooting Notes
* **Custom IP `Makefile` Bug on Windows:** If a newly packaged IP driver fails to compile with `cc1.exe: fatal error: *.c: Invalid argument`, update `ip_repo/<ip_name>/drivers/<ip_name>/src/Makefile` to use `LIBSOURCES=$(wildcard *.c)` and `OBJECTS = $(addsuffix .o, $(basename $(wildcard *.c)))`, then repackage the IP in Vivado 2022.2.