#!/bin/bash
#
# Downloads the Freeway iOS app, builds it for the iPhone simulator and
# launches it on two simulated iPhones. Written for the stock macOS bash (3.2).
#
# Usage: bash freeway-simulator.sh          (two simulated iPhones)
#        bash freeway-simulator.sh phone    (the iPhone plugged into this Mac)
#
# Run from inside an unzipped copy of the source (Tools/Scripts), it builds that
# copy. Run on its own, it downloads the source first.

REPO_URL="https://github.com/maxbarz-prog/element-x-ios.git"
BRANCH="freeway"
WORK_DIR="$HOME/freeway-ios"
BUILD_LOG="$HOME/Downloads/build.log"
SETUP_LOG="$HOME/Downloads/setup.log"
ERRORS_FILE="$HOME/Downloads/build-errors.txt"
# Kept outside the source folder so a freshly unzipped copy reuses the previous build.
BUILD_DIR="$HOME/freeway-ios-build"

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
MODE="${1:-simulator}"

# Homebrew is not on the PATH of a fresh non-login shell.
PATH="/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:$PATH"
export PATH

main() {
    if [ "$MODE" = "shot" ]; then
        take_screenshots
        return
    fi
    check_requirements
    if [ -f "$SCRIPT_DIR/../../project.yml" ]; then
        use_local_source
    else
        download_source
    fi
    setup_project
    if [ "$MODE" = "phone" ]; then
        build_app 'generic/platform=iOS' -allowProvisioningUpdates
        install_on_phone
    elif [ "$MODE" = "screenshots" ]; then
        build_app 'generic/platform=iOS Simulator' ARCHS="$(uname -m)" ONLY_ACTIVE_ARCH=NO
        launch_for_screenshots
    else
        build_app 'generic/platform=iOS Simulator' ARCHS="$(uname -m)" ONLY_ACTIVE_ARCH=NO
        launch_on_two_simulators
    fi
}

say() {
    printf '\n==> %s\n' "$1"
}

fail() {
    printf '\nSTOPPED: %s\n' "$1" >&2
    exit 1
}

check_requirements() {
    say "Checking Xcode, Homebrew and git"
    missing=0

    if ! xcodebuild -version >/dev/null 2>&1; then
        echo "MISSING Xcode. Fix: install Xcode from the Mac App Store, open it once, then run: sudo xcode-select -s /Applications/Xcode.app"
        missing=1
    fi
    if ! command -v brew >/dev/null 2>&1; then
        echo "MISSING Homebrew. Fix: install it with the one-line command shown at https://brew.sh"
        missing=1
    fi
    if ! command -v git >/dev/null 2>&1; then
        echo "MISSING git. Fix: run: xcode-select --install"
        missing=1
    fi

    if [ "$missing" -ne 0 ]; then
        fail "install the missing tools above, then run this script again."
    fi
    xcodebuild -version | head -n 1
}

download_source() {
    say "Downloading the $BRANCH branch into $WORK_DIR"
    # The repository keeps test screenshots in Git LFS; the app does not need them.
    GIT_LFS_SKIP_SMUDGE=1
    export GIT_LFS_SKIP_SMUDGE

    if [ -d "$WORK_DIR/.git" ]; then
        existing_url=$(git -C "$WORK_DIR" config --get remote.origin.url)
        if [ "$existing_url" != "$REPO_URL" ]; then
            fail "$WORK_DIR exists but is a different project. Move it away and run again."
        fi
        # Reuse the folder so the previous build's cache makes this one faster.
        git -C "$WORK_DIR" fetch --depth 1 origin "$BRANCH" || fail "could not download the latest code."
        git -C "$WORK_DIR" checkout -q -B "$BRANCH" FETCH_HEAD || fail "could not switch to the latest code."
        git -C "$WORK_DIR" reset -q --hard FETCH_HEAD || fail "could not reset to the latest code."
    elif [ -e "$WORK_DIR" ]; then
        fail "$WORK_DIR exists but is not a download made by this script. Move it away and run again."
    else
        git clone --depth 1 --branch "$BRANCH" "$REPO_URL" "$WORK_DIR" || fail "could not download the code."
    fi

    cd "$WORK_DIR" || fail "could not open $WORK_DIR."
    echo "Code version: $(git log -1 --format='%h %s')"
}

# Used when the script is run from inside an unzipped copy of the source.
use_local_source() {
    WORK_DIR=$(cd "$SCRIPT_DIR/../.." && pwd)
    say "Using the source code in $WORK_DIR"
    cd "$WORK_DIR" || fail "could not open $WORK_DIR."
    # The project setup configures git hooks, which needs a git folder to exist.
    if [ ! -d .git ]; then
        git init -q . || fail "could not prepare the folder."
    fi
}

setup_project() {
    say "Installing build tools and generating the Xcode project (log: $SETUP_LOG)"
    if ! swift run tools setup-project >"$SETUP_LOG" 2>&1; then
        tail -n 30 "$SETUP_LOG"
        fail "project setup failed. Send back $SETUP_LOG"
    fi
}

# Usage: build_app <destination> [extra xcodebuild arguments...]
build_app() {
    destination="$1"
    shift
    say "Building for $destination. A first build can take 15 to 40 minutes (log: $BUILD_LOG)"
    rm -f "$BUILD_LOG" "$ERRORS_FILE"

    script -q "$BUILD_LOG" xcodebuild \
        -project ElementX.xcodeproj \
        -scheme ElementX \
        -configuration Debug \
        -destination "$destination" \
        -derivedDataPath "$BUILD_DIR" \
        -skipPackagePluginValidation \
        -skipMacroValidation \
        "$@" \
        build >/dev/null

    if ! grep -q "BUILD SUCCEEDED" "$BUILD_LOG"; then
        grep -n -A 4 -E "error:|fatal error|BUILD FAILED|The following build commands failed" "$BUILD_LOG" >"$ERRORS_FILE"
        if [ ! -s "$ERRORS_FILE" ]; then
            tail -n 60 "$BUILD_LOG" >"$ERRORS_FILE"
        fi
        echo
        head -n 40 "$ERRORS_FILE"
        fail "the build failed. Send back $ERRORS_FILE"
    fi
    echo "Build succeeded."
}

# Xcode 27 replaced Simulator.app with Device Hub.
open_simulator_app() {
    open -a DeviceHub 2>/dev/null || open -a Simulator 2>/dev/null \
        || echo "Could not open the simulator window. Open it from Xcode > Open Developer Tool."
}

install_on_phone() {
    products="$BUILD_DIR/Build/Products/Debug-iphoneos"
    app_path=$(find "$products" -maxdepth 1 -name '*.app' | head -n 1)
    if [ -z "$app_path" ]; then
        fail "the build finished but no app was found in $products."
    fi
    bundle_id=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app_path/Info.plist")

    device_id=$(xcrun devicectl list devices 2>/dev/null \
        | grep -i 'iPhone' \
        | grep -E -o '[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}' \
        | head -n 1)
    if [ -z "$device_id" ]; then
        fail "no iPhone found. Plug it in with a cable, unlock it, tap Trust if asked, then run this again."
    fi

    say "Installing on the iPhone"
    xcrun devicectl device install app --device "$device_id" "$app_path" \
        || fail "could not install on the iPhone. Keep it unlocked and check Developer Mode is on."
    xcrun devicectl device process launch --device "$device_id" "$bundle_id" \
        || echo "Installed. Open Freeway from the home screen."

    say "Done. Freeway is on your iPhone."
}

launch_on_two_simulators() {
    products="$BUILD_DIR/Build/Products/Debug-iphonesimulator"
    app_path=$(find "$products" -maxdepth 1 -name '*.app' | head -n 1)
    if [ -z "$app_path" ]; then
        fail "the build finished but no app was found in $products."
    fi
    bundle_id=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app_path/Info.plist")
    if [ -z "$bundle_id" ]; then
        fail "could not read the app identifier from $app_path."
    fi

    # Lines look like: "    iPhone 17 (A1B2C3D4-....) (Shutdown)"
    device_ids=$(xcrun simctl list devices available \
        | grep 'iPhone' \
        | sed -E 's/.*\(([0-9A-Fa-f-]{36})\).*/\1/' \
        | grep -E '^[0-9A-Fa-f-]{36}$' \
        | head -n 2)
    first_id=$(echo "$device_ids" | sed -n 1p)
    second_id=$(echo "$device_ids" | sed -n 2p)
    if [ -z "$first_id" ] || [ -z "$second_id" ]; then
        fail "fewer than two iPhone simulators are installed. Fix: Xcode > Settings > Components, add an iOS simulator."
    fi

    say "Starting two simulated iPhones"
    open_simulator_app
    for device_id in "$first_id" "$second_id"; do
        xcrun simctl boot "$device_id" 2>/dev/null
        xcrun simctl bootstatus "$device_id" -b >/dev/null || fail "simulator $device_id did not start."
        # Remove the previous copy so every run starts signed out, on the start screen.
        xcrun simctl uninstall "$device_id" "$bundle_id" 2>/dev/null
        xcrun simctl install "$device_id" "$app_path" || fail "could not install the app on simulator $device_id."
        xcrun simctl launch "$device_id" "$bundle_id" || fail "could not launch the app on simulator $device_id."
    done

    say "Done. Freeway is running on two simulated iPhones."
    echo "Sign in to freewaychat.com with a different test account on each."
}

# Prints the ID of an available simulator whose name matches $1 (a grep pattern),
# creating one from the newest matching device type if none exists.
simulator_matching() {
    found=$(xcrun simctl list devices available \
        | grep -E "$1" \
        | sed -E 's/.*\(([0-9A-Fa-f-]{36})\).*/\1/' \
        | grep -E '^[0-9A-Fa-f-]{36}$' \
        | head -n 1)
    if [ -z "$found" ]; then
        # Lines look like: "iPhone 17 Pro Max (com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max)"
        type_line=$(xcrun simctl list devicetypes | grep -E "$1" | tail -n 1)
        type_name=$(echo "$type_line" | sed -E 's/ \(com\.apple.*//')
        type_id=$(echo "$type_line" | sed -E 's/.*\((com\.apple[^)]*)\).*/\1/')
        if [ -n "$type_id" ]; then
            found=$(xcrun simctl create "$type_name" "$type_id" 2>/dev/null)
        fi
    fi
    echo "$found"
}

# Opens Freeway on the two screen sizes the App Store asks for, with a tidy status bar.
launch_for_screenshots() {
    products="$BUILD_DIR/Build/Products/Debug-iphonesimulator"
    app_path=$(find "$products" -maxdepth 1 -name '*.app' | head -n 1)
    [ -n "$app_path" ] || fail "the build finished but no app was found in $products."
    bundle_id=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app_path/Info.plist")

    iphone_id=$(simulator_matching 'iPhone [0-9]+ Pro Max')
    ipad_id=$(simulator_matching 'iPad Pro 13')
    [ -n "$iphone_id" ] || fail "no iPhone Pro Max simulator is available. Fix: Xcode > Settings > Components, add the latest iOS simulator."

    say "Starting the screenshot simulators"
    open_simulator_app
    for device_id in "$iphone_id" "$ipad_id"; do
        [ -n "$device_id" ] || continue
        xcrun simctl boot "$device_id" 2>/dev/null
        xcrun simctl bootstatus "$device_id" -b >/dev/null || fail "simulator $device_id did not start."
        xcrun simctl status_bar "$device_id" override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 \
            --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100 2>/dev/null
        xcrun simctl uninstall "$device_id" "$bundle_id" 2>/dev/null
        xcrun simctl install "$device_id" "$app_path" || fail "could not install the app on simulator $device_id."
        xcrun simctl launch "$device_id" "$bundle_id" || fail "could not launch the app on simulator $device_id."
    done

    say "Done. Freeway is open on a big iPhone and a big iPad."
    if [ -z "$ipad_id" ]; then
        echo "(No iPad simulator was found, so only the iPhone is open.)"
    fi
    echo "Sign in with the demo account, open the screen you want, then run:"
    echo "  bash \"$SCRIPT_DIR/freeway-simulator.sh\" shot"
}

# Saves a full-size screenshot of every running simulator to ~/Downloads/freeway-screenshots.
take_screenshots() {
    out_dir="$HOME/Downloads/freeway-screenshots"
    mkdir -p "$out_dir"
    stamp=$(date +%H%M%S)
    # Lines look like: "    iPhone 17 Pro Max (A1B2C3D4-....) (Booted)"
    xcrun simctl list devices booted | grep -E '\(Booted\)' | while read -r line; do
        device_id=$(echo "$line" | sed -E 's/.*\(([0-9A-Fa-f-]{36})\).*/\1/')
        name=$(echo "$line" | sed -E 's/ \([0-9A-Fa-f-]{36}\).*//' | tr ' ' '-')
        xcrun simctl io "$device_id" screenshot "$out_dir/$name-$stamp.png" >/dev/null 2>&1 \
            && echo "Saved $out_dir/$name-$stamp.png"
    done
}

main
