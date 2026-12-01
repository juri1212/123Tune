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
TuneDash is a rev counter for classic cars with a 123\TUNE+ Bluetooth ignition. It connects to the ignition over Bluetooth and shows engine speed on a large analog gauge, with live readouts for ignition advance, manifold pressure, temperature, battery voltage, coil current and tuning mode.

It can also show the next turn of a route from Apple Maps above the gauge.

TuneDash only reads data. It never changes the ignition's curves or settings.

You need a 123\TUNE+ ignition to use it. TuneDash is an independent project, not affiliated with or supported by 123ignition.
```

### Beta App Review Information

| Field | Value |
|---|---|
| Contact first name, last name, phone, email | yours; Apple uses them only if review has questions |
| Sign-in required | **off** (the app has no account) |
| Review notes | see below |

**Review notes**

```text
TuneDash is a dashboard for the 123\TUNE+, an electronic ignition for classic cars made by 123ignition. It connects to the ignition over Bluetooth LE and shows live engine data. It has no account and no in-app purchases. Its only network use is optional navigation: place search and driving routes from Apple Maps (MapKit).

Without a 123\TUNE+ in range, the app shows the empty dashboard ("Connect to your 123\TUNE+"). Tap the antenna button at the top right to open the Connection screen: it asks for Bluetooth permission and searches for the ignition, and also holds the gauge settings and a debug log that can be shared as a text file.

Navigation works without the ignition: tap the arrow button next to the antenna, allow location access, and search for a place. The next turn of the route then shows above the rev counter.

To see live data without the car, the repository includes a Mac simulator that advertises over Bluetooth like the real unit: https://github.com/juri1212/123Tune (README, "On a real iPhone"). On a Mac with Xcode: cd TuneKit && swift run tune-sim. The iPhone then finds "123\TUNE+" on the Connection screen.

The app is read-only. It sends only a carriage return and a version request to the ignition, never commands that change its settings.
```

## App Privacy

*App Store → App Privacy → Get Started.*

- **Do you or your third-party partners collect data from this app?** No.

That's all: the app collects nothing. Settings and the debug log stay on the device, and a log the user shares themselves doesn't count as collection. Navigation sends searches, the location and the destination to Apple's MapKit service only to answer each request; the developer never receives them and has no partner who does, so they aren't collected in Apple's sense either. *Open in Google Maps* opens a link only when the user taps it. `TuneDash/PrivacyInfo.xcprivacy` declares the same (no tracking, no collected data), plus the one required-reason API the app uses (`UserDefaults`, reason `CA92.1`).

## What to Test

*Per build: TestFlight → the build → Test Details, or when adding it to a group.* Update it for each build. For 0.1:

```text
First beta. Thanks for testing!

You need a 123\TUNE+ ignition and the car nearby. Best done with a helper, or parked: please don't look at the phone while driving.

Please try:
1. Connect: tap the antenna button, allow Bluetooth, pick your 123\TUNE+. Does it find it, and how long does connecting take?
2. Ignition on, engine off: do battery voltage, temperature and manifold pressure look right?
3. Engine running: does the rev counter follow the engine smoothly, without lag or jumps? Compare idle and a few revs with the car's own tachometer if it has one. Do advance and coil current look plausible?
4. Reconnect: switch the ignition off and on, walk out of range and back, and reopen the app after a while. Does it reconnect by itself?
5. Gauge settings: set the scale and redline for your engine (Connection → Gauge). Do they stick after restarting the app?
6. Landscape, and iPad if you have one.
7. Navigation (optional, before you set off or with a helper): tap the arrow button, allow location, pick a destination. Does the next turn show up and count down to the right turns? Miss a turn: does a new route come within about 15 seconds? Does it say you've arrived?

If something goes wrong, please send the debug log: Connection → Debug log → Share log. Tapping "Add marker" just before you start the engine helps us find the moment. The log contains no personal data or locations, but read it before posting it publicly.

Feedback: take a screenshot in TestFlight, or open an issue at https://github.com/juri1212/123Tune/issues. Please mention your 123\TUNE+ firmware (shown on the dashboard when connected) and your car.
```
