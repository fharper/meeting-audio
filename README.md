# Meeting Audio

![The Meeting Audio card, with the app's menu: a status line, the Meeting Audio and Meeting Apps submenus, Pause, Notify When Switching, Open at Login and Quit](media/social-preview.png)

A macOS menubar app that switches the sound output to your meeting device when a meeting starts, and back to the previous output when it ends.

## Heads-up

I didn't write this code, and I haven't reviewed it. It was written entirely by an AI coding agent, to solve one very specific problem in my own setup. It works for me, but that's the only guarantee I can give, so read it before you run it.

I'm sharing it because it might be useful to someone else, and putting useful things online is still something I care about.

Since it's built around my own needs, I may not merge pull requests, especially ones that take it in a different direction. Suggestions and issues are still welcome: if something is broken or there's a better way to do it, I'd like to know. And if you need it to work differently, fork it and make it yours.

## How it works

A meeting starts when one of the meeting apps (Zoom, Brave, Chrome, Riverside and Riverside Studio to start with) starts recording from a mic, and ends once the mic has been closed for 3 seconds. Any process inside the app counts, so browser helper processes are covered. In a browser, any tab using the mic counts.

- If the meeting device isn't connected when the meeting starts, nothing changes. If it connects during the meeting, the output switches then.
- If you pick another output by hand during the meeting, it's left alone at the end.
- Quitting during a meeting puts the previous output back.

## Requirements

A Mac with Apple silicon, on macOS 14.2 or later.

## Install

```sh
brew trust --cask fharper/tap/meeting-audio
brew install fharper/tap/meeting-audio
```

Meeting Audio isn't notarized, so macOS blocks its first launch. To allow it, open System Settings > Privacy & Security and click Open Anyway.

Click the headphones icon in the menubar and pick your meeting device under **Meeting Audio**. Until you do, it doesn't switch anything.

## Build

Building needs the Xcode Command Line Tools (`xcode-select --install`), for `swiftc` and `codesign`.

```sh
git clone https://github.com/fharper/meeting-audio.git
cd meeting-audio
./build.sh
```

The result is `MeetingAudio.app`, as a test build named Meeting Audio Dev with its own bundle ID, so it never mixes its settings with an installed copy. To build the real app, run `./build.sh --release`. It's signed with the first code signing identity in your keychain, or ad-hoc if you have none.

The app icon is `AppIcon.icns`, drawn by `make-icon.swift`. To redraw it, run `swift make-icon.swift` in this folder, then build again.

To use your build, build the real app, quit Meeting Audio if it's running, then move the build to Applications and open it:

```sh
./build.sh --release
pkill -x MeetingAudio
rm -rf /Applications/MeetingAudio.app
mv MeetingAudio.app /Applications/
open /Applications/MeetingAudio.app
```

## Menu

The headphones icon is full white during a meeting, dimmed the rest of the time, and dimmed with a slash while paused.

- Status: waiting, which app is using the mic, paused, or a reminder to pick your meeting device
- Meeting Audio: the device to switch to
- Meeting Apps: click an app to turn it on or off, or Add App… to add another one
- Pause
- Notify When Switching: a notification each time the output switches, on by default
- Open at Login
- Quit

Both lists are sorted A to Z.

## Logs

What it did over the last day:

```sh
/usr/bin/log show --last 1d --style compact --predicate 'subsystem == "com.fharper.meetingaudio"'
```
