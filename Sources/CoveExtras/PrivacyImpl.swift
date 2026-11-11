import Foundation
import AppKit
import CoreAudio
import CoreMediaIO

private let knownApps: [String] = [
    "zoom.us", "FaceTime", "Photo Booth", "QuickTime Player", "Google Chrome", "Safari",
    "Discord", "Microsoft Teams", "Teams", "OBS", "OBS Studio", "Adobe Premiere Pro", "Premiere",
]

extension PrivacyMonitor {
    func startMonitoring() {
        guard !started else { return }
        started = true
        // Cihaz listesi değişince yeniden kur
        var cmioList = Self.cmioAddr(kCMIOHardwarePropertyDevices)
        _ = CMIOObjectAddPropertyListenerBlock(CMIOObjectID(kCMIOObjectSystemObject), &cmioList, DispatchQueue.main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.rebuildCamera(); self?.refresh() }
        }
        var audioList = Self.audioAddr(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal)
        _ = AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &audioList, DispatchQueue.main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.rebuildAudio(); self?.refresh() }
        }
        rebuildCamera()
        rebuildAudio()
        refresh()
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        fallbackTimer = t
    }

    func refresh() {
        let cam = cmioDevices.contains { Self.cmioRunning($0) }
        let mic = audioDevices.contains { Self.audioRunning($0) }
        var apps: [String] = []
        if cam || mic, let name = NSWorkspace.shared.frontmostApplication?.localizedName,
           knownApps.contains(where: { name.localizedCaseInsensitiveContains($0) }) {
            apps = [name]
        }
        publish(camera: cam, mic: mic, apps: apps)
    }

    // MARK: Kamera (CoreMediaIO)

    private static func cmioAddr(_ sel: Int) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(sel),
                                  mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                  mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    }

    private func rebuildCamera() {
        var addr = Self.cmioAddr(kCMIOHardwarePropertyDevices)
        var size: UInt32 = 0
        let sys = CMIOObjectID(kCMIOObjectSystemObject)
        guard CMIOObjectGetPropertyDataSize(sys, &addr, 0, nil, &size) == 0, size > 0 else { cmioDevices = []; return }
        var ids = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(sys, &addr, 0, nil, size, &used, &ids) == 0 else { cmioDevices = []; return }
        let fresh = ids.filter { !cmioDevices.contains($0) }
        for id in fresh {
            var a = Self.cmioAddr(kCMIODevicePropertyDeviceIsRunningSomewhere)
            _ = CMIOObjectAddPropertyListenerBlock(id, &a, DispatchQueue.main) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        cmioDevices = ids
    }

    private static func cmioRunning(_ id: CMIOObjectID) -> Bool {
        var addr = cmioAddr(kCMIODevicePropertyDeviceIsRunningSomewhere)
        var value: UInt32 = 0
        var used: UInt32 = 0
        let st = CMIOObjectGetPropertyData(id, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &value)
        return st == 0 && value != 0
    }

    // MARK: Mikrofon (CoreAudio)

    private static func audioAddr(_ sel: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private func rebuildAudio() {
        var addr = Self.audioAddr(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal)
        let sys = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(sys, &addr, 0, nil, &size) == noErr, size > 0 else { audioDevices = []; return }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(sys, &addr, 0, nil, &size, &ids) == noErr else { audioDevices = []; return }
        let inputs = ids.filter(Self.hasInput)
        for id in inputs where !audioDevices.contains(id) {
            var a = Self.audioAddr(kAudioDevicePropertyDeviceIsRunningSomewhere, kAudioObjectPropertyScopeGlobal)
            _ = AudioObjectAddPropertyListenerBlock(id, &a, DispatchQueue.main) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        audioDevices = inputs
    }

    private static func hasInput(_ id: AudioObjectID) -> Bool {
        var addr = audioAddr(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == noErr && size > 0
    }

    private static func audioRunning(_ id: AudioObjectID) -> Bool {
        var addr = audioAddr(kAudioDevicePropertyDeviceIsRunningSomewhere, kAudioObjectPropertyScopeGlobal)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value) == noErr && value != 0
    }
}
