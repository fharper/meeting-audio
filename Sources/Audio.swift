import CoreAudio
import Foundation
import os

// An app counts when any process inside its bundle records from a mic
// (browsers record from a helper process inside the app)
struct MeetingApp: Codable {
    var name: String
    var path: String
    var on = true
}

// Starting set for the Meeting Apps menu
let defaultMeetingApps = [
    MeetingApp(name: "Zoom", path: "/Applications/zoom.us.app"),
    MeetingApp(name: "Brave", path: "/Applications/Brave Browser.app"),
    MeetingApp(name: "Chrome", path: "/Applications/Google Chrome.app"),
    MeetingApp(name: "Riverside", path: "/Applications/Riverside.app"),
    MeetingApp(name: "Riverside Studio", path: "/Applications/Riverside Studio.app"),
]

let systemObject = AudioObjectID(kAudioObjectSystemObject)

struct OutputDevice {
    let id: AudioObjectID
    let uid: String
    let name: String
}

// Name of the meeting app recording from a mic right now, if any
func meetingAppUsingMic(_ apps: [MeetingApp]) -> String? {
    for process in objectIDs(systemObject, kAudioHardwarePropertyProcessObjectList)
    where uint32(process, kAudioProcessPropertyIsRunningInput) == 1 {
        guard
            let path = executablePath(pid_t(bitPattern: uint32(process, kAudioProcessPropertyPID)))
        else { continue }
        if let app = apps.first(where: { $0.on && path.hasPrefix($0.path + "/") }) {
            return app.name
        }
    }
    return nil
}

func executablePath(_ pid: pid_t) -> String? {
    var buffer = [CChar](repeating: 0, count: 4096)
    guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
    return String(cString: buffer)
}

func outputDevices() -> [OutputDevice] {
    objectIDs(systemObject, kAudioHardwarePropertyDevices).compactMap { id in
        var streams = address(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeOutput)
        var size: UInt32 = 0
        AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &size)
        guard size > 0, let deviceUID = uid(of: id), let deviceName = name(of: id) else {
            return nil
        }
        return OutputDevice(id: id, uid: deviceUID, name: deviceName)
    }
}

func defaultOutput() -> AudioObjectID {
    uint32(systemObject, kAudioHardwarePropertyDefaultOutputDevice)
}

func setDefaultOutput(_ device: AudioObjectID) {
    var property = address(kAudioHardwarePropertyDefaultOutputDevice)
    var value = device
    let status = AudioObjectSetPropertyData(
        systemObject, &property, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &value)
    if status != noErr { note("Could not switch the output (error \(status))") }
}

// Device IDs change when a device reconnects, UIDs don't
func deviceID(uid: String) -> AudioObjectID? {
    outputDevices().first { $0.uid == uid }?.id
}

// Public, so the log shows device and app names instead of <private>
func note(_ message: String) {
    Logger(subsystem: "com.fharper.meetingaudio", category: "app").notice(
        "\(message, privacy: .public)")
}

func uid(of device: AudioObjectID) -> String? { string(device, kAudioDevicePropertyDeviceUID) }

func name(of device: AudioObjectID) -> String? { string(device, kAudioObjectPropertyName) }

// CoreAudio plumbing

func address(
    _ selector: AudioObjectPropertySelector,
    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(
        mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}

func objectIDs(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> [AudioObjectID]
{
    var property = address(selector)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(object, &property, 0, nil, &size) == noErr else {
        return []
    }
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(object, &property, 0, nil, &size, &ids) == noErr else {
        return []
    }
    return ids
}

func uint32(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32 {
    var property = address(selector)
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    AudioObjectGetPropertyData(object, &property, 0, nil, &size, &value)
    return value
}

func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
    var property = address(selector)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(object, &property, 0, nil, &size, &value) == noErr, let value
    else { return nil }
    return value.takeRetainedValue() as String
}
