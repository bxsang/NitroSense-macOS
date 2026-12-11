# NitroSense for macOS

A native macOS take on Acer **NitroSense** for Hackintosh laptops: fan control, power plan,
4-zone RGB keyboard, battery charge limit and live monitoring, from a menu bar app that looks
like the Windows original.

This is [@bxsang](https://github.com/bxsang)'s fork of
[ptnzzn/NitroSense-macOS](https://github.com/ptnzzn/NitroSense-macOS) 1.1.1, adding and
verifying **Acer Nitro 5 AN515-56** support.

> [!IMPORTANT]
> **AN515-57:** upstream, tested on macOS 26.7.1 with OpenCore 1.0.9.
>
> **AN515-56 (this fork): verified on macOS 26.7.3** with OpenCore 1.0.8 on an
> i5-11300H / BIOS V1.10 unit: fan control, 4-zone RGB, the NitroSense key,
> Quiet/Default/Extreme power modes and battery-limit readback all work.
> The EC register map is the same family as the AN515-57; power modes use an
> AN515-56-specific EC `0x2C` fallback. See [docs/AN515-56.md](docs/AN515-56.md).

> [!WARNING]
> The kext writes to the embedded controller. It is only verified on the
> **AN515-57** (upstream) and **AN515-56** (this fork). Do not install it on a
> different Nitro/Predator model without checking that model's EC layout first.
> Read the [safety notes](#safety).

![Main window](docs/images/main.png)

## Supported models

| Model | Status | Notes |
| --- | --- | --- |
| Acer Nitro 5 **AN515-57** | ✅ Upstream tested | i5-11400H, macOS 26.7.1, OpenCore 1.0.9 |
| Acer Nitro 5 **AN515-56** | ✅ Verified in this fork | i5-11300H, BIOS V1.10, macOS 26.7.3, OpenCore 1.0.8; EFI: [bxsang/AN515-56-EFI](https://github.com/bxsang/AN515-56-EFI) |

Both use `\_SB.PC00.WMID`, `\_SB.PC00.LPCB.EC0`, `\_SB.PC00.LPCB.PS2K` and
EC RAM at `0xFE0B0800`.

## Features

- **Fan Control**: Auto, Max, Custom (separate CPU / GPU duty) and a temperature **Curve** with an
  editor. The curve drives the CPU fan by default; the GPU fan can follow it too.
- **Failsafe**: both fans go to max at 95 °C (configurable) until things cool down 10 °C, in
  every fan mode. Fans return to Auto whenever the daemon stops.
- **Power Plan**: Quiet / Balance / Extreme (the firmware operating mode).
- **Keyboard Lighting**: 4-zone static colours with per-zone on/off, dynamic effects
  (Breathing, Wave, Zoom, Meteor, Shifting, Neon, Twinkling) with speed, direction and colour,
  brightness, and "backlight off after 30 seconds".
- **Battery charge limit (80 %)**, **USB charging when powered off**.
- **Monitoring**: CPU / GPU temperature, CPU load and CPU package power (W) with 5-minute graphs
  and a hover readout; whole-machine draw while on battery.
- The **NitroSense key** above the keyboard opens the window (press again to close it).
- **Menu bar** readout of CPU · GPU temperature with quick controls. The app starts in the
  background at login; open it from the menu bar, Launchpad or Finder.
- Settings live in a root daemon and are **re-applied at boot and after sleep** (the firmware
  forgets PSEE, the keyboard colours and some modes on every boot).
- `nitroctl` command-line tool for everything above.

| Keyboard Lighting (static) | Keyboard Lighting (dynamic) |
| --- | --- |
| ![Static](docs/images/lighting-static.png) | ![Dynamic](docs/images/lighting-dynamic.png) |

| Fan Curve | Menu bar | Settings |
| --- | --- | --- |
| ![Fan curve](docs/images/curve.png) | ![Menu bar](docs/images/menu.png) | ![Settings](docs/images/settings.png) |

![Monitoring hover](docs/images/monitoring-hover.png)

## Verified on the AN515-56 (2026-12-12)

| Test | Result |
| --- | --- |
| EC base / map | `0xFE0B0800`; CPU/GPU temps, fan RPM and battery string `AP18E7M` match |
| Fan max | CPU **2205 → 5357 RPM**, GPU **2542 → 6382 RPM**; CPU temp 77 → 51 °C |
| Fan manual 50 % | CPU **4000 RPM**, GPU **4545 RPM**; Auto restores ~1935/2325 |
| 4-zone RGB | all red, then per-zone `00FF00 / 0000FF / FF00FF / FFFF00`, restored white |
| NitroSense key | opens/closes the app (`e0 75` → F20) |
| Power modes | Quiet/Default/Extreme all change EC `0x2C` with no firmware rejection |
| Battery limit | `WMBE 0x14` readback works |

Not yet exercised on hardware: fan curve/failsafe, battery-limit set on/off and
sleep/wake re-apply. The upstream daemon implements all three.

## How it works

```
NitroSense.app ─┐                      ┌─ EC RAM (0xFE0B0800, read / whitelisted writes)
nitroctl ───────┼─ /var/run/nitrod.sock ─ nitrod (root) ─ NitroEC.kext ─ SSDT-NITRO ─┤
                │    (JSON, admin group)                                               └─ WMI WMBH / WMBE (firmware)
                └─ (nitroctl can also talk to the kext directly with sudo)
```

| Part | What it does |
| --- | --- |
| `ACPI/SSDT-NITRO.dsl` | Adds `\_SB.NTRO` (`_HID NTRO0001`, Darwin only) with methods to read/write EC RAM and call the firmware WMI methods `WMBH` (gaming) and `WMBE` (battery health). Also gives VoodooPS2 an `RMCF` that maps the NitroSense key (PS/2 `e0 75`) to F20, which the app catches as a hotkey. |
| `Kext/` NitroEC.kext | Matches `NTRO0001` and exposes a user client: read byte, dump, and **whitelisted** writes / WMI calls (only the registers and opcodes listed below; root only). Puts the fans back to Auto when unloaded. |
| `Daemon/` nitrod | Root LaunchDaemon. Keeps `config.json`, re-applies it at start / wake, runs the fan curve and failsafe every 2 s, reads CPU power from `powermetrics`, serves the app over a Unix socket. |
| `App/` NitroSense.app | SwiftUI app styled after NitroSense 3. Talks only to nitrod, needs no root. |
| `CLI/` nitroctl | Status, dumps, and every control from the terminal. |

EC map used on the AN515-57 and AN515-56 (offsets into EC RAM):

| Function | Offset | Values |
| --- | --- | --- |
| Flags | `0x03` | bit 4 PSEE (gaming software present, required for fan control), bit 6 80 % charge limit |
| Keyboard 30 s timeout | `0x06` | `1E` on / `00` off |
| USB power-off charging | `0x08` | `0F` on / `1F` off |
| CPU / GPU fan RPM | `0x13` / `0x15` | 16-bit little endian |
| Keyboard effect, speed, brightness, direction, colour | `0x17`–`0x1E` | |
| GPU / CPU fan mode | `0x21` / `0x22` | `10/20/30` and `04/08/0C` = auto / max / manual |
| Operating mode | `0x2C` | 0 quiet, 1 default, 4 extreme |
| CPU / GPU manual duty | `0x37` / `0x3A` | 20–100 % |
| Zone colours | `0x3C`–`0x47` | R, G, B × 4 |
| CPU / GPU temperature | `0xB0` / `0xB6` | °C |

Firmware calls: `WMBH 0x05` + `0x02 [08 0 0 0 0 0F]` enables the 4-zone keyboard, `0x06` zone
colour, `0x14` effect, `0x16 [0B, mode]` operating mode on the AN515-57; `WMBE 0x14 / 0x15`
read / set the charge limit. On the AN515-56, `WMBH 0x16 [0B, 01]` answers status `0x03`, so
`setNitroMode` falls back to the EC `0x2C` register (`0` quiet / `1` default / `4` extreme).

## Requirements

- An **Acer Nitro 5 AN515-57 or AN515-56** Hackintosh (Intel 11th gen) booting with
  **OpenCore**. The verified EFIs are
  [ptnzzn/Hackintosh-Acer-Nitro-5-AN515-57](https://github.com/ptnzzn/Hackintosh-Acer-Nitro-5-AN515-57)
  and [bxsang/AN515-56-EFI](https://github.com/bxsang/AN515-56-EFI).
- macOS 15.5 or newer (verified on macOS 26.7.1 on AN515-57 and 26.7.3 on AN515-56).
- SIP configured to allow unsigned kexts (`csr-active-config` with `CSR_ALLOW_UNTRUSTED_KEXTS`),
  as on most Hackintoshes that load third-party kexts from `/Library/Extensions` or inject
  them from OpenCore.
- Firmware WMI device at `\_SB.PC00.WMID` and EC RAM mapped at `0xFE0B0800` (true for both
  verified BIOSes).

## Install

### AN515-56 (this fork, verified)

Build and install with the upstream scripts:

```bash
make IASL=/path/to/iasl     # or leave iasl at .tools/iasl
EFI_DISK=disk2s1 ./Scripts/install-all.sh   # 1401 USB EFI on this unit
sudo reboot
```

`install-all.sh` backs up `config.plist`, adds `SSDT-NITRO.aml` to `ACPI > Add`,
installs `NitroEC.kext` into `/Library/Extensions`, and installs the daemon and
app. `EFI_DISK` defaults to `disk0s1` (internal ESP); pass the ESP you actually
boot from (`diskutil list`). If macOS asks after the first boot, allow the kext
in **System Settings → Privacy & Security**, then reboot again.

The AN515-56 port uses the same SSDT and kext; the verified hardware results are
in the table above and in [docs/AN515-56.md](docs/AN515-56.md). The first daemon
start seeds its config from the current EC state (fan Auto, current power mode,
current keyboard colours).

### AN515-57 / upstream release

1. Download `NitroSense-macOS-<version>.zip` from the
   [upstream releases](https://github.com/ptnzzn/NitroSense-macOS/releases) and unzip it.
2. Remove the quarantine flag and run the installer:

   ```bash
   cd NitroSense-macOS-<version>
   xattr -dr com.apple.quarantine .
   ./Scripts/install-all.sh
   ```

   It backs up `EFI/OC/config.plist`, copies `SSDT-NITRO.aml` and adds it to `ACPI > Add`,
   installs `NitroEC.kext` into `/Library/Extensions`, installs the `nitrod` LaunchDaemon and
   copies `NitroSense.app` to `/Applications`.
3. If macOS asks, allow the kext in **System Settings → Privacy & Security**, then **reboot**.
4. Check it:

   ```bash
   ./build/nitroctl status
   ./Scripts/check-reapply.sh
   ```

The app registers itself to start at login (in the background). Turn that off in the gear menu.

## Build from source

Needs Xcode (or the Command Line Tools with the macOS SDK) and
[`iasl`](https://github.com/acpica/acpica) (point `IASL=` at it, default `.tools/iasl`).

```bash
make                    # SSDT, kext, nitroctl, nitrod, NitroSense.app into build/
make probe              # read-only kext + tools into build-probe/ for a first probe
make release VERSION=1.0.0   # zip into dist/
```

Individual steps: `sudo ./Scripts/install.sh` (SSDT + kext),
`sudo ./Scripts/install-daemon.sh`, `./Scripts/install-app.sh`.

## Command line

```bash
nitroctl status                                  # sensors, fans, modes, keyboard
nitroctl watch 1                                 # live status
sudo nitroctl fan auto | max | manual 60         # [cpu|gpu|all]
sudo nitroctl mode quiet | default | extreme
sudo nitroctl battery limit on | off | status
sudo nitroctl led zone all FF0000                # also: effect wave 5 00FFFF dir1, brightness 50, off, restore
sudo nitroctl usb-charge on | off
sudo nitroctl kb-timeout on | off
nitroctl daemon status                           # talk to nitrod (no sudo, admin group)
nitroctl daemon set '{"fan":{"mode":"curve"},"led":{"brightness":60}}'
```

Writes made with `sudo nitroctl` are not saved; use `nitroctl daemon set` (or the app) to keep a
setting across reboots.

## Uninstall

```bash
sudo ./Scripts/uninstall-daemon.sh   # stops nitrod, fans back to Auto
sudo ./Scripts/uninstall.sh          # removes the kext and the SSDT entry (config.plist is backed up)
```

Turn off "Launch at login" in the gear menu, quit the app from the menu bar and delete
`/Applications/NitroSense.app`. Settings stay in `/Library/Application Support/NitroSense`.

## Safety

- This writes to your laptop's embedded controller. The kext only allows a fixed whitelist of
  registers, values and WMI opcodes known to be safe on the **AN515-57** and **AN515-56**, and
  refuses everything else.
- On a different model the same offsets may control something else. **Do not install it on
  another laptop** unless you have checked its DSDT / EC layout yourself.
- If the kext misbehaves, boot with Shift (Safe Mode) and run `sudo ./Scripts/uninstall.sh`, or
  disable `SSDT-NITRO.aml` in your OpenCore `config.plist`.
- Provided as is, without warranty.

## Known limitations

- On macOS the power plan does not change CPU power limits (they are applied by Windows-only
  NVIDIA and Intel DPTF drivers); it mainly changes the EC's automatic fan behaviour.
- On the **AN515-56**, power modes are written through EC `0x2C` instead of the AN515-57
  `WMBH 0x16` path, because this firmware rejects `WMBH 0x16 [0B, 01]` with status `0x03`.
- CPU power is the Intel package (cores + iGPU + system agent) from `powermetrics`; there is no
  reading for the NVIDIA GPU.
- In Custom mode the GPU fan does not spin below roughly 3,700 RPM.

## Credits

The EC map and WMI calls were worked out from the AN515-57 ACPI tables and then
confirmed on the AN515-56 by the read-only probe and hardware tests, with help from these
Linux projects:

- [0x7375646F/Linuwu-Sense](https://github.com/0x7375646F/Linuwu-Sense) (battery health WMI, RGB, fans)
- [JafarAkhondali/acer-predator-turbo-and-rgb-keyboard-linux-module](https://github.com/JafarAkhondali/acer-predator-turbo-and-rgb-keyboard-linux-module) (4-zone keyboard enable sequence)
- [MehmetCanWT/OpeNitro](https://github.com/MehmetCanWT/OpeNitro) (EC fan registers)
- [negihimanshu015/NitroSense-Linux](https://github.com/negihimanshu015/NitroSense-Linux) (WMBH protocol on the AN515-57)
- [Packss/Linux-NitroSense](https://github.com/Packss/Linux-NitroSense)
- [OrnelasD-Rogers/acer-nitro-ec](https://github.com/OrnelasD-Rogers/acer-nitro-ec)
- [Phan-Trong-Hau/linux-nitrosense](https://github.com/Phan-Trong-Hau/linux-nitrosense) and
  [Bobster05/omarchy-nitrosense](https://github.com/bobster05/omarchy-nitrosense) (AN515-56
  EC `0x2C` power-mode register)

NitroSense and Acer are trademarks of Acer Inc. This project is not affiliated with Acer.

## License

[GPL-3.0](LICENSE)
