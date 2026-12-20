#!/bin/bash
# Two isolated stores, one temporary Bonjour service and no user interface.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ${1:-} != --locked ]]; then
    lock=${GARDEN_LOCK:-"$PWD/.build/mac.lock"}
    mkdir -p "$(dirname "$lock")"
    exec /usr/bin/lockf -k -t 900 "$lock" /bin/bash Tests/check_nearby.sh --locked
fi
derived="${GARDEN_BUILD_DIR:-$PWD/.build/mac/Derived}"
mkdir -p "$derived"
derived=$(cd "$derived" && pwd -P)
arch=$(uname -m)
xcodebuild -quiet -project FocusGarden.xcodeproj -scheme GardenMac -configuration Acceptance \
    -destination "platform=macOS,arch=$arch" -derivedDataPath "$derived" -jobs 2 \
    ENABLE_TESTABILITY=YES ENABLE_APP_SANDBOX=NO ENABLE_DEBUG_DYLIB=NO build
obj="$derived/Build/Intermediates.noindex/FocusGarden.build/Acceptance/GardenMac.build/Objects-normal/$arch"
objects=()
while IFS= read -r file; do
    case "$file" in
        */GardenApp.o) continue ;;
        *.o) objects+=("$file") ;;
    esac
done < "$obj/FocusGarden.LinkFileList"
xcrun swiftc -parse-as-library -target "$arch-apple-macos14.0" -I "$derived/Build/Products/Acceptance" \
    Tests/nearby.swift "${objects[@]}" -o "$derived/NearbyTests"
"$derived/NearbyTests" --library "qa-$(uuidgen)"
