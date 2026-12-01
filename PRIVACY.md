# Privacy Policy

TuneDash, the rev counter app for the 123\TUNE+ ignition.

Effective date: 1 December 2026

## Short version

TuneDash collects no personal data. It has no account, no analytics, no ads and no tracking, and it has no server of its own. What it reads from your ignition stays on your iPhone. If you use navigation, your searches, your location and the destination go to Apple Maps to find places and routes. TuneDash doesn't keep them.

## What the app does with data

**Bluetooth.** TuneDash uses Bluetooth only to find your 123\TUNE+ and read its live data: engine speed, ignition advance, manifold pressure, temperature, battery voltage, coil current and tuning mode. That data is shown on screen and isn't stored, except as described under *Debug log*. The app only reads; it never changes the ignition's settings.

**Location and navigation.** Navigation is optional. When you first open it, TuneDash asks for location access while you use the app. It uses your location only while a route is active, and once when you open the search, so nearby places come first. To find places and routes, TuneDash sends what you type in the search, your location and the destination to Apple Maps (Apple's MapKit service), under [Apple's privacy policy](https://www.apple.com/legal/privacy/). TuneDash doesn't store your location, searches or destinations, and they're not in the debug log. They're gone when you end the route or close the app.

*Open in Apple Maps* hands the destination to the Maps app on your iPhone. *Open in Google Maps* opens a Google Maps link that contains the destination's coordinates, so Google receives them under [Google's privacy policy](https://policies.google.com/privacy). Nothing is sent to Google unless you tap it.

**Settings on your device.** The app saves a few settings on your iPhone so they're still there next time: the gauge scale and redline, whether *Log every packet* is on, and the last ignition you connected to (the Bluetooth identifier that iOS gives it and its name, `123\TUNE+`). These never leave the device.

**Debug log.** To help find connection problems, the app keeps a log file on your iPhone. It contains the app and iOS version, the iPhone model (such as `iPhone16,1`), the time zone's UTC offset, Bluetooth events, signal strength and identifiers of nearby Bluetooth devices seen while searching, the data received from the ignition, and navigation events such as a route's length and duration or leaving the route. It doesn't contain the names of other people's Bluetooth devices, and it doesn't contain your location, searches or destinations. The log stays on your iPhone, is limited to about 8 MB and is deleted with the app. You can clear it at any time under *Connection → Debug log → Clear log*.

The log leaves your iPhone only if you send it yourself with *Share log*, for example by Mail or AirDrop. Whoever you send it to then has a copy. Please read it before attaching it to a public issue.

**Network.** The App Store and TestFlight versions use the internet only for navigation: place search and routes from Apple Maps. They don't use your local network.

## TestFlight

If you test a beta through TestFlight, Apple may share crash reports and the feedback and screenshots you send through TestFlight with the developer, along with the email address you were invited with. Apple's handling of that data is described in [Apple's privacy policy](https://www.apple.com/legal/privacy/) and in the TestFlight app. TuneDash itself adds nothing to it. Feedback is used only to fix and improve the app.

## Children

TuneDash isn't directed at children and collects no data from anyone.

## Deleting your data

Delete the app. That removes its settings and the debug log. To remove only the log, use *Clear log*.

## Changes

Changes to this policy are published in this file, and its history is visible in the repository. The effective date above shows the latest version.

## Contact

Questions about privacy: open an issue at [github.com/juri1212/123Tune/issues](https://github.com/juri1212/123Tune/issues). For something you'd rather not post publicly, use *Security → Report a vulnerability* on the repository.
