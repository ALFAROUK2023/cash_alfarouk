#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if ! xcrun --find xcodebuild >/dev/null 2>&1; then
  echo 'Select full Xcode in Settings > Locations > Command Line Tools.' >&2
  exit 1
fi
device="$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin); print(next(x["udid"] for k,v in d["devices"].items() if "iOS" in k for x in v if x["isAvailable"] and "iPhone" in x["name"]))')"
xcodebuild -project CashAlfarouk.xcodeproj -scheme CashAlfarouk -destination "platform=iOS Simulator,id=$device" -derivedDataPath DerivedData -resultBundlePath TestResults.xcresult -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO test
