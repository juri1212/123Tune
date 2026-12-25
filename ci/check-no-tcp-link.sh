#!/bin/bash
# Fails if a built TuneDash.app contains the development-only TCP link to
# tune-sim. Release builds compile it out (the TCP_LINK Swift flag is set for
# Debug only), so this guards against the flag leaking into what ships. The same
# goes for the launch arguments in DebugStart.
#
# Usage: ci/check-no-tcp-link.sh path/to/TuneDash.app
set -euo pipefail

app="${1:?usage: $0 path/to/TuneDash.app}"
if [[ ! -f "$app/Info.plist" ]]; then
  echo "error: $app is not an app bundle" >&2
  exit 2
fi

failed=0
fail() {
  echo "error: $*" >&2
  failed=1
}

if /usr/libexec/PlistBuddy -c 'Print :NSLocalNetworkUsageDescription' "$app/Info.plist" >/dev/null 2>&1; then
  fail "Info.plist has NSLocalNetworkUsageDescription, which only Debug builds need"
fi

checked=0
while IFS= read -r -d '' file; do
  file -b "$file" | grep -q '^Mach-O' || continue
  checked=$((checked + 1))
  name="${file#"$app"/}"
  if otool -L "$file" | grep -q '/Network.framework/'; then
    fail "$name links Network.framework"
  fi
  matches=$(strings -a "$file" | grep -E 'TCPLink|tune-sim|DebugStart' | sort -u || true)
  if [[ -n "$matches" ]]; then
    fail "$name contains debug-only code:"$'\n'"$matches"
  fi
done < <(find "$app" -type f -print0)

if ((checked == 0)); then
  fail "no Mach-O binaries found in $app"
fi

if ((failed)); then
  exit 1
fi
echo "OK: no TCP link or debug launch arguments in $(basename "$app") ($checked binaries checked)"
