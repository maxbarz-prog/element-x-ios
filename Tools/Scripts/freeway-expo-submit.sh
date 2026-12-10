#!/bin/bash
#
# Builds Freeway and submits it to App Store Connect through Expo (EAS Submit).
# Expo creates the App Store Connect app record on the first submission, using the
# Apple account already linked to the user's Expo account.
# Written for the stock macOS bash (3.2).
#
# Usage: bash freeway-expo-submit.sh
#   Reuses ~/Downloads/freeway-release/Freeway.xcarchive if freeway-release.sh already built it.
#   Set FRESH=1 to rebuild the archive anyway.

TEAM_ID="JBU794N8HG"
BUNDLE_ID="com.freewaychat.ios"
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
WORK_DIR=$(cd "$SCRIPT_DIR/../.." && pwd)
OUTPUT_DIR="$HOME/Downloads/freeway-release"
EXPO_DIR="$HOME/Downloads/freeway-expo"
LOG="$HOME/Downloads/release.log"
ERRORS_FILE="$HOME/Downloads/release-errors.txt"
ARCHIVE="$OUTPUT_DIR/Freeway.xcarchive"
IPA_DIR="$OUTPUT_DIR/ipa"

PATH="/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:$PATH"
export PATH

say() {
    printf '\n==> %s\n' "$1"
}

fail() {
    grep -n -A 4 -E "error:|Error:|fatal error|BUILD FAILED|EXPORT FAILED|ARCHIVE FAILED|The following build commands failed" "$LOG" >"$ERRORS_FILE" 2>/dev/null
    if [ ! -s "$ERRORS_FILE" ]; then
        tail -n 80 "$LOG" >"$ERRORS_FILE" 2>/dev/null
    fi
    printf '\nSTOPPED: %s\n' "$1" >&2
    printf 'Send back %s\n' "$ERRORS_FILE" >&2
    exit 1
}

build_archive() {
    cd "$WORK_DIR" || fail "could not open $WORK_DIR."
    xcodebuild -version >/dev/null 2>&1 || fail "Xcode is not installed or not selected."
    rm -rf "$ARCHIVE"
    if [ ! -d .git ]; then
        git init -q . || fail "could not prepare the folder."
    fi
    say "Generating the Xcode project"
    swift run tools setup-project >>"$LOG" 2>&1 || fail "project setup failed."
    say "Building the App Store archive. This can take 15 to 40 minutes (log: $LOG)"
    script -q -a "$LOG" xcodebuild \
        -project ElementX.xcodeproj \
        -scheme ElementX \
        -configuration Release \
        -destination 'generic/platform=iOS' \
        -archivePath "$ARCHIVE" \
        -skipPackagePluginValidation \
        -skipMacroValidation \
        -allowProvisioningUpdates \
        DEVELOPMENT_TEAM="$TEAM_ID" \
        CODE_SIGN_STYLE=Automatic \
        archive >/dev/null
    grep -q "ARCHIVE SUCCEEDED" "$LOG" || fail "the archive failed."
}

export_ipa() {
    say "Signing the app file for the App Store"
    rm -rf "$IPA_DIR"
    mkdir -p "$IPA_DIR"
    cat >"$OUTPUT_DIR/ExportOptions-ipa.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>app-store-connect</string>
    <key>destination</key>
    <string>export</string>
    <key>teamID</key>
    <string>$TEAM_ID</string>
    <key>signingStyle</key>
    <string>automatic</string>
    <key>uploadSymbols</key>
    <true/>
    <key>manageAppVersionAndBuildNumber</key>
    <false/>
</dict>
</plist>
PLIST
    script -q -a "$LOG" xcodebuild -exportArchive \
        -archivePath "$ARCHIVE" \
        -exportOptionsPlist "$OUTPUT_DIR/ExportOptions-ipa.plist" \
        -exportPath "$IPA_DIR" \
        -allowProvisioningUpdates >/dev/null
    IPA=$(ls "$IPA_DIR"/*.ipa 2>/dev/null | head -n 1)
    [ -n "$IPA" ] || fail "could not make the app file."
}

prepare_expo() {
    command -v npx >/dev/null 2>&1 || fail "Node.js is missing. Install it from nodejs.org (the LTS button), then run this again."
    mkdir -p "$EXPO_DIR"
    if [ ! -f "$EXPO_DIR/app.json" ]; then
        cat >"$EXPO_DIR/app.json" <<JSON
{
  "expo": {
    "name": "Freeway",
    "slug": "freeway",
    "ios": { "bundleIdentifier": "$BUNDLE_ID" }
  }
}
JSON
    fi
    # Expo only treats a folder as a project if it has a package.json.
    if [ ! -f "$EXPO_DIR/package.json" ]; then
        cat >"$EXPO_DIR/package.json" <<JSON
{
  "name": "freeway",
  "version": "1.0.0",
  "private": true
}
JSON
    fi
    cat >"$EXPO_DIR/eas.json" <<JSON
{
  "cli": { "appVersionSource": "local" },
  "submit": {
    "production": {
      "ios": {
        "appleTeamId": "$TEAM_ID",
        "appName": "Freeway",
        "sku": "freeway-ios",
        "language": "en-US"
      }
    }
  }
}
JSON
}

main() {
    mkdir -p "$OUTPUT_DIR"
    rm -f "$LOG" "$ERRORS_FILE"
    if [ -n "$FRESH" ] || [ ! -d "$ARCHIVE" ]; then
        build_archive
    else
        say "Using the app already built at $ARCHIVE"
    fi
    export_ipa
    prepare_expo

    say "Handing the app to Expo. It may ask you to log in to Expo and to your Apple account; answer its questions."
    cd "$EXPO_DIR" || fail "could not open $EXPO_DIR."
    # Run Expo in a real terminal session (script) so it can ask its questions; piping its output makes it think nobody is there.
    EXPO_LOG="$OUTPUT_DIR/expo.log"
    rm -f "$EXPO_LOG"
    script -q "$EXPO_LOG" npx --yes eas-cli@latest submit --platform ios --profile production --path "$IPA"
    if grep -q -i -E "submit command failed|Error:" "$EXPO_LOG"; then
        tail -n 60 "$EXPO_LOG" >"$ERRORS_FILE"
        printf '\nSTOPPED: Expo could not submit the app.\nSend back %s\n' "$ERRORS_FILE" >&2
        exit 1
    fi
    say "Done. The build appears under TestFlight in App Store Connect after Apple processes it (usually 10 to 30 minutes)."
}

main
