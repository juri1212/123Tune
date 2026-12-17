# 123Tune: TuneDash

An iOS rev counter for the **123\TUNE+** Bluetooth ignition, plus a Mac simulator that sends the same data, so you can develop without the car. The dashboard can be arranged (gauges moved, resized, added or taken away) and drawn in a British or a German period look. It also shows the GPS speed and records drives as GPX files, with the ignition's readings in every track point, and plays them back from the driver's seat of a period roadster: the map through the windscreen, an Austin-Healey style dash, and a wood-rimmed wheel that turns as the car did. Before a drive, it can also take a destination and show the next turn of an Apple Maps route at the top of the dashboard.

```
123Tune/
├── TuneDash.xcodeproj         iOS app project (open this)
├── TuneDash/                  SwiftUI app: rev counter, live readouts, GPS speed, next turn, drive recording and playback
├── TuneKit/                   Swift package
│   ├── Sources/TuneProtocol   frame decoder/encoder, BLE UUIDs (shared by app and simulator)
│   ├── Sources/TuneTrack      GPX writer and reader for drive recordings, playback timeline
│   ├── Sources/TuneEngine     simulated engine and ignition (tune-sim, and the app's demo mode)
│   ├── Sources/TuneSim        `tune-sim`, the macOS simulator
│   └── Tests/                 protocol tests against frames captured from a real unit, GPX and engine tests
├── ci/                        TestFlight export options, release-build check
├── tools/make-demo-drive.py   makes the demo's sample drive (TuneDash/Demo/DemoDrive.gpx)
├── docs/gpx.md                the recordings' GPX format
├── docs/testflight.md         texts for external TestFlight testing
├── .github/workflows/         TestFlight upload
└── 123Tune-plus-Simulator/    upstream reverse-engineering repo (iafilius), kept for reference
```

## Quick start (iOS Simulator)

```sh
cd TuneKit
swift run tune-sim            # streams a simulated drive cycle
```

Then open `TuneDash.xcodeproj` and run the **TuneDash** scheme on an iPhone simulator. In the Simulator, a Debug build connects to `localhost:12300` by itself. The very first launch stays on the welcome screen until you tap *Open the dashboard*; later launches go to the dashboard by themselves once connected (see [Launch screen and demo mode](#launch-screen-and-demo-mode)). To skip the welcome on a fresh install, launch with `-launch.welcomeSeen YES`.

`tune-sim` options:

| | |
|---|---|
| `--profile drive\|sweep\|idle\|<rpm>` | engine behavior (default `drive`: four gears, cruise, coast, idle, a rev-limiter hit at 4650 rpm) |
| `--hz <n>` | data bursts per second (default 10; the upstream simulator uses 1) |
| `--port <n>` | TCP port (default 12300) |
| `--raytac` | offer the Nordic UART service of units with a Raytac module instead of BRSP |
| `--engine-off` | start with the ignition on and the engine stopped: no live data, only replies to `\r` and `v@`, like a real unit |
| `--no-ble` / `--no-tcp` | turn off one transport |
| `--off` | start with the ignition off |
| `--cycle <on>:<off>` | switch the ignition on for `<on>` seconds, then off for `<off>` seconds, over and over (e.g. `60:10`) |

While it runs, type `drive`, `sweep`, `idle`, an rpm such as `3000`, `engine off`/`engine on`, `t`/`+`/`-` (tuning mode), `off`/`on` (ignition), or `q`, then press return.

`engine off` keeps the ignition on with the engine stopped. With the ignition off, `tune-sim` behaves like a unit without power: it drops connected clients, refuses new TCP connections and stops advertising over Bluetooth, while the engine cools down. Switching it on again starts the engine from a standstill, so you can test how the app loses the car and finds it again. Scripts and test agents can switch it with signals: `pkill -USR1 -x tune-sim` turns it off, `pkill -USR2 -x tune-sim` on. macOS can't drop a Bluetooth central from the Mac's side, so an iPhone connected over Bluetooth may stay linked for a while; the service goes away and the data stops.

Instead of running the scheme in Xcode, you can build the current checkout and launch it in a simulator from the command line (set `SIM` to any device from `xcrun simctl list devices available`):

```sh
SIM="iPhone 17"
xcodebuild -project TuneDash.xcodeproj -scheme TuneDash -configuration Debug \
  -destination "platform=iOS Simulator,name=$SIM" -derivedDataPath build -quiet build &&
xcrun simctl bootstatus "$SIM" -b >/dev/null &&
xcrun simctl install "$SIM" build/Build/Products/Debug-iphonesimulator/TuneDash.app &&
xcrun simctl launch "$SIM" com.be4th.TuneDash
open -a Simulator             # show the simulator window
```

Run it from the repository root. The build goes to `build/`, which git ignores.

## On a real iPhone

The iOS Simulator has no Bluetooth, so `tune-sim` also advertises over Bluetooth LE as `123\TUNE+`, with the same GATT layout as a real unit (BRSP, or Nordic UART with `--raytac`). Run the app on an iPhone, tap the gear button, which opens Settings, and pick the device. The first run of `tune-sim` with BLE asks for Bluetooth permission for your terminal app.

To run on a device under your own Apple account, set your team under *Signing & Capabilities* and change the bundle ID (`com.be4th.TuneDash`).

### Two Bluetooth modules

A 123\TUNE+ has one of two Bluetooth modules, and each offers its own serial port. Units with a BlueRadios module offer BRSP, which iafilius reverse engineered. Units with a Raytac module offer the Nordic UART service instead. The official 123\Tune+ app (8.2.5 for Android) supports both. It tells them apart by the company ID in the advertised manufacturer data and sends the same bytes over either. TuneDash uses whichever of the two services the unit offers. It also lists a device whose manufacturer data names a 123\TUNE+, even if its name doesn't say so.

## Launch screen and demo mode

Every launch opens on a launch screen that waits for the 123\TUNE+ and fades to the dashboard once it's connected (after at least 1.8 s, so it doesn't just flash). The first time, it explains what the app does and how to set it up; after that it shows how the connection to the saved unit is going, and *How TuneDash works* brings the explanation back. A short reminder not to operate the app while driving sits above its buttons, so it's always on screen. *Open the dashboard* or *Not now* skips it, to look at recordings or use the GPS speed without the car. On the first launch it only closes by itself for a connection the user started there, so it doesn't disappear while being read.

Once there are recordings, the launch screen lists the latest three under *Recent drives*, right under the connection status, with *See all* beside the heading for the full list; a drive opens full screen. That's for an iPad or a Mac, which is mostly for watching drives synced from the iPhone rather than for connecting. While a drive or the list is open, the launch screen doesn't hand over to the dashboard, even if the unit connects; closing them does.

**Try the demo**, on the launch screen and under *Settings → Demo*, runs a simulated engine inside the app: `tune-sim`'s drive cycle (`TuneKit/Sources/TuneEngine`), encoded into the same frames a real unit sends, so the decoder, gauges and recordings work as they do with the car. It's there to try TuneDash without a car, and for App Review. The status badge reads *Demo · Simulated engine*. The demo is never saved as the device: *End demo*, or the next launch, goes back to the saved unit. The demo ships in Release builds; it has nothing to do with the TCP link.

The speed readout shows the simulated car's speed in the demo, geared to the engine's revs, instead of GPS.

**Record** works in the demo too, without GPS or location access: it records nothing. Instead, the gauges and the speed play a sample drive, and stopping saves the part that was played, timed to end at that moment, so the file holds what you just watched and plays back like any other. Past the sample's end the car stands idling until you stop. The sample is the same every time: just under 5 minutes and 3 km up the Kesselberg hairpins above Kochelsee in Bavaria, with a made-up speed that follows the bends, the revs and advance a 123\TUNE+ would show, and the g-forces that speed and those bends give (`TuneDash/Demo/DemoDrive.gpx`, made by `tools/make-demo-drive.py` from an OpenStreetMap route). Its track's name starts with *Demo drive* and its `src` says it's a sample. Ending the demo stops a demo recording and saves it. A real recording that runs while the demo starts keeps its GPS fixes but gets no ignition readings from the simulated engine.

## Arranging the dashboard

The dashboard below the status bar is the user's own: which gauges it shows, in what order and how large, and the look they're drawn in. Touching and holding a gauge, or *Settings → Dashboard → Arrange dashboard*, starts arranging, as on the Home Screen: the elements rock and get a dashed outline. Drag one onto another to swap places; the button on a gauge's rim steps it through small, medium and large (a third, half or all of a row's width); the minus takes it away. The bar on top replaces the status while arranging: **+** adds back what was taken away, the palette switches the look, the grid offers ready-made layouts (*Standard*, and *Rev counter and speedometer* side by side), and **Done** ends it. VoiceOver users get the same as actions on each element (move earlier or later, larger, smaller, remove).

The elements are the rev counter, the rpm in figures (with the peak; the Connect button until a unit is chosen), a speedometer, a G-force gauge, the temperature, battery and advance gauges, and the Speed and Record tile. The speedometer shows the GPS speed (the simulated car's in the demo) and, on its trip meter, the distance of the running recording; its lamp lights with the ignition on and the engine stopped. The G-force gauge, after the g-meters of modern sports cars, shows the car's g-forces as a white ball on a friction circle (speeding up is up, braking down, a right-hand bend to the right, as in the replay) with rings every 0.25 g and cross hairs ticked every 0.05 g; the strongest g-force each way since the last tap on the gauge is printed at the end of its axis and marked on it with a red tell-tale, and three small windows give the g-forces now in figures (total, sideways with a left or right arrow, and along the car with an up or down arrow), updated five times a second. Its lamp is green while live and blinks amber while the motion sensors still learn which way is forward (see Recording; a drive in the same mount as before needs no learning); then the dial says *Drive to calibrate*. The sensors run only while the gauge is on the dashboard and the app is in front (and while recording). In the demo it shows the simulated car's g-forces, from its speed on a made-up winding road. The Speed and Record tile can move but not go, so recording is always on the dashboard. The standard layout is the one TuneDash always had: the large rev counter, the rpm in figures, three small gauges and the tile.

Gauges fill rows left to right and shrink together when the screen is too short for them; upright, the column is centred under the status bar. On its side the dashboard has two columns, the status bar over the right one, and splits the elements where the gauges come out largest: with the standard layout, the rev counter on the left and the rest on the right. The layout is in UserDefaults (`dashboard.layout`, JSON); `DashLayout` and `DashArrangement` in `TuneKit/Sources/TuneDashCore` hold the rules and are unit tested, and `DashGrid` applies them in SwiftUI.

**Look** (*Settings → Dashboard*, or the palette while arranging) changes every instrument: on the dashboard, the launch screen, in Settings and in replays. *British* is the 1950s Smiths style TuneDash started with: wide chrome bezels, charcoal faces, squared numerals and cream centre discs. *German*, after the instruments of late-1950s German sports cars, has matt black faces in thin chrome rings, pale green DIN figures and ticks, a green ring round the centre and slim white needles on chrome cones; its rev counter prints the working range as a green band of thin lines and the redline as a red one, as those dials did, and has two lamps in the centre, green while the engine turns and red over the redline. In the German look the plates and buttons on the dashboard get chrome edges instead of cream ones. The maker's name is never printed on a dial; the dial name from Settings goes there.

## GPS speed and recording

The **Speed** readout below the small gauges shows the iPhone's GPS speed. Tapping it, or **Record**, asks for location access the first time. The unit (km/h or mph) is under *Settings → Speed and recordings*.

**Record** saves the drive as a GPX file, one track point per GPS fix (about once a second): position, time, speed and course, plus rpm, advance, manifold pressure, temperature, voltage, coil current and tuning mode while live data is arriving, and the car's g-forces (sideways and along the car, average and peak since the previous point) from the iPhone's accelerometer and gyroscope. The motion sensors run only while recording or while the G-force gauge is shown. Since the iPhone can sit in its mount at any angle, the app learns which way is forward by comparing the accelerometer with the GPS speed and the gyroscope's turn rate (`GForceMeter` in `TuneKit/Sources/TuneDashCore`), and writes g-forces once it has; it keeps what it learned for the next drive in the same mount. Speed and course use Garmin's TrackPointExtension, so most GPX tools show them; the ignition's readings are in a namespace of their own. [docs/gpx.md](docs/gpx.md) describes the format.

Recordings are in the app's Documents folder. The Recordings button on the dashboard, or *Settings → Recordings*, lists them with the town each drive started in and how far it went: tap one to play it back, swipe right to share it, swipe left to delete it. The distance comes from the file; the town from Apple's reverse geocoder (MapKit, or Core Location before iOS 26), asked once per drive and reused for drives that start within 250 m of an earlier one. Both are kept in `Library/Caches/RecordingDetails.json` (`TuneDash/Recording/RecordingDetails.swift`), so the list reads each file once. A recording that's only in iCloud is downloaded when its row shows. They're also in the Files app (*On My iPhone › TuneDash*). With iCloud Drive on, finished recordings move to *iCloud Drive › TuneDash* and show up on the user's other devices, so a drive recorded on the iPhone can be watched on the iPad. Recording itself always writes to the device first (see [docs/gpx.md](docs/gpx.md#icloud-drive)). The screen stays on while recording. Recording runs only while the app is in the foreground: in the background iOS stops location updates, and after a pause of more than 10 seconds the track continues in a new segment. If the app is killed while recording, the next launch closes the file after the last complete point.

### Playing back a drive

A recording opens in the driver's seat. Through the windscreen, the map is tilted and turned the way the car was heading, with the route, a flag at the start and the finish, and a marker at the playback position. Below the screen sit the car's paint (red unless you pick your own *Body colour* in *Connection*), a padded dash roll and an Austin-Healey style instrument panel with the readings at the marker, its instruments in the dashboard's look. As from the seat of the real car, the rev counter and a speedometer show through the steering wheel, between the top of the rim and the spokes; the speedometer's trip meter shows the distance so far and its odometer the whole drive. Outside the rim sit the dual battery and temperature gauge where the oil and water gauge sits, and the advance gauge in place of the fuel gauge. The speedometer's IGNITION lamp lights where the ignition was on with the engine stopped.

The steering wheel turns as the car turned, and leaves the two large instruments clear up to about 40° either way; in tighter corners its spokes pass over them, as they would in the car. The angle is worked out from how fast the course changed and the speed (a 2.3 m wheelbase and a 15:1 steering box, so about three turns lock to lock); below walking pace, where GPS courses wander, the wheel stays straight.

The slider at the bottom runs over the drive's time or its distance (*Time* / *Distance*); with *Distance*, stops take no room on the slider. Between two track points the position and the readings are interpolated. During a gap between track segments, the marker waits at the last point and the needles drop to their stops, since nothing was recorded. **Play** replays the drive at 1×, 10× or 60× and skips those gaps. The steering-wheel button brings back the driver's view; the map button shows the whole route from above, north up. Moving the map by hand leaves the driver's view too.

Swiping the dash to the left brings up the data page: the readings at the playhead as plain numbers, a summary of the drive, and charts of speed, rpm and, for drives recorded with them, g-forces, each with the playhead on it. For those drives a friction circle shows the car's g-forces at the playhead (cornering across, speeding up and braking up and down) as a dot with a trail of the last 4 seconds, over faint dots for the whole drive; beside it, the cornering and along-the-car readings in g. The summary adds the strongest cornering, braking and acceleration (the peaks between track points), and like top speed and max rpm, tapping one moves the playhead there.

The viewer reads other apps' GPX files too, if they're in the same folder: tracks with times, the speed from Garmin's extension or GPX 1.0 (otherwise worked out from the positions), and no ignition data.

In the iOS Simulator, simulate a drive with a route, for example:

```sh
xcrun simctl location booted start --speed=22 48.1374,11.5755 48.1600,11.6000 48.2000,11.6500
```

## Navigation

The arrow button in the dashboard's header opens a search for a place. Pick one, and the next turn shows under the header, above the gauges: a turn arrow, the distance to the turn, Apple's instruction ("Turn left onto Frankenstraße"), the arrival time and the distance left. It's a black plate like the Speed and Record tile, in the dashboard's look: the arrow sits on a cream enamel tile in the British look and glows in the dials' green in the German one. The plate keeps its height whatever it shows, so the gauges don't jump as instructions come and go. On its side, the dashboard shows it under the header in the right-hand column. It isn't one of the elements you arrange: like the Connect button, it's there only while there's a route, and it steps aside while arranging. Tapping it opens the navigation sheet again, with *End route*. Set the destination before you drive.

iOS doesn't let one app read another app's navigation, so TuneDash can't show what Google Maps or the Apple Maps app is doing. It asks MapKit for its own route instead, which comes from Apple Maps, and follows it with the same GPS fixes as the speed readout (`TuneDash/Navigation`; the route logic is `RouteTracker` and `RoadDistance` in `TuneKit/Sources/TuneDashCore`, with tests):

- `RouteTracker` matches each fix to the route line, looking 150 m back and 2 km ahead of the last position, and works out the step and the distance to its end. A MapKit step's instruction is the maneuver at the *end* of that step.
- MapKit gives no maneuver type, only text, so the arrow comes from the road geometry: the angle between the 30 m before and after the maneuver. Roundabouts are recognized by the word in the instruction (English, German, French, Italian, Spanish, Dutch and a few more) and use the direction 150 m past the entry, which is past the circle.
- Three fixes in a row more than about 40 m from the line ask for a new route, at most every 10 seconds, to stay clear of MapKit's throttling. Within 30 m of the route's end it says you've arrived, or within 50 m of the destination when the car left the route in its last 250 m.
- Opening the search asks for location access the first time, as the speed readout and Record do. Like the speed readout, the guidance pauses while another app is on screen, unless a drive is recording. The screen stays on while a route is active.

There are no spoken directions, lanes or live traffic. For spoken directions, the navigation sheet can hand the destination to Apple Maps or Google Maps: start it there, then switch back to TuneDash. Both keep talking in the background. Their route can differ from TuneDash's. Instructions come in the iPhone's language; the rest of the app is in English.

To try it in the iOS Simulator, set a location (`xcrun simctl location booted set 48.8346,9.1520`), pick a destination, then move the location along the route with more `set` calls.

## Debug and Release builds

The TCP link to `tune-sim` is for development only. It's compiled only when the `TCP_LINK` Swift flag is set, and the project sets that flag for the Debug configuration only. Release builds (Archive, TestFlight, App Store) contain no TCP code, don't link `Network.framework` and don't ask for local network access; they connect over Bluetooth only.

`ci/check-no-tcp-link.sh path/to/TuneDash.app` checks a built app for any trace of the TCP link. CI runs it before every upload.

## TestFlight

`.github/workflows/testflight.yml` runs the TuneKit tests, archives the Release configuration, runs the TCP check, then signs the build and uploads it to TestFlight. Start it from *Actions → TestFlight → Run workflow*, or push a tag such as `v0.1.1`. A pushed tag sets the version (`v0.1.1` builds 0.1.1) and also gets a GitHub release, once the upload succeeds, with the commits since the previous tag as its notes. The tag must be `v` followed by one to three period-separated numbers. A manual run uses `MARKETING_VERSION` from the project. The build number is the workflow's run number.

One-time setup:

1. **Bundle ID.** Register the app's bundle ID (`com.be4th.TuneDash`) under *Certificates, Identifiers & Profiles → Identifiers*. In a fork, first change `PRODUCT_BUNDLE_IDENTIFIER` (both configurations of the TuneDash target) and `teamID` in `ci/ExportOptions.plist` to your own.
   - **iCloud.** Recordings sync through iCloud Drive, so the App ID needs the iCloud capability. Under *Identifiers → +*, choose **iCloud Containers** and register `iCloud.com.be4th.TuneDash`. Then open the app's identifier, turn on **iCloud** (choose *Include CloudKit support*, the option that lets you assign containers; the app itself uses only iCloud Documents), and under *Configure* select that container. In a fork, change the container ID in `TuneDash/TuneDash.entitlements` and `TuneDash/Info.plist` too. Profiles made before this don't allow iCloud: make a new one (step 5) and update `APP_STORE_PROFILE`. Debug builds from Xcode set this up by themselves when signing is automatic.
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

The archive is built unsigned and signed during export, so the runner needs no development certificate. Since export takes the entitlements from the archived app's signature, the workflow first signs the archived app ad hoc with `TuneDash/TuneDash.entitlements`. The app declares `ITSAppUsesNonExemptEncryption = NO` (it uses no encryption beyond what iOS provides), so builds don't wait on the export-compliance question in TestFlight.

## Debug log

The app keeps a debug log, including in TestFlight builds. To see or share it, tap the gear button on the dashboard and then **Debug log**. **Share log** sends one text file, for example by AirDrop, Mail or Messages. **Add marker** writes a numbered line, so you can find a moment later, such as starting the engine.

The log records:

- **Bluetooth**: state and permission, the devices seen while scanning (RSSI, services, manufacturer data, and the name only for devices that look like a 123\TUNE+), the Bluetooth module named in the manufacturer data, connect attempts, the services and characteristics the unit offers, which serial port it uses, the data-mode write, the notification subscription, and every disconnect with its error code. If a device has neither serial port service (BRSP or Nordic UART), the app lists every service's characteristics, descriptions and Device Information strings once per app session before it gives up. It only reads; serial number and system ID are left out.
- **Data stream**: requests sent, the first 200 received packets of each connection in hex and ASCII, the first frame on each channel, the version report, and then a summary every 10 seconds. Turn on **Log every packet** to log the whole stream.
- **App**: launch, foreground and background changes, retries.
- **Navigation**: route requests with the number of steps, length and duration, leaving the route and new routes, arrival, and failed requests. No places, searches or coordinates.
- **Motion**: while recording or showing the G-force gauge, whether the motion sensors are there, how far learning which way is forward has got (fixes learned from, how well they agree, and the angle of forward from straight out of the iPhone's back), when the iPhone was moved in the car, and every 30 seconds the strongest g-forces in each direction.

Each session and the exported file start with the app version, the iOS version, the iPhone model and the UTC offset. Other people's device names stay out of the log, since they often contain the owner's name. Still, read the log before you attach it to a public issue.

Lines also go to the unified log (subsystem = bundle ID), so Console.app shows them live while the iPhone is plugged into a Mac. The file is in `Library/Application Support/Logs`. It rotates at 4 MB and keeps one older file.

## Why not run the upstream simulator directly?

`123Tune-plus-Simulator` needs Linux with bluez 5.50, or an ESP32 board on the 2019 Arduino core. Neither runs on a Mac, and the iOS Simulator can't reach Bluetooth anyway. `tune-sim` is a Swift port of its protocol and device behavior:

- **GATT**: BRSP service `DA2B84F1-…`. `rx` `BF03260C-…` takes writes, `tx` `18CDA784-…` sends notifications, and the `mode` characteristic takes `0x01` for data mode. With `--raytac`, the Nordic UART service `6E400001-…` instead: `rx` `6E400002-…`, `tx` `6E400003-…`, no mode.
- **Live frames**: 5 bytes each, `[channel, hexHi, hexLo, checksum, ' ']`. Channels are `0` rpm (×50), `1` advance (×0.2°), `2` MAP kPa, `3` temperature (−30 °C), `4` tuning mode, `5` coil current, `A` voltage and `B` status. The checksum is `id + 0x10 + (hi − '0') + (lo − '0')`. The official app (8.2.5) checks `((id + hi + lo) & 0x3F) + '0'` instead; the two agree for every value of channels `0`–`3` and differ only for implausible values of `4`, `5`, `A` and `B` ([#33](https://github.com/juri1212/123Tune/issues/33)). The debug log reports every frame-shaped run it rejects, with what both formulas give.
- **Commands**: `\r` (echo), `v@\r` (version, voltage, temperature, pressure) and the tuning keys `t`/`a`/`r`. Curve read/write (`10@\r` …) is not ported yet. `$` keep-alives are ignored.
- **Engine off**: a real unit seems to stream live frames only while the engine turns. The official app (8.2.5) counts 2 s without data as idle and then reads `v@`, which is where its battery and temperature come from with the engine off. TuneDash asks for `v@` every 2 s while idle, as often as the official app did in a log from a real unit. iOS shares one connection between apps, so while the official app is open TuneDash also sees its replies; the debug log leaves those out, since `11@` returns the PIN. Like the official app, it also sends `$` on connect, every 1.65 s, after every `\r` of the running stream and at the end of each command.
- **Advance**: computed from the upstream simulator's default RPM and MAP curves, plus the tuning offset.

## Safety

The dashboard is read-only. It sends only `$` keep-alives, `\r` and the `v@` version request, never tuning or curve commands. The upstream author also reports an authentication weakness in the 123\TUNE+ itself (see its README).

To report a security problem, see [SECURITY.md](SECURITY.md).

## Privacy

TuneDash collects no data. In Release builds its only network use is Apple Maps: the map tiles in the recording viewer, the town at the start of each recorded drive for the recordings list, and, if you use navigation, place search and driving routes, which send the search, the location and the destination. Apart from those, location and recordings stay on the device unless you share a recording yourself. See [PRIVACY.md](PRIVACY.md); `TuneDash/PrivacyInfo.xcprivacy` is the matching privacy manifest.

## Credits

The 123\TUNE+ Bluetooth protocol was reverse engineered by iafilius in [123Tune-plus-Simulator](https://github.com/iafilius/123Tune-plus-Simulator). `TuneProtocol` and `tune-sim` follow the protocol and device behavior documented there, including its default advance curves. The upstream repository isn't part of this one. To keep it next to the project for reference, clone it into `123Tune-plus-Simulator/`, which git ignores.

The demo's sample drive follows a route from [OpenStreetMap](https://www.openstreetmap.org/copyright), © OpenStreetMap contributors, available under the Open Database Licence, routed with [OSRM](https://project-osrm.org).

## Disclaimer

TuneDash is an independent project. It isn't affiliated with, endorsed by or supported by 123ignition. 123\TUNE+ is their product name, used here only to say which device the app works with.

The software comes without any warranty. Use it at your own risk.

## Licence

MIT. See [LICENSE](LICENSE).
