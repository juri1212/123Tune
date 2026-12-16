# Privacy Policy

TuneDash, the rev counter app for the 123\TUNE+ ignition.

Effective date: 16 December 2026

## Short version

TuneDash collects no personal data. It has no account, no analytics, no ads and no tracking, and it has no server of its own. What it reads from your ignition and your location stay on your iPhone, except that the starting point of each recorded drive goes to Apple Maps once, to name the town it started in, and that navigation, if you use it, sends your searches, your location and the destination to Apple Maps to find places and routes. Your recorded drives stay on your iPhone too, or, if you use iCloud Drive, in your own iCloud, where only you and your devices can get at them. When you look at a recorded drive, the map comes from Apple Maps, so Apple learns which area the map shows.

## What the app does with data

**Bluetooth.** TuneDash uses Bluetooth only to find your 123\TUNE+ and read its live data: engine speed, ignition advance, manifold pressure, temperature, battery voltage, coil current and tuning mode. That data is shown on screen and isn't stored, except as described under *Recordings* and *Debug log*. The app only reads; it never changes the ignition's settings.

**Location.** If you allow it, TuneDash uses your iPhone's location to show your speed, to follow a route you start, and to record drives. It asks the first time you tap the speed readout or *Record*, or open navigation, and it uses your location only while the app is open, or while a drive is recording: then it keeps recording when you switch to another app, and iOS shows the location indicator in the status bar until you stop the recording. Your location isn't sent anywhere, apart from where each recorded drive started (see *Town names*) and what navigation needs (see *Navigation*). You can turn location access off at any time in *Settings → TuneDash → Location*; speed, navigation and recording then stop working, and everything else keeps working.

**Navigation.** Navigation is optional. To find places and routes, TuneDash sends what you type in the search, your location and the destination to Apple Maps (Apple's MapKit service), under [Apple's privacy policy](https://www.apple.com/legal/privacy/): your location so nearby places come first and the route starts where you are, and again whenever you leave the route and need a new one. TuneDash doesn't store your searches or destinations, and neither they nor your location are in the debug log. They're gone when you end the route or close the app.

*Open in Apple Maps* hands the destination to the Maps app on your iPhone. *Open in Google Maps* opens a Google Maps link that contains the destination's coordinates, so Google receives them under [Google's privacy policy](https://policies.google.com/privacy). Nothing is sent to Google unless you tap it.

**Recordings.** When you tap *Record*, TuneDash saves the drive as a GPX file on your iPhone: your position, the time and the speed about once a second, together with the ignition's readings and the car's g-forces (how hard it cornered, accelerated and braked). TuneDash works the g-forces out from your iPhone's motion sensors (accelerometer and gyroscope), which it reads only while a drive is recording or the G-force gauge is on the dashboard with the app open; that needs no permission. The sensor readings themselves aren't stored, only the g-forces in the recording. The gauge's strongest g-forces are kept only while the app runs. The files are in the app's own folder, which the Files app shows under *On My iPhone › TuneDash*. If you're signed in to iCloud and iCloud Drive is on for TuneDash, each finished recording moves to your iCloud Drive, into the folder *iCloud Drive › TuneDash*, so it shows up on your other devices, such as your iPad. It's then stored by Apple in your iCloud account under [Apple's privacy policy](https://www.apple.com/legal/privacy/); the developer has no access to it. To keep recordings on your iPhone only, turn iCloud Drive off for TuneDash in *Settings → [your name] → iCloud → iCloud Drive*. Apart from that, recordings leave your iPhone only if you share them yourself, for example by AirDrop or Mail, or copy them out with the Files app. A recording shows where and when you drove, so think about who you send it to. You can delete recordings in the app, under the *Recordings* button on the dashboard, or in the Files app. Deleting a recording that's in iCloud Drive deletes it on all your devices.

**Town names.** The recordings list shows the town each drive started in and how far it went. TuneDash works both out from the file on your device. For the town, it sends the drive's starting point (the first position in the recording, without the time or the rest of the drive) to Apple's map service (MapKit), which answers with the town's name, under [Apple's privacy policy](https://www.apple.com/legal/privacy/). That happens once per drive: the answer stays on the device, and a drive that starts within 250 m of an earlier one gets that drive's town without asking again. On a device where a recording is only in iCloud so far, it's downloaded from your iCloud Drive when the list shows it.

**Looking at a recording.** Tapping a recording plays it back on a map. TuneDash reads the file on your iPhone and draws the route itself. The map underneath comes from Apple Maps (Apple's MapKit service): to show it, your iPhone downloads the map tiles for the area on screen from Apple, under [Apple's privacy policy](https://www.apple.com/legal/privacy/). The recording itself isn't sent anywhere.

**Settings on your device.** The app saves a few settings on your iPhone so they're still there next time: the gauge scale, redline, dial name, temperature unit (°C or °F) and speed unit (km/h or mph), whether playback runs over time or distance and at which speed, whether *Log every packet* is on, how your iPhone sits in its mount (which way is forward for the g-forces, so the next recording needn't learn it again), and the last ignition you connected to (the Bluetooth identifier that iOS gives it and its name, `123\TUNE+`). These never leave the device.

**Debug log.** To help find connection problems, the app keeps a log file on your iPhone. It contains the app and iOS version, the iPhone model (such as `iPhone16,1`), the time zone's UTC offset, Bluetooth events, signal strength and identifiers of nearby Bluetooth devices seen while searching, the data received from the ignition, whether location access is allowed, whether iCloud Drive is available, when recordings start and stop and when they move to iCloud, how far the app has got learning which way is forward for the g-forces and the strongest g-forces every 30 seconds while the motion sensors run, when looking up a drive's town fails, the number of points, length and duration of a recording you open, and navigation events such as a route's length and duration, leaving the route or arriving. It doesn't contain the names of other people's Bluetooth devices, and it doesn't contain your location, searches or destinations. The log stays on your iPhone, is limited to about 8 MB and is deleted with the app. You can clear it at any time in the app: gear button on the dashboard, then *Debug log → Clear log*.

The log leaves your iPhone only if you send it yourself with *Share log*, for example by Mail or AirDrop. Whoever you send it to then has a copy. Please read it before attaching it to a public issue.

**Network.** The App Store and TestFlight versions use the internet only for Apple Maps: to load the map when you look at a recorded drive, to look up the town each recorded drive started in, and, if you use navigation, to find places and routes. *Open in Google Maps* opens a Google link only when you tap it. They don't use your local network.

## TestFlight

If you test a beta through TestFlight, Apple may share crash reports and the feedback and screenshots you send through TestFlight with the developer, along with the email address you were invited with. Apple's handling of that data is described in [Apple's privacy policy](https://www.apple.com/legal/privacy/) and in the TestFlight app. TuneDash itself adds nothing to it. Feedback is used only to fix and improve the app.

## Children

TuneDash isn't directed at children and collects no data from anyone.

## Deleting your data

Delete the app. That removes its settings, the recordings on the device and the debug log. Recordings in iCloud Drive stay there until you delete them, in the app or in the Files app (*iCloud Drive › TuneDash*). To remove only the log, use *Clear log*. To remove a recording, swipe it away in the app's *Recordings* list.

## Changes

Changes to this policy are published in this file, and its history is visible in the repository. The effective date above shows the latest version.

## Contact

Questions about privacy: open an issue at [github.com/juri1212/123Tune/issues](https://github.com/juri1212/123Tune/issues). For something you'd rather not post publicly, use *Security → Report a vulnerability* on the repository.
