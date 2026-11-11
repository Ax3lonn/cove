import SwiftUI
import AppKit
import ServiceManagement
import CoveSystem
import CoveMedia
import CoveCleaner
import CoveExport
import CoveDevices
import CoveNotify

// MARK: - Müzik

struct CPMusicTab: View {
    @ObservedObject var settings: Settings
    @ObservedObject var nowPlaying: NowPlayingService

    var body: some View {
        CPGroup(title: "Gösterim", onReset: {
            settings.reset(\.showMusic); settings.reset(\.showArtwork)
            settings.reset(\.showProgress); settings.reset(\.musicTitleInNotch)
        }) {
            CPToggleRow("Çalan müziği göster", isOn: $settings.showMusic)
            CPToggleRow("Albüm kapağını göster", isOn: $settings.showArtwork)
            CPToggleRow("İlerleme çubuğunu göster", isOn: $settings.showProgress)
            CPToggleRow("Kapalı notch'ta şarkı adı", subtitle: "Müzik çalarken kapağın yanında ad ve sanatçı.",
                        isOn: $settings.musicTitleInNotch)
        }
        CPGroup(title: "Kaynaklar", onReset: {
            settings.reset(\.sourceSpotify); settings.reset(\.sourceMusic); settings.reset(\.sourceYouTube)
        }) {
            CPToggleRow("Spotify", isOn: $settings.sourceSpotify)
            CPToggleRow("Müzik", isOn: $settings.sourceMusic)
            CPToggleRow("YouTube (Chrome)", isOn: $settings.sourceYouTube)
        }
        CPGroup(title: "İzinler") {
            CPStatusRow(title: "Otomasyon izni", ok: !nowPlaying.needsAutomationPermission,
                        okText: "İzin verildi", badText: "İzin gerekli")
            if nowPlaying.needsAutomationPermission {
                CPInfoBox(tint: Palette.warn, symbol: "lock.shield.fill") {
                    Text("Sistem Ayarları › Gizlilik ve Güvenlik › Otomasyon bölümünde Cove'un altında Spotify ve Müzik'i aç.")
                    Button("Otomasyon ayarlarını aç") { CPLinks.open(CPLinks.automation) }
                        .controlSize(.small)
                }
            }
            CPStatusRow(title: "Chrome ayarı", ok: !nowPlaying.needsChromeJavaScriptSetting,
                        okText: "Tamam", badText: "Ayar gerekli")
            if nowPlaying.needsChromeJavaScriptSetting {
                CPInfoBox("Chrome menüsünde Görünüm › Geliştirici › \"Apple Events'ten JavaScript'e izin ver\" seçeneğini aç. Kapalıyken yalnız sekme başlığı görünür, kontroller çalışmaz.",
                          tint: Palette.warn, symbol: "exclamationmark.triangle.fill")
            }
        }
    }
}

// MARK: - Bildirim (bildirimler, takvim, hava)

struct CPNotifyTab: View {
    @ObservedObject var settings: Settings
    @ObservedObject var notifications: NotificationMirror
    @ObservedObject var calendar: CalendarService
    @ObservedObject var weather: WeatherService

    var body: some View {
        CPGroup(title: "Bildirimler",
                description: "Gelen bildirimler notch'ta kısa süre görünür. macOS'un kendi bildirim kutusu da görünmeye devam eder.",
                onReset: { settings.reset(\.notifyEnabled); settings.reset(\.notifySeconds); settings.reset(\.notifyMuted) }) {
            CPToggleRow("Bildirimleri notch'ta göster", isOn: $settings.notifyEnabled)
            CPSliderRow(title: "Görünme süresi", value: $settings.notifySeconds, range: 2...10, step: 1,
                        format: { "\(Int($0)) sn" }, valueWidth: 40)
            if notifications.needsAccessibilityPermission {
                CPInfoBox(tint: .orange, symbol: "exclamationmark.triangle.fill") {
                    Text("Bildirimleri okumak için Erişilebilirlik izni gerekiyor. Sistem Ayarları › Gizlilik ve Güvenlik › Erişilebilirlik'te Cove'u aç.")
                    Button("Erişilebilirlik ayarlarını aç") { notifications.requestAccessibilityPermission() }
                        .controlSize(.small)
                }
            }
            CPRow(title: "Sessize alınan uygulamalar", subtitle: "Uygulama adları, virgülle") {
                TextField("WhatsApp, Mail", text: Binding(
                    get: { settings.notifyMuted.joined(separator: ", ") },
                    set: { settings.notifyMuted = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
                ))
                .textFieldStyle(.roundedBorder).frame(width: 180)
            }
        }
        CPGroup(title: "Takvim", onReset: { settings.reset(\.showCalendar) }) {
            CPToggleRow("Sıradaki etkinliği göster", isOn: $settings.showCalendar)
            CPStatusRow(title: "Takvim erişimi", ok: calendar.accessGranted, okText: "İzin verildi", badText: "İzin gerekli")
            if let e = calendar.nextEvent {
                CPRow(e.title, value: e.isOngoing ? "Şu an" : CPFormat.date(e.start))
            }
        }
        CPGroup(title: "Hava durumu", onReset: {
            settings.reset(\.showWeather); settings.reset(\.city); settings.reset(\.fahrenheit)
        }) {
            CPToggleRow("Hava durumunu göster", isOn: $settings.showWeather)
            CPRow(title: "Şehir") {
                TextField("Şehir", text: $settings.city).textFieldStyle(.roundedBorder).frame(width: 160)
            }
            CPPickerRow(title: "Birim", selection: $settings.fahrenheit, options: [(false, "°C"), (true, "°F")])
            if let w = weather.current {
                CPRow(title: w.city) {
                    Label(settings.fahrenheit ? "\(Int((w.temperatureC * 9 / 5 + 32).rounded()))°F" : "\(Int(w.temperatureC.rounded()))°C",
                          systemImage: w.sfSymbol).foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - Cihazlar

struct CPDevicesTab: View {
    @ObservedObject var settings: Settings
    @ObservedObject var devices: DeviceMonitor

    static let sounds = ["Cove", "Glass", "Pop", "Tink", "Purr", "Hero", "Ping"]

    var body: some View {
        CPGroup(title: "Bağlantı sesi", description: "Bluetooth cihazı bağlanınca ya da ayrılınca kısa bir ses çalar.",
                onReset: { settings.reset(\.deviceSounds); settings.reset(\.deviceSoundName) }) {
            CPToggleRow("Bağlanınca ve ayrılınca ses çal", isOn: $settings.deviceSounds)
            CPRow(title: "Ses") {
                HStack(spacing: 8) {
                    Picker("Ses", selection: $settings.deviceSoundName) {
                        ForEach(Self.sounds, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden().pickerStyle(.menu).fixedSize()
                    Button("Dinle") { preview() }.controlSize(.small)
                }
            }
        }
        CPGroup(title: "Notch göstergeleri", description: "macOS'un kendi göstergesi de görünmeye devam eder.",
                onReset: { settings.reset(\.deviceBanner); settings.reset(\.hudVolume); settings.reset(\.hudBrightness) }) {
            CPToggleRow("Cihaz bağlanınca göster", subtitle: "Cihazın adı ve pil durumu 3 saniye görünür.",
                        isOn: $settings.deviceBanner)
            CPToggleRow("Ses değişince göster", isOn: $settings.hudVolume)
            CPToggleRow("Parlaklık değişince göster", isOn: $settings.hudBrightness)
        }
        CPGroup(title: "Denetim sekmesi", onReset: { settings.reset(\.showControlTab); settings.reset(\.focusShortcutName) }) {
            CPToggleRow("Denetim sekmesini göster",
                        subtitle: "Açık notch'ta Wi‑Fi, Bluetooth, odak, uyanık tut, karanlık mod, parlaklık ve ses.",
                        isOn: $settings.showControlTab)
            CPRow(title: "Odak kestirmesi", subtitle: "Odak karosunun çalıştıracağı kestirmenin adı.") {
                TextField("Kestirme adı", text: $settings.focusShortcutName)
                    .textFieldStyle(.roundedBorder).frame(width: 150)
            }
            CPInfoBox(tint: CPTab.devices.color, symbol: "info.circle.fill") {
                Text("Odak karosu Kestirmeler'deki bir kestirmeyi çalıştırır. Kurmak için:")
                Text("1. Kestirmeler uygulamasında yeni bir kestirme oluştur.\n2. \"Odak'ı aç/kapat\" eylemini ekle; odak modunu ve \"Aç/Kapat\" seçeneğini seç.\n3. Kestirmenin adını yukarıdaki adla aynı yap (ör. \"\(settings.focusShortcutName.isEmpty ? "Cove Odak" : settings.focusShortcutName)\").")
                Button("Kestirmeler'i aç") { CPLinks.open("shortcuts://") }.controlSize(.small)
            }
        }
        CPGroup(title: "Bağlı cihazlar") {
            if devices.devices.isEmpty {
                CPRow("Bağlı cihaz yok", value: "")
            } else {
                ForEach(devices.devices) { d in
                    CPRow(title: d.name.isEmpty ? d.kindLabel : d.name, subtitle: d.kindLabel) {
                        HStack(spacing: 6) {
                            Image(systemName: d.symbol)
                            Text(d.batteryText ?? "Pil bilgisi yok").monospacedDigit()
                            if d.isCharging { Image(systemName: "bolt.fill").foregroundStyle(Palette.ok) }
                        }
                        .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .onAppear { devices.refreshBatteries() }
    }

    /// Seçili sesi çal; yerleşik "Cove" tonu için Pop yeterli bir önizleme.
    private func preview() {
        let name = settings.deviceSoundName == "Cove" ? "Pop" : settings.deviceSoundName
        guard let s = NSSound(named: NSSound.Name(name)) else { return }
        s.stop()
        s.play()
    }
}

// MARK: - Sistem (ve export)

struct CPSystemTab: View {
    @ObservedObject var settings: Settings
    @ObservedObject var system: SystemMonitor
    @ObservedObject var export: ExportMonitorService
    @StateObject private var history = CPHistory()

    var body: some View {
        CPGroup(title: "Gösterim", onReset: {
            settings.reset(\.showCPU); settings.reset(\.showRAM); settings.reset(\.showSwapDisk); settings.reset(\.refreshInterval)
        }) {
            CPToggleRow("CPU'yu göster", isOn: $settings.showCPU)
            CPToggleRow("RAM'i göster", isOn: $settings.showRAM)
            CPToggleRow("Swap ve diski göster", isOn: $settings.showSwapDisk)
            CPPickerRow(title: "Yenileme sıklığı", selection: $settings.refreshInterval,
                        options: [(1.0, "1 sn"), (2.0, "2 sn"), (5.0, "5 sn")])
        }
        CPGroup(title: "Uyarı eşikleri", description: "Gösterge bu doluluğa ulaşınca kırmızıya döner.",
                onReset: { settings.reset(\.ramWarn); settings.reset(\.cpuWarn) }) {
            CPPercentSlider(title: "RAM uyarısı", value: $settings.ramWarn)
            CPPercentSlider(title: "CPU uyarısı", value: $settings.cpuWarn)
        }
        CPGroup(title: "Son 5 dakika", freeform: true) {
            HStack(spacing: 14) {
                legend("CPU", Palette.ok)
                legend("RAM", Palette.export)
                Spacer()
                Text("5 sn'de bir örnek").font(.system(size: 10.5)).foregroundStyle(.secondary)
            }
            CPLineChart(series: [(history.cpu, Palette.ok), (history.ram, Palette.export)],
                        capacity: history.capacity, height: 64)
        }
        .onAppear { history.start(system) }
        .onDisappear { history.stop() }
        CPGroup(title: "En çok bellek kullananlar", onReset: { settings.reset(\.topProcessCount) }) {
            CPRow(title: "Gösterilecek süreç") {
                HStack(spacing: 6) {
                    Text("\(settings.topProcessCount)").monospacedDigit().foregroundStyle(.secondary)
                    Stepper("Gösterilecek süreç", value: $settings.topProcessCount, in: 3...10).labelsHidden()
                }
            }
            if system.topProcesses.isEmpty {
                Text("Henüz veri yok").foregroundStyle(.secondary).padding(.vertical, 8)
            }
            ForEach(Array(system.topProcesses.prefix(settings.topProcessCount))) { p in
                CPRow(p.name.replacingOccurrences(of: ".app", with: ""), value: ByteFormat.gb(p.memoryBytes, digits: 2))
            }
        }
        CPGroup(title: "Export", description: "Media Encoder ve Premiere export'ları.", onReset: {
            settings.reset(\.exportMode); settings.reset(\.exportAutoExpand)
            settings.reset(\.exportSuggestClose); settings.reset(\.exportFinishFlash)
        }) {
            CPToggleRow("Export modu", subtitle: "Media Encoder / Premiere ilerlemesini notch'ta göster.", isOn: $settings.exportMode)
            CPToggleRow("Export başlayınca notch'u aç", isOn: $settings.exportAutoExpand)
            CPToggleRow("Ağır uygulamayı kapatmayı öner", subtitle: "Export sırasında.", isOn: $settings.exportSuggestClose)
            CPToggleRow("Export bitince parlat", isOn: $settings.exportFinishFlash)
            CPRow("Durum", value: exportStatus)
            CPStatusRow(title: "Erişilebilirlik izni", ok: !export.needsAccessibilityPermission,
                        okText: "İzin verildi", badText: "İzin gerekli")
            if export.needsAccessibilityPermission {
                CPInfoBox(tint: CPTab.system.color) {
                    Text("İzin olmadan da Cove export'un başladığını Media Encoder logundan ve yoğun CPU kullanımından anlar, ama yüzde ve kalan süre bilinmez.")
                    HStack {
                        Button("İzin iste") { export.requestAccessibilityPermission() }
                        Button("Erişilebilirlik ayarlarını aç") { export.openAccessibilitySettings() }
                    }
                    .controlSize(.small)
                }
            }
            if let m = export.detectionMethod {
                CPRow("Algılama yöntemi", value: methodLabel(m))
            }
        }
    }

    private var exportStatus: String {
        if let job = export.job {
            let p = job.progress.map { CPFormat.percent($0) } ?? "sürüyor"
            let left = job.remaining.map { " · \($0.trDuration) kaldı" } ?? ""
            return "\(job.fileName ?? job.appName) · \(p)\(left)"
        }
        if let last = export.lastFinished, let at = export.finishedAt {
            return "Son: \(last.fileName ?? last.appName) \(export.lastFinishedSucceeded ? "bitti" : "başarısız") · \(CPFormat.time(at))"
        }
        return "Aktif export yok"
    }

    private func legend(_ t: String, _ c: Color) -> some View {
        HStack(spacing: 4) { Circle().fill(c).frame(width: 7, height: 7); Text(t).font(.system(size: 11)) }
    }

    private func methodLabel(_ m: ExportDetectionMethod) -> String {
        switch m {
        case .accessibility: return "Uygulama penceresi"
        case .encoderLog: return "Media Encoder logu"
        case .cpuActivity: return "CPU etkinliği"
        }
    }
}

// MARK: - Temizlik

struct CPCleanerTab: View {
    let state: AppState
    @ObservedObject var settings: Settings
    @ObservedObject var cleaner: CleanerEngine

    var body: some View {
        CPGroup(title: "Tarama", onReset: { settings.reset(\.cleanerScanHours); settings.reset(\.showCleanerInFooter) }) {
            CPPickerRow(title: "Otomatik tarama", selection: $settings.cleanerScanHours,
                        options: [(0.0, "Kapalı"), (1.0, "1 saat"), (6.0, "6 saat"), (24.0, "Günlük")])
            CPToggleRow("Temizlenebilir alanı alt bilgide göster", isOn: $settings.showCleanerInFooter)
            HStack {
                Button {
                    Task { await cleaner.scan() }
                } label: {
                    if cleaner.isScanning {
                        HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Taranıyor…") }
                    } else {
                        Text("Şimdi tara")
                    }
                }
                .disabled(cleaner.isScanning)
                Button("Temizlik penceresini aç") { state.openCleaner() }
                Spacer()
            }
            .padding(.vertical, 8)
        }
        CPGroup(title: "Durum") {
            CPRow("Güvenle temizlenebilir", value: CleanerEngine.format(cleaner.safeBytes))
            CPRow("Son tarama", value: cleaner.lastScan.map(CPFormat.date) ?? "Henüz yok")
            CPStatusRow(title: "Tam disk erişimi", ok: cleaner.hasFullDiskAccess, okText: "İzin verildi", badText: "İzin gerekli")
            if !cleaner.hasFullDiskAccess {
                CPInfoBox(tint: Palette.warn, symbol: "lock.shield.fill") {
                    Text("Tam disk erişimi yok; bazı klasörler taranamaz.")
                    Button("Tam disk erişimi ayarlarını aç") { CPLinks.open(CPLinks.fullDisk) }.controlSize(.small)
                }
            }
        }
    }
}

// MARK: - Gelişmiş

struct CPAdvancedTab: View {
    @ObservedObject var settings: Settings
    @StateObject private var launchAtLogin = Box(SMAppService.mainApp.status == .enabled)
    @StateObject private var loginError = Box<String?>(nil)
    @StateObject private var confirmReset = Box(false)
    @StateObject private var didReset = Box(false)

    private var version: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "geliştirme"
        let b = info?["CFBundleVersion"] as? String
        return b.map { "\(v) (\($0))" } ?? v
    }

    var body: some View {
        CPGroup(title: "Başlangıç") {
            CPToggleRow("Girişte başlat", isOn: $launchAtLogin.value)
                .onChange(of: launchAtLogin.value) { _, on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        loginError.value = nil
                    } catch {
                        loginError.value = "Ayarlanamadı: \(error.localizedDescription)"
                    }
                }
            if let err = loginError.value {
                Text(err).font(.system(size: 11)).foregroundStyle(.red).padding(.vertical, 6)
            }
        }
        CPGroup(title: "Hata ayıklama", description: "Kayıtlar ~/Library/Logs/Cove klasörüne yazılır.",
                onReset: { settings.reset(\.debugLog) }) {
            CPToggleRow("Hata ayıklama kaydı", isOn: $settings.debugLog)
            CPRow(title: "Kayıt klasörü") {
                Button("Göster") {
                    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Cove")
                    NSWorkspace.shared.open(url)
                }
                .controlSize(.small)
            }
        }
        CPGroup(title: "Sıfırla") {
            CPRow(title: "Tüm ayarları varsayılana döndür") {
                Button("Varsayılanlara dön", role: .destructive) { confirmReset.value = true }
                    .controlSize(.small)
            }
            if didReset.value {
                CPInfoBox("Ayarlar sıfırlandı. Tam uygulanması için Cove'u yeniden başlat.",
                          tint: Palette.warn, symbol: "arrow.clockwise.circle.fill")
            }
        }
        .alert("Tüm ayarlar varsayılana dönsün mü?", isPresented: $confirmReset.value) {
            Button("Varsayılanlara dön", role: .destructive) {
                settings.resetAll()
                didReset.value = true
            }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("Bu işlem geri alınamaz. Değişikliklerin tam uygulanması için Cove'u yeniden başlatman gerekir.")
        }
        CPGroup(title: "Hakkında") {
            CPRow("Sürüm", value: version)
            CPRow(title: "Uygulama") {
                Button("Cove'dan çık") { NSApp.terminate(nil) }.controlSize(.small)
            }
        }
    }
}
