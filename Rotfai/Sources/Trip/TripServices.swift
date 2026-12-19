import Foundation
import MapKit

// MARK: - Wetter (Open-Meteo, gratis, ohne Schlüssel)

enum WeatherService {
    private struct Response: Decodable {
        struct Hourly: Decodable {
            let time: [String]
            let apparent_temperature: [Double?]?
            let precipitation_probability: [Double?]?
            let precipitation: [Double?]?
        }
        let hourly: Hourly?
    }

    /// Prognose für Tage innerhalb von 15 Tagen, sonst Mittel der letzten 3 Jahre am selben Kalendertag.
    static func load(for trip: Trip) async -> TripWeather {
        var w = TripWeather()
        let today = DayKeys.key(Date(), in: trip.timeZone)
        let horizon = DayKeys.add(today, days: 15)
        let days = trip.days
        guard let first = days.first, let last = days.last else { return w }

        // 1) Prognose
        if first <= horizon && last >= today {
            let s = max(first, today), e = min(last, horizon)
            let url = "https://api.open-meteo.com/v1/forecast?latitude=\(trip.destination.lat)&longitude=\(trip.destination.lon)"
                + "&hourly=apparent_temperature,precipitation_probability&timezone=auto&start_date=\(s)&end_date=\(e)"
            if let r = await fetch(url), let h = r.hourly {
                let byDay = group(h.time, h.apparent_temperature ?? [])
                let rain = group(h.time, h.precipitation_probability ?? [])
                for (d, v) in byDay where v.count == 24 {
                    w.feelsLike[d] = v
                    w.forecastDays.insert(d)
                }
                for (d, v) in rain where v.count == 24 { w.rain[d] = v }
            }
        }

        // 2) Klima: dieselben Tage der letzten 3 Jahre mitteln
        let missing = days.filter { w.feelsLike[$0] == nil }
        if !missing.isEmpty, let mf = missing.first, let ml = missing.last {
            var sums: [DayKey: [Double]] = [:]
            var counts: [DayKey: [Double]] = [:]
            var rainSums: [DayKey: [Double]] = [:]
            let thisYear = Int(today.prefix(4)) ?? 2026
            for back in 1...3 {
                let shift = { (k: DayKey) -> DayKey in
                    let y = (Int(k.prefix(4)) ?? thisYear) - back
                    var rest = String(k.dropFirst(4))
                    if rest == "-02-29" { rest = "-02-28" }
                    return String(format: "%04d", y) + rest
                }
                let s = shift(mf), e = shift(ml)
                guard s <= e else { continue }
                let url = "https://archive-api.open-meteo.com/v1/archive?latitude=\(trip.destination.lat)&longitude=\(trip.destination.lon)"
                    + "&hourly=apparent_temperature,precipitation&timezone=auto&start_date=\(s)&end_date=\(e)"
                guard let r = await fetch(url), let h = r.hourly else { continue }
                let byDay = group(h.time, h.apparent_temperature ?? [])
                let rainDay = group(h.time, h.precipitation ?? [])
                for d in missing {
                    guard let v = byDay[shift(d)], v.count == 24 else { continue }
                    sums[d] = zip(sums[d] ?? Array(repeating: 0, count: 24), v).map { $0 + $1 }
                    counts[d] = (counts[d] ?? Array(repeating: 0, count: 24)).map { $0 + 1 }
                    if let rv = rainDay[shift(d)], rv.count == 24 {
                        rainSums[d] = zip(rainSums[d] ?? Array(repeating: 0, count: 24), rv).map { $0 + ($1 > 0.2 ? 33 : 0) }
                    }
                }
            }
            for d in missing {
                if let s = sums[d], let c = counts[d] {
                    w.feelsLike[d] = zip(s, c).map { $1 > 0 ? $0 / $1 : $0 }
                }
                if let r = rainSums[d] { w.rain[d] = r.map { min(100, $0) } }
            }
        }
        w.fetched = Date()
        return w
    }

    private static func fetch(_ urlString: String) async -> Response? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(Response.self, from: data)
    }

    /// "2027-02-15T08:00" → Tag → 24 Werte
    private static func group(_ times: [String], _ values: [Double?]) -> [DayKey: [Double]] {
        var out: [DayKey: [Double]] = [:]
        for (i, t) in times.enumerated() where i < values.count {
            let day = String(t.prefix(10))
            let fallback = out[day]?.last ?? 25
            let v = values[i] ?? fallback
            out[day, default: []].append(v)
        }
        return out
    }
}

// MARK: - Öffnungszeiten aus OpenStreetMap (Nominatim)

enum OSMHoursService {
    private struct Hit: Decodable {
        let lat: String
        let lon: String
        let name: String?
        let display_name: String?
        let extratags: [String: String]?
    }

    /// Sucht den Ort in OSM nahe der Koordinate und liefert `opening_hours`, falls eingetragen.
    static func openingHours(name: String, near c: Coord) async -> String? {
        let d = 0.01
        var comps = URLComponents(string: "https://nominatim.openstreetmap.org/search")!
        comps.queryItems = [
            .init(name: "q", value: name),
            .init(name: "format", value: "jsonv2"),
            .init(name: "extratags", value: "1"),
            .init(name: "limit", value: "8"),
            .init(name: "bounded", value: "1"),
            .init(name: "viewbox", value: "\(c.lon - d),\(c.lat + d),\(c.lon + d),\(c.lat - d)"),
        ]
        guard let url = comps.url else { return nil }
        var req = URLRequest(url: url)
        req.setValue("Reiseplaner-iOS/1.0 (privat, Einzelnutzer)", forHTTPHeaderField: "User-Agent")
        req.setValue("de", forHTTPHeaderField: "Accept-Language")
        req.timeoutInterval = 15
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let hits = try? JSONDecoder().decode([Hit].self, from: data) else { return nil }
        let withHours = hits.compactMap { h -> (Double, String)? in
            guard let oh = h.extratags?["opening_hours"], let la = Double(h.lat), let lo = Double(h.lon) else { return nil }
            return (Coord(lat: la, lon: lo).distance(to: c), oh)
        }
        return withHours.filter { $0.0 < 600 }.min { $0.0 < $1.0 }?.1
    }
}

// MARK: - Ortssuche (Apple Maps, weltweit)

struct FoundPlace: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let subtitle: String
    let coord: Coord
    let timeZoneID: String?
    let category: SightCategory?
}

enum PlaceFinder {
    /// Ziel (Stadt/Region) suchen
    static func destinations(_ text: String) async -> [FoundPlace] {
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = text
        req.resultTypes = [.address]
        guard let items = try? await MKLocalSearch(request: req).start().mapItems else { return [] }
        return items.prefix(10).map { item in
            let pm = item.placemark
            let sub = [pm.administrativeArea, pm.country].compactMap { $0 }.joined(separator: ", ")
            return FoundPlace(name: pm.locality ?? item.name ?? text, subtitle: sub, coord: Coord(pm.coordinate),
                              timeZoneID: item.timeZone?.identifier, category: nil)
        }
    }

    /// Sehenswürdigkeit / Ort im Umkreis des Reiseziels suchen
    static func places(_ text: String, near c: Coord) async -> [FoundPlace] {
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = text
        req.region = MKCoordinateRegion(center: c.cl, latitudinalMeters: 80_000, longitudinalMeters: 80_000)
        req.resultTypes = [.pointOfInterest, .address]
        guard let items = try? await MKLocalSearch(request: req).start().mapItems else { return [] }
        return items.prefix(12).map { item in
            let pm = item.placemark
            let sub = [pm.thoroughfare, pm.subLocality ?? pm.locality].compactMap { $0 }.joined(separator: ", ")
            return FoundPlace(name: item.name ?? text, subtitle: sub, coord: Coord(pm.coordinate),
                              timeZoneID: item.timeZone?.identifier, category: guessCategory(item.pointOfInterestCategory))
        }
    }

    static func guessCategory(_ c: MKPointOfInterestCategory?) -> SightCategory? {
        guard let c else { return nil }
        switch c {
        case .museum, .aquarium, .movieTheater, .theater, .library, .store, .bakery, .cafe, .restaurant, .fitnessCenter:
            return .indoor
        case .park, .nationalPark, .beach, .zoo, .amusementPark, .campground, .marina, .stadium:
            return .outdoor
        case .nightlife, .winery, .brewery:
            return .evening
        default:
            return nil
        }
    }
}
