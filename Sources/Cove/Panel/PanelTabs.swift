import SwiftUI

// MARK: - Sekmeler

enum CPTab: String, CaseIterable, Identifiable, Hashable {
    case theme, notch, music, notify, devices, system, cleaner, advanced
    var id: String { rawValue }

    var title: String {
        switch self {
        case .theme: return "Tema"
        case .notch: return "Notch"
        case .music: return "Müzik"
        case .notify: return "Bildirim"
        case .devices: return "Cihazlar"
        case .system: return "Sistem"
        case .cleaner: return "Temizlik"
        case .advanced: return "Gelişmiş"
        }
    }

    var symbol: String {
        switch self {
        case .theme: return "paintpalette"
        case .notch: return "rectangle.topthird.inset.filled"
        case .music: return "music.note"
        case .notify: return "bell.badge"
        case .devices: return "headphones"
        case .system: return "cpu"
        case .cleaner: return "trash"
        case .advanced: return "gearshape.2"
        }
    }

    /// İki ton: başlık bandı geçişi açık → koyu. İlki anahtar rengidir.
    var colors: (Color, Color) {
        switch self {
        case .theme: return (CPTheme.rgb(0xF0, 0x6F, 0xA4), CPTheme.rgb(0x8E, 0x3B, 0xC9))
        case .notch: return (CPTheme.rgb(0x7D, 0x8C, 0xA8), CPTheme.rgb(0x3E, 0x47, 0x5C))
        case .music: return (CPTheme.rgb(0xFF, 0x5F, 0x5A), CPTheme.rgb(0xB0, 0x26, 0x4A))
        case .notify: return (CPTheme.rgb(0x3C, 0xC8, 0xC0), CPTheme.rgb(0x16, 0x78, 0x96))
        case .devices: return (CPTheme.rgb(0x7A, 0x82, 0xF5), CPTheme.rgb(0x3E, 0x3E, 0xB6))
        case .system: return (CPTheme.rgb(0x4C, 0xC9, 0x7A), CPTheme.rgb(0x15, 0x7E, 0x55))
        case .cleaner: return (CPTheme.rgb(0xF7, 0xB9, 0x3E), CPTheme.rgb(0xC8, 0x6A, 0x14))
        case .advanced: return (CPTheme.rgb(0x9A, 0x9A, 0xA4), CPTheme.rgb(0x4F, 0x4F, 0x5A))
        }
    }

    var color: Color { colors.0 }
}

// MARK: - Arama dizini

/// Aranabilir bir ayar satırı: hangi sekmede, hangi bölümde.
struct CPSearchEntry: Identifiable, Hashable {
    var tab: CPTab
    var group: String
    var title: String
    var keywords: String = ""
    var id: String { "\(tab.rawValue)|\(group)|\(title)" }

    func matches(_ q: String) -> Bool {
        CPFormat.matches(title, q) || CPFormat.matches(group, q) || CPFormat.matches(keywords, q)
    }
}

enum CPSearchIndex {
    static func results(_ q: String) -> [CPSearchEntry] {
        let t = q.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return [] }
        return all.filter { $0.matches(t) }
    }

    private static func e(_ tab: CPTab, _ group: String, _ titles: [String], _ kw: String = "") -> [CPSearchEntry] {
        titles.map { CPSearchEntry(tab: tab, group: group, title: $0, keywords: kw) }
    }

    /// Sekmelerdeki bölüm başlıklarıyla birebir aynı olmalı (kaydırma hedefi).
    static let all: [CPSearchEntry] = {
        let groups: [[CPSearchEntry]] = [
            e(.theme, "Hazır temalar", ["Kapaktan", "Minimal", "Editör", "Gece", "Canlı"], "tema önayar preset"),
            e(.theme, "Kendi temam", ["Temayı kaydet", "Dışa aktar", "İçe aktar"], "json özel tema"),
            e(.theme, "Saate göre tema", ["Saate göre tema değiştir", "Gündüz teması", "Gece teması"], "otomatik gece gündüz"),
            e(.theme, "Renk", ["Vurgu rengi", "Durum renkleri", "Açık notch rengi", "Müzik yokken"], "renk ton kapak siyah günün saati"),
            e(.theme, "Yazı ve kartlar", ["Yazı biçimi", "Kart opaklığı"], "font yuvarlak rounded"),
            e(.theme, "Menü çubuğu", ["Menü çubuğu simgesi", "Canlı simgeler", "Duraklatılmış müziği de göster", "Cove simgesi notch'u açsın"], "menu bar"),
            e(.theme, "Kontrol paneli", ["Panel arka planı"], "cam koyu duvar kağıdı"),
            e(.notch, "Açılma", ["Açılma biçimi", "Açılma gecikmesi", "Kapanma gecikmesi", "Animasyon hızı",
                                 "Yalnız çentiğin ortası açsın", "Dokunsal geri bildirim", "Tam ekranda gizle"], "hover tıklama"),
            e(.notch, "Şekil", ["Köşe yarıçapı", "Omuz", "Kanat genişliği", "Gölge"], "yarıçap şekil"),
            e(.notch, "Kapalıyken", ["Sol kanat", "Sağ kanat", "Gösterge biçimi", "Kanatlarda kapak ve ses dalgası",
                                     "Döngü modu", "Döngü öğeleri", "Değişme süresi",
                                     "Mini grafikler", "Alt kenarda ışık", "Işık yavaşça nefes alsın"], "kanat halka sayı çubuk nokta"),
            e(.notch, "Açıkken", ["Açık notch boyutu", "Panel boyutu", "Bölüm sırası", "Ana sekme kartları", "Alt bilgi satırı"], "ölçek kompakt geniş"),
            e(.notch, "Uygulama kuralları", ["Uygulama kuralı ekle"], "export minimal gizli uygulama"),
            e(.music, "Gösterim", ["Çalan müziği göster", "Albüm kapağını göster", "İlerleme çubuğunu göster", "Kapalı notch'ta şarkı adı"]),
            e(.music, "Kaynaklar", ["Spotify", "Müzik", "YouTube (Chrome)"]),
            e(.music, "İzinler", ["Otomasyon izni", "Chrome ayarı"], "javascript apple events"),
            e(.notify, "Bildirimler", ["Bildirimleri notch'ta göster", "Görünme süresi", "Sessize alınan uygulamalar"], "notification erişilebilirlik"),
            e(.notify, "Takvim", ["Sıradaki etkinliği göster", "Takvim erişimi"], "etkinlik"),
            e(.notify, "Hava durumu", ["Hava durumunu göster", "Şehir", "Birim"], "°C °F sıcaklık"),
            e(.devices, "Bağlantı sesi", ["Bağlanınca ve ayrılınca ses çal", "Ses"], "bluetooth"),
            e(.devices, "Notch göstergeleri", ["Cihaz bağlanınca göster", "Ses değişince göster", "Parlaklık değişince göster"], "hud"),
            e(.devices, "Denetim sekmesi", ["Denetim sekmesini göster", "Odak kestirmesi"], "wifi bluetooth odak kestirmeler"),
            e(.devices, "Bağlı cihazlar", ["Bağlı cihazlar"], "airpods pil kulaklık"),
            e(.system, "Gösterim", ["CPU'yu göster", "RAM'i göster", "Swap ve diski göster", "Yenileme sıklığı"]),
            e(.system, "Uyarı eşikleri", ["RAM uyarısı", "CPU uyarısı"]),
            e(.system, "Son 5 dakika", ["CPU ve RAM geçmişi"], "grafik"),
            e(.system, "En çok bellek kullananlar", ["Gösterilecek süreç"], "süreç"),
            e(.system, "Export", ["Export modu", "Export başlayınca notch'u aç", "Ağır uygulamayı kapatmayı öner",
                                  "Export bitince parlat", "Erişilebilirlik izni"], "media encoder premiere render"),
            e(.cleaner, "Tarama", ["Otomatik tarama", "Temizlenebilir alanı alt bilgide göster", "Şimdi tara"]),
            e(.cleaner, "Durum", ["Güvenle temizlenebilir", "Son tarama", "Tam disk erişimi"]),
            e(.advanced, "Başlangıç", ["Girişte başlat"], "login"),
            e(.advanced, "Hata ayıklama", ["Hata ayıklama kaydı", "Kayıt klasörü"], "log"),
            e(.advanced, "Sıfırla", ["Tüm ayarları varsayılana döndür"], "reset"),
            e(.advanced, "Hakkında", ["Sürüm", "Cove'dan çık"]),
        ]
        return groups.flatMap { $0 }
    }()
}
