import Foundation
import CoreLocation

/// Ein Ort für Start oder Ziel.
struct Place: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var subtitle: String
    var lat: Double
    var lon: Double
    var isCurrentLocation = false

    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
    var location: CLLocation { CLLocation(latitude: lat, longitude: lon) }

    static func station(_ g: StationGroup) -> Place {
        let lines = g.stations.map(\.code).joined(separator: " · ")
        return Place(id: "station:\(g.id)", name: g.name, subtitle: "Station \(lines)",
                     lat: g.coordinate.latitude, lon: g.coordinate.longitude)
    }

    static func current(_ c: CLLocationCoordinate2D) -> Place {
        Place(id: "current", name: "Aktueller Standort", subtitle: "", lat: c.latitude, lon: c.longitude, isCurrentLocation: true)
    }
}

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    // Grab-Schätzung (anpassbar, da Grab keine öffentliche Preis-API hat)
    @Published var carBase: Double { didSet { d.set(carBase, forKey: "carBase") } }
    @Published var carPerKm: Double { didSet { d.set(carPerKm, forKey: "carPerKm") } }
    @Published var bikeBase: Double { didSet { d.set(bikeBase, forKey: "bikeBase") } }
    @Published var bikePerKm: Double { didSet { d.set(bikePerKm, forKey: "bikePerKm") } }
    @Published var tollEstimate: Double { didSet { d.set(tollEstimate, forKey: "tollEstimate") } }
    @Published var airportSurcharge: Double { didSet { d.set(airportSurcharge, forKey: "airportSurcharge") } }
    @Published var surgeHigh: Double { didSet { d.set(surgeHigh, forKey: "surgeHigh") } }
    // Gehen
    @Published var walkSpeedKmh: Double { didSet { d.set(walkSpeedKmh, forKey: "walkSpeedKmh") } }
    @Published var maxWalkMeters: Double { didSet { d.set(maxWalkMeters, forKey: "maxWalkMeters") } }

    private init() {
        func v(_ k: String, _ def: Double) -> Double {
            let ud = UserDefaults.standard
            return ud.object(forKey: k) == nil ? def : ud.double(forKey: k)
        }
        carBase = v("carBase", 45)
        carPerKm = v("carPerKm", 9)
        bikeBase = v("bikeBase", 25)
        bikePerKm = v("bikePerKm", 7)
        tollEstimate = v("tollEstimate", 75)
        airportSurcharge = v("airportSurcharge", 50)
        surgeHigh = v("surgeHigh", 1.3)
        walkSpeedKmh = v("walkSpeedKmh", 4.5)
        maxWalkMeters = v("maxWalkMeters", 1500)
    }

    func resetGrab() {
        carBase = 45; carPerKm = 9; bikeBase = 25; bikePerKm = 7
        tollEstimate = 75; airportSurcharge = 50; surgeHigh = 1.3
    }

    var metersPerMinute: Double { walkSpeedKmh * 1000 / 60 }
}

@MainActor
final class SavedStore: ObservableObject {
    static let shared = SavedStore()
    private let d = UserDefaults.standard

    @Published var home: Place? { didSet { save(home, "home") } }
    @Published var places: [Place] { didSet { save(places, "places") } }
    @Published var stationGroups: [String] { didSet { d.set(stationGroups, forKey: "stationGroups") } }
    @Published var recents: [Place] { didSet { save(recents, "recents") } }

    private init() {
        home = SavedStore.load("home")
        places = SavedStore.load("places") ?? []
        stationGroups = d.stringArray(forKey: "stationGroups") ?? []
        recents = SavedStore.load("recents") ?? []
    }

    private static func load<T: Decodable>(_ key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func save<T: Encodable>(_ v: T, _ key: String) {
        d.set(try? JSONEncoder().encode(v), forKey: key)
    }

    func addRecent(_ p: Place) {
        guard !p.isCurrentLocation else { return }
        recents.removeAll { $0.id == p.id }
        recents.insert(p, at: 0)
        if recents.count > 12 { recents = Array(recents.prefix(12)) }
    }

    func isSaved(group: StationGroup) -> Bool { stationGroups.contains(group.id) }

    func toggle(group: StationGroup) {
        if let i = stationGroups.firstIndex(of: group.id) { stationGroups.remove(at: i) }
        else { stationGroups.append(group.id) }
    }

    func isSaved(place: Place) -> Bool { places.contains { $0.id == place.id } }

    func toggle(place: Place) {
        if let i = places.firstIndex(where: { $0.id == place.id }) { places.remove(at: i) }
        else { places.append(place) }
    }
}
