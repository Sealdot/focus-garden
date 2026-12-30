#!/bin/bash
# Build and test the native Mac client without opening the app or a simulator.
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ ${1:-} != --locked ]]; then
    lock=${GARDEN_LOCK:-"$PWD/.build/mac.lock"}
    mkdir -p "$(dirname "$lock")"
    exec /usr/bin/lockf -k -t 900 "$lock" /bin/bash Tests/check_mac.sh --locked
fi

derived=${GARDEN_BUILD_DIR:-"$PWD/.build/mac/Derived"}
mkdir -p "$derived"
derived=$(cd "$derived" && pwd -P)
run=$(mktemp -d "$derived/check.XXXXXXXX")
echo "Run artifacts: $run"
arch=$(uname -m)
products="$derived/Build/Products"
client="$products/Acceptance/FocusGarden.app/Contents/MacOS/FocusGarden"
profile="qa-$(uuidgen)"
export GARDEN_ART_DIR="$run/art"
mkdir "$GARDEN_ART_DIR"

build_client() {
    local config=$1
    shift
    echo "Building $config"
    if ! xcodebuild -quiet -project FocusGarden.xcodeproj -scheme GardenMac \
        -configuration "$config" -derivedDataPath "$derived" -jobs 2 "$@" build \
        >"$run/$config.log" 2>&1; then
        cat "$run/$config.log" >&2
        exit 1
    fi
    echo "PASS $config build"
}

python3 Tests/design_contract.py

build_client Acceptance -destination "platform=macOS,arch=$arch" \
    ENABLE_TESTABILITY=YES ENABLE_APP_SANDBOX=NO ENABLE_DEBUG_DYLIB=NO
"$client" --verify-features "$run/features" --library "$profile" | tee "$run/features.log"
"$client" --verify-companion --profile "$run/companion" --library "$profile" | tee "$run/companion.log"
"$client" --verify-brew --profile "$run/brew" --library "$profile" | tee "$run/brew.log"

# Link the offscreen tools against this build's object list. Drop the app's
# entry point. Using the link file avoids stale objects from incremental builds.
obj="$derived/Build/Intermediates.noindex/FocusGarden.build/Acceptance/GardenMac.build/Objects-normal/$arch"
objects=()
while IFS= read -r object; do
    case "$object" in
        */GardenApp.o) continue ;;
        *.o) objects+=("$object") ;;
    esac
done < "$obj/FocusGarden.LinkFileList"
for test in companion_window menu_render menu_residency workspace_render task_desk auto_alerts frontier care_signals care_coordination todo_acceptance todo_import volume_acceptance; do
    xcrun swiftc -parse-as-library -O -target "$arch-apple-macos14.0" \
        -I "$products/Acceptance" "Tests/$test.swift" "${objects[@]}" -o "$run/$test"
done
xcrun swiftc -parse-as-library MacStatus/{StatusAPI,LocalActivity,CodexStatusReader,DecisionHooks,DevinAllowance}.swift Tests/auto_sources.swift -o "$run/auto_sources"
"$run/auto_sources" | tee "$run/sources.log"
"$run/menu_residency" 30 --profile "$run/residency" --library "qa-$(uuidgen)" | tee "$run/residency.log"
"$run/auto_alerts" | tee "$run/alerts.log"
"$run/frontier" --library "qa-$(uuidgen)" | tee "$run/frontier.log"
"$run/care_signals" | tee "$run/care.log"
"$run/care_coordination" --library "qa-$(uuidgen)" | tee "$run/coordination.log"
python3 -B Tests/garden_run_test.py
python3 -B Tests/garden_agent_test.py
xcrun swiftc -j1 -parse-as-library MacStatus/{StatusAPI,TaskMailbox}.swift Tests/gate_mailbox.swift -o "$run/mailbox"
python3 -B Tests/gate_mailbox_test.py "$run/mailbox"
"$run/task_desk" --library "qa-$(uuidgen)" | tee "$run/desk.log"
for test in todo_acceptance todo_import volume_acceptance; do
    "$run/$test" --profile "$run/$test-data" --library "qa-$(uuidgen)" | tee "$run/$test.log"
done
for stage in seed reopen; do
    "$run/companion_window" "$stage" --profile "$run/window" --library "$profile" | tee "$run/$stage.log"
done
"$run/workspace_render" --profile "$run/workspace" --library "qa-$(uuidgen)" | tee "$run/workspace.log"
"$run/menu_render" --profile "$run/menu" --library "$profile" | tee "$run/menu.log"
xcrun swift Tests/menu_alignment.swift "$run/menu" "$run/volume_acceptance-data"

build_client Release -destination "generic/platform=macOS" "ARCHS=arm64 x86_64" ONLY_ACTIVE_ARCH=NO
app="$products/Release/FocusGarden.app"
exe="$app/Contents/MacOS/FocusGarden"
xcrun lipo -archs "$exe"
for slice in arm64 x86_64; do
    xcrun lipo "$exe" -verify_arch "$slice"
done
/usr/bin/codesign --verify --strict --all-architectures --verbose=2 "$app"
version=$(/usr/bin/plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
number=$(/usr/bin/plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")
echo "PASS signed universal Mac $version ($number) at $app"
/usr/bin/shasum -a 256 "$exe" | tee "$run/release.sha256"
