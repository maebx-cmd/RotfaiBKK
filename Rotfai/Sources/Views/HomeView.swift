import SwiftUI
import CoreLocation

struct PlanRequest: Identifiable, Hashable {
    let id = UUID()
    var from: Place?
    var to: Place?
    /// Abfahrt zu einer festen Zeit (z. B. aus dem Tagesplan)
    var departAt: Date? = nil
}

struct HomeView: View {
    @EnvironmentObject var store: NetworkStore
    @EnvironmentObject var location: LocationService
    @EnvironmentObject var saved: SavedStore
    @State private var plan: PlanRequest?
    @State private var showSettings = false
    @State private var pickHome = false

    private let quickTargets: [[String]] = [
        ["arl:A1", "Suvarnabhumi", "Flughafen BKK · ARL"],
        ["srt_dark_red:RN08", "Don Mueang", "Flughafen DMK · SRT Red"],
        ["bts_sukhumvit:CEN", "Siam", "Shopping · BTS"],
        ["mrt_blue:BL13", "Chatuchak", "Wochenendmarkt · MRT/BTS"],
        ["bts_gold:G2", "ICONSIAM", "BTS Gold Line"],
        ["mrt_blue:BL31", "Sanam Chai", "Wat Pho · Grand Palace"],
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    header
                    VStack(alignment: .leading, spacing: 12) {
                        if let err = store.loadError {
                            Text(err).foregroundStyle(Theme.warning).card()
                        }
                        nearby
                        Text("Ziele").font(.system(size: 18, weight: .bold)).padding(.top, 6)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(quickTargets, id: \.self) { t in
                                if let st = store.station(t[0]), let g = store.group(of: st.id) {
                                    Button {
                                        plan = PlanRequest(from: nil, to: Place(id: "station:\(g.id)", name: t[1], subtitle: t[2],
                                                                                 lat: st.lat, lon: st.lon))
                                    } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(t[1]).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.ink)
                                            Text(t[2]).font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(1)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(12)
                                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
                                    }
                                }
                            }
                        }
                        Text(store.file?.source ?? "")
                            .font(.system(size: 11)).foregroundStyle(Theme.secondary).padding(.top, 8)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                }
            }
            .background(Theme.bg)
            .ignoresSafeArea(edges: .top)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $plan) { req in PlannerView(request: req) }
            .navigationDestination(for: StationGroup.self) { g in StationView(group: g) }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $pickHome) {
                PlaceSearchView(title: "Hotel / Zuhause festlegen") { p in saved.home = p }
            }
            .onAppear { location.start() }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                HStack(spacing: 10) {
                    Image(systemName: "tram.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 34, height: 34)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 10))
                    Text("Rotfai").font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(.white)
                }
                Spacer()
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape").font(.system(size: 18)).foregroundStyle(.white)
                        .frame(width: 44, height: 44).background(Theme.inkSoft, in: Circle())
                }
                .accessibilityLabel("Einstellungen")
            }
            Button { plan = PlanRequest(from: nil, to: nil) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondary)
                    Text("Wohin?").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                    Spacer()
                }
                .padding(.horizontal, 16).frame(height: 54)
                .background(.white, in: RoundedRectangle(cornerRadius: 14))
            }
            HStack(spacing: 10) {
                Button {
                    if let h = saved.home { plan = PlanRequest(from: nil, to: h) } else { pickHome = true }
                } label: {
                    shortcut(title: "Hotel", value: saved.home?.name ?? "Festlegen")
                }
                .contextMenu { Button("Ändern") { pickHome = true } }
                Button {
                    if let st = store.station("arl:A1") {
                        plan = PlanRequest(from: nil, to: Place(id: "station:arl", name: "Suvarnabhumi Airport", subtitle: "BKK",
                                                                 lat: st.lat, lon: st.lon))
                    }
                } label: { shortcut(title: "Flughafen", value: "BKK · Suvarnabhumi") }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 64)
        .padding(.bottom, 22)
        .background(Theme.ink)
    }

    private func shortcut(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.onInkSecondary)
            Text(value).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(Theme.inkSoft, in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder private var nearby: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("In der Nähe").font(.system(size: 18, weight: .bold))
            Spacer()
            Text("planmäßig, kein Live").font(.system(size: 12)).foregroundStyle(Theme.secondary)
        }
        if let loc = location.location {
            let groups = store.nearbyGroups(loc, within: 2500, limit: 3)
            if groups.isEmpty {
                Text("Keine Bahnstation im Umkreis von 2,5 km.").font(.system(size: 14)).foregroundStyle(Theme.secondary).card()
            }
            ForEach(groups) { n in
                NavigationLink(value: n.group) { NearbyCard(group: n.group, meters: n.meters) }
            }
        } else if location.isDenied {
            Text("Ortung ist aus. Start und Ziel kannst du über „Wohin?“ manuell suchen.")
                .font(.system(size: 14)).foregroundStyle(Theme.secondary).card()
        } else {
            Text("Standort wird ermittelt …").font(.system(size: 14)).foregroundStyle(Theme.secondary).card()
        }
    }
}

struct NearbyCard: View {
    @EnvironmentObject var store: NetworkStore
    @EnvironmentObject var settings: AppSettings
    let group: StationGroup
    let meters: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                ForEach(group.stations) { s in
                    if let l = store.line(s.line) { LineBadge(text: s.code, line: l) }
                }
                Text(group.name).font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer()
                Text("\(Int((meters * 1.3 / settings.metersPerMinute).rounded())) min").font(.system(size: 13)).foregroundStyle(Theme.secondary)
            }
            ForEach(group.stations.prefix(2)) { s in
                if let l = store.line(s.line) {
                    ForEach(StationDirections.directions(for: s, line: l, store: store).prefix(2), id: \.label) { dir in
                        HStack {
                            Text("→ \(dir.label)").font(.system(size: 14)).foregroundStyle(Theme.ink).lineLimit(1)
                            Spacer()
                            Text(dir.summary(line: l)).font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.ink)
                        }
                    }
                }
            }
        }
        .card()
    }
}

/// Fahrtrichtungen an einer Station (Endstationen).
struct StationDirections {
    let label: String
    let offset: Double

    func summary(line: Line) -> String {
        let deps = Schedule.nextDepartures(line, at: .now, offset: offset, count: 2)
        guard !deps.isEmpty else { return "Betriebsschluss" }
        return deps.map { "\(Int($0.rounded()))" }.joined(separator: " · ") + " min"
    }

    @MainActor
    static func directions(for s: Station, line: Line, store: NetworkStore) -> [StationDirections] {
        let codes = line.stations
        guard let i = codes.firstIndex(of: s.code) else {
            // Station auf einem Ast
            return [StationDirections(label: line.termini.first ?? "", offset: 0)]
        }
        var res: [StationDirections] = []
        let firstName = store.station("\(line.id):\(codes.first!)")?.name ?? ""
        let lastName = store.station("\(line.id):\(codes.last!)")?.name ?? ""
        if i < codes.count - 1 { res.append(StationDirections(label: line.id == "mrt_blue" ? "\(lastName) (Ring)" : lastName, offset: Double(i) * 0.7)) }
        if i > 0 { res.append(StationDirections(label: firstName, offset: Double(codes.count - i) * 0.9)) }
        return res
    }
}
