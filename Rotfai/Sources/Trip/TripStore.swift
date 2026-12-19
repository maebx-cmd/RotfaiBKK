import Foundation
import CoreLocation

/// Speichert alle Reisen lokal (JSON in Dokumente) und rechnet Pläne.
@MainActor
final class TripStore: ObservableObject {
    static let shared = TripStore()

    @Published var trips: [Trip] = [] { didSet { save() } }
    @Published var busy: Set<UUID> = []
    @Published var message: String?

    private let url: URL = {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("reisen.json")
    }()

    private init() {
        if let data = try? Data(contentsOf: url),
           let t = try? JSONDecoder().decode([Trip].self, from: data) {
            trips = t
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(trips) else { return }
        try? data.write(to: url, options: .atomic)
    }

    func trip(_ id: UUID) -> Trip? { trips.first { $0.id == id } }

    func update(_ t: Trip) {
        if let i = trips.firstIndex(where: { $0.id == t.id }) { trips[i] = t } else { trips.append(t) }
    }

    func delete(_ id: UUID) { trips.removeAll { $0.id == id } }

    /// Reise, die heute läuft (sonst die nächste kommende)
    var current: Trip? {
        if let r = trips.first(where: { $0.isRunning }) { return r }
        return trips.filter { $0.startDay >= DayKeys.key(Date()) }.min { $0.startDay < $1.startDay }
    }

    /// Orte der laufenden Bangkok-Reise – für die Ortssuche der Routenplanung
    var bangkokTripPlaces: (name: String, places: [Place])? {
        guard let t = trips.first(where: { $0.isBangkok && ($0.isRunning || $0.startDay >= DayKeys.key(Date())) }) else { return nil }
        var ps = t.sights.map(\.place)
        if let b = t.basePlace { ps.insert(b, at: 0) }
        return (t.name, ps)
    }

    // MARK: Reisezeiten

    func travelFunction(for trip: Trip) -> TravelFn {
        let network = NetworkStore.shared
        let settings = AppSettings.shared
        let useRail = trip.isBangkok && trip.travelMode == .transit && network.file != nil
        let mode = trip.travelMode
        let tz = trip.timeZone
        var cache: [String: TravelInfo] = [:]
        return { a, b, day, minute in
            let key = String(format: "%.4f,%.4f>%.4f,%.4f", a.lat, a.lon, b.lat, b.lon)
            if let c = cache[key] { return c }
            var info = TravelEstimate.estimate(a, b, mode: mode)
            if useRail && a.distance(to: b) > 700 {
                let router = Router(store: network, settings: settings)
                let from = Place(id: "a", name: "Start", subtitle: "", lat: a.lat, lon: a.lon)
                let to = Place(id: "b", name: "Ziel", subtitle: "", lat: b.lat, lon: b.lon)
                let journeys = router.plan(from: from, to: to, depart: DayKeys.instant(day, minute: minute, tz: tz))
                if let j = journeys.min(by: { $0.totalMinutes < $1.totalMinutes }) {
                    info = TripStore.info(from: j, a: a, b: b)
                }
            }
            cache[key] = info
            return info
        }
    }

    static func info(from j: Journey, a: Coord, b: Coord) -> TravelInfo {
        let meters = j.legs.map { $0.kind == .ride ? $0.km * 1000 : $0.meters }.reduce(0, +)
        if j.isWalkOnly {
            return TravelInfo(minutes: max(1, Int(j.totalMinutes.rounded())), meters: meters, mode: .walking, from: a, to: b, exact: true)
        }
        let transfers = j.transferCount == 0 ? "ohne Umstieg" : "\(j.transferCount) Umstieg\(j.transferCount > 1 ? "e" : "")"
        let fare = (j.fareEstimate ? "ca. " : "") + "฿\(j.fare)"
        return TravelInfo(minutes: Int(j.totalMinutes.rounded()), meters: meters, mode: .transit, from: a, to: b,
                          detail: "\(transfers) · \(fare)",
                          lines: j.rides.compactMap(\.line).map { LineTag(text: $0.badge, color: $0.color, textColor: $0.textColor) },
                          exact: true)
    }

    // MARK: Planen

    /// Wetter holen (falls nötig) und die ganze Reise neu planen
    func plan(_ id: UUID, refreshWeather: Bool = false) async {
        guard var t = trip(id) else { return }
        busy.insert(id)
        defer { busy.remove(id) }
        let missingDays = t.days.contains { t.weather.feelsLike[$0] == nil }
        if refreshWeather || missingDays || (t.weather.fetched.map { Date().timeIntervalSince($0) > 6 * 3600 } ?? true) {
            let w = await WeatherService.load(for: t)
            if !w.feelsLike.isEmpty { t.weather = w }
            else if t.weather.feelsLike.isEmpty { message = "Keine Wetterdaten (offline?) – geplant ohne Hitzeregel." }
        }
        guard let fresh = trip(id) else { return }
        t.sights = fresh.sights   // Änderungen während des Ladens übernehmen
        let planner = TripPlanner(trip: t, travel: travelFunction(for: t))
        let r = planner.planAll()
        t.plan = r.plan
        t.unplanned = r.unplanned
        t.lastPlanned = Date()
        update(t)
    }

    /// Rest eines Tages ab jetzt (und ab dem aktuellen Standort) neu planen
    func replanRest(_ id: UUID, day: DayKey, from location: CLLocation?) {
        guard var t = trip(id), let di = t.plan.firstIndex(where: { $0.day == day }) else { return }
        let nowMin = day == t.todayKey ? DayKeys.nowMinute(in: t.timeZone) : t.dayStartMinute
        let dp = t.plan[di]
        let kept = dp.items.filter { it in
            if it.kind == .visit, let s = t.sight(it.sightID) { return s.done || it.startMinute < nowMin && it.endMinute > nowMin }
            return it.endMinute <= nowMin
        }
        let keptIDs = Set(kept.compactMap(\.sightID))
        var open = dp.visits.compactMap { t.sight($0.sightID) }.filter { !keptIDs.contains($0.id) }
        // bisher nicht eingeplante Orte, die heute offen haben, mit probieren
        open += t.unplanned.compactMap { t.sight($0.sightID) }.filter { !$0.done }
        let lastEnd = max(nowMin, kept.map(\.endMinute).max() ?? nowMin)
        let pos = location.map { Coord($0.coordinate) }
            ?? kept.last.flatMap { t.sight($0.sightID)?.coord } ?? t.base
        let planner = TripPlanner(trip: t, travel: travelFunction(for: t))
        let r = planner.scheduleDay(day, sights: open, start: .init(minute: lastEnd, pos: pos))
        var newPlan = r.plan
        newPlan.items = kept + r.plan.items
        t.plan[di] = newPlan
        let placed = Set(newPlan.visits.compactMap(\.sightID))
        t.unplanned.removeAll { placed.contains($0.sightID) }
        for (s, reason) in r.left where !t.unplanned.contains(where: { $0.sightID == s.id }) {
            t.unplanned.append(.init(sightID: s.id, reason: reason + " (heute)"))
        }
        update(t)
    }

    /// Eine in Rotfai gewählte Verbindung für eine Etappe übernehmen
    func adopt(_ journey: Journey, trip id: UUID, day: DayKey, item: UUID) {
        guard var t = trip(id), let di = t.plan.firstIndex(where: { $0.day == day }),
              let ii = t.plan[di].items.firstIndex(where: { $0.id == item }),
              let old = t.plan[di].items[ii].travel else { return }
        var info = TripStore.info(from: journey, a: old.from, b: old.to)
        info.adopted = true
        t.plan[di].items[ii].travel = info
        let planner = TripPlanner(trip: t, travel: travelFunction(for: t))
        t.plan[di] = planner.retime(t.plan[di])
        update(t)
    }

    func setDone(_ sightID: UUID, in id: UUID, _ done: Bool) {
        guard var t = trip(id), let i = t.sights.firstIndex(where: { $0.id == sightID }) else { return }
        t.sights[i].done = done
        update(t)
    }
}
