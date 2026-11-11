import Foundation
import AppKit
import Combine

/// SÖZLEŞME: public API'yi değiştirme; uygulama bunu kullanıyor.
/// Servis uygulamaları: NowPlaying.swift, CalendarService.swift, WeatherService.swift

public struct NowPlayingTrack: Equatable {
    public var title: String
    public var artist: String
    public var appName: String        // "Spotify", "Music"
    public var artwork: NSImage?
    public var duration: TimeInterval?
    public var position: TimeInterval?
    public var isPlaying: Bool
    public init(title: String, artist: String, appName: String, artwork: NSImage? = nil,
                duration: TimeInterval? = nil, position: TimeInterval? = nil, isPlaying: Bool) {
        self.title = title; self.artist = artist; self.appName = appName; self.artwork = artwork
        self.duration = duration; self.position = position; self.isPlaying = isPlaying
    }
}

public struct UpcomingEvent: Equatable {
    public var title: String
    public var start: Date
    public var isOngoing: Bool
    public init(title: String, start: Date, isOngoing: Bool) { self.title = title; self.start = start; self.isOngoing = isOngoing }
}

public struct WeatherNow: Equatable {
    public var city: String
    public var temperatureC: Double
    public var sfSymbol: String       // örn. "cloud.sun"
    public init(city: String, temperatureC: Double, sfSymbol: String) { self.city = city; self.temperatureC = temperatureC; self.sfSymbol = sfSymbol }
}
