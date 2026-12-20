<div align="center">
  <img src="docs/vitals-icon.png" width="90" alt="Vitals">
  <h1>Vitals</h1>
  <p><strong>See how hard your Mac is working, right from the menu bar.</strong></p>
  <p><a href="https://github.com/Marat-ctrl/vitals/releases/download/v1.1.2/Vitals-1.1.2-arm64.zip"><strong>Download Vitals for Apple Silicon</strong></a> · <a href="https://github.com/Marat-ctrl/vitals/releases/latest">Release notes</a></p>
  <p>macOS 14+ · No Dock icon · No admin privileges</p>
</div>

When your Mac feels hot or slow, Vitals gives you the numbers without making you leave what you’re doing. Keep CPU load, chip temperature, and memory use up top. Click the pulse icon for per-core readings, live graphs, and a breakdown of available temperature sensors.

<div align="center">
  <img src="docs/vitals-overview.png" width="46%" alt="Vitals in dark mode showing total CPU load, performance and efficiency cores, and GPU history">
  <img src="docs/vitals-sensors.png" width="46%" alt="Vitals in light mode showing CPU, GPU, SSD, battery, memory, and case temperatures">
</div>

<sub>Previews of the Vitals interface with sample readings. The current app interface is in Russian.</sub>

## A quick look or the full picture

| At a glance | One click away |
| --- | --- |
| CPU load, chip temperature, and memory use | CPU by core, GPU load, memory pressure, and swap |
| One reading, two, all three, or just the icon | Available temperature sensors, disk and network throughput, and battery status |
| Compact text that fits the current values | Up to 60 seconds of CPU, GPU, and temperature history while the panel is open |

Vitals runs in the menu bar and only samples the readings you’ve asked it to show when the panel is closed. Choose icon-only mode to stop polling altogether while the panel is closed. The gear menu lets you choose cards, refresh frequency, and whether to start at login.

## Install

1. [Download the ZIP](https://github.com/Marat-ctrl/vitals/releases/download/v1.1.2/Vitals-1.1.2-arm64.zip) for Apple Silicon.
2. Unzip it and move `Vitals.app` to Applications or `~/Applications`.
3. Open Vitals and look for the pulse icon in the menu bar.

The downloadable build is ad-hoc signed, not notarized. If macOS blocks the downloaded copy, build it locally with Apple’s Command Line Tools.

## Build locally

```sh
./build.sh --install
./Tests/regression.sh
./Tests/smoke.sh
```

The build produces `Vitals.app` in the checkout. With `--install` it also installs a copy to `~/Applications`. No Xcode project is needed. The release was tested on a MacBook Air M3.

Vitals uses SwiftUI and AppKit. It uses Liquid Glass on macOS 26 and later when built with the matching SDK, and a translucent system material on compatible older versions. Sensor availability depends on the hardware. Current CPU/GPU frequencies and total system power aren’t shown in this release; battery wattage is not whole-Mac power.

## Developer

[**Marat Vakilov (@Marat-ctrl)**](https://github.com/Marat-ctrl) · Project lead, [product design](docs/design.md), and maintainer.
