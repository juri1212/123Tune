# TuneDash GPX recordings

**Record** on the dashboard saves a drive as a [GPX 1.1](https://www.topografix.com/GPX/1/1/) file. Each GPS fix (about one per second) becomes a track point with the position, the GPS speed, the 123\TUNE+'s latest readings and the car's g-forces from the iPhone's motion sensors. Any GPX tool shows the track. Tools that read Garmin's TrackPointExtension also show the speed. The ignition's readings are in their own namespace, which this page describes.

Recording writes to the app's Documents folder. Tap a recording with the **Recordings** button on the dashboard (or under **Settings → Recordings**) to play it back on a map with the dashboard, swipe right to share it, or open the folder in the Files app under *On My iPhone › TuneDash*. With iCloud Drive on, finished recordings move to iCloud Drive (see [iCloud Drive](#icloud-drive)).

## Example

```xml
<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="TuneDash 0.1 (12)"
     xmlns="http://www.topografix.com/GPX/1/1"
     xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v2"
     xmlns:tune="https://github.com/juri1212/123Tune/blob/main/docs/gpx.md" …>
  <metadata>
    <name>Drive 1 Dec 2026 at 07:55</name>
    <time>2026-12-01T06:55:12.004Z</time>
  </metadata>
  <trk>
    <name>Drive 1 Dec 2026 at 07:55</name>
    <src>iPhone GPS, 123\TUNE+ firmware 41-10-45</src>
    <trkseg>
      <trkpt lat="48.1374000" lon="11.5755000">
        <ele>519.4</ele>
        <time>2026-12-01T06:55:13.000Z</time>
        <extensions>
          <gpxtpx:TrackPointExtension>
            <gpxtpx:speed>13.89</gpxtpx:speed>
            <gpxtpx:course>271.0</gpxtpx:course>
          </gpxtpx:TrackPointExtension>
          <tune:ignition>
            <tune:rpm>2450</tune:rpm>
            <tune:advance>24.4</tune:advance>
            <tune:map>65</tune:map>
            <tune:temp>41</tune:temp>
            <tune:voltage>13.88</tune:voltage>
            <tune:coil>4.39</tune:coil>
            <tune:tuning>0</tune:tuning>
          </tune:ignition>
          <tune:gforce>
            <tune:lateral>0.18</tune:lateral>
            <tune:longitudinal>-0.06</tune:longitudinal>
            <tune:lateralPeak>0.24</tune:lateralPeak>
            <tune:longitudinalPeak>-0.11</tune:longitudinalPeak>
          </tune:gforce>
        </extensions>
      </trkpt>
      …
    </trkseg>
  </trk>
</gpx>
```

## Track points

| Element | Meaning |
|---|---|
| `lat`, `lon` | WGS 84 position, 7 decimals |
| `ele` | meters above mean sea level, left out when the iPhone has no altitude |
| `time` | UTC, with milliseconds |
| `gpxtpx:speed` | GPS ground speed in m/s, left out when the fix has none |
| `gpxtpx:course` | direction of travel in degrees from true north, left out when unknown |

Fixes less accurate than 50 m are left out. A pause of more than 10 seconds between fixes, for example while the GPS had no reception, starts a new `trkseg`.

## Ignition readings

Namespace `https://github.com/juri1212/123Tune/blob/main/docs/gpx.md`, prefix `tune`. The `tune:ignition` element holds the 123\TUNE+'s latest value on each channel when the fix arrived. It's left out while no live data is arriving: not connected, or no rpm frame for 2 seconds. A channel the unit hasn't sent yet is left out too. A recording never takes readings from the demo's simulated engine. Recording in demo mode instead saves the played part of a sample drive whose readings, and g-forces, are made up as well; its track's `src` starts with `TuneDash demo`, its track `type` is `demo`, and its file name has ` (demo)` after the start time, such as `Drive 2026-12-01 07-55-12 (demo).gpx`. The recordings list marks it as a demo by that name. Its times run from when Record was tapped.

| Element | Unit | Resolution | Channel |
|---|---|---|---|
| `tune:rpm` | rpm | 50 rpm | `0` |
| `tune:advance` | degrees BTDC | 0.2° | `1` |
| `tune:map` | kPa absolute (100 ≈ atmospheric) | 1 kPa | `2` |
| `tune:temp` | °C, inside the ignition unit | 1 °C | `3` |
| `tune:voltage` | V, supply | ≈ 0.22 V | `A` |
| `tune:coil` | A, coil current | ≈ 0.12 A | `5` |
| `tune:tuning` | `1` when tuning mode is on, else `0` | | `4` |

The unit sends its channels several times a second. A track point has one value per channel, sampled at the GPS fix, so short peaks between two fixes don't show.

## G-forces

The `tune:gforce` element holds the car's acceleration, from the iPhone's accelerometer and gyroscope, over the time since the previous track point (about a second). It's in the same namespace as the ignition's readings but has nothing to do with the ignition: it's there with or without a 123\TUNE+.

| Element | Unit | Meaning |
|---|---|---|
| `tune:lateral` | g | average sideways acceleration, positive toward the right (a right-hand bend), negative toward the left |
| `tune:longitudinal` | g | average acceleration along the car, positive speeding up, negative braking |
| `tune:lateralPeak` | g | the sideways reading furthest from zero in that time, with its sign |
| `tune:longitudinalPeak` | g | the reading along the car furthest from zero in that time, with its sign |

1 g is 9.81 m/s². Values have two decimals. Readers should take a missing peak to be the average.

The iPhone reads its sensors 50 times a second, and a low-pass filter at 2 Hz takes out the engine's and the road's shaking before the averages and peaks are taken. Gravity is removed, so a hill doesn't show as acceleration.

The iPhone can sit in its mount at any angle, so TuneDash learns which way the car's forward is. Between two fixes above 3 m/s (11 km/h) it compares what the accelerometer measured with what GPS and the gyroscope say the car did: the change in GPS speed along the car, and the speed times the turn rate across it. Once 10 such fixes with enough acceleration agree well, usually within the first minute or two of a drive, it knows the angle, and points get a `tune:gforce` from then on. Points before that, and points while the iPhone is being tilted, such as taken out of its mount, have none. TuneDash keeps what it learned for the next drive, so with the iPhone in the same mount the g-forces start with the first point. Tilting the iPhone for more than 2 seconds starts the learning over; turning it about the vertical only is followed more slowly, as new fixes outweigh the old ones.

Readings without a GPS fix (`tune:sample`) have no g-forces. A demo recording has made-up ones, worked out from the sample drive's speed and bends, on every point.

## Readings without a GPS fix

A track point needs a position, so while the iPhone has no usable fix (in a garage, in a tunnel, or before the first fix after starting), TuneDash keeps the ignition's readings in `tune:sample` elements instead, about once a second. They start 5 seconds after the last usable fix and are only written while live data is arriving.

The samples go in the current segment's own `extensions`, after its last point, which GPX 1.1 allows. When a fix comes back, a new `trkseg` starts, so other GPX tools show a break in the track where the readings without position are. Each `tune:sample` has its UTC time in a `time` attribute and the same channels as `tune:ignition`:

```xml
    <trkseg>
      <trkpt …>…</trkpt>
      <extensions>
        <tune:sample time="2026-12-01T07:02:41.003Z">
          <tune:rpm>2650</tune:rpm>
          <tune:advance>26.0</tune:advance>
          …
        </tune:sample>
        …
      </extensions>
    </trkseg>
    <trkseg>
      <trkpt …>…</trkpt>
```

A recording without a single usable fix is still saved when it has readings: its only `trkseg` holds no `trkpt`, just the samples, and the file name ends in `(no GPS)`, such as `Drive 2026-12-01 07-55-12 (no GPS).gpx`. The recordings list marks it, and its replay plays the gauges without a map. A recording with neither a fix nor readings isn't kept.

## Interrupted recordings

The file is written as the drive goes on. If iOS ends the app during a recording, the next launch closes the file after the last complete track point or sample, so the drive up to that point is kept.

## iCloud Drive

When the user is signed in to iCloud and iCloud Drive is on for TuneDash, finished recordings move to the app's iCloud container (`iCloud.com.be4th.TuneDash`), which the Files app shows as *iCloud Drive › TuneDash*. They then show up under **Recordings** on every device with the same Apple Account: record on the iPhone, watch on the iPad.

- A recording in progress is always written locally and moves only once stopped. iCloud doesn't upload a file that grows every second, and the recovery of a cut-off recording still works on the local file.
- Recordings made while iCloud was off or unavailable move as soon as it's back, at the next launch at the latest. Files copied into *On My iPhone › TuneDash* move the same way.
- A recording from another device that isn't downloaded yet shows a cloud icon. Opening it downloads it first; sharing works once it's downloaded.
- Deleting a recording in iCloud deletes it on all devices.
- Turning iCloud Drive off for TuneDash hides the iCloud recordings from the app; they stay in iCloud Drive. Recordings then stay on the device.
