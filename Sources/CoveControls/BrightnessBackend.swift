import Foundation
import CoreGraphics

/// Yerleşik ekran parlaklığı. Açık API yok; özel DisplayServices çerçevesi çalışma
/// anında dlopen/dlsym ile yüklenir. Yalnız kullanıcının kendi ekranının parlaklığını
/// okur/yazar. Semboller bulunamazsa `isAvailable` false olur.
final class BrightnessBackend: @unchecked Sendable {
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private let getFn: GetFn?
    private let setFn: SetFn?
    let loadError: String?

    init() {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        guard let handle = dlopen(path, RTLD_LAZY) else {
            getFn = nil; setFn = nil
            loadError = "Parlaklık okunamıyor: DisplayServices çerçevesi yüklenemedi."
            return
        }
        let g = dlsym(handle, "DisplayServicesGetBrightness")
        let s = dlsym(handle, "DisplayServicesSetBrightness")
        getFn = g.map { unsafeBitCast($0, to: GetFn.self) }
        setFn = s.map { unsafeBitCast($0, to: SetFn.self) }
        loadError = (g == nil || s == nil)
            ? "Parlaklık okunamıyor: bu macOS sürümünde DisplayServices işlevleri bulunamadı."
            : nil
    }

    var isAvailable: Bool { getFn != nil && setFn != nil }

    /// Yerleşik ekranın kimliği (dış monitör ana ekran olsa bile).
    static func builtinDisplay() -> CGDirectDisplayID? {
        let main = CGMainDisplayID()
        if CGDisplayIsBuiltin(main) != 0 { return main }
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return nil }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    func read() -> Double? {
        guard let getFn, let id = Self.builtinDisplay() else { return nil }
        var v: Float = 0
        guard getFn(id, &v) == 0 else { return nil }
        return Double(min(max(v, 0), 1))
    }

    @discardableResult
    func write(_ value: Double) -> Bool {
        guard let setFn, let id = Self.builtinDisplay() else { return false }
        return setFn(id, Float(min(max(value, 0), 1))) == 0
    }
}
