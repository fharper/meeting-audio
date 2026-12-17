#!/bin/zsh
# Builds MeetingAudio.app next to this script
set -e
cd "${0:A:h}"
# Signs with the first codesigning identity in the keychain, or ad-hoc when there is none.
# The same identity each time means macOS sees every rebuild as the same app.
sign_id="$(security find-identity -v -p codesigning | sed -n 's/.*"\(.*\)"/\1/p' | head -1)"
mkdir -p MeetingAudio.app/Contents/MacOS
mkdir -p MeetingAudio.app/Contents/Resources
cp Info.plist MeetingAudio.app/Contents/Info.plist
cp AppIcon.icns MeetingAudio.app/Contents/Resources/AppIcon.icns
swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macos14.2 Sources/*.swift -o MeetingAudio.app/Contents/MacOS/MeetingAudio
codesign --force --sign "${sign_id:--}" MeetingAudio.app
echo "Built $(pwd)/MeetingAudio.app"
