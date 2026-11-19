import AppKit
import Combine
import CoveSystem
import CoveCleaner
import CoveMedia
import CoveExport
import CoveDevices
import CoveControls
import CoveNotify
import CoveExtras

/// Tüm servisleri tek yerde tutar; notch ve menü çubuğu buradan okur.
@MainActor
final class AppState: ObservableObject {
    let settings = Settings()
    let system = SystemMonitor()
    let cleaner = CleanerEngine()
    let nowPlaying = NowPlayingService()
    let calendar = CalendarService()
    let weather = WeatherService()
    let export = ExportMonitorService()
    let devices = DeviceMonitor()
    let controls = SystemControls()
    let notifications = NotificationMirror()
    let clipboard = ClipboardHistory()
    let privacy = PrivacyMonitor()
    let quickNotes = QuickNoteStore()
    let shelf = ShelfStore()
    let screenshots = ScreenshotWatcher()

    var openCleaner: () -> Void = {}
    var openSettings: () -> Void = {}

    private var bag = Set<AnyCancellable>()
    private var cleanerTimer: Timer?
    private var appliedInterval: Double = 0
    private var appliedScanHours: Double = -1

    func start() {
        settings.migrate()
        screenshots.shelf = shelf
        applySettings()
        nowPlaying.start()
        calendar.start()
        weather.start()
        export.start()
        devices.start()
        controls.start()
        notifications.start()
        clipboard.start()
        privacy.start()
        quickNotes.loadToday()
        shelf.start()
        Task { await cleaner.scan() }
        settings.objectWillChange
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.applySettings() }
            .store(in: &bag)
    }

    func applySettings() {
        devices.playSounds = settings.deviceSounds
        var sources = Set<String>()
        if settings.sourceSpotify { sources.insert("Spotify") }
        if settings.sourceMusic { sources.insert("Music") }
        if settings.sourceYouTube { sources.insert("YouTube") }
        nowPlaying.enabledSources = sources
        nowPlaying.enabled = settings.showMusic
        weather.enabled = settings.showWeather
        calendar.enabled = settings.showCalendar
        notifications.enabled = settings.notifyEnabled
        clipboard.enabled = settings.clipboardEnabled
        screenshots.enabled = settings.shelfEnabled && settings.screenshotsToShelf
        notifications.mutedApps = Set(settings.notifyMuted)
        devices.soundName = settings.deviceSoundName
        if weather.city != settings.city {
            weather.city = settings.city
            weather.start()
        }
        // Sistem yenileme aralığı
        if settings.refreshInterval != appliedInterval {
            appliedInterval = settings.refreshInterval
            system.start(interval: max(1, settings.refreshInterval))
        }
        // Otomatik temizlik taraması
        if settings.cleanerScanHours != appliedScanHours {
            appliedScanHours = settings.cleanerScanHours
            cleanerTimer?.invalidate(); cleanerTimer = nil
            if settings.cleanerScanHours > 0 {
                cleanerTimer = Timer.scheduledTimer(withTimeInterval: settings.cleanerScanHours * 3600, repeats: true) { [weak self] _ in
                    Task { @MainActor in await self?.cleaner.scan() }
                }
            }
        }
    }

    /// Export sırasında kapatılması önerilecek en ağır Adobe dışı uygulama.
    func heaviestNonAdobeApp() -> (name: String, bytes: UInt64, app: NSRunningApplication)? {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        for p in system.topProcesses {
            let lower = p.name.lowercased()
            if lower.contains("adobe") || lower.contains("premiere") || lower.contains("media encoder")
                || lower.contains("cove") || lower.contains("finder") || lower.contains("kernel") { continue }
            let base = p.name.replacingOccurrences(of: ".app", with: "")
            if let app = running.first(where: { $0.localizedName == base || $0.bundleURL?.lastPathComponent == p.name }) {
                return (base, p.memoryBytes, app)
            }
        }
        return nil
    }
}
