#!/usr/bin/env zsh
# Builds MeetingAudio.app next to this script
# A test build gets its own bundle ID, so it never shares the installed app's
# menubar setting, permissions or login item. --release builds the real app.
set -e # noka: ZC1143
cd "${0:A:h}" || exit 1
# Signs with the first codesigning identity in the keychain, or ad-hoc when there is none.
# The same identity each time means macOS sees every rebuild as the same app.
sign_id="$(security find-identity -v -p codesigning | sed -n 's/.*"\(.*\)"/\1/p' | head -1)"
mkdir -p MeetingAudio.app/Contents/MacOS
mkdir -p MeetingAudio.app/Contents/Resources
cp Info.plist MeetingAudio.app/Contents/Info.plist
if [[ "${1:-}" != "--release" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.fharper.meetingaudio.dev" \
        -c "Set :CFBundleName Meeting Audio Dev" MeetingAudio.app/Contents/Info.plist
fi
cp AppIcon.icns MeetingAudio.app/Contents/Resources/AppIcon.icns
swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macos14.2 Sources/*.swift -o MeetingAudio.app/Contents/MacOS/MeetingAudio
codesign --force --sign "${sign_id:--}" MeetingAudio.app
print -r -- "Built $(pwd)/MeetingAudio.app"
