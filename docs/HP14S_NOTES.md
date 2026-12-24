# HP 14s-dq5xxx Patch Notes (v0.10.22-hp14s.1)

Branch: hp14s-0.10.22 (based on labrouss/S0ixStandby v0.10.22, commit f474ca0).
Target: HP Laptop 14s-dq5xxx (Board 8A1F, BIOS F.22, RTL8822CE 01:00.0 under RP08 00:1c.0), macOS Sonoma 14.8.9 (23J631).

## Why this fork branch exists

Upstream S0ixStandby 0.10.22 does not include -s0ixrtwpm or -s0ixd3sleep, both required on HP 14s-dq5xxx. This branch ports both from hp14s-0.10.3 (77c258a) and adds read-only L1SS diagnostics:

- -s0ixrtwpm: manages RTL8822CE DBI 0x0719 (CLKREQ_SW_EN | L1_SW_EN, CLKREQ_N_PAD) during sleep/wake and restores the saved value on wake without modifying the Wi-Fi kext.
- -s0ixd3sleep: keeps driverless PCI endpoints 00:04.0 (8086:461d DPTF) and 00:08.0 (8086:464f GNA0) in D0 while awake and transitions them to D3hot only during sleep, preserving upstream 0.10.22 PME_En/PME_Status cleanup.
- Read-only RTL8822CE L1SS diagnostics: walks PCIe extended cap 0x001E on 01:00.0 and parent bridge 00:1c.0 (IOPCI2PCIBridge), publishing EP/RP LnkCtl, DevCtl2, and L1Sub1.

## Live sleep/wake verification (internal EFI, 2026-12-24 13:25:50 -> 13:26:19)

```text
Wake from Deep Idle [CDNVA] (29s battery sleep, 19% -> 19%, BT earbuds connected)
Last sleep type = 7   Last DSM entry/exit = Yes   PC10 = 99%   CC7 = 99%
Last wake source: GPE 0x6e (EC), GPE 0x70, GPE 0x71
EC filter totals: 1 sleeps, 0 ignored wakes, 0 queries ignored
HDA PCI power state: PMCSR D3/D3, PGCTL 0x1b->0x00, CGCTL 0x00->0xfb09ff
LPSS 00:15.0 / 00:15.1: D3 at sleep and halt
GPU state after sleep: retained (status page / execlist mode)
RTL8822CE L1SS: EP LnkCtl=0x0143 DevCtl2=0x0400 L1Sub1=0x406e000f | RP LnkCtl=0x0043 DevCtl2=0x0400 L1Sub1=0x406e281f
Last SLP_S0 blockers at halt: ("SPB")   Last residency us = 0
```

Binary SHA-256: 53846785c937c1c78a9a2174ff1715ea6813e488848a074472f3141e7ceac308
Info.plist SHA-256: 74e6eff4805612d0fff7cc3e15f74eb14c3a7d5163e295c3181f1a2a121de22a

## Safety notes for future sessions

- Never add -s0ixacnortc on BIOS F.22 (triggers CMOS Checksum Reset 502 and counterfeit battery warning).
- s0ixtrace= stays off by default (zero CMOS writes). Do not enable it without explicit reason.
- Release binary strips local symbols (__realmain/__antimain/__start/__stop) while retaining _kmod_info; verify active state via kextstat and IORegistry.
- SPB (00:1c.0 -> RTL8822CE 01:00.0) remains the sole SLP_S0 blocker (residency 0 us) despite PC10 = 99%.
