import SwiftUI
import MapKit

struct JourneyDetailView: View {
    @EnvironmentObject var store: NetworkStore
    let journey: Journey
    let from: Place
    let to: Place
    @State private var position: MapCameraPosition = .automatic
    @State private var expanded: Set<UUID> = []

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                map.frame(height: 260)
                summary
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(journey.legs) { leg in legRow(leg) }
                    HStack(alignment: .top, spacing: 12) {
                        Text(Fmt.time(journey.arrive)).font(.system(size: 13, weight: .bold)).frame(width: 46, alignment: .leading)
                        Color.clear.frame(width: 4)
                        Text(to.name).font(.system(size: 15, weight: .bold))
                    }
                    if !journey.fareParts.isEmpty { fareBox.padding(.top, 16) }
                }
                .foregroundStyle(Theme.ink)
                .padding(18)
            }
        }
        .background(Theme.bg)
        .navigationTitle("Route")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var map: some View {
        Map(position: $position) {
            ForEach(journey.rides) { leg in
                MapPolyline(coordinates: leg.stations.map(\.coordinate))
                    .stroke(Color(hex: leg.line?.color ?? "888888"), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            }
            ForEach(journey.legs.filter { $0.kind != .ride }) { leg in
                MapPolyline(coordinates: leg.walkPath ?? [leg.fromCoord, leg.toCoord])
                    .stroke(Theme.secondary, style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [2, 7]))
            }
            ForEach(endpoints) { s in
                Annotation(s.name, coordinate: s.coordinate) {
                    Circle().fill(.white).overlay(Circle().stroke(Theme.ink, lineWidth: 3)).frame(width: 12, height: 12)
                }
            }
            Marker(from.name, systemImage: "figure.walk", coordinate: from.coordinate).tint(Theme.ink)
            Marker(to.name, systemImage: "flag.fill", coordinate: to.coordinate).tint(Theme.accentDark)
            UserAnnotation()
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
    }

    private var endpoints: [Station] {
        var res: [Station] = []
        for leg in journey.rides {
            for s in [leg.stations.first, leg.stations.last].compactMap({ $0 }) where !res.contains(s) { res.append(s) }
        }
        return res
    }

    private var summary: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(Fmt.minutes(journey.totalMinutes)).font(.system(size: 24, weight: .bold, design: .rounded))
                Text("\(Fmt.time(journey.depart)) → an \(Fmt.time(journey.arrive))" + (journey.fareParts.isEmpty ? "" : " · " + (journey.fareEstimate ? "ca. " : "") + Fmt.baht(journey.fare)))
                    .font(.system(size: 13)).foregroundStyle(Theme.onInkSecondary)
            }
            Spacer()
            Button {
                let item = MKMapItem(placemark: MKPlacemark(coordinate: to.coordinate))
                item.name = to.name
                item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeTransit])
            } label: {
                Text("In Karten").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.ink)
                    .padding(.horizontal, 14).frame(height: 40).background(Theme.accent, in: Capsule())
            }
            .accessibilityHint("Öffnet die Route in Apple Karten, etwa für Busse")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18).padding(.vertical, 14)
        .background(Theme.ink)
    }

    @ViewBuilder private func legRow(_ leg: Leg) -> some View {
        switch leg.kind {
        case .walk:
            timelineRow(time: leg.start, bar: AnyView(dashedBar)) {
                Text(leg.fromName).font(.system(size: 15, weight: .bold))
                Text("\(Int(leg.minutes.rounded())) min zu Fuß · \(Fmt.meters(leg.meters))" + (leg.walkPath == nil ? " (Luftlinie geschätzt)" : ""))
                    .font(.system(size: 13)).foregroundStyle(Theme.secondary)
            }
        case .transfer:
            timelineRow(time: leg.start, bar: AnyView(dashedBar)) {
                Text("\(leg.fromName) · umsteigen").font(.system(size: 15, weight: .bold))
                Text("\(Int(leg.minutes.rounded())) min · \(leg.note)").font(.system(size: 13)).foregroundStyle(Theme.secondary)
            }
        case .ride:
            if let line = leg.line {
                timelineRow(time: leg.start.addingTimeInterval(leg.wait * 60),
                            bar: AnyView(RoundedRectangle(cornerRadius: 2).fill(Color(hex: line.color)).frame(width: 4))) {
                    HStack(spacing: 8) {
                        LineBadge(text: line.badge, line: line)
                        Text("→ \(direction(leg))").font(.system(size: 15, weight: .bold)).lineLimit(1)
                    }
                    Text("ab \(leg.fromName) · \(leg.stops) Station\(leg.stops == 1 ? "" : "en") · \(Int(leg.minutes.rounded())) min")
                        .font(.system(size: 13)).foregroundStyle(Theme.secondary)
                    Text("Takt ca. alle \(Int(Schedule.headway(line, at: leg.start).rounded())) min · Wartezeit ~\(Int(leg.wait.rounded())) min eingerechnet")
                        .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    Text(line.pay).font(.system(size: 13, weight: .semibold))
                    if leg.stops > 1 {
                        Button {
                            if expanded.contains(leg.id) { expanded.remove(leg.id) } else { expanded.insert(leg.id) }
                        } label: {
                            Text(expanded.contains(leg.id) ? "Zwischenhalte ausblenden" : "\(leg.stops - 1) Zwischenhalte anzeigen")
                                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accentDark)
                        }
                        if expanded.contains(leg.id) {
                            ForEach(leg.stations.dropFirst().dropLast()) { s in
                                Text("· \(s.name)").font(.system(size: 13)).foregroundStyle(Theme.secondary)
                            }
                        }
                    }
                    Text("aus bei \(leg.toName)").font(.system(size: 13, weight: .semibold)).padding(.top, 2)
                    if !Schedule.isOperating(line, at: leg.start) {
                        Label("Fährt um diese Zeit nicht (\(line.hours.joined(separator: "–")))", systemImage: "moon.zzz.fill")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.warning)
                    }
                }
            }
        }
    }

    private var dashedBar: some View {
        VerticalLine().stroke(Color(hex: "9AA0A8"), style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [2, 7]))
    }

    private func timelineRow<C: View>(time: Date, bar: AnyView, @ViewBuilder content: () -> C) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(Fmt.time(time)).font(.system(size: 13, weight: .bold)).frame(width: 46, alignment: .leading).padding(.top, 2)
            bar.frame(width: 4)
            VStack(alignment: .leading, spacing: 4) { content() }
                .padding(.bottom, 16)
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func direction(_ leg: Leg) -> String {
        guard let line = leg.line, leg.stations.count >= 2 else { return leg.toName }
        let codes = line.stations
        let a = codes.firstIndex(of: leg.stations[0].code)
        let b = codes.firstIndex(of: leg.stations[1].code)
        if let a, let b {
            let target = b > a ? codes.last! : codes.first!
            return store.station("\(line.id):\(target)")?.name ?? leg.toName
        }
        return leg.toName
    }

    private var fareBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Fahrpreis")
            ForEach(journey.fareParts) { p in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(p.label).font(.system(size: 14, weight: .semibold))
                        Text(p.pay).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                    Text((p.estimate ? "ca. " : "") + Fmt.baht(p.amount)).font(.system(size: 14, weight: .bold))
                }
            }
            if journey.fareParts.count > 1 {
                Text("Getrennte Systeme: an jedem Umstieg neu bezahlen.").font(.system(size: 12)).foregroundStyle(Theme.secondary)
            }
        }
        .card()
    }
}

struct VerticalLine: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY + 4))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - 4))
        return p
    }
}
