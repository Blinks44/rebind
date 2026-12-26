#!/bin/bash
# Compile the same transport and device I/O as the app without starting Rebind.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -r "$work"' EXIT
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
sources=Packages/HIDPP/Sources/HIDPP
xcrun swiftc -swift-version 6 -emit-library -static -emit-module -module-name HIDPP \
    -emit-module-path "$work/HIDPP.swiftmodule" "$sources"/*.swift "$sources"/Features/*.swift -o "$work/libHIDPP.a"
xcrun swiftc -swift-version 6 -I "$work" -L "$work" -lHIDPP \
    rebind/Devices/HIDReportDevice.swift tools/logitech-probe.swift -o "$work/probe"
"$work/probe"
