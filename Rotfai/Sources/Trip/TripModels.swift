import Foundation
import CoreLocation

// MARK: - Grundtypen

struct Coord: Codable, Hashable {
    var lat: Double
    var lon: Double

    init(lat: Double, lon: Double) { self.lat = lat; self.lon = lon }
    init(_ c: CLLocationCoordinate2D) { lat = c.latitude; lon = c.longitude }

    var cl: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }

    /// Luftlinie in Metern
    func distance(to o: Coord) -> Double {
        let r = 6_371_000.0
        let dLat = (o.lat - lat) * .pi / 180
        let dLon = (o.lon - lon) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(lat * .pi / 180) * cos(o.lat * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * atan2(sqrt(a), sqrt(1 - a))
    }
}

/// Kalendertag ohne Zeitzone, z. B. "2027-02-15"
typealias DayKey = String

enum DayKeys {
    static var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    static func date(_ key: DayKey) -> Date {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return Date() }
        return utc.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)) ?? Date()
    }

    /// Kalendertag eines Datums in einer Zeitzone
    static func key(_ d: Date, in tz: TimeZone = .current) -> DayKey {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tz
        let x = c.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", x.year ?? 2000, x.month ?? 1, x.day ?? 1)
    }

    static func add(_ key: DayKey, days: Int) -> DayKey {
        let d = utc.date(byAdding: .day, value: days, to: date(key)) ?? date(key)
        return self.key(d, in: TimeZone(identifier: "UTC")!)
    }

    /// 1 = Montag … 7 = Sonntag
    static func weekday(_ key: DayKey) -> Int {
        let w = utc.component(.weekday, from: date(key))
        return w == 1 ? 7 : w - 1
    }

    static func label(_ key: DayKey, style: String = "EEE, d. MMM") -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_AT")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = style
        return f.string(from: date(key))
    }

    /// Minute des Tages "jetzt" in einer Zeitzone
    static func nowMinute(in tz: TimeZone) -> Int {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tz
        let x = c.dateComponents([.hour, .minute], from: Date())
        return (x.hour ?? 0) * 60 + (x.minute ?? 0)
    }

    /// Echter Zeitpunkt für Tag + Minute in einer Zeitzone
    static func instant(_ key: DayKey, minute: Int, tz: TimeZone) -> Date {
        let p = key.split(separator: "-").compactMap { Int($0) }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tz
        guard p.count == 3 else { return Date() }
        return c.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: minute / 60, minute: minute % 60)) ?? Date()
    }
}

enum SightCategory: String, Codable, CaseIterable, Identifiable {
    case outdoor, indoor, evening, flexible
    var id: String { rawValue }

    var label: String {
        switch self {
        case .outdoor: return "Draußen"
        case .indoor: return "Drinnen"
        case .evening: return "Abends"
        case .flexible: return "Egal"
        }
    }

    var symbol: String {
        switch self {
        case .outdoor: return "sun.max.fill"
        case .indoor: return "building.2.fill"
        case .evening: return "moon.stars.fill"
        case .flexible: return "circle.dashed"
        }
    }

    var hint: String {
        switch self {
        case .outdoor: return "Wird nicht in heiße Stunden gelegt."
        case .indoor: return "Füllt gern die Mittagshitze."
        case .evening: return "Frühestens ab 17 Uhr."
        case .flexible: return "Jederzeit, Hitze zählt halb."
        }
    }
}

enum SightPriority: Int, Codable, CaseIterable, Identifiable {
    case low = 0, normal = 1, must = 2
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .low: return "Wenn Zeit bleibt"
        case .normal: return "Normal"
        case .must: return "Muss"
        }
    }
}

enum TripTravelMode: String, Codable, CaseIterable, Identifiable {
    case transit, walking, driving
    var id: String { rawValue }
    var label: String {
        switch self {
        case .transit: return "Öffis + Fuß"
        case .walking: return "Nur Fuß"
        case .driving: return "Taxi"
        }
    }
}

// MARK: - Sehenswürdigkeit

struct Sight: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var address: String = ""
    var coord: Coord
    var category: SightCategory = .flexible
    var durationMinutes: Int = 90
    /// OpenStreetMap-Format, z. B. "Mo-Fr 08:30-15:30; Sa,Su off". Leer = unbekannt.
    var openingHours: String = ""
    var hoursFromOSM = false
    var priority: SightPriority = .normal
    /// Fester Tag (Reservierung, Tour)
    var fixedDay: DayKey?
    /// Feste Startzeit an diesem Tag (Minuten ab Mitternacht)
    var fixedStartMinute: Int?
    var notes: String = ""
    var done = false

    var hours: OpeningHours { OpeningHours(openingHours) }

    var place: Place { Place(id: "sight:\(id.uuidString)", name: name, subtitle: address, lat: coord.lat, lon: coord.lon) }
}

// MARK: - Plan

/// Linienabzeichen einer Bahnverbindung (aus Rotfai)
struct LineTag: Codable, Hashable {
    var text: String
    var color: String
    var textColor: String
}

struct TravelInfo: Codable, Hashable {
    var minutes: Int
    var meters: Double
    var mode: TripTravelMode
    var from: Coord
    var to: Coord
    /// z. B. "1 Umstieg · ฿59" – nur bei genauer Bahnverbindung
    var detail: String?
    var lines: [LineTag] = []
    /// true = genaue Rotfai-Verbindung, false = Schätzung
    var exact = false
    /// vom Nutzer übernommene Verbindung – bleibt beim Neuberechnen der Zeiten stehen
    var adopted = false

    var summary: String {
        var s = mode == .walking || (lines.isEmpty && meters < 1300) ? "zu Fuß" : (exact ? "Bahn" : "Öffis")
        if mode == .driving { s = "Taxi" }
        s += exact ? " · \(minutes) min" : " ca. \(minutes) min"
        s += " · " + (meters < 1000 ? "\(Int((meters / 10).rounded() * 10)) m" : String(format: "%.1f km", meters / 1000))
        if let detail { s += " · \(detail)" }
        return s
    }
}

enum PlanItemKind: String, Codable { case visit, heatBreak }

struct PlanItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var kind: PlanItemKind
    var sightID: UUID?
    var title: String
    var startMinute: Int
    var endMinute: Int
    /// Anreise zu diesem Punkt
    var travel: TravelInfo?
    var feelsLike: Double?
    var note: String?
}

struct DayPlan: Codable, Identifiable, Hashable {
    var day: DayKey
    var items: [PlanItem] = []
    var returnTravel: TravelInfo?
    var maxFeelsLike: Double?
    var hotFrom: Int?
    var hotTo: Int?
    var id: DayKey { day }

    var visits: [PlanItem] { items.filter { $0.kind == .visit } }
}

struct UnplannedSight: Codable, Hashable, Identifiable {
    var sightID: UUID
    var reason: String
    var id: UUID { sightID }
}

/// Stündliche gefühlte Temperatur je Tag (24 Werte) + Quelle
struct TripWeather: Codable, Hashable {
    var feelsLike: [DayKey: [Double]] = [:]
    var rain: [DayKey: [Double]] = [:]
    var forecastDays: Set<DayKey> = []
    var fetched: Date?

    func temp(_ day: DayKey, minute: Int) -> Double? {
        guard let t = feelsLike[day], t.count == 24 else { return nil }
        return t[max(0, min(23, minute / 60))]
    }
}

// MARK: - Reise

struct Trip: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var destinationName: String
    var destination: Coord
    var timeZoneID: String = TimeZone.current.identifier
    var startDay: DayKey
    var endDay: DayKey
    var baseName: String = ""
    var base: Coord?
    var dayStartMinute = 8 * 60
    var dayEndMinute = 22 * 60
    var heatThreshold: Double = 31
    var travelMode: TripTravelMode = .transit
    var sights: [Sight] = []
    var plan: [DayPlan] = []
    var unplanned: [UnplannedSight] = []
    var weather = TripWeather()
    var lastPlanned: Date?

    var timeZone: TimeZone { TimeZone(identifier: timeZoneID) ?? .current }

    var days: [DayKey] {
        var out: [DayKey] = []
        var d = startDay
        while d <= endDay && out.count < 60 {
            out.append(d)
            d = DayKeys.add(d, days: 1)
        }
        return out
    }

    var todayKey: DayKey { DayKeys.key(Date(), in: timeZone) }
    var isRunning: Bool { days.contains(todayKey) }

    /// Liegt das Ziel im Bangkoker Bahnnetz (Rotfai)?
    var isBangkok: Bool {
        Coord(lat: 13.76, lon: 100.56).distance(to: destination) < 60_000
    }

    func sight(_ id: UUID?) -> Sight? {
        guard let id else { return nil }
        return sights.first { $0.id == id }
    }

    func dayIndex(_ d: DayKey) -> Int { days.firstIndex(of: d) ?? 0 }

    var basePlace: Place? {
        guard let base else { return nil }
        return Place(id: "base:\(id.uuidString)", name: baseName.isEmpty ? "Unterkunft" : baseName, subtitle: name,
                     lat: base.lat, lon: base.lon)
    }
}

extension Int {
    /// 615 → "10:15"
    var clockString: String {
        let m = ((self % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", m / 60, m % 60)
    }
}

enum DayColors {
    static let hex = ["2563EB", "EA580C", "7C3AED", "15803D", "DB2777", "0891B2", "CA8A04", "4F46E5", "B91C1C", "0D9488"]
    static func hex(_ i: Int) -> String { hex[((i % hex.count) + hex.count) % hex.count] }
}
