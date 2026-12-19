import Foundation
import CoreLocation

enum LegKind { case walk, ride, transfer }

struct Leg: Identifiable {
    let id = UUID()
    var kind: LegKind
    var minutes: Double
    var meters: Double = 0
    var wait: Double = 0
    var line: Line? = nil
    var stations: [Station] = []
    var edges: [(String, String)] = []
    var km: Double = 0
    var fromName: String
    var toName: String
    var note: String = ""
    var fromCoord: CLLocationCoordinate2D
    var toCoord: CLLocationCoordinate2D
    var walkPath: [CLLocationCoordinate2D]? = nil
    var start: Date = .now

    var stops: Int { max(0, stations.count - 1) }
    var end: Date { start.addingTimeInterval((wait + minutes) * 60) }
}

struct FarePart: Identifiable {
    let id = UUID()
    let label: String
    let amount: Int
    let estimate: Bool
    let pay: String
}

struct Journey: Identifiable {
    let id = UUID()
    var legs: [Leg]
    var depart: Date
    var fareParts: [FarePart]
    var tags: [String] = []

    var fare: Int { fareParts.map(\.amount).reduce(0, +) }
    var fareEstimate: Bool { fareParts.contains { $0.estimate } }
    var totalMinutes: Double { legs.map { $0.minutes + $0.wait }.reduce(0, +) }
    var arrive: Date { depart.addingTimeInterval(totalMinutes * 60) }
    var rides: [Leg] { legs.filter { $0.kind == .ride } }
    var transferCount: Int { max(0, rides.count - 1) }
    var walkMinutes: Double { legs.filter { $0.kind != .ride }.map(\.minutes).reduce(0, +) }
    var isWalkOnly: Bool { rides.isEmpty }
    /// Linienfolge inkl. Umstiegsstationen, ohne Ein-/Ausstiegsstation – fasst Varianten mit anderem Fußweg zusammen.
    var lineSignature: String {
        let rs = rides
        var parts: [String] = []
        for (i, r) in rs.enumerated() {
            var p = r.line?.id ?? ""
            if i > 0, let s = r.stations.first { p += "@\(s.code)" }
            parts.append(p)
        }
        return parts.joined(separator: ">")
    }
    var signature: String { rides.map { "\($0.line?.id ?? "")>\($0.stations.first?.id ?? "")>\($0.stations.last?.id ?? "")" }.joined(separator: "|") }

    var closedLines: [Line] {
        rides.compactMap { leg in
            guard let l = leg.line, !Schedule.isOperating(l, at: leg.start) else { return nil }
            return l
        }
    }

    mutating func retime() {
        var t = depart
        for i in legs.indices {
            legs[i].start = t
            t = legs[i].end
        }
    }
}

@MainActor
struct Router {
    let store: NetworkStore
    let settings: AppSettings

    static func key(_ a: String, _ b: String) -> String { a < b ? "\(a)|\(b)" : "\(b)|\(a)" }

    private enum Step { case start(walkM: Double), ride(from: String, line: String, minutes: Double, km: Double), transfer(Transfer) }

    func walkMinutes(_ straightMeters: Double) -> Double {
        straightMeters * 1.3 / settings.metersPerMinute
    }

    func plan(from: Place, to: Place, depart: Date) -> [Journey] {
        var results: [Journey] = []
        let direct = from.location.distance(from: to.location)

        if direct <= 2000 {
            let leg = Leg(kind: .walk, minutes: walkMinutes(direct), meters: direct * 1.3, fromName: from.name, toName: to.name,
                          fromCoord: from.coordinate, toCoord: to.coordinate)
            var j = Journey(legs: [leg], depart: depart, fareParts: [])
            j.retime()
            results.append(j)
        }

        let origins = store.nearbyStations(from.location, within: settings.maxWalkMeters, minimum: 3).prefix(10)
        let dests = store.nearbyStations(to.location, within: settings.maxWalkMeters, minimum: 3).prefix(10)
        guard !origins.isEmpty, !dests.isEmpty else { return results }

        var runs: [(origins: [(Station, Double)], penalty: Double)] = [
            (Array(origins), 0),
            (Array(origins), 12),
        ]
        // je nächstgelegener Linie ein eigener Lauf → Alternativen
        var seenLines = Set<String>()
        for o in origins where !seenLines.contains(o.0.line) {
            seenLines.insert(o.0.line)
            runs.append(([o], 0))
            if seenLines.count >= 3 { break }
        }

        func collect(_ res: (dist: [String: Double], prev: [String: (String?, Step)])) -> [Journey] {
            var found: [Journey] = []
            for (d, dm) in dests {
                guard res.dist[d.id] != nil else { continue }
                if let j = buildJourney(dest: d, destMeters: dm, from: from, to: to, prev: res.prev, depart: depart) {
                    found.append(j)
                }
            }
            return found
        }

        var base: [Journey] = []
        for run in runs {
            base += collect(dijkstra(origins: run.origins, depart: depart, penalty: run.penalty))
        }
        results += base

        // Alternativen: je einen genutzten Umstieg (bzw. Umstiegspaar) sperren und neu suchen
        var bannedSets: [Set<String>] = []
        let ranked = base.sorted { $0.totalMinutes < $1.totalMinutes }
        var seenSig = Set<String>()
        for j in ranked where !seenSig.contains(j.lineSignature) {
            seenSig.insert(j.lineSignature)
            let keys = j.legs.filter { $0.kind == .transfer }.compactMap { leg -> String? in
                guard let a = leg.stations.first, let b = leg.stations.last else { return nil }
                return Router.key(a.id, b.id)
            }
            for k in keys { bannedSets.append([k]) }
            if keys.count > 1 { bannedSets.append(Set(keys)) }
            if seenSig.count >= 3 { break }
        }
        var bannedDone = Set<String>()
        for b in bannedSets.prefix(10) {
            let id = b.sorted().joined(separator: ",")
            if bannedDone.contains(id) { continue }
            bannedDone.insert(id)
            results += collect(dijkstra(origins: Array(origins), depart: depart, penalty: 0, banned: b))
        }
        // zweite Stufe: Umstiege der neu gefundenen Wege ebenfalls sperren (findet Wege mit mehr Umstiegen)
        let second = results.filter { !$0.isWalkOnly && !seenSig.contains($0.lineSignature) }
            .sorted { $0.totalMinutes < $1.totalMinutes }.prefix(3)
        for j in second {
            let keys = j.legs.filter { $0.kind == .transfer }.compactMap { leg -> String? in
                guard let a = leg.stations.first, let b = leg.stations.last else { return nil }
                return Router.key(a.id, b.id)
            }
            for k in keys {
                let set: Set<String> = [k]
                let id = set.sorted().joined(separator: ",")
                if bannedDone.contains(id) { continue }
                bannedDone.insert(id)
                results += collect(dijkstra(origins: Array(origins), depart: depart, penalty: 0, banned: set))
            }
        }

        // Duplikate entfernen, sortieren, ausdünnen
        var best: [String: Journey] = [:]
        for j in results {
            let key = j.isWalkOnly ? "walk" : j.lineSignature
            if let e = best[key], e.totalMinutes <= j.totalMinutes { continue }
            best[key] = j
        }
        var list = best.values.sorted { $0.totalMinutes < $1.totalMinutes }
        guard let fastest = list.first(where: { !$0.isWalkOnly }) ?? list.first else { return [] }
        let limit = fastest.totalMinutes * 1.5 + 10
        list = list.filter { $0.totalMinutes <= limit || ($0.isWalkOnly && $0.totalMinutes <= 30) }
        var transit = list.filter { !$0.isWalkOnly }
        let walk = list.first { $0.isWalkOnly }
        transit = Array(transit.prefix(5))
        if let first = transit.first {
            transit[0].tags.append("Schnellste")
            if let cheapIdx = transit.indices.min(by: { transit[$0].fare < transit[$1].fare }),
               transit[cheapIdx].fare < first.fare {
                transit[cheapIdx].tags.append("Günstigste")
            }
            if let fewIdx = transit.indices.min(by: { transit[$0].transferCount < transit[$1].transferCount }),
               transit[fewIdx].transferCount < first.transferCount {
                transit[fewIdx].tags.append("Weniger Umstiege")
            }
        }
        var out = transit
        if let w = walk { out.append(w) }
        return out
    }

    private func dijkstra(origins: [(Station, Double)], depart: Date, penalty: Double,
                          banned: Set<String> = []) -> (dist: [String: Double], prev: [String: (String?, Step)]) {
        var dist: [String: Double] = [:]
        var prev: [String: (String?, Step)] = [:]
        var queue: [(String, Double)] = []

        func push(_ id: String, _ cost: Double) {
            queue.append((id, cost))
        }

        for (s, m) in origins {
            guard let line = store.line(s.line) else { continue }
            let c = walkMinutes(m) + Schedule.headway(line, at: depart) / 2
            if c < dist[s.id] ?? .infinity {
                dist[s.id] = c
                prev[s.id] = (nil, .start(walkM: m))
                push(s.id, c)
            }
        }
        var done = Set<String>()
        while !queue.isEmpty {
            var bi = 0
            for i in queue.indices where queue[i].1 < queue[bi].1 { bi = i }
            let (u, du) = queue.remove(at: bi)
            if done.contains(u) { continue }
            done.insert(u)
            for n in store.neighbors[u] ?? [] {
                let c = du + n.minutes
                if c < dist[n.to] ?? .infinity {
                    dist[n.to] = c
                    prev[n.to] = (u, .ride(from: u, line: n.line, minutes: n.minutes, km: n.km))
                    push(n.to, c)
                }
            }
            for t in store.transfersFrom[u] ?? [] {
                if banned.contains(Router.key(t.from, t.to)) { continue }
                guard let toSt = store.station(t.to), let line = store.line(toSt.line) else { continue }
                let c = du + t.minutes + Schedule.headway(line, at: depart) / 2 + 1 + penalty
                if c < dist[t.to] ?? .infinity {
                    dist[t.to] = c
                    prev[t.to] = (u, .transfer(t))
                    push(t.to, c)
                }
            }
        }
        return (dist, prev)
    }

    private func buildJourney(dest: Station, destMeters: Double, from: Place, to: Place,
                              prev: [String: (String?, Step)], depart: Date) -> Journey? {
        var steps: [(String, Step)] = []
        var cur: String? = dest.id
        var guardCount = 0
        while let c = cur, let p = prev[c], guardCount < 500 {
            steps.append((c, p.1))
            cur = p.0
            guardCount += 1
        }
        steps.reverse()
        guard case .start(let startM)? = steps.first?.1, let firstSt = store.station(steps[0].0) else { return nil }

        var legs: [Leg] = []
        legs.append(Leg(kind: .walk, minutes: walkMinutes(startM), meters: startM * 1.3, fromName: from.name,
                        toName: firstSt.name, note: "Zur Station \(firstSt.name)",
                        fromCoord: from.coordinate, toCoord: firstSt.coordinate))

        var ride: Leg? = nil
        func closeRide() {
            if let r = ride { legs.append(r) }
            ride = nil
        }
        func newRide(at st: Station, line: Line) -> Leg {
            Leg(kind: .ride, minutes: 0, wait: Schedule.headway(line, at: depart) / 2, line: line, stations: [st],
                fromName: st.name, toName: st.name, fromCoord: st.coordinate, toCoord: st.coordinate)
        }

        for (node, step) in steps.dropFirst() {
            guard let st = store.station(node) else { return nil }
            switch step {
            case .ride(let fromId, let lineId, let minutes, let km):
                guard let line = store.line(lineId), let fromSt = store.station(fromId) else { return nil }
                if ride == nil || ride?.line?.id != lineId {
                    closeRide()
                    ride = newRide(at: fromSt, line: line)
                }
                ride!.stations.append(st)
                ride!.edges.append((fromId, node))
                ride!.minutes += minutes
                ride!.km += km
                ride!.toName = st.name
                ride!.toCoord = st.coordinate
            case .transfer(let t):
                closeRide()
                guard let a = store.station(t.from) else { return nil }
                legs.append(Leg(kind: .transfer, minutes: t.minutes, stations: [a, st], fromName: a.name, toName: st.name,
                                note: t.note, fromCoord: a.coordinate, toCoord: st.coordinate))
            case .start:
                break
            }
        }
        closeRide()
        // Ein Umstieg ohne Fahrt danach (Ziel direkt an der Umsteigestation) ist überflüssig
        while let last = legs.last, last.kind == .transfer { legs.removeLast() }
        guard legs.contains(where: { $0.kind == .ride }), let lastRide = legs.last(where: { $0.kind == .ride }),
              let endSt = lastRide.stations.last else { return nil }
        // Wenn die Zielstation umgekehrt erreicht wurde, endet die Fahrt an endSt
        let endMeters = endSt.id == dest.id ? destMeters : endSt.location.distance(from: to.location)
        legs.append(Leg(kind: .walk, minutes: walkMinutes(endMeters), meters: endMeters * 1.3, fromName: endSt.name,
                        toName: to.name, fromCoord: endSt.coordinate, toCoord: to.coordinate))

        var j = Journey(legs: legs, depart: depart, fareParts: fares(for: legs))
        j.retime()
        return j
    }

    private func fares(for legs: [Leg]) -> [FarePart] {
        var parts: [FarePart] = []
        var groupLine: Line? = nil
        var groupEdges: [(String, String)] = []
        var groupKm = 0.0
        var lastWasSameSystemTransfer = false
        func flush() {
            guard let l = groupLine else { return }
            let r = Fares.fare(line: l, edges: groupEdges, km: groupKm, store: store)
            let label = l.system == "bts" ? "BTS" : l.name
            parts.append(FarePart(label: label, amount: r.amount, estimate: r.estimate, pay: l.pay))
            groupLine = nil; groupEdges = []; groupKm = 0
        }
        for leg in legs {
            switch leg.kind {
            case .ride:
                guard let l = leg.line else { continue }
                if let g = groupLine, g.fareSystem == l.fareSystem, lastWasSameSystemTransfer || g.id == l.id {
                    groupEdges += leg.edges; groupKm += leg.km
                } else {
                    flush()
                    groupLine = l; groupEdges = leg.edges; groupKm = leg.km
                }
                lastWasSameSystemTransfer = false
            case .transfer:
                if let a = leg.stations.first, let b = leg.stations.last,
                   let la = store.line(a.line), let lb = store.line(b.line), la.fareSystem == lb.fareSystem {
                    lastWasSameSystemTransfer = true
                } else {
                    lastWasSameSystemTransfer = false
                }
            case .walk:
                break
            }
        }
        flush()
        return parts
    }
}
