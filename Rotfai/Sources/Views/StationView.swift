import SwiftUI
import MapKit

struct StationView: View {
    @EnvironmentObject var store: NetworkStore
    @EnvironmentObject var saved: SavedStore
    @EnvironmentObject var settings: AppSettings
    let group: StationGroup
    @State private var pois: [MKMapItem] = []
    @State private var plan: PlanRequest?
    @State private var now = Date()
    private let timer = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                VStack(alignment: .leading, spacing: 12) {
                    departures
                    transfers
                    hours
                    nearby
                    Button { plan = PlanRequest(from: nil, to: .station(group)) } label: {
                        Text("Route hierher").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity).frame(height: 48).background(Theme.accent, in: RoundedRectangle(cornerRadius: 14))
                    }
                    Button { plan = PlanRequest(from: .station(group), to: nil) } label: {
                        Text("Route von hier").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity).frame(height: 48).background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
                    }
                }
                .padding(16)
            }
        }
        .background(Theme.bg)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { saved.toggle(group: group) } label: {
                    Image(systemName: saved.isSaved(group: group) ? "star.fill" : "star")
                }
                .accessibilityLabel(saved.isSaved(group: group) ? "Nicht mehr merken" : "Station merken")
            }
        }
        .navigationDestination(item: $plan) { PlannerView(request: $0) }
        .onReceive(timer) { now = $0 }
        .task { await loadPOIs() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(group.stations) { s in
                    if let l = store.line(s.line) { LineBadge(text: "\(s.code) \(l.badge)", line: l) }
                }
            }
            Text(group.name).font(.system(size: 28, weight: .bold, design: .rounded)).foregroundStyle(.white)
            if let th = group.nameTh { Text(th).font(.system(size: 15)).foregroundStyle(Theme.onInkSecondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18).padding(.vertical, 18)
        .background(Theme.ink)
    }

    private var departures: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Abfahrten (planmäßig)")
            ForEach(group.stations) { s in
                if let l = store.line(s.line) {
                    ForEach(StationDirections.directions(for: s, line: l, store: store), id: \.label) { dir in
                        HStack(spacing: 10) {
                            Circle().fill(Color(hex: l.color)).frame(width: 10, height: 10)
                            Text("→ \(dir.label)").font(.system(size: 14)).lineLimit(1)
                            Spacer()
                            Text(depText(l, dir)).font(.system(size: 14, weight: .bold))
                        }
                    }
                }
            }
            Text("Aus dem Takt berechnet, keine Echtzeitdaten.").font(.system(size: 12)).foregroundStyle(Theme.secondary)
        }
        .foregroundStyle(Theme.ink)
        .card()
    }

    private func depText(_ l: Line, _ dir: StationDirections) -> String {
        let deps = Schedule.nextDepartures(l, at: now, offset: dir.offset, count: 3)
        guard !deps.isEmpty else { return "Betriebsschluss" }
        return deps.map { "\(Int($0.rounded()))" }.joined(separator: " · ") + " min"
    }

    @ViewBuilder private var transfers: some View {
        let ts = group.stations.flatMap { store.transfersFrom[$0.id] ?? [] }
        if !ts.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "Umsteigen")
                ForEach(Array(ts.enumerated()), id: \.offset) { _, t in
                    if let a = store.station(t.from), let b = store.station(t.to), let la = store.line(a.line), let lb = store.line(b.line) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                LineBadge(text: la.badge, line: la)
                                Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold))
                                LineBadge(text: lb.badge, line: lb)
                                Spacer()
                                Text("ca. \(Int(t.minutes)) min").font(.system(size: 13, weight: .semibold))
                            }
                            Text(t.note + (la.fareSystem == lb.fareSystem ? " · gleiches Ticket" : " · neu bezahlen"))
                                .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                        }
                    }
                }
            }
            .foregroundStyle(Theme.ink)
            .card()
        }
    }

    private var hours: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Betriebszeit und Bezahlen")
            ForEach(group.stations) { s in
                if let l = store.line(s.line) {
                    HStack(alignment: .top) {
                        LineBadge(text: l.badge, line: l)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("ca. \(l.hours.joined(separator: "–")) Uhr").font(.system(size: 13, weight: .semibold))
                            Text(l.pay).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                        }
                    }
                }
            }
        }
        .foregroundStyle(Theme.ink)
        .card()
    }

    @ViewBuilder private var nearby: some View {
        if !pois.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "In der Umgebung")
                ForEach(pois, id: \.self) { item in
                    Button {
                        let c = item.placemark.coordinate
                        plan = PlanRequest(from: nil, to: Place(id: "poi:\(item.name ?? "")|\(c.latitude)", name: item.name ?? "Ziel",
                                                                 subtitle: group.name, lat: c.latitude, lon: c.longitude))
                    } label: {
                        HStack {
                            Text(item.name ?? "").font(.system(size: 14)).lineLimit(1)
                            Spacer()
                            let m = item.placemark.location?.distance(from: group.location) ?? 0
                            Text("\(Int((m * 1.3 / settings.metersPerMinute).rounded())) min zu Fuß")
                                .font(.system(size: 13)).foregroundStyle(Theme.secondary)
                        }
                        .foregroundStyle(Theme.ink)
                    }
                }
            }
            .card()
        }
    }

    private func loadPOIs() async {
        let req = MKLocalPointsOfInterestRequest(center: group.coordinate, radius: 700)
        req.pointOfInterestFilter = MKPointOfInterestFilter(including: [.store, .museum, .park, .hotel, .hospital, .university, .nationalPark, .stadium, .theater, .amusementPark])
        guard let items = try? await MKLocalSearch(request: req).start().mapItems else { return }
        pois = Array(items.sorted {
            ($0.placemark.location?.distance(from: group.location) ?? 0) < ($1.placemark.location?.distance(from: group.location) ?? 0)
        }.prefix(6))
    }
}
