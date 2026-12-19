import SwiftUI
import MapKit

struct LinesView: View {
    @EnvironmentObject var store: NetworkStore
    @State private var mode = 0

    private struct LineSection: Identifiable {
        let title: String
        let systems: [String]
        var id: String { title }
    }

    private let sections: [LineSection] = [
        LineSection(title: "BTS Skytrain · Rabbit Card", systems: ["bts", "gold"]),
        LineSection(title: "MRT · Kreditkarte kontaktlos", systems: ["mrt_blue", "mrt_purple", "mrt_yellow", "mrt_pink"]),
        LineSection(title: "SRT · Flughäfen", systems: ["arl", "srt_red"]),
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Linien").font(.system(size: 26, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    Picker("Ansicht", selection: $mode) {
                        Text("Liste").tag(0)
                        Text("Netzplan").tag(1)
                        Text("Tarife").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .colorScheme(.dark)
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 14)
                .background(Theme.ink)

                switch mode {
                case 0: list
                case 1: NetworkMapView()
                default: fares
                }
            }
            .background(Theme.bg)
            .toolbarBackground(Theme.ink, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .navigationDestination(for: Line.self) { LineDetailView(line: $0) }
            .navigationDestination(for: StationGroup.self) { StationView(group: $0) }
        }
    }

    private func lines(_ systems: [String]) -> [Line] { store.lines.filter { systems.contains($0.system) } }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(sections) { sec in
                    SectionLabel(text: sec.title).padding(.top, 6)
                    VStack(spacing: 0) {
                        ForEach(lines(sec.systems)) { l in
                            NavigationLink(value: l) { LineRow(line: l) }
                            if l.id != lines(sec.systems).last?.id { Rectangle().fill(Theme.separator).frame(height: 1) }
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 4)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
                }
                Text("Orange Line noch nicht in Betrieb. Keine Buslinien – dafür Google Maps oder Apple Maps.")
                    .font(.system(size: 12)).foregroundStyle(Theme.secondary).padding(.top, 4)
            }
            .padding(16)
        }
    }

    private var fares: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(store.lines) { l in
                    VStack(alignment: .leading, spacing: 6) {
                        LineBadge(text: l.badge, line: l)
                        Text(Fares.describe(l)).font(.system(size: 14))
                        Text(l.pay).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    }
                    .foregroundStyle(Theme.ink)
                    .card()
                }
                Text("Normaltarife für Erwachsene, Stand Dez. 2026. Die 17–45-฿-Obergrenze ab 1.1.2027 gilt nur für registrierte Thai-Staatsbürger. Zwischen getrennten Systemen (z. B. BTS ↔ MRT) wird jeweils neu bezahlt.")
                    .font(.system(size: 12)).foregroundStyle(Theme.secondary)
            }
            .padding(16)
        }
    }
}

struct LineRow: View {
    @EnvironmentObject var store: NetworkStore
    let line: Line

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 3).fill(Color(hex: line.color)).frame(width: 6, height: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(line.name).font(.system(size: 15, weight: .bold))
                Text(line.termini.joined(separator: " – ")).font(.system(size: 12)).foregroundStyle(Theme.secondary)
            }
            Spacer()
            Text("\(line.stations.count + line.branches.map(\.stations.count).reduce(0, +)) Stationen")
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondary)
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondary)
        }
        .foregroundStyle(Theme.ink)
        .padding(.vertical, 10)
    }
}

struct LineDetailView: View {
    @EnvironmentObject var store: NetworkStore
    let line: Line

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(Fares.describe(line)).font(.system(size: 14))
                    Text("Betrieb ca. \(line.hours.joined(separator: "–")) · Takt \(Int(line.headway.peak))–\(Int(line.headway.night)) min")
                        .font(.system(size: 13)).foregroundStyle(Theme.secondary)
                    Text(line.pay).font(.system(size: 13)).foregroundStyle(Theme.secondary)
                }
            }
            Section("Stationen") { stationRows(store.stations(of: line)) }
            ForEach(Array(store.branchStations(of: line).enumerated()), id: \.offset) { _, br in
                Section("Ast") { stationRows(br) }
            }
        }
        .navigationTitle(line.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func stationRows(_ stations: [Station]) -> some View {
        ForEach(stations) { s in
            if let g = store.group(of: s.id) {
                NavigationLink(value: g) {
                    HStack(spacing: 12) {
                        Circle().fill(.white).overlay(Circle().stroke(Color(hex: line.color), lineWidth: 3)).frame(width: 14, height: 14)
                        Text(s.code).font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(Theme.secondary).frame(width: 40, alignment: .leading)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(s.name).font(.system(size: 15))
                            if let th = s.nameTh { Text(th).font(.system(size: 12)).foregroundStyle(Theme.secondary) }
                        }
                        Spacer()
                        HStack(spacing: 3) {
                            ForEach(g.stations.filter { $0.line != line.id }) { o in
                                if let l = store.line(o.line) {
                                    Circle().fill(Color(hex: l.color)).frame(width: 10, height: 10)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

struct NetworkMapView: View {
    @EnvironmentObject var store: NetworkStore
    @State private var position: MapCameraPosition = .region(MKCoordinateRegion(
        center: .init(latitude: 13.76, longitude: 100.55), latitudinalMeters: 32_000, longitudinalMeters: 32_000))
    @State private var selected: StationGroup?

    private var segments: [MapSegment] {
        var res: [MapSegment] = []
        for l in store.lines {
            res.append(MapSegment(id: l.id, color: l.color, coords: store.stations(of: l).map(\.coordinate)))
            for (i, br) in store.branchStations(of: l).enumerated() {
                let from = l.branches[i].from
                let start = store.station("\(l.id):\(from)").map { [$0.coordinate] } ?? []
                res.append(MapSegment(id: "\(l.id)-br\(i)", color: l.color, coords: start + br.map(\.coordinate)))
            }
            if l.id == "mrt_blue", let a = store.station("mrt_blue:BL32"), let b = store.station("mrt_blue:BL01") {
                res.append(MapSegment(id: "blue-loop", color: l.color, coords: [a.coordinate, b.coordinate]))
            }
        }
        return res
    }

    var body: some View {
        Map(position: $position) {
            ForEach(segments) { seg in
                MapPolyline(coordinates: seg.coords).stroke(Color(hex: seg.color), lineWidth: 4)
            }
            ForEach(store.groups) { g in
                Annotation(g.name, coordinate: g.coordinate, anchor: .center) {
                    Button { selected = g } label: {
                        Circle().fill(.white).overlay(Circle().stroke(Theme.ink, lineWidth: g.stations.count > 1 ? 3 : 2))
                            .frame(width: g.stations.count > 1 ? 12 : 8, height: g.stations.count > 1 ? 12 : 8)
                    }
                }
                .annotationTitles(.hidden)
            }
            UserAnnotation()
        }
        .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
        .sheet(item: $selected) { g in
            NavigationStack { StationView(group: g) }.presentationDetents([.medium, .large])
        }
    }
}

struct MapSegment: Identifiable {
    let id: String
    let color: String
    let coords: [CLLocationCoordinate2D]
}
