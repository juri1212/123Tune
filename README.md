# 123Tune: TuneDash

An iOS rev counter for the **123\TUNE+** Bluetooth ignition, plus a Mac simulator that sends the same data, so you can develop without the car.

```
123Tune/
├── TuneDash.xcodeproj         iOS app project (open this)
├── TuneDash/                  SwiftUI app: rev counter + live readouts
├── TuneKit/                   Swift package
│   ├── Sources/TuneProtocol   frame decoder/encoder, BLE UUIDs (shared by app and simulator)
│   ├── Sources/TuneSim        `tune-sim`, the macOS simulator
│   └── Tests/                 protocol tests against frames captured from a real unit
└── 123Tune-plus-Simulator/    upstream reverse-engineering repo (iafilius), kept for reference
```

## Quick start (iOS Simulator)

```sh
cd TuneKit
swift run tune-sim            # streams a simulated drive cycle
```

Then open `TuneDash.xcodeproj` and run the **TuneDash** scheme on an iPhone simulator. In the Simulator the app connects to `localhost:12300` by itself.

`tune-sim` options:

| | |
|---|---|
| `--profile drive\|sweep\|idle\|<rpm>` | engine behavior (default `drive`: four gears, cruise, coast, idle, a rev-limiter hit at 4650 rpm) |
| `--hz <n>` | data bursts per second (default 10; the upstream simulator uses 1) |
| `--port <n>` | TCP port (default 12300) |
| `--no-ble` / `--no-tcp` | turn off one transport |

While it runs, type `drive`, `sweep`, `idle`, an rpm such as `3000`, `t`/`+`/`-` (tuning mode), or `q`, then press return.

## On a real iPhone

The iOS Simulator has no Bluetooth, so `tune-sim` also advertises over Bluetooth LE as `123\TUNE+`, with the same GATT layout as the real unit. Run the app on an iPhone, tap the antenna button and pick the device. The first run of `tune-sim` with BLE asks for Bluetooth permission for your terminal app.

To run on a device, set your team under *Signing & Capabilities* and change the bundle ID (`com.example.TuneDash`).

## Debug log

The app keeps a debug log, including in TestFlight builds. To see or share it, open the antenna button and tap **Debug log**. **Share log** sends one text file, for example by AirDrop, Mail or Messages. **Add marker** writes a numbered line, so you can find a moment later, such as starting the engine.

The log records:

- **Bluetooth**: state and permission, the devices seen while scanning (RSSI, services, manufacturer data, and the name only for devices that look like a 123\TUNE+), connect attempts, the services and characteristics the unit offers, the data-mode write, the notification subscription, and every disconnect with its error code.
- **Data stream**: requests sent, the first 200 received packets of each connection in hex and ASCII, the first frame on each channel, the version report, and then a summary every 10 seconds. Turn on **Log every packet** to log the whole stream.
- **App**: launch, foreground and background changes, retries.

Each session and the exported file start with the app version, the iOS version, the iPhone model and the UTC offset. Other people's device names stay out of the log, since they often contain the owner's name. Still, read the log before you attach it to a public issue.

Lines also go to the unified log (subsystem = bundle ID), so Console.app shows them live while the iPhone is plugged into a Mac. The file is in `Library/Application Support/Logs`. It rotates at 4 MB and keeps one older file.

## Why not run the upstream simulator directly?

`123Tune-plus-Simulator` needs Linux with bluez 5.50, or an ESP32 board on the 2019 Arduino core. Neither runs on a Mac, and the iOS Simulator can't reach Bluetooth anyway. `tune-sim` is a Swift port of its protocol and device behavior:

- **GATT**: BRSP service `DA2B84F1-…`. `rx` `BF03260C-…` takes writes, `tx` `18CDA784-…` sends notifications, and the `mode` characteristic takes `0x01` for data mode.
- **Live frames**: 5 bytes each, `[channel, hexHi, hexLo, checksum, ' ']`. Channels are `0` rpm (×50), `1` advance (×0.2°), `2` MAP kPa, `3` temperature (−30 °C), `4` tuning mode, `5` coil current, `A` voltage and `B` status. The checksum is `id + 0x10 + (hi − '0') + (lo − '0')`.
- **Commands**: `\r` (echo), `v@\r` (version, voltage, temperature, pressure) and the tuning keys `t`/`a`/`r`. Curve read/write (`10@\r` …) is not ported yet.
- **Advance**: computed from the upstream simulator's default RPM and MAP curves, plus the tuning offset.

## Safety

The dashboard is read-only. It sends only `\r` and the `v@` version request, never tuning or curve commands. The upstream author also reports an authentication weakness in the 123\TUNE+ itself (see its README).

To report a security problem, see [SECURITY.md](SECURITY.md).

## Credits

The 123\TUNE+ Bluetooth protocol was reverse engineered by iafilius in [123Tune-plus-Simulator](https://github.com/iafilius/123Tune-plus-Simulator). `TuneProtocol` and `tune-sim` follow the protocol and device behavior documented there, including its default advance curves. The upstream repository isn't part of this one. To keep it next to the project for reference, clone it into `123Tune-plus-Simulator/`, which git ignores.

## Disclaimer

TuneDash is an independent project. It isn't affiliated with, endorsed by or supported by 123ignition. 123\TUNE+ is their product name, used here only to say which device the app works with.

The software comes without any warranty. Use it at your own risk.

## Licence

MIT. See [LICENSE](LICENSE).
