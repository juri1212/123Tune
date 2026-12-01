# 123Tune: TuneDash

An iOS rev counter for the **123\TUNE+** Bluetooth ignition, plus a Mac simulator that sends the same data, so you can develop without the car. It can also show the next turn of a route from Apple Maps above the gauge.

```
123Tune/
├── TuneDash.xcodeproj         iOS app project (open this)
├── TuneDash/                  SwiftUI app: rev counter + live readouts
├── TuneKit/                   Swift package
│   ├── Sources/TuneProtocol   frame decoder/encoder, BLE UUIDs (shared by app and simulator)
│   ├── Sources/TuneSim        `tune-sim`, the macOS simulator
│   └── Tests/                 protocol tests against frames captured from a real unit
├── ci/                        TestFlight export options, release-build check
├── docs/testflight.md         texts for external TestFlight testing
├── .github/workflows/         TestFlight upload
└── 123Tune-plus-Simulator/    upstream reverse-engineering repo (iafilius), kept for reference
```

## Quick start (iOS Simulator)

```sh
cd TuneKit
swift run tune-sim            # streams a simulated drive cycle
```

Then open `TuneDash.xcodeproj` and run the **TuneDash** scheme on an iPhone simulator. In the Simulator, a Debug build connects to `localhost:12300` by itself.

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

To run on a device under your own Apple account, set your team under *Signing & Capabilities* and change the bundle ID (`com.be4th.TuneDash`).

## Navigation

Tap the arrow button next to the antenna, search for a place, and the next turn shows above the rev counter: a turn arrow, the distance to it, Apple's instruction ("Turn left onto Frankenstraße"), arrival time and distance left. Set the destination before you drive.

iOS doesn't let one app read another app's navigation, so TuneDash can't show what Google Maps or the Apple Maps app is doing. It asks MapKit for its own route instead, which comes from Apple Maps, and follows it with the GPS (`TuneDash/Navigation`):

- `RouteTracker` matches each fix to the route line, looking 150 m back and 2 km ahead of the last position, and works out the step and the distance to its end. A MapKit step's instruction is the maneuver at the *end* of that step.
- MapKit gives no maneuver type, only text, so the arrow comes from the road geometry: the angle between the 30 m before and after the maneuver. Roundabouts are recognized by the word in the instruction (English, German, French, Italian, Spanish, Dutch and a few more) and use the direction 150 m past the entry, which is past the circle.
- Three fixes in a row more than about 40 m from the line ask for a new route, at most every 10 seconds, to stay clear of MapKit's throttling. Within 30 m of the end it says you've arrived.
- Location runs only while a route is active, plus one fix when the search opens, so nearby places come first. It stops in the background, so the guidance pauses while another app is on screen.

There are no spoken directions, lanes or live traffic. For spoken directions, the navigation screen can hand the destination to Apple Maps or Google Maps: start it there, then switch back to TuneDash. Both keep talking in the background. Their route can differ from TuneDash's.

To try it in the iOS Simulator, set a location (`xcrun simctl location booted set 48.8346,9.1520`), pick a destination, then move the location along the route with more `set` calls. Instructions come in the iPhone's language.

## Debug and Release builds

The TCP link to `tune-sim` is for development only. It's compiled only when the `TCP_LINK` Swift flag is set, and the project sets that flag for the Debug configuration only. Release builds (Archive, TestFlight, App Store) contain no TCP code, don't link `Network.framework` and don't ask for local network access; they connect to the ignition over Bluetooth only. Their only internet use is navigation, through MapKit.

`ci/check-no-tcp-link.sh path/to/TuneDash.app` checks a built app for any trace of the TCP link. CI runs it before every upload.

## TestFlight

`.github/workflows/testflight.yml` runs the TuneKit tests, archives the Release configuration, runs the TCP check, then signs the build and uploads it to TestFlight. Start it from *Actions → TestFlight → Run workflow*, or push a tag such as `v0.1`. A pushed tag also gets a GitHub release, once the upload succeeds, with the commits since the previous tag as its notes. The build number is the workflow's run number. The version is `MARKETING_VERSION` in the project.

One-time setup:

1. **Bundle ID.** Register the app's bundle ID (`com.be4th.TuneDash`) under *Certificates, Identifiers & Profiles → Identifiers*. In a fork, first change `PRODUCT_BUNDLE_IDENTIFIER` (both configurations of the TuneDash target) and `teamID` in `ci/ExportOptions.plist` to your own.
2. **App record.** In App Store Connect, *Apps → + → New App*, with that bundle ID.
3. **API key.** In App Store Connect, *Users and Access → Integrations → App Store Connect API → Team Keys*, create a key. You can download the `.p8` file only once. Pick the role:
   - **Admin**: Xcode creates the profile and signs with a cloud-managed distribution certificate, so steps 1–4 are all you need.
   - **App Manager**: the key can upload builds but can't manage certificates or profiles (on an Individual team only the Account Holder can). Also do step 5. The workflow then signs with your own certificate and uses the key only to upload.
4. **Secrets.** In the GitHub repository, *Settings → Secrets and variables → Actions*:

   | Secret | Value |
   |---|---|
   | `ASC_KEY_ID` | the key's ID |
   | `ASC_ISSUER_ID` | the issuer ID shown above the key list |
   | `ASC_PRIVATE_KEY` | the full contents of the `.p8` file |

5. **Your own certificate and profile** (needed with an App Manager key, optional with Admin):
   1. Under *Certificates, Identifiers & Profiles → Profiles → +*, choose **App Store Connect** (Distribution), then the bundle ID and your Apple Distribution certificate. Download the profile.
   2. In Keychain Access → *My Certificates*, export *Apple Distribution: …* as a `.p12` with a password.
   3. Add three more secrets:

      | Secret | Value |
      |---|---|
      | `DISTRIBUTION_CERTIFICATE_P12` | the output of `base64 -i Certificates.p12` |
      | `DISTRIBUTION_CERTIFICATE_PASSWORD` | the `.p12` password |
      | `APP_STORE_PROFILE` | the output of `base64 -i <profile>.mobileprovision` |

   With `APP_STORE_PROFILE` set, the workflow signs manually and doesn't let Xcode change anything in your developer account. The certificate and the profile expire after a year (the run log shows the profile's date); then make new ones and update these three secrets.

For external testers (Test Information, Beta App Review notes, App Privacy answers and the *What to Test* text), see [docs/testflight.md](docs/testflight.md).

The archive is built unsigned and signed during export, so the runner needs no development certificate. The app declares `ITSAppUsesNonExemptEncryption = NO` (it uses no encryption beyond what iOS provides), so builds don't wait on the export-compliance question in TestFlight.

## Debug log

The app keeps a debug log, including in TestFlight builds. To see or share it, open the antenna button and tap **Debug log**. **Share log** sends one text file, for example by AirDrop, Mail or Messages. **Add marker** writes a numbered line, so you can find a moment later, such as starting the engine.

The log records:

- **Bluetooth**: state and permission, the devices seen while scanning (RSSI, services, manufacturer data, and the name only for devices that look like a 123\TUNE+), connect attempts, the services and characteristics the unit offers, the data-mode write, the notification subscription, and every disconnect with its error code.
- **Data stream**: requests sent, the first 200 received packets of each connection in hex and ASCII, the first frame on each channel, the version report, and then a summary every 10 seconds. Turn on **Log every packet** to log the whole stream.
- **App**: launch, foreground and background changes, retries.
- **Navigation**: location permission, route requests with the number of steps, length and duration, leaving the route, arrival. No places, searches or coordinates.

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

## Privacy

TuneDash collects no data. In Release builds, its only network use is navigation: searches, the location and the destination go to Apple Maps to find places and routes, and TuneDash doesn't keep them. See [PRIVACY.md](PRIVACY.md); `TuneDash/PrivacyInfo.xcprivacy` is the matching privacy manifest.

## Credits

The 123\TUNE+ Bluetooth protocol was reverse engineered by iafilius in [123Tune-plus-Simulator](https://github.com/iafilius/123Tune-plus-Simulator). `TuneProtocol` and `tune-sim` follow the protocol and device behavior documented there, including its default advance curves. The upstream repository isn't part of this one. To keep it next to the project for reference, clone it into `123Tune-plus-Simulator/`, which git ignores.

## Disclaimer

TuneDash is an independent project. It isn't affiliated with, endorsed by or supported by 123ignition. 123\TUNE+ is their product name, used here only to say which device the app works with.

The software comes without any warranty. Use it at your own risk.

## Licence

MIT. See [LICENSE](LICENSE).
