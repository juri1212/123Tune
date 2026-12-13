#!/usr/bin/env python3
"""Makes TuneDash/Demo/DemoDrive.gpx, the drive the demo mode records.

The route is the Kesselberg road (B11) from Kochel am See up the hairpins,
taken from OpenStreetMap through the public OSRM router. Route data
(c) OpenStreetMap contributors, ODbL: https://www.openstreetmap.org/copyright

Everything else is made up, deterministically: a speed that follows the bends,
a four-speed classic car's revs, the advance a 123\\TUNE+ would show with
the simulator's curves (TuneKit/Sources/TuneEngine/IgnitionMap.swift), and the
g-forces that speed and those bends give, as the app's motion sensors would
record them (docs/gpx.md, G-forces).

    python3 tools/make-demo-drive.py [route.json] > TuneDash/Demo/DemoDrive.gpx

Without route.json it asks OSRM for the route. The app shifts the times so
the drive ends when the demo recording stops, and writes its own header.
"""

import json
import math
import random
import sys
import urllib.request
from datetime import datetime, timedelta, timezone

ROUTE_URL = (
    "https://router.project-osrm.org/route/v1/driving/"
    "11.3560,47.6395;11.3405,47.6090?overview=full&geometries=geojson"
)
# The hairpins, without the detour near the start.
START_M, END_M = 1500.0, 4500.0

STEP_M = 2.0  # resampling
LATERAL = 1.8  # m/s², a relaxed pace through the bends
TOP_SPEED = 60 / 3.6
HAIRPIN_SPEED = 15 / 3.6
BRAKING = 2.0  # m/s²
IDLE_BEFORE, IDLE_AFTER = 6, 5  # seconds at rest

KMH_PER_1000 = [7.8, 13.5, 20.0, 27.0]  # by gear
IDLE_RPM = 850.0
RPM_CURVE = [(500, 0), (700, 0), (800, 0), (1000, 4), (1500, 12), (1800, 17), (3000, 30), (4500, 33), (8000, 33)]
MAP_CURVE = [(0, 11), (29, 11), (30, 11), (40, 11), (88, 0), (100, 0), (200, 0)]
MAP_CURVE_START_RPM = 1200

GRAVITY = 9.80665
G_STEPS = 10  # samples per second for the g-forces' averages and peaks

T0 = datetime(2026, 6, 20, 9, 30, 0, tzinfo=timezone.utc)
random.seed(123)
# The g-forces' noise has its own generator, so the other readings stay as they were.
g_noise = random.Random(35)


def load_route():
    if len(sys.argv) > 1:
        with open(sys.argv[1]) as f:
            data = json.load(f)
    else:
        request = urllib.request.Request(ROUTE_URL, headers={"User-Agent": "make-demo-drive"})
        with urllib.request.urlopen(request, timeout=30) as response:
            data = json.load(response)
    return data["routes"][0]["geometry"]["coordinates"]  # [lon, lat]


def interpolate(curve, x):
    if x < curve[0][0]:
        return 0.0
    for (x0, y0), (x1, y1) in zip(curve, curve[1:]):
        if x <= x1:
            return y0 if x1 == x0 else y0 + (x - x0) / (x1 - x0) * (y1 - y0)
    return curve[-1][1]


def advance(rpm, kpa):
    degrees = interpolate(RPM_CURVE, rpm)
    if rpm >= MAP_CURVE_START_RPM:
        degrees += interpolate(MAP_CURVE, kpa)
    return max(0.0, degrees)


def main():
    coords = load_route()
    lat0 = sum(c[1] for c in coords) / len(coords)
    lon0 = sum(c[0] for c in coords) / len(coords)
    mx = 111320 * math.cos(math.radians(lat0))
    my = 110540
    xy = [((lon - lon0) * mx, (lat - lat0) * my) for lon, lat in coords]

    # Distance along the route, then evenly spaced points on the excerpt.
    along = [0.0]
    for (x0, y0), (x1, y1) in zip(xy, xy[1:]):
        along.append(along[-1] + math.hypot(x1 - x0, y1 - y0))

    def at(s):
        for i in range(1, len(along)):
            if along[i] >= s:
                f = (s - along[i - 1]) / max(along[i] - along[i - 1], 1e-9)
                return (xy[i - 1][0] + f * (xy[i][0] - xy[i - 1][0]), xy[i - 1][1] + f * (xy[i][1] - xy[i - 1][1]))
        return xy[-1]

    n = int((END_M - START_M) / STEP_M) + 1
    path = [at(START_M + i * STEP_M) for i in range(n)]
    # A little smoothing, as a driver cuts the polyline's corners.
    smooth = []
    for i in range(n):
        window = path[max(0, i - 3): i + 4]
        smooth.append((sum(p[0] for p in window) / len(window), sum(p[1] for p in window) / len(window)))
    path = smooth

    # Fastest speed each bend allows, from the radius through points 12 m apart.
    # The curvature keeps its sign for the g-forces: positive bending right.
    limit = []
    curvature = []
    k = 6
    for i in range(n):
        a, b, c = path[max(0, i - k)], path[i], path[min(n - 1, i + k)]
        ab, bc, ca = math.dist(a, b), math.dist(b, c), math.dist(c, a)
        signed = (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
        cross = abs(signed)
        radius = ab * bc * ca / (2 * cross) if cross > 1e-6 else 1e9
        limit.append(min(TOP_SPEED, max(HAIRPIN_SPEED, math.sqrt(LATERAL * radius))))
        # x east, y north: a positive cross product turns left.
        curvature.append(-math.copysign(1 / radius, signed) if cross > 1e-6 else 0.0)

    # Accelerate and brake within those limits, from rest to rest.
    v = limit[:]
    v[0] = 0.0
    for i in range(1, n):
        accel = max(0.5, 1.4 - 0.04 * v[i - 1])  # uphill, less pull at speed
        v[i] = min(v[i], math.sqrt(v[i - 1] ** 2 + 2 * accel * STEP_M))
    v[-1] = 0.0
    for i in range(n - 2, -1, -1):
        v[i] = min(v[i], math.sqrt(v[i + 1] ** 2 + 2 * BRAKING * STEP_M))

    times = [0.0]
    for i in range(1, n):
        times.append(times[-1] + STEP_M / max((v[i - 1] + v[i]) / 2, 0.3))

    def locate(t):
        """The path step at t seconds after pulling away, and how far into it."""
        if t <= 0:
            return 0, 0.0
        if t >= times[-1]:
            return n - 2, 1.0
        i = next(j for j in range(1, n) if times[j] >= t) - 1
        return i, (t - times[i]) / (times[i + 1] - times[i])

    def g_force(t):
        """The car's acceleration in g at t: toward the right, and along it."""
        i, f = locate(t)
        speed = v[i] + f * (v[i + 1] - v[i])
        bend = curvature[i] + f * (curvature[i + 1] - curvature[i])
        h = 0.05
        along = (state(t + h)[2] - state(t - h)[2]) / (2 * h)
        return speed * speed * bend / GRAVITY, along / GRAVITY

    def state(t):
        """Position, speed and heading at t seconds after pulling away."""
        i, f = locate(t)
        x = path[i][0] + f * (path[i + 1][0] - path[i][0])
        y = path[i][1] + f * (path[i + 1][1] - path[i][1])
        speed = v[i] + f * (v[i + 1] - v[i])
        a, b = path[max(0, i - 1)], path[min(n - 1, i + 2)]
        course = math.degrees(math.atan2(b[0] - a[0], b[1] - a[1])) % 360
        return x, y, speed, course

    driving = math.ceil(times[-1])
    total = IDLE_BEFORE + driving + IDLE_AFTER
    gear = 1
    temp = 54.0
    voltage = 13.8
    points = []
    for second in range(total + 1):
        t = second - IDLE_BEFORE
        x, y, speed, course = state(t)
        next_speed = state(t + 1)[2]
        accel = next_speed - speed
        moving = 0 < t < driving and speed > 0.05

        kmh = speed * 3.6
        if not moving:
            gear, rpm, kpa = 1, IDLE_RPM, 35.0
        else:
            # Shift up when the revs climb, down before it lugs.
            up_at = 3100 if accel > 0.4 else 2500
            while gear < 4 and kmh / KMH_PER_1000[gear - 1] * 1000 > up_at:
                gear += 1
            while gear > 1 and kmh / KMH_PER_1000[gear - 1] * 1000 < 1450:
                gear -= 1
            rpm = kmh / KMH_PER_1000[gear - 1] * 1000
            if kmh < 8:
                # Clutch slipping when pulling away, in when rolling to a stop.
                rpm = max(rpm, 1300.0) if accel >= 0 else max(rpm, 950.0)
            # Climbing about 6 %, plus rolling and air resistance.
            effort = accel + 0.55 + 0.15 + 0.0004 * speed ** 2
            load = min(1.0, max(0.0, effort / 2.0))
            kpa = 22 + 75 * load if effort > 0.25 else 22.0
        rpm = max(0.0, rpm + random.uniform(-20, 20))
        kpa = min(99.0, max(18.0, kpa + random.uniform(-1.5, 1.5)))

        temp += (62 - temp) / 400
        voltage += ((14.2 if rpm > 1100 else 13.8) - voltage) * 0.6
        coil = 3.1 - rpm / 8000 * 0.7 + random.uniform(-0.03, 0.03)

        # Averages and peaks over the second before the point, as the app records
        # them, with a little of the road's shake the filter lets through.
        if 0 < t <= driving:
            samples = [g_force(t - 1 + (j + 1) / G_STEPS) for j in range(G_STEPS)]
        else:
            samples = [(0.0, 0.0)] * G_STEPS
        shake = 0.012 if moving else 0.003
        lateral = [s[0] + g_noise.gauss(0, shake) for s in samples]
        longitudinal = [s[1] + g_noise.gauss(0, shake) for s in samples]

        lat = lat0 + y / my
        lon = lon0 + x / mx
        points.append({
            "time": T0 + timedelta(seconds=second),
            "lat": lat, "lon": lon,
            "speed": speed if moving else 0.0,
            "course": course if moving else None,
            "rpm": rpm, "advance": advance(rpm, kpa), "map": kpa,
            "temp": temp, "voltage": voltage + random.uniform(-0.03, 0.03), "coil": coil,
            "lateral": sum(lateral) / G_STEPS, "longitudinal": sum(longitudinal) / G_STEPS,
            "lateral_peak": max(lateral, key=abs), "longitudinal_peak": max(longitudinal, key=abs),
        })

    write(points)
    distance = sum(
        math.hypot((b["lon"] - a["lon"]) * mx, (b["lat"] - a["lat"]) * my) for a, b in zip(points, points[1:])
    )
    print(
        f"{len(points)} points, {total} s, {distance:.0f} m, top {max(p['speed'] for p in points) * 3.6:.0f} km/h",
        file=sys.stderr,
    )
    print(
        f"g-forces: up to {max(abs(p['lateral_peak']) for p in points):.2f} g cornering, "
        f"{-min(p['longitudinal_peak'] for p in points):.2f} g braking, "
        f"{max(p['longitudinal_peak'] for p in points):.2f} g accelerating",
        file=sys.stderr,
    )


def write(points):
    def stamp(time):
        return time.strftime("%Y-%m-%dT%H:%M:%S.000Z")

    def g(value):
        # As the app writes them: two decimals, no "-0.00".
        text = f"{value:.2f}"
        return "0.00" if text == "-0.00" else text

    out = [
        '<?xml version="1.0" encoding="UTF-8"?>',
        '<gpx version="1.1" creator="TuneDash" xmlns="http://www.topografix.com/GPX/1/1"'
        ' xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v2"'
        ' xmlns:tune="https://github.com/juri1212/123Tune/blob/main/docs/gpx.md">',
        "  <metadata>",
        "    <name>TuneDash demo drive</name>",
        "    <desc>Made by tools/make-demo-drive.py. Route data (c) OpenStreetMap contributors, ODbL.</desc>",
        f"    <time>{stamp(points[0]['time'])}</time>",
        "  </metadata>",
        "  <trk>",
        "    <name>TuneDash demo drive</name>",
        "    <trkseg>",
    ]
    for p in points:
        motion = [f"<gpxtpx:speed>{p['speed']:.2f}</gpxtpx:speed>"]
        if p["course"] is not None:
            motion.append(f"<gpxtpx:course>{p['course']:.1f}</gpxtpx:course>")
        out += [
            f'      <trkpt lat="{p["lat"]:.7f}" lon="{p["lon"]:.7f}">',
            f"        <time>{stamp(p['time'])}</time>",
            "        <extensions>",
            "          <gpxtpx:TrackPointExtension>",
            *("            " + m for m in motion),
            "          </gpxtpx:TrackPointExtension>",
            "          <tune:ignition>",
            f"            <tune:rpm>{p['rpm']:.0f}</tune:rpm>",
            f"            <tune:advance>{p['advance']:.1f}</tune:advance>",
            f"            <tune:map>{p['map']:.0f}</tune:map>",
            f"            <tune:temp>{p['temp']:.0f}</tune:temp>",
            f"            <tune:voltage>{p['voltage']:.2f}</tune:voltage>",
            f"            <tune:coil>{p['coil']:.2f}</tune:coil>",
            "            <tune:tuning>0</tune:tuning>",
            "          </tune:ignition>",
            "          <tune:gforce>",
            f"            <tune:lateral>{g(p['lateral'])}</tune:lateral>",
            f"            <tune:longitudinal>{g(p['longitudinal'])}</tune:longitudinal>",
            f"            <tune:lateralPeak>{g(p['lateral_peak'])}</tune:lateralPeak>",
            f"            <tune:longitudinalPeak>{g(p['longitudinal_peak'])}</tune:longitudinalPeak>",
            "          </tune:gforce>",
            "        </extensions>",
            "      </trkpt>",
        ]
    out += ["    </trkseg>", "  </trk>", "</gpx>", ""]
    sys.stdout.write("\n".join(out))


if __name__ == "__main__":
    main()
