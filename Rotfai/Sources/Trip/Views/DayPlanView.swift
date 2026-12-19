import SwiftUI

struct DayPlanView: View {
    @EnvironmentObject var trips: TripStore
    @EnvironmentObject var location: LocationService
    let tripID: UUID
    @State private var selected: DayKey?

    var body: some View {
        if let trip = trips.trip(tripID) {
            if trip.plan.isEmpty {
                VStack(spacing: 14) {
                    Spacer()
                    Image(systemName: "calendar.badge.clock").font(.system(size: 40)).foregroundStyle(Theme.secondary)
                    Text("Noch kein Plan").font(.system(size: 18, weight: .bold))
                    Text("Trag unter „Orte“ deine Wunsch-Sehenswürdigkeiten ein und tippe auf „Tage automatisch planen“.")
                        .font(.system(size: 14)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                    Spacer()
                }
                .padding(32)
            } else {
                content(trip)
            }
        }
    }

    private func currentDay(_ t: Trip) -> DayKey {
        if let s = selected, t.plan.contains(where: { $0.day == s }) { return s }
        if t.isRunning { return t.todayKey }
        return t.plan.first?.day ?? t.startDay
    }

    @ViewBuilder private func content(_ t: Trip) -> some View {
        let day = currentDay(t)
        let dp = t.plan.first { $0.day == day }
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                dayChips(t, selectedDay: day)
                if let dp {
                    dayCard(t, dp)
                    timeline(t, dp)
                    replanButton(t, dp)
                }
                if !t.unplanned.isEmpty { unplannedSection(t) }
                if let w = t.weather.fetched {
                    Text("Temperaturen: \(t.weather.forecastDays.contains(day) ? "Prognose" : "Klimamittel der Vorjahre") (Open-Meteo, Stand \(w.formatted(date: .abbreviated, time: .shortened)))."
                         + (t.isBangkok && t.travelMode == .transit ? " Bahnzeiten planmäßig, kein Live." : " Öffi-Zeiten geschätzt."))
                        .font(.system(size: 11)).foregroundStyle(Theme.secondary)
                }
            }
            .padding(16)
        }
    }

    // MARK: Tage

    private func dayChips(_ t: Trip, selectedDay: DayKey) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(t.days.enumerated()), id: \.element) { i, d in
                    let on = d == selectedDay
                    let count = t.plan.first { $0.day == d }?.visits.count ?? 0
                    Button { selected = d } label: {
                        VStack(spacing: 2) {
                            Text(DayKeys.label(d, style: "EE")).font(.system(size: 12, weight: .semibold))
                            Text(DayKeys.label(d, style: "d")).font(.system(size: 20, weight: .bold))
                            Circle().fill(count > 0 ? Color(hex: DayColors.hex(i)) : .clear).frame(width: 7, height: 7)
                        }
                        .foregroundStyle(Theme.ink)
                        .frame(width: 56, height: 66)
                        .background(on ? Theme.accent : Theme.card, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .accessibilityLabel("\(DayKeys.label(d)), \(count) Orte")
                }
            }
        }
    }

    private func dayCard(_ t: Trip, _ dp: DayPlan) -> some View {
        let km = dp.items.compactMap(\.travel).map(\.meters).reduce(0, +) / 1000
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(DayKeys.label(dp.day)) · Tag \(t.dayIndex(dp.day) + 1)").font(.system(size: 17, weight: .bold))
                Spacer()
                if let m = dp.maxFeelsLike {
                    Text("bis \(Int(m.rounded())) °C").font(.system(size: 14, weight: .bold))
                        .foregroundStyle(m >= t.heatThreshold ? Theme.accentDark : Theme.secondary)
                }
            }
            Text(summaryLine(dp, km: km))
                .font(.system(size: 13)).foregroundStyle(Theme.secondary)
            if let temps = t.weather.feelsLike[dp.day], temps.count == 24 {
                WeatherBars(temps: temps, fromHour: t.dayStartMinute / 60, toHour: min(24, (t.dayEndMinute + 59) / 60),
                            threshold: t.heatThreshold, onDark: false)
            }
        }
        .card()
    }

    private func summaryLine(_ dp: DayPlan, km: Double) -> String {
        var parts: [String] = []
        if let a = dp.hotFrom { parts.append("Heiß \(a / 60)–\((dp.hotTo ?? a) / 60) Uhr") }
        parts.append("\(dp.visits.count) Orte")
        if km > 0 { parts.append(String(format: "%.1f km unterwegs", km)) }
        return parts.joined(separator: " · ")
    }

    // MARK: Zeitleiste

    private func timeline(_ t: Trip, _ dp: DayPlan) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let base = t.basePlace {
                stopRow(time: t.dayStartMinute.clockString, title: "Start: \(base.name)", sub: nil, done: true, pause: false, toggle: nil)
            }
            ForEach(Array(dp.items.enumerated()), id: \.element.id) { idx, it in
                if let tr = it.travel {
                    legRow(t, dp, idx: idx, item: it, travel: tr)
                }
                if it.kind == .heatBreak {
                    stopRow(time: "\(it.startMinute.clockString) – \(it.endMinute.clockString)", title: "Hitzepause",
                            sub: [it.feelsLike.map { "bis \(Int($0.rounded())) °C" }, it.note].compactMap { $0 }.joined(separator: " – "),
                            done: false, pause: true, toggle: nil)
                } else if let s = t.sight(it.sightID) {
                    stopRow(time: "\(it.startMinute.clockString) – \(it.endMinute.clockString)", title: s.name,
                            sub: visitSub(s, it, day: dp.day), done: s.done, pause: false,
                            toggle: { trips.setDone(s.id, in: t.id, !s.done) })
                        .contextMenu { moveMenu(t, s) }
                }
            }
            if let back = dp.returnTravel, let base = t.basePlace {
                legRow(t, dp, idx: dp.items.count, item: nil, travel: back)
                stopRow(time: ((dp.items.last?.endMinute ?? t.dayStartMinute) + back.minutes).clockString, title: "Zurück: \(base.name)",
                        sub: nil, done: false, pause: false, toggle: nil)
            }
        }
    }

    private func visitSub(_ s: Sight, _ it: PlanItem, day: DayKey) -> String {
        var parts = [s.category.label]
        if let f = it.feelsLike { parts.append("\(Int(f.rounded())) °C") }
        if let w = s.hours.windows(weekday: DayKeys.weekday(day)).first(where: { $0.contains(it.startMinute) }), w.upperBound < 1440, !s.openingHours.isEmpty {
            parts.append("schließt \(w.upperBound.clockString)")
        }
        if s.fixedDay == day { parts.append("fixiert") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private func moveMenu(_ t: Trip, _ s: Sight) -> some View {
        Menu("Auf anderen Tag legen") {
            ForEach(t.days, id: \.self) { d in
                Button(DayKeys.label(d)) { pin(t, s, to: d) }
            }
        }
        if s.fixedDay != nil {
            Button("Fixierung lösen") { pin(t, s, to: nil) }
        }
        Button(s.done ? "Als offen markieren" : "Als erledigt markieren") { trips.setDone(s.id, in: t.id, !s.done) }
    }

    private func pin(_ t: Trip, _ s: Sight, to d: DayKey?) {
        var u = t
        if let i = u.sights.firstIndex(where: { $0.id == s.id }) {
            u.sights[i].fixedDay = d
            if d == nil { u.sights[i].fixedStartMinute = nil }
        }
        trips.update(u)
        if let d { selected = d }
        Task { await trips.plan(t.id) }
    }

    private func stopRow(time: String, title: String, sub: String?, done: Bool, pause: Bool, toggle: (() -> Void)?) -> some View {
        HStack(spacing: 12) {
            Button { toggle?() } label: {
                ZStack {
                    Circle().stroke(pause ? Theme.accent : Theme.green, lineWidth: 2)
                        .background(Circle().fill(done ? Theme.green : (pause ? Color(hex: "FFF4E3") : .white)))
                    if done { Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(.white) }
                }
                .frame(width: 28, height: 28)
                .frame(width: 44, height: 44)
            }
            .disabled(toggle == nil)
            .accessibilityLabel(done ? "Erledigt" : "Offen")
            VStack(alignment: .leading, spacing: 1) {
                Text(time).font(.system(size: 13).monospacedDigit()).foregroundStyle(Theme.secondary)
                Text(title).font(.system(size: 16, weight: .bold)).foregroundStyle(pause ? Theme.accentDark : Theme.ink)
                if let sub, !sub.isEmpty { Text(sub).font(.system(size: 13)).foregroundStyle(Theme.secondary) }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4).padding(.trailing, 12).padding(.leading, 2)
        .background(pause ? Color(hex: "FFF4E3") : Theme.card, in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder private func legRow(_ t: Trip, _ dp: DayPlan, idx: Int, item: PlanItem?, travel tr: TravelInfo) -> some View {
        let row = HStack(spacing: 8) {
            Rectangle().fill(Color(hex: "D8D3CA")).frame(width: 2).padding(.leading, 23).padding(.trailing, 6)
            VStack(alignment: .leading, spacing: 4) {
                if !tr.lines.isEmpty {
                    HStack(spacing: 4) { ForEach(tr.lines, id: \.self) { TagBadge(tag: $0) } }
                }
                HStack(spacing: 4) {
                    Image(systemName: tr.mode == .walking ? "figure.walk" : (tr.mode == .driving ? "car.fill" : "tram.fill"))
                        .font(.system(size: 11))
                    Text(tr.summary + (tr.adopted ? " · übernommen" : ""))
                }
                .font(.system(size: 13)).foregroundStyle(Theme.secondary)
            }
            .padding(.vertical, 4)
            Spacer(minLength: 0)
        }
        let fromPlace = previousPlace(t, dp, before: idx)
        let adopt: ((Journey) -> Void)? = item.map { it in
            { (j: Journey) in trips.adopt(j, trip: t.id, day: dp.day, item: it.id) }
        }
        let toPlace = item.flatMap { t.sight($0.sightID)?.place } ?? t.basePlace
        if t.isBangkok && t.travelMode == .transit, let toPlace {
            NavigationLink {
                PlannerView(request: PlanRequest(from: fromPlace, to: toPlace,
                                                 departAt: DayKeys.instant(dp.day, minute: (item?.startMinute ?? (dp.items.last?.endMinute ?? t.dayEndMinute) + tr.minutes) - tr.minutes, tz: t.timeZone)),
                            onAdopt: adopt)
            } label: {
                HStack { row; Text("Verbindungen ›").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.accentDark) }
            }
            .buttonStyle(.plain)
        } else {
            HStack {
                row
                Menu {
                    if let u = MapsLink.apple(from: tr.from, to: tr.to, mode: t.travelMode) { Link("Apple Karten", destination: u) }
                    if let u = MapsLink.google(from: tr.from, to: tr.to, mode: t.travelMode) { Link("Google Maps", destination: u) }
                } label: {
                    Text("Route ›").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.accentDark)
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
        }
    }

    private func previousPlace(_ t: Trip, _ dp: DayPlan, before idx: Int) -> Place? {
        var i = idx - 1
        while i >= 0 {
            if let s = t.sight(dp.items[i].sightID) { return s.place }
            i -= 1
        }
        return t.basePlace
    }

    // MARK: Neu planen / nicht eingeplant

    private func replanButton(_ t: Trip, _ dp: DayPlan) -> some View {
        let today = dp.day == t.todayKey
        return Button {
            trips.replanRest(t.id, day: dp.day, from: today ? location.location : nil)
        } label: {
            Text(today ? "Rest des Tages ab hier neu planen" : "Diesen Tag neu planen")
                .font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity).frame(height: 50)
                .background(Theme.ink, in: RoundedRectangle(cornerRadius: 14))
        }
        .padding(.top, 4)
    }

    private func unplannedSection(_ t: Trip) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Nicht eingeplant")
            ForEach(t.unplanned) { u in
                if let s = t.sight(u.sightID) {
                    HStack(spacing: 10) {
                        CategoryIcon(category: s.category, size: 30)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(s.name).font(.system(size: 15, weight: .semibold))
                            Text(u.reason).font(.system(size: 12)).foregroundStyle(Theme.warning)
                        }
                        Spacer()
                        Menu {
                            ForEach(t.days, id: \.self) { d in Button(DayKeys.label(d)) { pin(t, s, to: d) } }
                        } label: {
                            Text("Tag wählen").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.accentDark)
                                .frame(minHeight: 44)
                        }
                    }
                    .card(padding: 10)
                }
            }
        }
        .padding(.top, 8)
    }
}
