import Foundation
import AppKit
import Combine

/// NSAppleScript iş parçacığı güvenli değil: tüm çalıştırmalar tek seri kuyrukta.
final class ScriptRunner: @unchecked Sendable {
    static let shared = ScriptRunner()
    struct Failure: Error { let code: Int; let message: String }
    private let queue = DispatchQueue(label: "cove.media.applescript", qos: .utility)
    private var cache: [String: NSAppleScript] = [:]   // yalnız kuyruktan erişilir

    private func exec(_ source: String) -> Result<NSAppleEventDescriptor, Failure> {
        if cache.count > 64 { cache.removeAll() }
        let script: NSAppleScript
        if let c = cache[source] { script = c } else {
            guard let s = NSAppleScript(source: source) else { return .failure(Failure(code: -1, message: "compile")) }
            cache[source] = s; script = s
        }
        var err: NSDictionary?
        let d = script.executeAndReturnError(&err)
        if let err {
            let code = (err[NSAppleScript.errorNumber] as? Int) ?? -1
            let msg = (err[NSAppleScript.errorMessage] as? String) ?? ""   // yalnız çağırana döner, günlüğe yazılmaz
            CoveLog.write("applescript hata \(code): \(CoveLog.generic(code))", error: true)
            return .failure(Failure(code: code, message: msg))
        }
        return .success(d)
    }

    func string(_ source: String) async -> Result<String, Failure> {
        await withCheckedContinuation { cont in
            queue.async { cont.resume(returning: self.exec(source).map { $0.stringValue ?? "" }) }
        }
    }

    func data(_ source: String) async -> Result<Data, Failure> {
        await withCheckedContinuation { cont in
            queue.async { cont.resume(returning: self.exec(source).map { $0.data }) }
        }
    }
}

private struct PlayerApp {
    let bundleID: String
    let name: String
    static let spotify = PlayerApp(bundleID: "com.spotify.client", name: "Spotify")
    static let music = PlayerApp(bundleID: "com.apple.Music", name: "Music")
    static let chrome = PlayerApp(bundleID: "com.google.Chrome", name: "YouTube")
    static let all = [spotify, music]
}

private struct Snapshot {
    var app: PlayerApp
    var title: String, artist: String, album: String
    var duration: TimeInterval?, position: TimeInterval?
    var isPlaying: Bool
    var artworkKey: String      // Spotify/YouTube: artwork url; Music: başlık|sanatçı|albüm
    var chromeTarget: ChromeTarget? = nil
}

private struct ChromeTarget { let window: Int; let tab: Int }

@MainActor
public final class NowPlayingService: ObservableObject {
    @Published public private(set) var track: NowPlayingTrack?
    /// Spotify/Music için Otomasyon izni reddedildiyse (-1743) true olur.
    @Published public private(set) var needsAutomationPermission: Bool = false
    /// Chrome'da "Apple Events'ten JavaScript'e izin ver" kapalıysa true olur (yalnız sekme başlığı gösterilir, kontroller devre dışı).
    @Published public private(set) var needsChromeJavaScriptSetting: Bool = false
    /// Parça (başlık/sanatçı/uygulama) her değiştiğinde güncellenir; animasyon için.
    @Published public private(set) var lastTrackChange: Date = .distantPast

    private var started = false
    private var pollTask: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private var lastApp: PlayerApp?
    private var artworkKey = ""
    private var artwork: NSImage?
    private var artworkTask: Task<Void, Never>?
    private var imageCache: [String: NSImage] = [:]
    private var wake: CheckedContinuationBox?
    private var chromeTarget: ChromeTarget?
    private var lastPlayed: [String: Date] = [:]
    private var cachedChrome: Snapshot?
    private var lastChromeQuery: Date = .distantPast
    private var forceChrome = false

    /// Açık kaynaklar: "Spotify", "Music", "YouTube". Kapalı kaynağa hiç AppleScript gönderilmez.
    public var enabledSources: Set<String> = ["Spotify", "Music", "YouTube"] {
        didSet { if enabledSources != oldValue { sourcesChanged() } }
    }
    /// Müzik özelliği tamamen açık/kapalı (showMusic). Kapalıyken yoklama durur.
    public var enabled: Bool = true {
        didSet { if enabled != oldValue { sourcesChanged() } }
    }
    private var isActive: Bool { enabled && !enabledSources.isEmpty }

    public init() {}

    private func sourcesChanged() {
        if !enabledSources.contains("YouTube") { chromeTarget = nil; cachedChrome = nil; needsChromeJavaScriptSetting = false }
        if !isActive { setTrack(nil, key: ""); needsAutomationPermission = false }
        forceChrome = true
        wake?.resume(); wake = nil
    }

    public func start() {
        guard !started else { return }
        started = true
        let dnc = DistributedNotificationCenter.default()
        for name in ["com.spotify.client.PlaybackStateChanged", "com.apple.Music.playerInfo"] {
            let o = dnc.addObserver(forName: NSNotification.Name(name), object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.isActive else { return }
                    self.pollNow()
                }
            }
            observers.append(o)
        }
        pollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                guard self.isActive else {
                    // Kapalı: iş yok; yalnız ayar değişince (wake) uyanır.
                    self.cachedChrome = nil
                    await self.sleepOrWake(86_400)
                    continue
                }
                await self.refresh()
                var interval: Double = (self.track?.isPlaying == true) ? 1 : 3
                if self.track?.isPlaying == true, self.track?.appName == PlayerApp.chrome.name { interval = 2 }
                await self.sleepOrWake(interval)
            }
        }
    }

    // MARK: Kontroller

    public func playPause() { control("playpause") }
    public func next() { control("next track") }
    public func previous() { control("previous track") }

    public func seek(to seconds: TimeInterval) {
        if track?.appName == PlayerApp.chrome.name {
            chromeControl("var v=document.querySelector('video.html5-main-video')||document.querySelector('video');if(v){v.currentTime=\(max(0, seconds));}")
            return
        }
        guard let app = targetApp() else { return }
        let s = "tell application id \"\(app.bundleID)\" to set player position to \(max(0, seconds))"
        Task { @MainActor in
            _ = await ScriptRunner.shared.string(s)
            try? await Task.sleep(nanoseconds: 200_000_000)
            pollNow()
        }
    }

    private func targetApp() -> PlayerApp? {
        let running = runningApps()
        if let n = track?.appName, let a = running.first(where: { $0.name == n }) { return a }
        return running.first
    }

    private func control(_ command: String) {
        if track?.appName == PlayerApp.chrome.name {
            switch command {
            case "playpause": chromeControl(Self.jsPlayPause)
            case "next track": chromeControl(Self.jsNext)
            default: chromeControl(Self.jsPrevious)
            }
            return
        }
        guard let app = targetApp() else { return }
        let s = "tell application id \"\(app.bundleID)\" to \(command)"
        Task { @MainActor in
            let r = await ScriptRunner.shared.string(s)
            if case .failure(let f) = r, f.code == -1743 { needsAutomationPermission = true }
            try? await Task.sleep(nanoseconds: 250_000_000)
            pollNow()
        }
    }

    // MARK: Yoklama

    private func pollNow() {
        wake?.resume(); wake = nil
    }

    private func sleepOrWake(_ seconds: Double) async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            let box = CheckedContinuationBox(c)
            wake = box
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
                box.resume()
                if let self, self.wake === box { self.wake = nil }
            }
        }
    }

    private func runningApps(includeChrome: Bool = false) -> [PlayerApp] {
        guard isActive else { return [] }
        let ids = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier })
        return (includeChrome ? PlayerApp.all + [PlayerApp.chrome] : PlayerApp.all)
            .filter { enabledSources.contains($0.name) && ids.contains($0.bundleID) }
    }

    private static let sep = "\u{1F}"

    private static func querySource(for app: PlayerApp) -> String {
        let artworkLine = app.bundleID == PlayerApp.spotify.bundleID
            ? "try\nset u to artwork url of curTrack\nend try"
            : "try\nset u to (album of curTrack)\nend try"
        return """
        if application id "\(app.bundleID)" is running then
          set sp to (character id 31)
          tell application id "\(app.bundleID)"
            set pState to player state as text
            if pState is not "playing" and pState is not "paused" then return "stopped"
            set curTrack to current track
            set u to ""
            set d to 0
            set p to 0
            set ar to ""
            try
              set d to duration of curTrack
            end try
            try
              set p to player position
            end try
            try
              set ar to artist of curTrack
            end try
            \(artworkLine)
            return pState & sp & (name of curTrack) & sp & ar & sp & (d as text) & sp & (p as text) & sp & u
          end tell
        end if
        return "notrunning"
        """
    }

    private func query(_ app: PlayerApp) async -> Snapshot? {
        let r = await ScriptRunner.shared.string(Self.querySource(for: app))
        switch r {
        case .failure(let f):
            if f.code == -1743 { needsAutomationPermission = true }
            return nil
        case .success(let out):
            CoveLog.write("\(app.name) yanıt alındı")
            if needsAutomationPermission { needsAutomationPermission = false }
            let p = out.components(separatedBy: Self.sep)
            guard p.count >= 6 else { return nil }
            func num(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".")) }
            let isSpotify = app.bundleID == PlayerApp.spotify.bundleID
            var dur = num(p[3]); if isSpotify, let d = dur { dur = d / 1000 }
            if let d = dur, d <= 0 { dur = nil }
            let key = isSpotify ? p[5] : "\(p[1])|\(p[2])|\(p[5])"
            return Snapshot(app: app, title: p[1], artist: p[2], album: isSpotify ? "" : p[5],
                            duration: dur, position: num(p[4]), isPlaying: p[0] == "playing", artworkKey: key)
        }
    }

    private func refresh() async {
        let apps = runningApps(includeChrome: true)
        CoveLog.write("çalışan oynatıcılar: \(apps.map(\.name))")
        guard !apps.isEmpty else { chromeTarget = nil; cachedChrome = nil; setTrack(nil, key: ""); return }
        var snaps: [Snapshot] = []
        for a in apps {
            if a.bundleID == PlayerApp.chrome.bundleID {
                // Seyrek yoklama: oynatılıyorsa 2 sn, değilse en çok 10 sn'de bir.
                let gap: TimeInterval = (cachedChrome?.isPlaying == true) ? 1.9 : 10
                if forceChrome || Date().timeIntervalSince(lastChromeQuery) >= gap {
                    forceChrome = false
                    lastChromeQuery = Date()
                    cachedChrome = await queryChrome()
                }
                if let s = cachedChrome { snaps.append(s) }
            } else if let s = await query(a) { snaps.append(s) }
        }
        let now = Date()
        for s in snaps where s.isPlaying { lastPlayed[s.app.bundleID] = now }
        // Çalan her zaman duraklatılanı yener; çalanlar arasında sıra (Spotify, Music, YouTube);
        // duraklatılmışlar arasında en son çalmış olan.
        func rank(_ s: Snapshot) -> Date {
            lastPlayed[s.app.bundleID] ?? (s.app.bundleID == lastApp?.bundleID ? Date(timeIntervalSince1970: 1) : .distantPast)
        }
        let chosen = snaps.first(where: { $0.isPlaying })
            ?? snaps.max(by: { rank($0) < rank($1) })
        guard let s = chosen else { chromeTarget = nil; setTrack(nil, key: ""); return }
        lastApp = s.app
        chromeTarget = s.chromeTarget
        apply(s)
    }

    // MARK: Chrome / YouTube

    private static let jsFind = "var v=document.querySelector('video.html5-main-video')||document.querySelector('#movie_player video')||document.querySelector('video');"
    private static let jsPlayPause = jsFind + "if(v){if(v.paused){v.play();}else{v.pause();}}"
    private static let jsNext = "var b=document.querySelector('.ytp-next-button')||document.querySelector('ytmusic-player-bar .next-button');if(b){b.click();}"
    private static let jsPrevious = jsFind + "if(location.hostname==='music.youtube.com'){var p=document.querySelector('ytmusic-player-bar .previous-button');if(p&&!(v&&v.currentTime>3)){p.click();}else if(v){v.currentTime=0;}}else if(v&&v.currentTime>3){v.currentTime=0;}else{history.back();}"

    /// Tek ve ucuz durum okuma: her zaman JSON string döner.
    private static let jsState = "(function(){try{" + jsFind + """
    var ms=navigator.mediaSession&&navigator.mediaSession.metadata;var t=(ms&&ms.title)||'';var a=(ms&&ms.artist)||'';var art='';var best=-1;
    if(ms&&ms.artwork){for(var i=0;i<ms.artwork.length;i++){var x=ms.artwork[i];var m=/(\\d+)x(\\d+)/.exec(x.sizes||'');var z=m?parseInt(m[1])*parseInt(m[2]):0;if(z>=best){best=z;art=x.src;}}}
    if(!t){t=document.title.replace(/^\\(\\d+\\)\\s*/,'').replace(/\\s+-\\s+(YouTube Music|YouTube)$/,'');}
    if(!a){var c=document.querySelector('ytd-video-owner-renderer #channel-name a, #owner #channel-name a, ytd-channel-name a, ytmusic-player-bar .byline');a=c?c.textContent.trim():'';}
    if(!art){var id=new URLSearchParams(location.search).get('v');if(id){art='https://i.ytimg.com/vi/'+id+'/hqdefault.jpg';}}
    return JSON.stringify({title:t,artist:a,artwork:art,paused:v?v.paused:null,time:v?v.currentTime:null,duration:v?v.duration:null});
    }catch(e){return JSON.stringify({error:String(e)});}})()
    """.replacingOccurrences(of: "\n", with: " ")

    private static func asLiteral(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func isJavaScriptDisabled(_ msg: String) -> Bool {
        let m = msg.lowercased()
        return m.contains("javascript") && (m.contains("apple events") || m.contains("applescript") || m.contains("turned off"))
    }

    /// 1. aşama: yalnız YouTube sekmelerinin URL/başlıkları (JS çalıştırmaz).
    private static let chromeTabsSource: String = #"""
    if application id "com.google.Chrome" is not running then return "notrunning"
    set sp to character id 31
    set rs to character id 30
    set out to ""
    tell application id "com.google.Chrome"
      repeat with wi from 1 to (count of windows)
        set w to window wi
        set wid to id of w
        set urls to URL of every tab of w
        set tids to id of every tab of w
        set ttls to title of every tab of w
        set actIdx to active tab index of w
        repeat with i from 1 to (count of urls)
          set u to item i of urls
          if (u contains "youtube.com/watch") or (u contains "youtube.com/shorts") or (u contains "music.youtube.com") then
            set out to out & (wid as text) & sp & ((item i of tids) as text) & sp & ((i = actIdx) as text) & sp & ((wi = 1) as text) & sp & u & sp & (item i of ttls) & rs
          end if
        end repeat
      end repeat
    end tell
    if out is "" then return "none"
    return out
    """#

    /// 2. aşama: yalnız seçilen (pencere, sekme) çiftlerinde JS çalıştırır; çalan bulununca durur.
    private static func chromeJSSource(pairs: [(Int, Int)]) -> String {
        let list = pairs.map { "{\($0.0), \($0.1)}" }.joined(separator: ", ")
        return """
        set sp to character id 31
        set rs to character id 30
        set js to "\(asLiteral(jsState))"
        set out to ""
        set pairsList to {\(list)}
        tell application id "com.google.Chrome"
          repeat with pr in pairsList
            set wid to item 1 of pr
            set tid to item 2 of pr
            set tabState to "ok"
            set pl to ""
            try
              set w to first window whose id is wid
              set t to first tab of w whose id is tid
              set pl to (execute t javascript js) as text
            on error em number en
              set tabState to "err" & (en as text)
              set pl to em
            end try
            set out to out & (wid as text) & sp & (tid as text) & sp & tabState & sp & pl & rs
            if tabState is not "ok" then exit repeat
            if pl contains "\\"paused\\":false" then exit repeat
          end repeat
        end tell
        return out
        """
    }

    private struct ChromeTab {
        var window: Int, tab: Int
        var active: Bool, front: Bool
        var title: String, status: String, payload: String
    }

    private func queryChrome() async -> Snapshot? {
        let out: String
        switch await ScriptRunner.shared.string(Self.chromeTabsSource) {
        case .failure(let f):
            if f.code == -1743 { needsAutomationPermission = true }
            return nil
        case .success(let o): out = o
        }
        if needsAutomationPermission { needsAutomationPermission = false }
        guard out != "notrunning", out != "none" else { return nil }

        var tabs: [ChromeTab] = []
        for rec in out.components(separatedBy: "\u{1E}") where !rec.isEmpty {
            let f = rec.components(separatedBy: Self.sep)
            guard f.count >= 6, let w = Int(f[0]), let t = Int(f[1]) else { continue }
            tabs.append(ChromeTab(window: w, tab: t, active: f[2] == "true", front: f[3] == "true",
                                  title: f[5], status: "skip", payload: ""))
        }
        guard !tabs.isEmpty else { return nil }

        // Önce ön plandaki/etkin sekmeler; en çok 8 sekmede JS.
        let order = tabs.indices.sorted { a, b in
            func score(_ t: ChromeTab) -> Int { (t.front ? 2 : 0) + (t.active ? 1 : 0) }
            return score(tabs[a]) > score(tabs[b])
        }.prefix(8)
        let pairs = order.map { (tabs[$0].window, tabs[$0].tab) }
        if case .success(let js) = await ScriptRunner.shared.string(Self.chromeJSSource(pairs: pairs)) {
            for rec in js.components(separatedBy: "\u{1E}") where !rec.isEmpty {
                let f = rec.components(separatedBy: Self.sep)
                guard f.count >= 4, let w = Int(f[0]), let t = Int(f[1]),
                      let idx = tabs.firstIndex(where: { $0.window == w && $0.tab == t }) else { continue }
                tabs[idx].status = f[2]
                tabs[idx].payload = f[3...].joined(separator: Self.sep)
            }
        }

        struct Info { var title: String, artist: String, artwork: String; var paused: Bool?; var time: Double?; var duration: Double? }
        func parse(_ t: ChromeTab) -> Info? {
            guard t.status == "ok", let d = t.payload.data(using: .utf8),
                  let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], o["error"] == nil else { return nil }
            return Info(title: (o["title"] as? String) ?? "", artist: (o["artist"] as? String) ?? "",
                        artwork: (o["artwork"] as? String) ?? "", paused: o["paused"] as? Bool,
                        time: (o["time"] as? NSNumber)?.doubleValue, duration: (o["duration"] as? NSNumber)?.doubleValue)
        }
        func clean(_ title: String) -> String {
            var t = title
            for suffix in [" - YouTube Music", " - YouTube"] where t.hasSuffix(suffix) { t = String(t.dropLast(suffix.count)); break }
            if t.hasPrefix("("), let close = t.firstIndex(of: ")"), t[t.index(after: t.startIndex)..<close].allSatisfy(\.isNumber) {
                t = String(t[t.index(after: close)...]).trimmingCharacters(in: .whitespaces)
            }
            return t
        }

        let parsed = tabs.compactMap { t in parse(t).map { (t, $0) } }
        if !parsed.isEmpty {
            if needsChromeJavaScriptSetting { needsChromeJavaScriptSetting = false }
            let pick = parsed.first(where: { $0.1.paused == false })
                ?? parsed.first(where: { $0.0.front && $0.0.active })
                ?? parsed[0]
            let (t, i) = pick
            let title = i.title.isEmpty ? clean(t.title) : i.title
            var dur = i.duration; if let d = dur, !(d > 0 && d.isFinite) { dur = nil }
            let key = i.artwork.isEmpty ? "yt|\(title)|\(i.artist)" : i.artwork
            return Snapshot(app: .chrome, title: title, artist: i.artist, album: "", duration: dur,
                            position: (i.time?.isFinite == true) ? i.time : nil,
                            isPlaying: i.paused == false, artworkKey: key,
                            chromeTarget: ChromeTarget(window: t.window, tab: t.tab))
        }

        // JS okunamadı
        if tabs.contains(where: { $0.status == "err-1743" }) { needsAutomationPermission = true; return nil }
        guard tabs.contains(where: { $0.status.hasPrefix("err") && Self.isJavaScriptDisabled($0.payload) }) else { return nil }
        needsChromeJavaScriptSetting = true
        let t = tabs.first(where: { $0.front && $0.active }) ?? tabs[0]
        let title = clean(t.title)
        return Snapshot(app: .chrome, title: title, artist: "", album: "", duration: nil, position: nil,
                        isPlaying: true, artworkKey: "yt|\(title)|", chromeTarget: nil)
    }

    private func chromeControl(_ js: String) {
        guard let t = chromeTarget, !needsChromeJavaScriptSetting else { return }
        let src = """
        tell application id "com.google.Chrome"
          set w to first window whose id is \(t.window)
          set t to first tab of w whose id is \(t.tab)
          execute t javascript "\(Self.asLiteral(js))"
        end tell
        """
        Task { @MainActor in
            let r = await ScriptRunner.shared.string(src)
            if case .failure(let f) = r {
                if f.code == -1743 { needsAutomationPermission = true }
                else if Self.isJavaScriptDisabled(f.message) { needsChromeJavaScriptSetting = true }
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
            pollNow()
        }
    }

    private func apply(_ s: Snapshot) {
        if s.artworkKey != artworkKey {
            artworkKey = s.artworkKey
            artworkTask?.cancel()
            artwork = imageCache[s.artworkKey]
            if artwork == nil { loadArtwork(for: s) }
        }
        setTrack(NowPlayingTrack(title: s.title, artist: s.artist, appName: s.app.name, artwork: artwork,
                                 duration: s.duration, position: s.position, isPlaying: s.isPlaying), key: s.artworkKey)
    }

    private func setTrack(_ new: NowPlayingTrack?, key: String) {
        if let new, let old = track, old.title == new.title, old.artist == new.artist, old.appName == new.appName {
            // aynı parça
        } else if new?.title != track?.title || new?.artist != track?.artist || new?.appName != track?.appName {
            lastTrackChange = Date()
        }
        if new == nil { artworkKey = ""; artwork = nil }
        if new != track { track = new }
    }

    /// Yalnız https ve bilinen kapak sunucuları.
    static func isTrustedArtworkURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.port == nil || url.port == 443,
              let host = url.host?.lowercased() else { return false }
        let exact: Set<String> = ["i.ytimg.com", "ytimg.com", "scdn.co", "spotifycdn.com", "mzstatic.com", "yt3.ggpht.com", "lh3.googleusercontent.com"]
        if exact.contains(host) { return true }
        for suffix in [".ytimg.com", ".scdn.co", ".spotifycdn.com", ".mzstatic.com"] where host.hasSuffix(suffix) { return true }
        return false
    }

    private func loadArtwork(for s: Snapshot) {
        let key = s.artworkKey
        let isSpotify = s.app.bundleID == PlayerApp.spotify.bundleID || s.app.bundleID == PlayerApp.chrome.bundleID   // URL tabanlı
        artworkTask = Task { @MainActor [weak self] in
            var image: NSImage?
            if isSpotify {
                if let url = URL(string: key), Self.isTrustedArtworkURL(url),
                   let (data, _) = try? await URLSession.shared.data(from: url) {
                    image = NSImage(data: data)
                }
            } else {
                let src = """
                tell application id "\(s.app.bundleID)"
                  return raw data of artwork 1 of current track
                end tell
                """
                if case .success(let data) = await ScriptRunner.shared.data(src), !data.isEmpty {
                    image = NSImage(data: data)
                }
            }
            guard let self, !Task.isCancelled, let image else { return }
            self.imageCache[key] = image
            if self.imageCache.count > 20, let k = self.imageCache.keys.first(where: { $0 != key }) { self.imageCache[k] = nil }
            if self.artworkKey == key {
                self.artwork = image
                if var t = self.track { t.artwork = image; self.track = t }
            }
        }
    }
}

/// Bir kez devam ettirilebilen continuation sarmalayıcı.
@MainActor
final class CheckedContinuationBox {
    private var c: CheckedContinuation<Void, Never>?
    init(_ c: CheckedContinuation<Void, Never>) { self.c = c }
    func resume() { c?.resume(); c = nil }
}
