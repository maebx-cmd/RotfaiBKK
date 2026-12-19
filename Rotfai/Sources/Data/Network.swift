import Foundation
import CoreLocation

struct Headway: Decodable, Hashable {
    let peak: Double
    let day: Double
    let evening: Double
    let night: Double
}

struct FareModel: Decodable, Hashable {
    let model: String
    let amount: Int?
    let table: [Int]?
    let base: Double?
    let step: Double?
    let max: Double?
    let perKm: Double?
    let estimate: Bool?
}

struct LineBranch: Decodable, Hashable {
    let from: String
    let stations: [String]
}

struct Line: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let short: String
    let system: String
    let color: String
    let textColor: String
    let pay: String
    let hours: [String]
    let headway: Headway
    let fare: FareModel
    let termini: [String]
    let stations: [String]
    let branches: [LineBranch]

    /// Fahrkartensystem: innerhalb eines Systems wird nur einmal bezahlt.
    var fareSystem: String { system == "bts" ? "bts" : id }

    /// Kurzname für Abzeichen, z. B. „BTS Sukhumvit“, „MRT Blue“, „ARL“.
    var badge: String {
        switch system {
        case "bts": return name
        case "gold": return "Gold Line"
        case "arl": return "ARL"
        case "srt_red": return "SRT Red"
        default: return "MRT \(short)"
        }
    }
}

struct Station: Decodable, Identifiable, Hashable {
    let id: String
    let line: String
    let code: String
    let name: String
    let nameTh: String?
    let lat: Double
    let lon: Double
    let estimated: Bool?

    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
    var location: CLLocation { CLLocation(latitude: lat, longitude: lon) }
}

struct Edge: Decodable, Hashable {
    let line: String
    let from: String
    let to: String
    let minutes: Double
    let km: Double
}

struct Transfer: Decodable, Hashable {
    let from: String
    let to: String
    let minutes: Double
    let note: String
}

struct BTSFare: Decodable, Hashable {
    let coreTable: [Int]
    let extBase: Int
    let extStep: Int
    let extMax: Int
    let silomExtMax: Int
    let cap: Int
}

struct NetworkFile: Decodable {
    let version: String
    let source: String
    let lines: [Line]
    let stations: [Station]
    let edges: [Edge]
    let transfers: [Transfer]
    let btsCore: [String: [String]]
    let btsFare: BTSFare
}

struct NearbyGroup: Identifiable {
    let group: StationGroup
    let meters: Double
    var id: String { group.id }
}

/// Eine physische Station (z. B. „Asok · Sukhumvit“) – fasst Linienstationen mit kurzem Umstieg zusammen.
struct StationGroup: Identifiable, Hashable {
    let id: String
    let stations: [Station]

    var name: String {
        var names: [String] = []
        for s in stations where !names.contains(s.name) { names.append(s.name) }
        return names.joined(separator: " · ")
    }

    var nameTh: String? {
        var names: [String] = []
        for s in stations { if let t = s.nameTh, !names.contains(t) { names.append(t) } }
        return names.isEmpty ? nil : names.joined(separator: " · ")
    }

    var coordinate: CLLocationCoordinate2D {
        let lat = stations.map(\.lat).reduce(0, +) / Double(stations.count)
        let lon = stations.map(\.lon).reduce(0, +) / Double(stations.count)
        return .init(latitude: lat, longitude: lon)
    }

    var location: CLLocation { CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude) }
}

@MainActor
final class NetworkStore: ObservableObject {
    static let shared = NetworkStore()

    let file: NetworkFile?
    let loadError: String?
    private(set) var lines: [Line] = []
    private(set) var lineById: [String: Line] = [:]
    private(set) var stationById: [String: Station] = [:]
    private(set) var groups: [StationGroup] = []
    private(set) var groupOfStation: [String: StationGroup] = [:]
    private(set) var neighbors: [String: [(to: String, minutes: Double, km: Double, line: String)]] = [:]
    private(set) var transfersFrom: [String: [Transfer]] = [:]

    private init() {
        var f: NetworkFile? = nil
        var err: String? = nil
        if let url = Bundle.main.url(forResource: "network", withExtension: "json") {
            do {
                f = try JSONDecoder().decode(NetworkFile.self, from: Data(contentsOf: url))
            } catch {
                err = "network.json unlesbar: \(error.localizedDescription)"
            }
        } else {
            err = "network.json fehlt im App-Paket"
        }
        file = f
        loadError = err
        if let f { build(f) }
    }

    private func build(_ f: NetworkFile) {
        lines = f.lines
        lineById = Dictionary(uniqueKeysWithValues: f.lines.map { ($0.id, $0) })
        stationById = Dictionary(uniqueKeysWithValues: f.stations.map { ($0.id, $0) })
        for e in f.edges {
            neighbors[e.from, default: []].append((e.to, e.minutes, e.km, e.line))
            neighbors[e.to, default: []].append((e.from, e.minutes, e.km, e.line))
        }
        for t in f.transfers {
            transfersFrom[t.from, default: []].append(t)
            transfersFrom[t.to, default: []].append(Transfer(from: t.to, to: t.from, minutes: t.minutes, note: t.note))
        }
        // Gruppen: Umstiege bis 7 min gelten als eine Station
        var parent: [String: String] = [:]
        func find(_ x: String) -> String {
            var x = x
            while let p = parent[x], p != x { x = p }
            return x
        }
        for s in f.stations { parent[s.id] = s.id }
        for t in f.transfers where t.minutes <= 7 {
            let a = find(t.from), b = find(t.to)
            if a != b { parent[a] = b }
        }
        var buckets: [String: [Station]] = [:]
        for s in f.stations { buckets[find(s.id), default: []].append(s) }
        let lineOrder = Dictionary(uniqueKeysWithValues: f.lines.enumerated().map { ($1.id, $0) })
        groups = buckets.map { key, list in
            StationGroup(id: key, stations: list.sorted { (lineOrder[$0.line] ?? 0) < (lineOrder[$1.line] ?? 0) })
        }.sorted { $0.name < $1.name }
        for g in groups { for s in g.stations { groupOfStation[s.id] = g } }
    }

    func line(_ id: String) -> Line? { lineById[id] }
    func station(_ id: String) -> Station? { stationById[id] }
    func group(of stationId: String) -> StationGroup? { groupOfStation[stationId] }

    func stations(of line: Line) -> [Station] {
        line.stations.compactMap { stationById["\(line.id):\($0)"] }
    }

    func branchStations(of line: Line) -> [[Station]] {
        line.branches.map { br in br.stations.compactMap { stationById["\(line.id):\($0)"] } }
    }

    /// Stationen im Umkreis, nach Luftlinie sortiert.
    func nearbyStations(_ loc: CLLocation, within meters: Double, minimum: Int = 2) -> [(Station, Double)] {
        let all = stationById.values.map { ($0, $0.location.distance(from: loc)) }.sorted { $0.1 < $1.1 }
        var res = all.filter { $0.1 <= meters }
        if res.count < minimum { res = Array(all.prefix(minimum)) }
        return res
    }

    func nearbyGroups(_ loc: CLLocation, within meters: Double, limit: Int) -> [NearbyGroup] {
        groups.map { NearbyGroup(group: $0, meters: $0.location.distance(from: loc)) }
            .filter { $0.meters <= meters }
            .sorted { $0.meters < $1.meters }
            .prefix(limit).map { $0 }
    }

    func search(_ text: String) -> [StationGroup] {
        let q = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return [] }
        return groups.filter { g in
            g.stations.contains { s in
                s.name.lowercased().contains(q) || s.code.lowercased() == q || (s.nameTh ?? "").contains(q)
            }
        }
    }
}
