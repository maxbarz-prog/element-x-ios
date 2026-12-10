#!/bin/bash
#
# Builds Freeway for the App Store and uploads it to App Store Connect.
# Written for the stock macOS bash (3.2).
#
# Usage: bash freeway-release.sh
#
# Before the first run:
#   - Xcode > Settings > Apple Accounts: signed in with an Apple ID on team JBU794N8HG.
#   - App Store Connect: an app record exists for the bundle ID com.freewaychat.ios.
#
# Optional, if signing with the Apple ID keeps failing: an App Store Connect API key.
#   export ASC_KEY_PATH=~/private_keys/AuthKey_XXXXXXXXXX.p8
#   export ASC_KEY_ID=XXXXXXXXXX
#   export ASC_ISSUER_ID=xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx

TEAM_ID="JBU794N8HG"
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
WORK_DIR=$(cd "$SCRIPT_DIR/../.." && pwd)
OUTPUT_DIR="$HOME/Downloads/freeway-release"
LOG="$HOME/Downloads/release.log"
ERRORS_FILE="$HOME/Downloads/release-errors.txt"
ARCHIVE="$OUTPUT_DIR/Freeway.xcarchive"

PATH="/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:$PATH"
export PATH

say() {
    printf '\n==> %s\n' "$1"
}

fail() {
    grep -n -A 4 -E "error:|fatal error|BUILD FAILED|EXPORT FAILED|ARCHIVE FAILED|The following build commands failed" "$LOG" >"$ERRORS_FILE" 2>/dev/null
    if [ ! -s "$ERRORS_FILE" ]; then
        tail -n 80 "$LOG" >"$ERRORS_FILE" 2>/dev/null
    fi
    printf '\nSTOPPED: %s\n' "$1" >&2
    printf 'Send back %s\n' "$ERRORS_FILE" >&2
    exit 1
}

auth_flags() {
    if [ -n "$ASC_KEY_PATH" ] && [ -n "$ASC_KEY_ID" ] && [ -n "$ASC_ISSUER_ID" ]; then
        echo "-authenticationKeyPath $ASC_KEY_PATH -authenticationKeyID $ASC_KEY_ID -authenticationKeyIssuerID $ASC_ISSUER_ID"
    fi
}

main() {
    cd "$WORK_DIR" || fail "could not open $WORK_DIR."
    xcodebuild -version >/dev/null 2>&1 || fail "Xcode is not installed or not selected."
    mkdir -p "$OUTPUT_DIR"
    rm -rf "$ARCHIVE" "$LOG" "$ERRORS_FILE"

    if [ ! -d .git ]; then
        git init -q . || fail "could not prepare the folder."
    fi

    say "Generating the Xcode project"
    swift run tools setup-project >"$LOG" 2>&1 || fail "project setup failed."

    say "Building the App Store archive. This can take 15 to 40 minutes (log: $LOG)"
    # shellcheck disable=SC2046
    script -q "$LOG" xcodebuild \
        -project ElementX.xcodeproj \
        -scheme ElementX \
        -configuration Release \
        -destination 'generic/platform=iOS' \
        -archivePath "$ARCHIVE" \
        -skipPackagePluginValidation \
        -skipMacroValidation \
        -allowProvisioningUpdates \
        $(auth_flags) \
        DEVELOPMENT_TEAM="$TEAM_ID" \
        CODE_SIGN_STYLE=Automatic \
        archive >/dev/null
    grep -q "ARCHIVE SUCCEEDED" "$LOG" || fail "the archive failed."

    say "Uploading to App Store Connect"
    cat >"$OUTPUT_DIR/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>app-store-connect</string>
    <key>destination</key>
    <string>upload</string>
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

    # shellcheck disable=SC2046
    script -q -a "$LOG" xcodebuild -exportArchive \
        -archivePath "$ARCHIVE" \
        -exportOptionsPlist "$OUTPUT_DIR/ExportOptions.plist" \
        -exportPath "$OUTPUT_DIR" \
        -allowProvisioningUpdates \
        $(auth_flags) >/dev/null

    if grep -q "EXPORT SUCCEEDED\|Upload succeeded\|Uploaded" "$LOG"; then
        say "Done. The build is uploading to App Store Connect."
        echo "It appears under TestFlight in App Store Connect after Apple processes it (usually 5 to 30 minutes)."
    else
        fail "the upload failed. The archive itself is at $ARCHIVE; it can also be uploaded from Xcode's Organizer (Window > Organizer > Distribute App)."
    fi
}

main
