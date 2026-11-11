import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @ObservedObject var settings: Settings
    @StateObject private var launchAtLogin = Box(SMAppService.mainApp.status == .enabled)
    @StateObject private var loginError = Box<String?>(nil)

    var body: some View {
        Form {
            Section("Notch'ta göster") {
                Toggle("CPU", isOn: $settings.showCPU)
                Toggle("RAM", isOn: $settings.showRAM)
                Toggle("Çalan müzik", isOn: $settings.showMusic)
                Toggle("Export modu (Media Encoder / Premiere)", isOn: $settings.exportMode)
            }
            Section("Uyarı eşikleri") {
                LabeledContent("RAM uyarısı: %\(Int(settings.ramWarn * 100))") {
                    Slider(value: $settings.ramWarn, in: 0.6...0.95, step: 0.05)
                }
            }
            Section("Genel") {
                TextField("Hava durumu şehri", text: $settings.city)
                Toggle("Girişte başlat", isOn: $launchAtLogin.value)
                    .onChange(of: launchAtLogin.value) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            loginError.value = nil
                        } catch {
                            loginError.value = "Ayarlanamadı: \(error.localizedDescription)"
                        }
                    }
                if let err = loginError.value { Text(err).font(.caption).foregroundStyle(.red) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 560)
    }
}
