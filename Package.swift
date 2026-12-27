// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MeetingAudio",
    platforms: [.macOS("14.2")],
    targets: [
        .executableTarget(name: "MeetingAudio", path: "Sources")
    ]
)
