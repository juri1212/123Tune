# TestFlight: external testing

Texts and answers for App Store Connect, ready to paste. External testers need a build that passed Beta App Review. The first build of a version is reviewed; later builds of the same version usually aren't.

Order of steps:

1. Fill in **TestFlight → Test Information** (below).
2. Fill in **App Privacy** (below). App Store Connect asks for it before the first external build.
3. Create an external group under **TestFlight → External Testing → +**, add the build and submit it for review.
4. Once approved, add testers by email or turn on a **public link** for the group.
5. For each later build, paste its **What to Test** text when adding it to the group.

## Test Information

*TestFlight → Test Information.* Fields left out here are optional.

| Field | Value |
|---|---|
| Beta App Description | see below |
| Feedback Email | an address you read (TestFlight shows it to testers) |
| Marketing URL | `https://github.com/juri1212/123Tune` |
| Privacy Policy URL | `https://github.com/juri1212/123Tune/blob/main/PRIVACY.md` |

**Beta App Description**

```text
TuneDash is a rev counter for classic cars with a 123\TUNE+ Bluetooth ignition. It connects to the ignition over Bluetooth and shows engine speed on a large analog gauge, with small gauges for temperature (°C or °F), battery voltage and ignition advance. Arrange the dashboard your way: move and resize the gauges, add a speedometer or a live G-force gauge, and draw every instrument in a British or a German period style.

It also shows your GPS speed and can record a drive as a GPX file: your track and speed together with the engine data. Play a drive back in the app from the driver's seat, with the map through the windscreen, a period instrument panel and a steering wheel that turns as you did, or open the file in any GPX tool.

Before you set off, pick a destination and the next turn of an Apple Maps route shows at the top of the dashboard.

TuneDash only reads data. It never changes the ignition's curves or settings.

You need a 123\TUNE+ ignition to use it. Without the car, try the demo: a simulated engine drives the gauges. TuneDash is an independent project, not affiliated with or supported by 123ignition.
```

### Beta App Review Information

| Field | Value |
|---|---|
| Contact first name, last name, phone, email | yours; Apple uses them only if review has questions |
| Sign-in required | **off** (the app has no account) |
| Review notes | see below |

**Review notes**

```text
TuneDash is a dashboard for the 123\TUNE+, an electronic ignition for classic cars made by 123ignition. It connects to the ignition over Bluetooth LE and shows live engine data. It has no account and no in-app purchases. Its only network use is Apple's MapKit: the map shown when playing back a recorded drive, the name of the town each recorded drive started in, shown in the recordings list, and optional navigation (place search and driving routes).

Demo mode: the app opens on a welcome screen that explains it and waits for the ignition. Tap "Try the demo" there to see the dashboard driven by a simulated engine (rev counter, temperature, battery and advance), the same data a real 123\TUNE+ sends. The badge at the top left then reads "Demo". The speed at the bottom left is the simulated car's. Record, at the bottom right, works in the demo without location access: the gauges then play a sample drive up a mountain road, and stopping saves the part you watched, which the Recordings button at the top right lists and plays back. To end the demo, tap the gear button at the top right and "End demo". "Not now" opens the dashboard without data.

The gear button at the top right opens Settings: it asks for Bluetooth permission and searches for the ignition, and also holds the demo, the dashboard's look and layout (Arrange dashboard; touching and holding a gauge does the same), the gauge settings, the list of recorded drives and a debug log that can be shared as a text file.

Location: the Speed readout below the small gauges shows the GPS speed. Tapping it, or Record next to it, asks for location permission (while using the app only). Record saves the drive as a GPX file on the device (track, speed and engine data) and keeps going while the user is in another app, with the location indicator in the status bar; stopping it offers to show the recordings, which can be played back on a map, shared or deleted. The Recordings button at the top of the dashboard opens the same list. Speed and recording work without the ignition, so they can be tried anywhere outdoors. Location never leaves the device unless the user shares a recording, or iCloud Drive is on for TuneDash: then finished recordings move to the user's own iCloud Drive (iCloud Drive › TuneDash) and show up on their other devices. The one exception is each recording's starting point, which goes to Apple's MapKit once to name the town shown in the recordings list. To try playback without driving, copy any GPX track into the app's folder with the Files app.

Navigation works without the ignition: tap the arrow button at the top right, allow location access, and search for a place. The next turn of the route then shows under the buttons at the top of the dashboard. The search, the location and the destination go to Apple's MapKit to find places and routes.

To test the Bluetooth connection itself without the car, the repository includes a Mac simulator that advertises over Bluetooth like the real unit: https://github.com/juri1212/123Tune (README, "On a real iPhone"). On a Mac with Xcode: cd TuneKit && swift run tune-sim. The iPhone then finds "123\TUNE+" on the Connection screen.

The app is read-only. It sends only a carriage return and a version request to the ignition, never commands that change its settings.
```

## App Privacy

*App Store → App Privacy → Get Started.*

- **Do you or your third-party partners collect data from this app?** No.

That's all: the app collects nothing. Location is used only on the device, and settings and the debug log stay there. Recordings stay on the device or, with iCloud Drive on, move to the user's own iCloud Drive; data in the user's private iCloud that the developer can't access isn't collection. The map in the recording viewer loads Apple Maps tiles through MapKit, the recordings list asks MapKit once per drive for the town at its starting point, and navigation sends the search, the location and the destination to MapKit to find places and routes; Apple handles all of it under its own policy and the developer receives nothing, so it isn't collection either. *Open in Google Maps* on the navigation sheet opens a Google Maps link with the destination's coordinates only when the user taps it. A recording or log the user shares themselves doesn't count as collection, since neither the developer nor a partner receives it. `TuneDash/PrivacyInfo.xcprivacy` declares the same (no tracking, no collected data), plus the required-reason APIs the app uses: `UserDefaults` (reason `CA92.1`) and file timestamps of its own recordings (reason `C617.1`).

## What to Test

*Per build: TestFlight → the build → Test Details, or when adding it to a group.* Update it for each build. For 0.1:

```text
First beta. Thanks for testing!

You need a 123\TUNE+ ignition and the car nearby. Best done with a helper, or parked: please don't look at the phone while driving.

Please try:
1. Connect: tap the gear button (Settings), allow Bluetooth, pick your 123\TUNE+. Does it find it, and how long does connecting take?
2. Ignition on, engine off: do the battery and temperature gauges look right?
3. Engine running: does the rev counter follow the engine smoothly, without lag or jumps? Compare idle and a few revs with the car's own tachometer if it has one. Does the advance gauge look plausible?
4. Reconnect: switch the ignition off and on, walk out of range and back, and reopen the app after a while. Does it reconnect by itself?
5. Gauge settings: set the scale and redline for your engine, the dial name printed on the rev counter, and °C or °F (Settings → Gauges). Do they stick after restarting the app?
6. Landscape, and iPad if you have one.
7. GPS speed and recording: tap Speed below the small gauges and allow location. Does the speed match the car's speedometer? Tap Record before a drive and stop it afterwards (only when parked, or let a passenger do it). During the recording, switch to Messages for a minute and come back: the track should have no gap. Share the GPX file from the Recordings list and open it in a GPX viewer: does the track look right, with rpm in each point? After the first minute or two of driving, points should also have g-forces (tune:gforce): positive lateral in right-hand bends, negative longitudinal when braking. If they never appear, please send the debug log.
8. Playback: tap Recordings on the dashboard and open a recording. Drag the slider, switch between Time and Distance, and try Play. Does the view through the windscreen follow the road, does the steering wheel turn the right way in bends, and do the gauges show what the car did at that point? Try the map button for the whole route, and the steering-wheel button to get back in the car. Pick your car's colour under Settings → Body colour.
9. Your own dashboard: touch and hold a gauge (or Settings → Arrange dashboard). Drag gauges to new places, change their size with the S/M/L button, take one away with the minus and add it back with +, and try the layouts (+ speedometer side by side with the rev counter). Add the G-force gauge: with the iPhone in its mount, its lamp blinks amber until it has learned which way is forward (a few minutes of normal driving, less if a recording already learned it in the same mount), then goes green and the ball follows the car: up when speeding up, down when braking, to the right in right-hand bends. Do the peak figures look plausible? Tap the gauge to clear them. Switch between the British and German look. Is anything hard to find or to hit, does it all still fit in landscape, and does your layout stay after restarting the app?
10. Navigation (optional, before you set off or with a helper): tap the arrow button at the top right, allow location, pick a destination. Does the next turn show up under the buttons and count down to the right turns? Miss a turn: does a new route come within about 15 seconds? Does it say you've arrived?

If something goes wrong, please send the debug log: Settings → Debug log → Share log. Tapping "Add marker" just before you start the engine helps us find the moment. The log contains no personal data, but read it before posting it publicly.

Feedback: take a screenshot in TestFlight, or open an issue at https://github.com/juri1212/123Tune/issues. Please mention your 123\TUNE+ firmware (shown on the dashboard when connected) and your car.
```
