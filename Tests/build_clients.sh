#!/bin/sh
# From any directory, build the desktop, simulator and unsigned device artifacts.
set -eu
cd "$(dirname "$0")/.."
out=${GARDEN_BUILD_DIR:-.build/ux22/Derived}
logs="$(dirname "$out")/build-logs"
mkdir -p "$logs"
build() {
    label=$1
    action=$2
    shift 2
    if ! xcodebuild -quiet -project FocusGarden.xcodeproj -derivedDataPath "$out" -jobs 2 "$@" "$action" >"$logs/$label.log" 2>&1; then
        cat "$logs/$label.log"
        exit 1
    fi
    echo "PASS $label"
}
build mac-acceptance build -scheme GardenMac -configuration Acceptance -destination "platform=macOS,arch=$(uname -m)" ENABLE_APP_SANDBOX=NO
build phone-acceptance build -scheme GardenPhone -configuration Acceptance -destination 'generic/platform=iOS Simulator'
build mac-debug build -scheme GardenMac -configuration Debug -destination "platform=macOS,arch=$(uname -m)"
build mac-universal build -scheme GardenMac -configuration Release -destination "generic/platform=macOS" "ARCHS=arm64 x86_64" ONLY_ACTIVE_ARCH=NO
build phone-debug build -scheme GardenPhone -configuration Debug -destination 'generic/platform=iOS Simulator'
build phone-device-unsigned build -scheme GardenPhone -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO
build phone-system-ui build-for-testing -scheme GardenPhone -configuration Acceptance -destination 'generic/platform=iOS Simulator' -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1
