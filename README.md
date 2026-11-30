# FPGA Polyphonic Synthesizer (ECE 385 — Urbana Board)

Hardware and embedded MicroBlaze software repository for the Spartan-7 (`xc7s50csga324-1`) Urbana Board using **AMD Vivado & Vitis 2022.2**.

---

## Current Project State

The current implementation is an eight-voice hardware MIDI synthesizer with an 88-key (A0-C8) piano renderer on the 640x480 HDMI display.

### Implemented Features

- Eight hardware synthesizer voices running in the `hdmi_text_controller` custom IP.
- Hardware MIDI event FIFO with 64 entries.
- Hardware tuning and key highlighting cover MIDI `21..108` (A0-C8); out-of-range MIDI notes are octave-folded into that range.
- Idle/release/active voice allocation and oldest-active voice stealing across all eight voices.
- Sine, sawtooth, square, and multi-harmonic acoustic piano waveforms with hardware velocity scaling and ADSR envelopes. Piano partials are processed over a four-cycle registered path.
- The eight-voice mixer applies quarter-scale gain plus additional attenuation for dense chords; the sigma-delta input is bounded to 75% of full scale.
- MIDI CC 64 sustain pedal with 3x natural damper bleed, silent-voice reclamation, a 1.1-second maximum hold, and damper-aware voice stealing; 4096-sample 16-bit echo buffer (about 335 ms at its decimated rate; two BRAM36 tiles).
- HDMI highlighting derived directly from the eight active hardware voice gates.
- A rising 128-frame note-history waterfall aligned to the 88-key keyboard, plus an eight-band shift-add audio spectrum analyzer beside the live oscilloscope.
- USB boot-keyboard support with six simultaneous HID key slots.
- HDMI oscilloscope trace, waveform and polyphony indicators, ADSR bars, and firmware octave/looper status HUD.
- USB piano controls, octave shifting from C2 to C7, waveform controls, live looper, and UART MIDI input.
- A PC-side Python MIDI bridge for USB MIDI controllers and MIDI files.
- Mono synth audio is duplicated to `audio_l` and `audio_r` on `B13`/`B14`.

### HDMI Visualizer Layout

- HUD remains at y=0..63.
- The oscilloscope occupies x=24..407, y=72..223; the eight-band spectrum analyzer is beside it at x=424..615, y=72..223.
- The 128-row note-history waterfall fills x=8..631, y=232..359 and scrolls upward by one row per frame. Active ribbons keep a constant preset color, inactive lanes use a solid dark background, and white-key trails continue beneath inactive black-key positions.
- The spectrum analyzer uses segmented cyan bars and suppresses peak caps when the live band level is zero.
- The A0-C8 keyboard is at x=8..631, y=364..459, with black keys ending at y=421.

### USB Keyboard Controls

| Key | Function |
|---|---|
| `A` through `'` | Piano notes in the selected octave |
| `[` / `]` | Shift the USB piano octave down/up |
| `1` / `2` / `3` | Select sine / sawtooth / square and restore the standard ADSR profile |
| `4` | Select the acoustic piano preset (smooth ADSR; echo off by default) |
| `5` | Toggle echo |
| `6` | Toggle the virtual sustain pedal (MIDI CC 64) |
| `-` | Start/stop live MIDI event recording |
| `=` | Toggle loop playback |
| `Backspace` | Panic: silence all voices |

The USB keyboard starts at octave C4 (`MIDI 60`). HID `ErrorRollOver`/`POSTFail` reports are ignored.

### Hardware Register Map

| Offset | Register | Purpose |
|---|---|---|
| `0x00` | `slv_reg0` | Software active-key mask bits `31..0` |
| `0x04` | `slv_reg1` | Software active-key mask bits `63..32` |
| `0x28` | `slv_reg10` | Waveform `[9:8]`, software override `[10]`, echo enable `[11]` |
| `0x2C` | `slv_reg11` | Packed MIDI packet `{status, data1, data2}` |
| `0x30` | `slv_reg12` | ADSR `[31:24]=release/10 ms`, `[23:16]=sustain`, `[15:8]=decay/10 ms`, `[7:0]=attack/ms`; Piano preset is `0x23006E0B` |
| `0x34` | `slv_reg13` | Firmware HUD state: mode `[4:3]`, octave index `[2:0]` |

The hardware engine combines its own gated voice mask with the software mask for the HDMI piano display.

### Validation Status

- Fresh Vivado 2022.2 standalone OOC synthesis reports setup WNS **+0.219 ns** with a 10 ns `axi_aclk` constraint; the derived 25 MHz clock reports **+25.434 ns**. Vivado notes that `HD.CLK_SRC` is unset, so OOC clock insertion delay/skew is not estimated. The current full-system routed result reports setup WNS **+0.565682 ns** and hold WHS **+0.054583 ns**.
- The standalone RTL regression passes the held-key Piano envelope decay-to-silence check, ADSR HUD bars, constant-color waterfall at both vertical edges, white-key continuity beneath inactive sharps, active-sharp overlay, and silent spectrum-cap checks. The integrated testbench compiles and elaborates, but its full XSim run remains too slow to complete locally.
- A clean MicroBlaze `synth_app.elf` build from current firmware sources succeeds using the generated MicroBlaze compile/link flags.
- Standalone XSim smoke tests previously passed MIDI A0/C8 mapping, out-of-range octave folding, key highlighting, and scope-trace rendering. Board-level audio and display behavior still requires hardware testing.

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

---

## Repository Structure

```text
FPGA-polyphonic-synthesizer/
├── hw/                     # [TRACKED] SystemVerilog/Verilog RTL, testbenches, constraints (.xdc)
├── ip_repo/                # [TRACKED] Custom AXI IP repositories (e.g., hdmi_text_controller)
├── sw/
│   ├── src/                # [TRACKED] MicroBlaze C/C++ application sources (.c, .h)
│   └── workspace/          # [IGNORED] Local Vitis workspace, BSPs, and .elf binaries
├── scripts/
│   ├── recreate.tcl        # [TRACKED] Vivado project & Block Design blueprint (2022.2)
│   ├── build_hw.tcl        # [TRACKED] Full hardware rebuild + timing check + local .xsa export
│   ├── rebuild_hw.tcl      # [TRACKED] Fast incremental RTL build + timing check + local .xsa export
│   ├── build_sw.tcl        # [TRACKED] Full Vitis platform + application workspace build
│   ├── rebuild_app.tcl     # [TRACKED] Fast incremental C build + board programming
│   ├── program_board.tcl   # [TRACKED] JTAG bitstream + MicroBlaze .elf flashing script
│   └── run.tcl             # [TRACKED] Full software rebuild + board programming (build_sw + program_board)
├── export/                 # [IGNORED] Locally generated .xsa hardware handoff (with bitstream)
└── build/                  # [IGNORED] Local Vivado project (build/<project_name>/*.xpr) & outputs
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