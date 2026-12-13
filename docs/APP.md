# The S0ixStandby app

A tour of the menu bar app with screenshots from an HP EliteBook 840 G8
(Tiger Lake). For what each pane shows, the install and the build, see
[app/README.md](../app/README.md).

The app reads what the kext measured; it changes nothing. Everything it
shows is also in `macos/s0ix-status.sh`, and its suggestions come from
`macos/s0ix-suggest.sh`, so the app and the terminal always agree.

## Menu bar

<img src="images/app/menu.png" width="364" alt="The menu bar dropdown: last sleep reached S0i3.0, SLP_S0 99.0 %, PC10 99 %, CC7 99 %, the S0i2.0 / S0i3.0 split, wake source, display and GPU state, two suggestions">

The last sleep at a glance: SLP_S0, package PC10 and core CC7 for the last
Deep Idle stretch, the S0i2.0 / S0i3.0 split, what woke it, the display and
GPU state at sleep, and the first two suggestions.

The figures here are for the **last Deep Idle stretch** (the time since the
last dark wake). The main window's *Last sleep* covers the **whole sleep**,
dark wakes included, so its SLP_S0 is lower when there were dark wakes
(99.0 % here, 80.5 % there for the same sleep with 14 dark wakes).

## Last sleep

![Last sleep: SLP_S0, PC10, CC7, dark wakes; substates and device states; PCH blocks still on at the halt; suggestions; C-states; recent sleeps](images/app/last-sleep.png)

- **Top:** SLP_S0 over the whole sleep, PC10, CC7 and the dark wakes.
- **Battery** (sleeps on battery): the charge before and after on a
  0–100 % gauge, what the sleep used, and the drain in %/h. It uses the
  battery's raw capacity, so it is finer than the whole-number `Charge:` in
  `pmset -g log` that `s0ix-test.sh night` uses (e.g. 0.99 %/h here against
  0.76 %/h from 90 % → 86 %).
- **Low-power substates:** the S0i2.0 / S0i3.0 split and what each device
  was doing (display, GPU, Wi-Fi, audio, ISH, HPET fix).
- **PCH blocks still on at the halt:** the PMC's list. When SLP_S0 was
  reached anyway, they didn't block it (CNVI here).
- **C-states:** package and boot core, as a share of the sleep and of the
  halt.
- **Recent sleeps:** the last five; *History* has them all.

## History

![History: SLP_S0 per sleep chart and a table of sleeps](images/app/history.png)

Every sleep with its length, power source, deepest substate, SLP_S0 over the
whole sleep, dark wakes and battery drain (%/h, for sleeps of an hour or more
on battery). Sleeps taken while the app wasn't running come from
`pmset -g log` and show a dash where only the kext could have measured.

## What to try next

![What to try next: two suggestions and the flags already set](images/app/try-next.png)

Hints from what worked on other machines, not a verdict. Flags already set
this boot are listed and not suggested again. The version hint in this
screenshot is real: the kext had been updated to 0.9.1 while the app (and the
scripts inside it) were still 0.9.0.

## Details

![Details: every kext property, grouped, with a filter](images/app/details.png)

Everything the kext reports, grouped as in `s0ix-status.sh`, with a filter.
Values can be selected and copied.

## Setup check

![Setup check: versions, platform and boot-args](images/app/setup-check.png)

Versions (kext, app, scripts), **Open at login** (on from the first launch of
0.10.2; the GPU restart watch only saves a hang while the app runs), the platform checks (Deep Idle, CPU model,
blocker map, `_DSM`, LPIT, HPET fix, power button, Wi-Fi driver), and the
boot-args of this boot next to the ones in NVRAM for the next boot.

## Report for GitHub

![Report for GitHub](images/app/report.png)

**Make report** runs `s0ix-status.sh` and removes UUIDs, kernel addresses,
your user and computer name, and serial numbers. Read it before you post it.
For the kernel log lines too, run the script with `sudo` in Terminal.
