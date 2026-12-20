<img src="docs/vitals-icon.png" align="right" width="96" alt="Vitals icon">

# Vitals

**A lightweight system monitor for the macOS menu bar.** Glance at CPU load, chip temperature, and memory use without opening Activity Monitor. Click the pulse icon for the full panel.

[Download for Apple Silicon](https://github.com/Marat-ctrl/vitals/releases/latest) · macOS 14+

## What it shows

- **Menu bar:** any one reading, CPU and temperature together, all three, or just the icon. The indicator fits the current text. It keeps the last valid CPU reading between samples rather than flashing a dash.
- **Detailed panel:** system and per-core CPU load, GPU utilization, memory pressure and swap, disk and network throughput, battery charge and cycles, and the temperatures your Mac exposes. CPU, GPU, and temperature charts show up to 60 seconds while the panel is open.
- **Controls:** choose the visible cards and refresh interval, and optionally launch at login. The app has no Dock icon. Close the panel with Esc or a click outside it.
- **Background sampling:** only the menu bar readings are polled when the panel is closed. Icon-only mode stops the polling timer altogether.

Vitals uses SwiftUI and AppKit. It uses Liquid Glass on macOS 26 and later when built with the matching SDK, and a translucent system material on older supported versions.

## Install

Download the ZIP from [Releases](https://github.com/Marat-ctrl/vitals/releases/latest), unzip it, and move `Vitals.app` to Applications or `~/Applications`. The release is ad-hoc signed, not notarized. If macOS blocks the downloaded copy, build it locally with the commands below.

## Build & test

Install Apple Command Line Tools, then run:

```sh
./build.sh --install
./Tests/regression.sh
./Tests/smoke.sh
```

The build produces `Vitals.app` in the checkout and installs a copy to `~/Applications` with `--install`. No Xcode project or administrator privileges are required. Build and runtime checks were run on a MacBook Air M3.

## Hardware notes

Temperature labels are grouped by component when identifiable; an SMC label is not necessarily a physical core number. Availability varies by Mac model and macOS version. Current CPU/GPU clocks and total Mac power are not reported by this release. Battery wattage measures charge or discharge at the battery, not the entire Mac.
