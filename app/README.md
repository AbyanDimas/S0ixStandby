# S0ixStandby app

A menu bar app that shows what the S0ixStandby kext measured in the last
sleep and what to try next. Read-only, no root, macOS 13 or newer.
Screenshots: [docs/APP.md](../docs/APP.md).

| Where | Shows |
|---|---|
| Menu bar icon | the last sleep at a glance: laptop with a filled moon = SLP_S0 reached, with dots = PC10 only, outline moon = no sleep measured yet, warning triangle = shallow |
| Dropdown | SLP_S0 / PC10 / CC7, the S0i2.0 / S0i3.0 split, wake source, display and GPU, the first two suggestions |
| Last sleep | SLP_S0, PC10, CC7, dark wakes; on battery, the battery before and after with the drain %/h; low-power substates and device states; package and core C-states; what to try next; recent sleeps |
| History | each sleep: length, AC / battery, dark wakes, wake source; for sleeps taken while the app runs also SLP_S0 over the whole sleep, deepest substate and drain %/h. Sleeps the app missed come from `pmset -g log` (last two weeks); charts and a table |
| What to try next | every suggestion and the S0ixStandby flags already set |
| Details | everything `s0ix-status.sh` shows, grouped the same way: sleep measurement, SLP_S0 blockers (at the halt and live), wake, devices, GPU (and WhateverXe's retained-GT flag), display power, PCIe link PM and PMC LTR, `_DSM` / CPU / HPET, sleep trace, the kext's recent log; any new property under "Other"; with a filter |
| Setup check | kext / app / scripts, open at login, Deep Idle, CPU model, blocker map, `_DSM`, LPIT, HPET, power button, Wi-Fi driver, boot-args this boot vs NVRAM |
| GPU restart | after a `.gpuRestart` in this boot: a banner and a warning icon, and WhateverXe's hang record saved to `~/Library/Application Support/S0ixStandby/gpu-hang-<time>.txt` before a reboot loses it |
| Report for GitHub | `s0ix-status.sh` with UUIDs, kernel addresses, user and computer name and serials removed, ready to paste |

It refreshes every 2 minutes, after each wake and on demand.

## Icons

`app/Resources/AppIcon-1024.png` is the master; `build.sh` makes every size
and the `.icns` with `sips` / `iconutil`. The menu bar glyphs
(`Menu{Armed,Standby,Idle}{,@2x,@3x}.png`) are black-on-transparent template
images, so macOS draws them white in dark mode. README icon:
`docs/images/icon.png`.

## How it works

- The figures come straight from the kext's IORegistry properties, as in
  `s0ix-status.sh`.
- The suggestions come from `macos/s0ix-suggest.sh --json`, shipped inside
  the app: the script is the single rules engine, so the app and the terminal
  always say the same thing.
- **Open at login** is turned on at the first launch of 0.10.2 or later, since
  the GPU restart watch and the History record only work while the app runs.
  Turn it off in Setup check or in System Settings → General → Login Items;
  the app keeps that choice.
- The GitHub "newer release" check is off by default (Setup check has the
  switch); when on, it is one request to api.github.com at each refresh.
- Dark mode follows macOS: system colors everywhere, plus five status colors
  with a light and a dark shade (`Theme.swift`).

## Install

From the release: `S0ixStandby-<version>.pkg` installs the app in
`/Applications` and the scripts in `/Library/Application Support/S0ixStandby`.
It does **not** install or change the kext, the SSDTs or the EFI.

The app and package are ad-hoc signed, not notarized: on first open macOS
says it can't check the developer. Open it once, then allow it in System
Settings → Privacy & Security → "Open Anyway". To start it at login: System
Settings → General → Login Items.

## Build

Only in CI (`.github/workflows/build.yml`, job `app`): `app/build.sh` builds
a universal binary with SwiftPM, assembles the bundle, signs it ad hoc, and
makes the zip and the `.pkg`.
