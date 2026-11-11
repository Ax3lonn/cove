import Foundation
import CoreWLAN

/// Arka planda komut çalıştırır (ana iş parçacığını bloklamaz).
enum ProcessRunner {
    struct Result: Sendable { var status: Int32; var stdout: String; var stderr: String }

    static func run(_ path: String, _ args: [String]) async -> Result {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: path)
                p.arguments = args
                let out = Pipe(), err = Pipe()
                p.standardOutput = out
                p.standardError = err
                p.standardInput = FileHandle.nullDevice
                do { try p.run() } catch {
                    cont.resume(returning: Result(status: -1, stdout: "", stderr: error.localizedDescription))
                    return
                }
                let o = out.fileHandleForReading.readDataToEndOfFile()
                let e = err.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                cont.resume(returning: Result(status: p.terminationStatus,
                                              stdout: String(decoding: o, as: UTF8.self),
                                              stderr: String(decoding: e, as: UTF8.self)))
            }
        }
    }
}

/// CoreWLAN olaylarını (güç, SSID) bir kapanışa iletir. Olaylar arka iş parçacığında gelir.
final class WiFiEventRelay: NSObject, CWEventDelegate, @unchecked Sendable {
    var onChange: (@Sendable () -> Void)?

    func powerStateDidChangeForWiFiInterface(withName interfaceName: String) { onChange?() }
    func ssidDidChangeForWiFiInterface(withName interfaceName: String) { onChange?() }
    func linkDidChangeForWiFiInterface(withName interfaceName: String) { onChange?() }
}

struct WiFiSnapshot: Sendable { var on: Bool; var name: String? }

enum WiFiBackend {
    static func snapshot() -> WiFiSnapshot {
        guard let iface = CWWiFiClient.shared().interface() else { return WiFiSnapshot(on: false, name: nil) }
        let on = iface.powerOn()
        guard on else { return WiFiSnapshot(on: false, name: nil) }
        if let ssid = iface.ssid(), !ssid.isEmpty { return WiFiSnapshot(on: true, name: ssid) }
        // Konum izni yoksa SSID gizlenir; bağlantı varsa yalnız "Bağlı" göster (konum izni İSTENMEZ).
        let connected = iface.wlanChannel() != nil || iface.rssiValue() != 0 || iface.transmitRate() > 0
        return WiFiSnapshot(on: true, name: connected ? "Bağlı" : nil)
    }

    static func setPower(_ on: Bool) -> String? {
        guard let iface = CWWiFiClient.shared().interface() else { return "Wi‑Fi arabirimi bulunamadı." }
        do { try iface.setPower(on); return nil }
        catch { return "Wi‑Fi \(on ? "açılamadı" : "kapatılamadı"): \(error.localizedDescription)" }
    }
}
