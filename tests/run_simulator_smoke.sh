#!/usr/bin/env bash
# Local sandbox fixtures only: Simulator cannot validate worse_query or GBox.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="$PWD/.work/ci"
mkdir -p "$OUT"
xcrun simctl list runtimes -j > "$OUT/simulator-runtimes.json"
RUNTIME=$(python3 - "$OUT/simulator-runtimes.json" <<'PY'
import json, sys
runtimes = [r for r in json.load(open(sys.argv[1]))['runtimes']
            if r.get('isAvailable') and 'iOS' in r['name'] and int(r['version'].split('.')[0]) >= 26]
print(sorted(runtimes, key=lambda r: tuple(map(int, r['version'].split('.'))))[-1]['identifier'] if runtimes else '')
PY
)
if [[ -z "$RUNTIME" ]]; then
    echo 'SKIPPED: runner has no installed iOS 26+ Simulator runtime. Device/Simulator UI checks remain pending.' | tee "$OUT/simulator-status.txt"
    exit 0
fi
APP="$OUT/simulator/WQFiles.app"
mkdir -p "$APP"
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
ARCH=$(uname -m)
# Same Objective-C sources as build.sh. App Intents are device-build checked by
# its preflight; this fixture build needs no Swift metadata or signing secrets.
SOURCES=(WQCore.m WQAccess.m WQScanTask.m WQLocalization.m WQLaunchServices.m WQUI.m WQSharing.m WQApps.m WQCache.m WQPlistEditor.m WQHexViewer.m WQSQLiteViewer.m WQSQLiteSave.m WQHealth.m WQTrash.m WQArchive.m WQSyntax.m WQMediaStream.m WQWebServer.m WQTheme.m WQInspector.m WQShortcuts.m main.m)
xcrun --sdk iphonesimulator clang -fobjc-arc -fmodules -fmodules-cache-path="$OUT/simulator/modules" \
    -target "$ARCH-apple-ios26.0-simulator" -isysroot "$SDK" -DWQ_SIMULATOR_SMOKE=1 -Wall -Wextra -Werror -O2 \
    -framework UIKit -framework Foundation -framework Security -framework UniformTypeIdentifiers -framework JavaScriptCore \
    "${SOURCES[@]}" -lsqlite3 -lz -o "$APP/WQFiles"
cp Info.plist "$APP/Info.plist"
for lproj in *.lproj; do cp -R "$lproj" "$APP/"; done
codesign -f -s - "$APP"
BUNDLE=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' Info.plist)
DEVICE_TYPE=com.apple.CoreSimulator.SimDeviceType.iPhone-16
DEVICE=$(xcrun simctl create WQFiles-Fixture-Smoke "$DEVICE_TYPE" "$RUNTIME")
cleanup() { xcrun simctl shutdown "$DEVICE" >/dev/null 2>&1 || true; xcrun simctl delete "$DEVICE" >/dev/null 2>&1 || true; }
trap cleanup EXIT
xcrun simctl boot "$DEVICE"
xcrun simctl bootstatus "$DEVICE" -b
xcrun simctl install "$DEVICE" "$APP"
DATA=$(xcrun simctl get_app_container "$DEVICE" "$BUNDLE" data)
for PHASE in seed restore; do
    STATUS="$DATA/Documents/wq-smoke-status.json"
    # The data path belongs to this freshly-created Simulator and this app.
    [[ ! -f "$STATUS" ]] || rm -f -- "$STATUS"
    SIMCTL_CHILD_WQ_UI_SMOKE="$PHASE" xcrun simctl launch "$DEVICE" "$BUNDLE"
    # Bounded wait inside CI, never an unbounded monitor in the Codex session.
    for ((attempt=0; attempt<60; attempt++)); do
        [[ ! -f "$STATUS" ]] || break
        sleep 1
    done
    if [[ ! -f "$STATUS" ]]; then
        xcrun simctl io "$DEVICE" screenshot "$OUT/simulator-$PHASE-failed.png" || true
        echo "FAIL: Simulator $PHASE did not produce a result in 60 seconds" >&2
        exit 1
    fi
    cp "$STATUS" "$OUT/simulator-$PHASE.json"
    cat "$STATUS"
    xcrun simctl io "$DEVICE" screenshot "$OUT/simulator-$PHASE.png" || true
    python3 - "$STATUS" <<'PY'
import json, sys
result = json.load(open(sys.argv[1]))
for warning in result.get('warnings', []):
    print(f'::warning::{warning}')
if result['status'] != 'PASS':
    raise SystemExit(result['detail'])
PY
    xcrun simctl terminate "$DEVICE" "$BUNDLE"
done
echo 'PASS: fixture browser checks, including application relaunch.' | tee "$OUT/simulator-status.txt"
