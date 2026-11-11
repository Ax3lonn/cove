import Foundation
import CoreAudio

/// CoreAudio (açık API) ile varsayılan çıkış aygıtının ses düzeyi ve sessiz durumu.
/// Tüm çağrılar hızlıdır; yazma işlemleri yine de arka kuyrukta yapılır.
enum AudioBackend {
    static let systemObject = AudioObjectID(kAudioObjectSystemObject)

    static func address(_ selector: AudioObjectPropertySelector,
                        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    static var defaultOutputAddress: AudioObjectPropertyAddress {
        address(kAudioHardwarePropertyDefaultOutputDevice)
    }

    static func defaultOutputDevice() -> AudioDeviceID? {
        var addr = defaultOutputAddress
        var id = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let st = AudioObjectGetPropertyData(systemObject, &addr, 0, nil, &size, &id)
        guard st == noErr, id != kAudioObjectUnknown else { return nil }
        return id
    }

    static func deviceName(_ dev: AudioDeviceID) -> String {
        var addr = address(kAudioObjectPropertyName)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let st = withUnsafeMutablePointer(to: &name) {
            AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, $0)
        }
        guard st == noErr, let n = name?.takeRetainedValue() else { return "" }
        return n as String
    }

    /// Ses düzeyinin bulunduğu öğeler: önce ana öğe, yoksa 1. ve 2. kanal.
    static func volumeElements(_ dev: AudioDeviceID) -> [AudioObjectPropertyElement] {
        var main = address(kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeOutput)
        if AudioObjectHasProperty(dev, &main) { return [kAudioObjectPropertyElementMain] }
        return [1, 2].filter { ch in
            var a = address(kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeOutput, element: ch)
            return AudioObjectHasProperty(dev, &a)
        }
    }

    static func muteElement(_ dev: AudioDeviceID) -> AudioObjectPropertyElement? {
        for el in [kAudioObjectPropertyElementMain, 1] {
            var a = address(kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput, element: el)
            if AudioObjectHasProperty(dev, &a) { return el }
        }
        return nil
    }

    static func volume(_ dev: AudioDeviceID) -> Double? {
        let els = volumeElements(dev)
        var values: [Float32] = []
        for el in els {
            var a = address(kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeOutput, element: el)
            var v: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &v) == noErr { values.append(v) }
        }
        guard !values.isEmpty else { return nil }
        return Double(values.reduce(0, +) / Float32(values.count))
    }

    static func isMuted(_ dev: AudioDeviceID) -> Bool {
        guard let el = muteElement(dev) else { return false }
        var a = address(kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput, element: el)
        var v: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &v) == noErr else { return false }
        return v != 0
    }

    @discardableResult
    static func setVolume(_ dev: AudioDeviceID, _ value: Double) -> Bool {
        var v = Float32(min(max(value, 0), 1))
        var ok = false
        for el in volumeElements(dev) {
            var a = address(kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeOutput, element: el)
            var settable: DarwinBoolean = false
            guard AudioObjectIsPropertySettable(dev, &a, &settable) == noErr, settable.boolValue else { continue }
            if AudioObjectSetPropertyData(dev, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &v) == noErr { ok = true }
        }
        return ok
    }

    @discardableResult
    static func setMuted(_ dev: AudioDeviceID, _ muted: Bool) -> Bool {
        guard let el = muteElement(dev) else { return false }
        var a = address(kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput, element: el)
        var settable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(dev, &a, &settable) == noErr, settable.boolValue else { return false }
        var v: UInt32 = muted ? 1 : 0
        return AudioObjectSetPropertyData(dev, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v) == noErr
    }

    /// Dinlenecek adresler (ses düzeyi öğeleri + sessiz).
    static func listenAddresses(_ dev: AudioDeviceID) -> [AudioObjectPropertyAddress] {
        var list = volumeElements(dev).map {
            address(kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeOutput, element: $0)
        }
        if let m = muteElement(dev) {
            list.append(address(kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput, element: m))
        }
        return list
    }
}
