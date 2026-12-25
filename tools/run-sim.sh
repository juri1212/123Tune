#!/bin/bash
# Builds this checkout (Debug), runs it in a simulator of its own and takes a
# screenshot. The last line of output is the screenshot's path.
#
# Usage: tools/run-sim.sh [options] [-- app launch arguments]
#
#   --show SCREEN    open a screen directly, past the launch screen: dashboard,
#                    arrange, connection, settings, navigation, recordings, replay
#                    (the newest recording, or the sample drive if there is none)
#   --demo           run the app's demo engine, for moving gauges
#   --landscape      turn the device on its side
#   --welcome        like a first visit: the welcome, and location access not asked for yet
#   --device TYPE    device type, such as "iPad mini (A20 Pro)" (default: iPhone 17)
#   --done           delete this checkout's simulators, when the work is finished
#
# Settings can be given as launch arguments: -- -dashboard.look german
#
# Each checkout has its own simulator, so parallel sessions don't get in each
# other's way. Its UDID is printed, for taps with other tools. Simulators unused
# for two hours are shut down, those of deleted checkouts deleted, on the next run.
set -euo pipefail
self="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
cd "$(dirname "$self")/.."

die() { echo "error: $*" >&2; exit 1; }
usage() { sed -n '2,/^set /{/^set /d;s/^# \{0,1\}//;p;}' "$self"; }

args=("$@")
type="iPhone 17" welcome=YES landscape=NO finished= launch_args=()
while (($#)); do
  case "$1" in
    --show)
      case "${2-}" in
        dashboard|arrange|connection|settings|navigation|recordings|replay) ;;
        *) die "--show needs dashboard, arrange, connection, settings, navigation, recordings or replay" ;;
      esac
      launch_args+=(-debug.show "$2"); shift ;;
    --demo) launch_args+=(-debug.demo YES) ;;
    --landscape) landscape=YES ;;
    --welcome) welcome=NO ;;
    --device) type="${2:?--device needs a device type}"; shift ;;
    --done) finished=1 ;;
    -h|--help) usage; exit ;;
    --) shift; break ;;
    *) usage >&2; die "unknown option: $1" ;;
  esac
  shift
done
launch_args=(-launch.welcomeSeen "$welcome" -debug.landscape "$landscape" ${launch_args[@]+"${launch_args[@]}"} "$@")

# Queue behind other sessions' simulators and builds where that tool exists.
# Waiting there doesn't count toward the time limits below.
if [[ -z "$finished" && -z "${TUNEDASH_IN_SLOT-}" ]] && command -v sim-slot >/dev/null; then
  TUNEDASH_IN_SLOT=1 exec sim-slot -- "$self" ${args[@]+"${args[@]}"}
fi

# step SECONDS NAME COMMAND...: runs a command with a time limit.
step() {
  local limit=$1 name=$2 start=$SECONDS status=0
  shift 2
  timeout -k 10 "$limit" "$@" || status=$?
  case $status in
    0) echo "$name: $((SECONDS - start)) s" >&2 ;;
    124|137) echo "error: $name took longer than $limit s" >&2 ;;
    *) echo "error: $name failed ($status)" >&2 ;;
  esac
  return "$status"
}
simctl() { timeout -k 10 60 xcrun simctl "$@"; }

# --- This checkout's simulator ---

devices="$HOME/Library/Developer/CoreSimulator/Devices"
state_of() { simctl list devices | sed -nE "s/.*\($1\) \(([^)]*)\).*/\1/p"; }

# Every simulator made here has a marker file with its checkout's path and device
# type. The marker's date is its last use.
udid=
for marker in "$devices"/*/tunedash-checkout; do
  [[ -f "$marker" ]] || continue
  id=$(basename "$(dirname "$marker")")
  { read -r owner && read -r owner_type; } <"$marker" || continue
  if [[ ! -d "$owner" ]] || [[ -n "$finished" && "$owner" == "$PWD" ]]; then
    simctl shutdown "$id" 2>/dev/null || true
    simctl delete "$id" && echo "deleted the simulator of $owner ($owner_type)" >&2
  elif [[ "$owner" == "$PWD" && "$owner_type" == "$type" ]]; then
    udid=$id
  elif [[ -n "$(find "$marker" -mmin +120)" && "$(state_of "$id")" == Booted ]]; then
    simctl shutdown "$id" && echo "shut down the unused simulator of $owner ($owner_type)" >&2
  fi
done
[[ -z "$finished" ]] || exit 0

state=
[[ -z "$udid" ]] || state=$(state_of "$udid")
if [[ -z "$state" ]]; then
  udid=$(simctl create "TuneDash $(basename "$PWD")" "$type") ||
    die "can't create a simulator of type \"$type\"; see: xcrun simctl list devicetypes"
  printf '%s\n' "$PWD" "$type" >"$devices/$udid/tunedash-checkout"
  state=Shutdown
fi
touch "$devices/$udid/tunedash-checkout"
echo "simulator: $type, $udid" >&2

# --- Build, install, launch ---

# Boot while building. bootstatus can hang on a device that is already booted, so
# ask it only for others, and go on if the device is up regardless.
boot() {
  step 240 boot xcrun simctl bootstatus "$udid" -b >/dev/null ||
    [[ "$(state_of "$udid")" == Booted ]]
}
booting=
if [[ "$state" != Booted ]]; then
  boot &
  booting=$!
fi

mkdir -p build
if ! step 900 build xcodebuild -project TuneDash.xcodeproj -scheme TuneDash -configuration Debug \
  -destination "platform=iOS Simulator,id=$udid" -derivedDataPath build -quiet build >build/run-sim.log 2>&1; then
  # Only the errors: the log repeats whole compiler command lines.
  { grep -A 2 -E '(^|: )(fatal )?error: ' build/run-sim.log || tail -n 20 build/run-sim.log; } | cut -c 1-300 | head -n 60 >&2
  die "the build failed; full log: $PWD/build/run-sim.log"
fi
grep '^build: ' build/run-sim.log >&2 || true
[[ -z "$booting" ]] || wait "$booting" || die "the simulator didn't boot; run again, or start over with --done"

# Right after a boot, on a busy Mac, installing alone can take two minutes.
step 300 install xcrun simctl install "$udid" build/Build/Products/Debug-iphonesimulator/TuneDash.app
# Otherwise the location prompt covers the screen in a new simulator.
if [[ "$welcome" == YES ]]; then access=grant; else access=reset; fi
simctl privacy "$udid" "$access" location com.be4th.TuneDash || echo "warning: couldn't $access location access" >&2
launch() {
  step 90 launch xcrun simctl launch --terminate-running-process "$udid" com.be4th.TuneDash "${launch_args[@]}" >/dev/null
}
launch || launch # a launch sometimes stalls once

# --- Screenshot ---

mkdir -p build/screenshots
shot="$PWD/build/screenshots/$(date +%Y%m%d-%H%M%S).png"
capture() { simctl io "$udid" screenshot "$shot" >/dev/null 2>&1; }

# The screen can stay blank for a while after the launch. Without the status bar and
# the home indicator, a blank one is a single colour and compresses to almost nothing.
is_blank() {
  local width height middle=build/screenshots/.middle.png
  { read -r width; read -r height; } < <(sips -g pixelWidth -g pixelHeight "$shot" | awk '/pixel/ { print $2 }')
  height=$((height * 7 / 10))
  sips -c "$height" "$width" "$shot" --out "$middle" >/dev/null 2>&1 || return 0
  # Measured in bytes per 1000 pixels: 20 when blank, 53 for a screen of plain text.
  (($(stat -f %z "$middle") * 1000 / (width * height) < 35))
}
deadline=$((SECONDS + 60))
until capture && ! is_blank; do
  ((SECONDS < deadline)) || die "the app launched, but its screen is still blank after 60 s: $shot"
  sleep 1
done
sleep 3 # for sheets to open, and for the launch screen to fade if tune-sim is running
capture || die "couldn't take a screenshot"
echo "$shot"
