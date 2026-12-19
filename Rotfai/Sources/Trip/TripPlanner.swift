import Foundation

typealias TravelFn = @MainActor (Coord, Coord, DayKey, Int) -> TravelInfo

enum TravelEstimate {
    /// Schätzung ohne Fahrplan: Umwegfaktor 1,3, je Verkehrsmittel eine Durchschnittsgeschwindigkeit.
    static func estimate(_ a: Coord, _ b: Coord, mode: TripTravelMode) -> TravelInfo {
        let road = a.distance(to: b) * 1.3
        let km = road / 1000
        let walkMin = Int((road / 75).rounded())
        switch mode {
        case .walking:
            return TravelInfo(minutes: max(1, walkMin), meters: road, mode: .walking, from: a, to: b)
        case .driving:
            return TravelInfo(minutes: max(3, Int((6 + km / 22 * 60).rounded())), meters: road, mode: .driving, from: a, to: b)
        case .transit:
            if road < 1300 || walkMin <= 15 {
                return TravelInfo(minutes: max(1, walkMin), meters: road, mode: .walking, from: a, to: b)
            }
            return TravelInfo(minutes: min(walkMin, Int((10 + km / 20 * 60).rounded())), meters: road, mode: .transit, from: a, to: b)
        }
    }
}

/// Verteilt Sehenswürdigkeiten auf Reisetage und erstellt je Tag einen Zeitplan.
@MainActor
struct TripPlanner {
    let trip: Trip
    let travel: TravelFn

    struct Start { var minute: Int; var pos: Coord? }

    private var dayCapacity: Int { max(120, trip.dayEndMinute - trip.dayStartMinute - 60) }

    private func load(_ s: Sight) -> Int { s.durationMinutes + 25 }

    // MARK: Ganze Reise

    func planAll() -> (plan: [DayPlan], unplanned: [UnplannedSight]) {
        let days = trip.days
        guard !days.isEmpty else { return ([], []) }
        var assigned: [DayKey: [Sight]] = Dictionary(uniqueKeysWithValues: days.map { ($0, []) })
        var unplanned: [UnplannedSight] = []

        // Bereits erledigte Orte bleiben an ihrem bisherigen Tag
        var previousDay: [UUID: DayKey] = [:]
        for d in trip.plan { for it in d.visits { if let id = it.sightID { previousDay[id] = d.day } } }

        var free: [Sight] = []
        for s in trip.sights {
            if let fd = s.fixedDay, days.contains(fd) {
                assigned[fd, default: []].append(s)
            } else if s.done, let pd = previousDay[s.id], days.contains(pd) {
                assigned[pd, default: []].append(s)
            } else if s.done {
                continue
            } else if openDays(s, days).isEmpty {
                unplanned.append(.init(sightID: s.id, reason: "An keinem Reisetag geöffnet"))
            } else {
                free.append(s)
            }
        }

        // 1) Nach Nähe gruppieren
        let k = min(days.count, free.count)
        let clusters = k > 0 ? cluster(free, k: k) : []

        // 2) Gruppen auf Tage verteilen (größte zuerst)
        var usedDays = Set<DayKey>()
        for group in clusters.sorted(by: { $0.map(load).reduce(0, +) > $1.map(load).reduce(0, +) }) where !group.isEmpty {
            let candidates = days.filter { !usedDays.contains($0) }
            let pool = candidates.isEmpty ? days : candidates
            let best = pool.min { dayScore(group, $0, assigned[$0] ?? []) < dayScore(group, $1, assigned[$1] ?? []) }!
            usedDays.insert(best)
            for s in group {
                if hoursClosed(s, best) {
                    // an diesem Tag zu → bester offener Tag in der Nähe
                    let alt = openDays(s, days).min { moveCost(s, $0, assigned) < moveCost(s, $1, assigned) }
                    assigned[alt ?? best, default: []].append(s)
                } else {
                    assigned[best, default: []].append(s)
                }
            }
        }

        // 3) Tage einplanen
        var plans: [DayKey: DayPlan] = [:]
        var leftovers: [(Sight, String)] = []
        for d in days {
            let r = scheduleDay(d, sights: assigned[d] ?? [], start: nil)
            plans[d] = r.plan
            leftovers += r.left
        }

        // 4) Übrige auf andere Tage verschieben, wenn dort Platz ist
        for (s, reason) in leftovers.sorted(by: { $0.0.priority.rawValue > $1.0.priority.rawValue }) {
            var placed = false
            let order = openDays(s, days).sorted { moveCost(s, $0, assigned) < moveCost(s, $1, assigned) }
            for d in order {
                let current = assigned[d] ?? []
                if current.contains(where: { $0.id == s.id }) { continue }
                let r = scheduleDay(d, sights: current + [s], start: nil)
                let scheduledIDs = Set(r.plan.visits.compactMap(\.sightID))
                let before = Set(plans[d]?.visits.compactMap(\.sightID) ?? [])
                if scheduledIDs.contains(s.id) && before.isSubset(of: scheduledIDs) {
                    assigned[d] = current + [s]
                    plans[d] = r.plan
                    placed = true
                    break
                }
            }
            if !placed { unplanned.append(.init(sightID: s.id, reason: reason)) }
        }

        return (days.compactMap { plans[$0] }, unplanned)
    }

    // MARK: Ein Tag

    func scheduleDay(_ day: DayKey, sights: [Sight], start: Start?) -> (plan: DayPlan, left: [(Sight, String)]) {
        let wd = DayKeys.weekday(day)
        var now = start?.minute ?? trip.dayStartMinute
        var pos: Coord? = start?.pos ?? trip.base
        var remaining = sights.filter { $0.done || $0.fixedStartMinute == nil || $0.fixedDay != day }
        var timed = sights.filter { $0.fixedStartMinute != nil && $0.fixedDay == day && !$0.done }
            .sorted { ($0.fixedStartMinute ?? 0) < ($1.fixedStartMinute ?? 0) }
        var items: [PlanItem] = []
        var left: [(Sight, String)] = []

        // erledigte Orte zuerst, ohne Zeitprüfung (bleiben im Plan stehen)
        for s in remaining where s.done {
            let tr = pos.map { travel($0, s.coord, day, now) }
            let st = now + (tr?.minutes ?? 0)
            items.append(visit(s, day: day, start: st, travel: tr))
            now = st + s.durationMinutes
            pos = s.coord
        }
        remaining.removeAll { $0.done }

        while true {
            let nextFixed = timed.first
            var best: (score: Double, sight: Sight, travel: TravelInfo?, start: Int, heat: Int)?

            for s in remaining {
                let tr = pos.map { travel($0, s.coord, day, now) }
                let arrive = now + (tr?.minutes ?? 0)
                guard let st = earliestStart(s, arrive: arrive, weekday: wd) else { continue }
                let end = st + s.durationMinutes
                if end > trip.dayEndMinute { continue }
                if let nf = nextFixed, let fs = nf.fixedStartMinute {
                    if end + travel(s.coord, nf.coord, day, end).minutes > fs { continue }
                }
                var heat = 0
                switch s.category {
                case .outdoor: heat = heatMinutes(day, st, end)
                case .flexible: heat = heatMinutes(day, st, end) / 2
                default: heat = 0
                }
                var score = Double(tr?.minutes ?? 0) + Double(st - arrive) * 0.6 + Double(heat) * 1.6
                if s.category == .indoor && isHot(day, st) { score -= 25 }
                if let w = s.hours.windows(weekday: wd).first(where: { $0.contains(st) }), w.upperBound - end < 90, w.upperBound < 1440 {
                    score -= 20
                }
                switch s.priority {
                case .must: score -= 15
                case .low: score += 25
                case .normal: break
                }
                if best == nil || score < best!.score { best = (score, s, tr, st, heat) }
            }

            guard let b = best else {
                if let nf = nextFixed, let fs = nf.fixedStartMinute {
                    let tr = pos.map { travel($0, nf.coord, day, now) }
                    let st = max(now + (tr?.minutes ?? 0), fs)
                    items.append(visit(nf, day: day, start: st, travel: tr))
                    now = st + nf.durationMinutes
                    pos = nf.coord
                    timed.removeFirst()
                    continue
                }
                break
            }

            // Hitzepause statt Draußen-Programm in der heißesten Zeit
            if b.sight.category == .outdoor && b.heat >= 30 && isHot(day, now) {
                var pauseEnd = now
                while pauseEnd < trip.dayEndMinute && isHot(day, pauseEnd) { pauseEnd += 15 }
                if pauseEnd - now >= 45 && pauseEnd <= trip.dayEndMinute - 60 {
                    let nearBase = trip.base.map { home in pos.map { $0.distance(to: home) < 3000 } ?? true } ?? false
                    items.append(PlanItem(kind: .heatBreak, sightID: nil, title: "Hitzepause",
                                          startMinute: now, endMinute: pauseEnd, travel: nil,
                                          feelsLike: maxTemp(day, now, pauseEnd),
                                          note: nearBase ? "Zurück ins Hotel, Pool oder Café" : "Pause drinnen: Café, Mall oder Museum"))
                    now = pauseEnd
                    continue
                }
            }

            items.append(visit(b.sight, day: day, start: b.start, travel: b.travel))
            now = b.start + b.sight.durationMinutes
            pos = b.sight.coord
            remaining.removeAll { $0.id == b.sight.id }
        }

        for s in remaining {
            left.append((s, s.hours.isClosedAllDay(weekday: wd) ? "An diesem Tag geschlossen" : "Passt zeitlich nicht mehr hinein"))
        }
        for s in timed { left.append((s, "Fixe Uhrzeit nicht erreichbar")) }

        var plan = DayPlan(day: day, items: items)
        if let p = pos, let base = trip.base, !items.isEmpty { plan.returnTravel = travel(p, base, day, now) }
        annotateWeather(&plan)
        return (plan, left)
    }

    /// Reihenfolge behalten, Uhrzeiten neu berechnen (z. B. nach Übernahme einer Bahnverbindung)
    func retime(_ dp: DayPlan) -> DayPlan {
        var out = dp
        var now = trip.dayStartMinute
        var pos = trip.base
        let wd = DayKeys.weekday(dp.day)
        for i in out.items.indices {
            var it = out.items[i]
            let dur = it.endMinute - it.startMinute
            if it.kind == .visit, let s = trip.sight(it.sightID) {
                var tr = it.travel
                if tr?.adopted != true { tr = pos.map { travel($0, s.coord, dp.day, now) } }
                let arrive = now + (tr?.minutes ?? 0)
                let st: Int
                if let fs = s.fixedStartMinute, s.fixedDay == dp.day { st = max(arrive, fs) }
                else { st = earliestStart(s, arrive: arrive, weekday: wd) ?? arrive }
                it.travel = tr
                it.startMinute = st
                it.endMinute = st + s.durationMinutes
                it.feelsLike = trip.weather.temp(dp.day, minute: st)
                pos = s.coord
            } else {
                it.startMinute = now
                it.endMinute = now + dur
            }
            now = it.endMinute
            out.items[i] = it
        }
        if let p = pos, let base = trip.base, !out.items.isEmpty { out.returnTravel = travel(p, base, dp.day, now) }
        return out
    }

    // MARK: Hilfen

    private func visit(_ s: Sight, day: DayKey, start: Int, travel: TravelInfo?) -> PlanItem {
        PlanItem(kind: .visit, sightID: s.id, title: s.name, startMinute: start, endMinute: start + s.durationMinutes,
                 travel: travel, feelsLike: trip.weather.temp(day, minute: start), note: nil)
    }

    private func earliestStart(_ s: Sight, arrive: Int, weekday: Int) -> Int? {
        let minStart = max(arrive, trip.dayStartMinute, s.category == .evening ? 17 * 60 : 0)
        for w in s.hours.windows(weekday: weekday) {
            let st = max(minStart, w.lowerBound)
            if st + s.durationMinutes <= w.upperBound { return st }
        }
        return nil
    }

    private func isHot(_ day: DayKey, _ minute: Int) -> Bool {
        (trip.weather.temp(day, minute: minute) ?? 0) >= trip.heatThreshold
    }

    private func heatMinutes(_ day: DayKey, _ a: Int, _ b: Int) -> Int {
        var m = a, n = 0
        while m < b { if isHot(day, m) { n += 15 }; m += 15 }
        return n
    }

    private func maxTemp(_ day: DayKey, _ a: Int, _ b: Int) -> Double? {
        var m = a, best: Double?
        while m < b {
            if let t = trip.weather.temp(day, minute: m) { best = max(best ?? t, t) }
            m += 60
        }
        return best
    }

    private func annotateWeather(_ plan: inout DayPlan) {
        plan.maxFeelsLike = maxTemp(plan.day, trip.dayStartMinute, trip.dayEndMinute)
        var first: Int?, last: Int?
        var m = (trip.dayStartMinute / 60) * 60
        while m < trip.dayEndMinute {
            if isHot(plan.day, m) { if first == nil { first = m }; last = m + 60 }
            m += 60
        }
        plan.hotFrom = first
        plan.hotTo = last
    }

    private func openDays(_ s: Sight, _ days: [DayKey]) -> [DayKey] {
        days.filter { !hoursClosed(s, $0) }
    }

    private func hoursClosed(_ s: Sight, _ day: DayKey) -> Bool {
        s.hours.isClosedAllDay(weekday: DayKeys.weekday(day))
    }

    private func centroid(_ xs: [Sight]) -> Coord? {
        guard !xs.isEmpty else { return nil }
        return Coord(lat: xs.map(\.coord.lat).reduce(0, +) / Double(xs.count),
                     lon: xs.map(\.coord.lon).reduce(0, +) / Double(xs.count))
    }

    /// Wie gut passt eine Gruppe auf einen Tag? (kleiner = besser)
    private func dayScore(_ group: [Sight], _ day: DayKey, _ already: [Sight]) -> Double {
        var score = 0.0
        score += Double(group.filter { hoursClosed($0, day) }.count) * 1000
        let outdoorShare = Double(group.filter { $0.category == .outdoor }.count) / Double(max(1, group.count))
        if let t = trip.weather.feelsLike[day], t.count == 24 {
            let daytime = t[9...17]
            score += outdoorShare * (daytime.reduce(0, +) / Double(daytime.count)) * 3
        }
        if let c = centroid(group), let a = centroid(already) { score += c.distance(to: a) / 1000 * 4 }
        let total = (group + already).map(load).reduce(0, +)
        if total > dayCapacity { score += Double(total - dayCapacity) }
        // Muss-Orte lieber früh in der Reise (Puffer für Ausweichtage)
        if group.contains(where: { $0.priority == .must }) { score += Double(trip.dayIndex(day)) * 2 }
        return score
    }

    private func moveCost(_ s: Sight, _ day: DayKey, _ assigned: [DayKey: [Sight]]) -> Double {
        let others = assigned[day] ?? []
        let dist = centroid(others).map { $0.distance(to: s.coord) / 1000 } ?? 5
        let total = others.map(load).reduce(0, +) + load(s)
        return dist * 4 + Double(max(0, total - dayCapacity))
    }

    /// k-Means mit deterministischem Start (am weitesten voneinander entfernte Punkte) + Kapazitätsausgleich
    private func cluster(_ xs: [Sight], k: Int) -> [[Sight]] {
        guard k > 1 else { return [xs] }
        let lat0 = xs.map(\.coord.lat).reduce(0, +) / Double(xs.count)
        let f = cos(lat0 * .pi / 180)
        let pts = xs.map { (x: $0.coord.lon * f, y: $0.coord.lat) }
        func d2(_ a: (x: Double, y: Double), _ b: (x: Double, y: Double)) -> Double {
            (a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)
        }
        let mean = (x: pts.map(\.x).reduce(0, +) / Double(pts.count), y: pts.map(\.y).reduce(0, +) / Double(pts.count))
        var centers = [pts[pts.indices.max { d2(pts[$0], mean) < d2(pts[$1], mean) }!]]
        while centers.count < k {
            let i = pts.indices.max { a, b in
                centers.map { d2(pts[a], $0) }.min()! < centers.map { d2(pts[b], $0) }.min()!
            }!
            centers.append(pts[i])
        }
        var label = Array(repeating: 0, count: pts.count)
        for _ in 0..<20 {
            for i in pts.indices {
                label[i] = centers.indices.min { d2(pts[i], centers[$0]) < d2(pts[i], centers[$1]) }!
            }
            for c in centers.indices {
                let m = pts.indices.filter { label[$0] == c }
                guard !m.isEmpty else { continue }
                centers[c] = (x: m.map { pts[$0].x }.reduce(0, +) / Double(m.count),
                              y: m.map { pts[$0].y }.reduce(0, +) / Double(m.count))
            }
        }
        // Kapazität: überladene Gruppen geben den entferntesten Ort an die nächste Gruppe mit Platz ab
        func loadOf(_ c: Int) -> Int { pts.indices.filter { label[$0] == c }.map { load(xs[$0]) }.reduce(0, +) }
        for _ in 0..<(xs.count * 2) {
            guard let over = centers.indices.first(where: { loadOf($0) > dayCapacity }) else { break }
            let members = pts.indices.filter { label[$0] == over }
            guard members.count > 1 else { break }
            let far = members.max { d2(pts[$0], centers[over]) < d2(pts[$1], centers[over]) }!
            let targets = centers.indices.filter { $0 != over && loadOf($0) + load(xs[far]) <= dayCapacity }
            guard let to = targets.min(by: { d2(pts[far], centers[$0]) < d2(pts[far], centers[$1]) }) else { break }
            label[far] = to
        }
        return centers.indices.map { c in pts.indices.filter { label[$0] == c }.map { xs[$0] } }
    }
}
