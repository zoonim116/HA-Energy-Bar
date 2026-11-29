# HA Energy Bar

Native macOS menu bar app for Home Assistant: live solar, microinverter,
battery, grid and home load, with today's energy totals.

It reads live data from [Home Assistant](https://www.home-assistant.io/) (including
the EV charger) and is the desktop companion to the Home Energy mobile app (Flutter),
using the same sensor detection and data rules.

## Screenshots

**Menu bar**: solar · home · battery (↓ charging / ↑ discharging) · grid

<p>
  <img src="docs/menubar-light.png" alt="Menu bar item on a light menu bar" height="24">
  &nbsp;
  <img src="docs/menubar-dark.png" alt="Menu bar item on a dark menu bar" height="24">
</p>

**Popover**: click the menu bar item. Three phosphor colours are available in Settings.

<table>
  <tr>
    <td align="center"><img src="docs/popover-day.png" alt="Day: solar export, EV charging" width="260"></td>
    <td align="center"><img src="docs/popover-evening.png" alt="Evening: battery discharging, grid import" width="260"></td>
    <td align="center"><img src="docs/popover-night.png" alt="Night: running on battery" width="260"></td>
  </tr>
  <tr>
    <td align="center"><sub>Day: exporting, EV charging, green</sub></td>
    <td align="center"><sub>Evening: battery + grid, amber</sub></td>
    <td align="center"><sub>Night: on battery, ice</sub></td>
  </tr>
</table>

<sub>Screenshots are generated from demo data: `swift run HomeEnergyBar --render-preview docs`.</sub>

## Features

- **Menu bar**: pick any of solar, solar + microinverter, home load,
  battery % (↓ charging / ↑ discharging), battery power, grid
  (positive = import, `−` = export), microinverter / GEN port, EV charger and
  inverter temperature. The item dims when the connection is lost.
- **Popover**: all live values with PV1 / PV2 strings, battery state and power,
  grid direction, GEN-port device (microinverter, generator or SmartLoad),
  inverter throughput and temperature, time to sunset or sunrise, the solar
  forecast for the rest of the day, and today's totals (generation, consumption,
  import, export, in kWh).
- **Live updates** over the Home Assistant WebSocket API (`subscribe_entities`),
  with automatic reconnects and reconnects after sleep.
- **Sensor auto-detection** for Deye / Solarman / Modbus-style names; any sensor
  can be overridden by hand. Battery and grid sign conventions are learned from
  the energy balance or set by hand.
- **Today's totals** come from recorder statistics. Meters set up in HA's Energy
  dashboard take priority.
- Monochrome "phosphor" look (green / amber / ice), JetBrains Mono, kW or W.
- Interface in English, Ukrainian and Russian (follows the system language).
- Cloudflare Access service-token support for instances behind Cloudflare Zero Trust.

## Install

1. Download the latest **HA-Energy-Bar-x.y.z.dmg** from
   [Releases](../../releases/latest), open it and drag **HA Energy Bar** to Applications.
2. The app is not notarized by Apple (no paid developer account), so macOS blocks
   the first launch with "Apple could not verify…". Allow it once:
   - **System Settings → Privacy & Security**, scroll down, **Open Anyway**; or
   - in Terminal: `xattr -dr com.apple.quarantine "/Applications/HA Energy Bar.app"`
3. Launch it. **Settings** opens on first run: enter your Home Assistant URL
   (e.g. `http://homeassistant.local:8123`) and a
   [long-lived access token](https://developers.home-assistant.io/docs/auth_api/#long-lived-access-token)
   (HA → Profile → Security → Long-lived access tokens), then press **Save & Connect**.

Requires **macOS 14 Sonoma or later**. Universal build (Apple Silicon and Intel).

The token (and the optional Cloudflare secret) are stored in the login Keychain.
Because the app is ad-hoc signed, macOS may ask for Keychain access once after each
update. Choose **Always Allow**.

## Build from source

Requires Xcode 15+ or the Swift 5.9+ toolchain (`xcode-select --install`).

```sh
git clone https://github.com/zoonim116/HA-Energy-Bar.git
cd HA-Energy-Bar
./build_app.sh                  # → "dist/HA Energy Bar.app" (universal, ad-hoc signed)
./build_app.sh install          # also copies it to /Applications and launches it
./build_app.sh package 1.0.0    # → dist/HA-Energy-Bar-1.0.0.dmg / .zip / .sha256
```

## Releasing

Releases are built by GitHub Actions (`.github/workflows/release.yml`). Tag a
version and push the tag:

```sh
git tag v1.0.0
git push origin v1.0.0
```

The workflow runs the tests, builds the universal app and publishes a GitHub
Release with the DMG, ZIP and SHA-256 checksums attached. `ci.yml` builds and
tests every push to `main` / `master` and every pull request.

## Usage

| Action | Result |
|---|---|
| Left click | Popover with all values |
| Right click | Refresh / Settings / Quit |
| Settings → Menu bar | Values shown in the bar, icons, kW/W, colour, launch at login |
| Settings → Signs | Force grid / battery sign conventions (default: learned) |
| Settings → Sensors | Override any detected entity (empty = auto) |

### Troubleshooting

```sh
# Connect with the saved settings and print the detected sensors and current values
"/Applications/HA Energy Bar.app/Contents/MacOS/HomeEnergyBar" --diagnose

# Regenerate the README screenshots from demo data (run from the repo root)
swift run HomeEnergyBar --render-preview docs
```

## Project layout

```
Package.swift
Sources/
  HomeEnergyCore/        UI-free logic (unit-tested)
    HAEntity.swift         entity model, subscribe_entities event decoding
    Detection.swift        sensor auto-detection (roles, scores, device prefix)
    Snapshot.swift         snapshot building, GEN port, sign learning, Energy prefs, day totals
  HomeEnergyBar/         the app (AppKit status item + SwiftUI)
    App.swift              entry point, status item, menu bar rendering, --diagnose / --render-preview
    HAClient.swift         REST /api/states + WebSocket client
    EnergyStore.swift      connection loop, live snapshot, statistics
    Settings.swift         preferences (UserDefaults) and Keychain
    DashboardView.swift    popover
    SettingsView.swift     settings window
    Theme.swift, L10n.swift
Resources/
  Fonts/                 JetBrains Mono (SIL OFL 1.1, see OFL-LICENSE.txt)
  Icons/                 line icons (SVG, rendered as templates)
Tests/HomeEnergyCoreTests/
build_app.sh             builds and signs the .app bundle
```

## Tests

```sh
swift test
```

## Credits

- [JetBrains Mono](https://www.jetbrains.com/lp/mono/) font, SIL Open Font License 1.1.
- Data from the [Home Assistant WebSocket API](https://developers.home-assistant.io/docs/api/websocket).
