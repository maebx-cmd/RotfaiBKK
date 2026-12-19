import SwiftUI
import MapKit

@MainActor
final class PlannerModel: ObservableObject {
    @Published var from: Place?
    @Published var to: Place?
    @Published var departNow = true
    @Published var departAt = Date()
    @Published var journeys: [Journey] = []
    @Published var rides: [RideEstimate] = []
    @Published var loadingRides = false
    @Published var computed = false
    private var task: Task<Void, Never>?

    var depart: Date { departNow ? Date() : departAt }

    func compute(store: NetworkStore, settings: AppSettings) {
        guard let from, let to, store.file != nil else { return }
        task?.cancel()
        let router = Router(store: store, settings: settings)
        let dep = depart
        journeys = router.plan(from: from, to: to, depart: dep)
        computed = true
        rides = []
        loadingRides = true
        task = Task {
            async let r = RideEstimator.estimate(from: from, to: to, depart: dep, settings: settings, store: store)
            await refineWalks()
            let est = await r
            if Task.isCancelled { return }
            rides = est
            loadingRides = false
        }
    }

    /// Erste und letzte Meile über Apple-Maps-Fußwege präzisieren.
    private func refineWalks() async {
        for ji in journeys.indices.prefix(4) {
            for li in journeys[ji].legs.indices where journeys[ji].legs[li].kind == .walk {
                if Task.isCancelled { return }
                let leg = journeys[ji].legs[li]
                guard leg.meters > 80 else { continue }
                if let r = await RideEstimator.walk(from: leg.fromCoord, to: leg.toCoord), ji < journeys.count, li < journeys[ji].legs.count {
                    journeys[ji].legs[li].minutes = r.expectedTravelTime / 60
                    journeys[ji].legs[li].meters = r.distance
                    let pts = r.polyline.points()
                    journeys[ji].legs[li].walkPath = (0..<r.polyline.pointCount).map { pts[$0].coordinate }
                    journeys[ji].retime()
                }
            }
        }
        // nach der Präzisierung neu sortieren (Fußweg zuletzt)
        let transit = journeys.filter { !$0.isWalkOnly }.sorted { $0.totalMinutes < $1.totalMinutes }
        let walk = journeys.filter { $0.isWalkOnly }
        journeys = transit + walk
    }
}

struct PlannerView: View {
    @EnvironmentObject var store: NetworkStore
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var location: LocationService
    @EnvironmentObject var saved: SavedStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = PlannerModel()
    @State private var picking: PickTarget?
    @State private var showTime = false
    let request: PlanRequest
    /// Aus dem Tagesplan geöffnet: gewählte Verbindung dort übernehmen
    var onAdopt: ((Journey) -> Void)? = nil

    enum PickTarget: String, Identifiable { case from, to; var id: String { rawValue } }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                content.padding(16)
            }
        }
        .background(Theme.bg)
        .ignoresSafeArea(edges: .top)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $picking) { t in
            PlaceSearchView(title: t == .from ? "Start" : "Ziel", allowCurrentLocation: true) { p in
                if t == .from { model.from = p } else { model.to = p }
                recompute()
            }
        }
        .sheet(isPresented: $showTime) { timeSheet.presentationDetents([.medium]) }
        .onAppear {
            guard model.from == nil && model.to == nil else { return }
            model.from = request.from ?? location.location.map { .current($0.coordinate) }
            model.to = request.to
            if let d = request.departAt, d > Date().addingTimeInterval(-600) {
                model.departNow = false
                model.departAt = d
            }
            if model.from == nil { picking = .from } else if model.to == nil { picking = .to }
            recompute()
        }
        .onChange(of: location.location) { _, new in
            if model.from == nil, let l = new { model.from = .current(l.coordinate); recompute() }
        }
    }

    private func recompute() { model.compute(store: store, settings: settings) }

    // MARK: Kopf
    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Zurück")
                VStack(spacing: 0) {
                    fieldRow(dot: Circle().fill(.white).frame(width: 8, height: 8), text: model.from?.name ?? "Start wählen",
                             bold: false) { picking = .from }
                    Rectangle().fill(Theme.inkLine).frame(height: 1)
                    fieldRow(dot: RoundedRectangle(cornerRadius: 2).fill(Theme.accent).frame(width: 8, height: 8),
                             text: model.to?.name ?? "Ziel wählen", bold: true) { picking = .to }
                }
                .padding(.horizontal, 12)
                .background(Theme.inkSoft, in: RoundedRectangle(cornerRadius: 12))
                Button {
                    let a = model.from
                    model.from = model.to
                    model.to = a
                    recompute()
                } label: {
                    Image(systemName: "arrow.up.arrow.down").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Start und Ziel tauschen")
            }
            HStack(spacing: 8) {
                Button { showTime = true } label: {
                    Text(model.departNow ? "Jetzt losfahren" : "Ab \(Fmt.time(model.departAt))")
                        .font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.ink)
                        .padding(.horizontal, 12).frame(height: 32)
                        .background(Theme.accent, in: Capsule())
                }
                if let to = model.to, !to.isCurrentLocation {
                    Button { saved.toggle(place: to) } label: {
                        Label(saved.isSaved(place: to) ? "Gemerkt" : "Ziel merken",
                              systemImage: saved.isSaved(place: to) ? "star.fill" : "star")
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 12).frame(height: 32)
                            .overlay(Capsule().stroke(Theme.inkLine))
                    }
                }
            }
            .padding(.leading, 52)
        }
        .padding(.horizontal, 12)
        .padding(.top, 56)
        .padding(.bottom, 16)
        .background(Theme.ink)
    }

    private func fieldRow<D: View>(dot: D, text: String, bold: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                dot
                Text(text).font(.system(size: 14, weight: bold ? .semibold : .regular)).foregroundStyle(.white).lineLimit(1)
                Spacer()
            }
            .frame(height: 40)
        }
    }

    private var timeSheet: some View {
        NavigationStack {
            Form {
                Toggle("Jetzt", isOn: $model.departNow)
                if !model.departNow {
                    DatePicker("Abfahrt (Bangkok-Zeit)", selection: $model.departAt)
                        .environment(\.timeZone, Bangkok.timeZone)
                }
            }
            .navigationTitle("Abfahrt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { showTime = false; recompute() }
                }
            }
        }
    }

    // MARK: Inhalt
    @ViewBuilder private var content: some View {
        if model.from == nil || model.to == nil {
            Text("Start und Ziel wählen – Station, Ort oder Adresse.")
                .font(.system(size: 15)).foregroundStyle(Theme.secondary).card()
        } else if model.computed {
            VStack(alignment: .leading, spacing: 10) {
                let transit = model.journeys.filter { !$0.isWalkOnly }
                SectionLabel(text: "Bahn")
                if transit.isEmpty {
                    Text("Keine sinnvolle Bahnverbindung gefunden. Für Busse Google Maps oder Apple Maps nutzen.")
                        .font(.system(size: 14)).foregroundStyle(Theme.secondary).card()
                }
                ForEach(transit) { j in
                    NavigationLink { JourneyDetailView(journey: j, from: model.from!, to: model.to!) } label: {
                        JourneyCard(journey: j, highlighted: j.id == transit.first?.id)
                    }
                    if let onAdopt {
                        Button {
                            onAdopt(j)
                            dismiss()
                        } label: {
                            Label("In den Tagesplan übernehmen", systemImage: "calendar.badge.plus")
                                .font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                                .frame(maxWidth: .infinity).frame(height: 44)
                                .background(Theme.ink, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }
                if let w = model.journeys.first(where: { $0.isWalkOnly }) {
                    NavigationLink { JourneyDetailView(journey: w, from: model.from!, to: model.to!) } label: {
                        HStack {
                            Image(systemName: "figure.walk").frame(width: 28)
                            Text("Zu Fuß").font(.system(size: 15, weight: .semibold))
                            Spacer()
                            Text("\(Fmt.minutes(w.totalMinutes)) · \(Fmt.meters(w.legs.first?.meters ?? 0))")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundStyle(Theme.ink)
                        .card()
                    }
                }

                SectionLabel(text: "Statt Bahn (Schätzung)").padding(.top, 6)
                rideCard
                if let best = transit.first, !model.rides.isEmpty {
                    PriceComparison(rail: best.fare, rides: model.rides)
                }
                Text("Grab-Preise sind Schätzspannen ohne Gewähr, keine Buchung in der App. Sätze anpassbar in den Einstellungen.")
                    .font(.system(size: 11)).foregroundStyle(Theme.secondary)
            }
        }
    }

    @ViewBuilder private var rideCard: some View {
        if model.loadingRides {
            HStack { ProgressView(); Text("Fahrzeit über Apple Maps …").font(.system(size: 14)).foregroundStyle(Theme.secondary) }.card()
        } else {
            VStack(spacing: 12) {
                ForEach(Array(model.rides.enumerated()), id: \.element.id) { i, r in
                    if i > 0 { Rectangle().fill(Theme.separator).frame(height: 1) }
                    HStack(spacing: 12) {
                        Image(systemName: r.kind == .car ? "car.fill" : "scooter")
                            .font(.system(size: 18)).foregroundStyle(Theme.green)
                            .frame(width: 40, height: 40).background(Theme.greenSoft, in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.kind.rawValue).font(.system(size: 15, weight: .bold))
                            Text(r.notes.joined(separator: " · ")).font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(2)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(Fmt.minuteRange(r.minutesLow, r.minutesHigh)).font(.system(size: 15, weight: .bold))
                            Text(Fmt.bahtRange(r.fareLow, r.fareHigh)).font(.system(size: 13, weight: .semibold))
                        }
                    }
                    .foregroundStyle(Theme.ink)
                }
            }
            .card()
        }
    }
}

struct JourneyCard: View {
    let journey: Journey
    var highlighted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(Fmt.minutes(journey.totalMinutes)).font(.system(size: highlighted ? 26 : 22, weight: .bold, design: .rounded))
                ForEach(journey.tags, id: \.self) { t in
                    Text(t).font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.green)
                }
                Spacer()
                Text((journey.fareEstimate ? "ca. " : "") + Fmt.baht(journey.fare)).font(.system(size: 17, weight: .bold))
            }
            LegStrip(journey: journey)
            HStack(spacing: 4) {
                Text("\(Fmt.time(journey.depart)) → \(Fmt.time(journey.arrive))")
                Text("·")
                Text(journey.transferCount == 0 ? "ohne Umstieg" : "\(journey.transferCount) Umstieg\(journey.transferCount > 1 ? "e" : "")")
                Text("·")
                Text("\(Int(journey.walkMinutes.rounded())) min zu Fuß")
            }
            .font(.system(size: 13)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.8)
            if !journey.closedLines.isEmpty {
                Label("Außerhalb der Betriebszeit: \(journey.closedLines.map(\.name).joined(separator: ", "))",
                      systemImage: "moon.zzz.fill")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.warning)
            }
        }
        .foregroundStyle(Theme.ink)
        .card()
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(highlighted ? Theme.accent : .clear, lineWidth: 2))
    }
}

struct LegStrip: View {
    let journey: Journey

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(journey.legs.enumerated()), id: \.element.id) { i, leg in
                switch leg.kind {
                case .ride:
                    if let l = leg.line { LineBadge(text: l.badge, line: l) }
                case .walk:
                    if leg.minutes >= 1 {
                        HStack(spacing: 1) {
                            Image(systemName: "figure.walk").font(.system(size: 12))
                            Text("\(Int(leg.minutes.rounded()))").font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(Theme.secondary)
                    }
                case .transfer:
                    EmptyView()
                }
                if i < journey.legs.count - 1 && leg.kind == .ride {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(Color(hex: "9AA0A8"))
                }
            }
        }
        .lineLimit(1)
    }
}

struct PriceComparison: View {
    let rail: Int
    let rides: [RideEstimate]

    var body: some View {
        let rows: [PriceRow] = [PriceRow(label: "Bahn", value: rail, color: Theme.accent)] +
            rides.map { PriceRow(label: $0.kind == .car ? "Car" : "Bike", value: $0.fareMid,
                                 color: $0.kind == .car ? Theme.green : Color(hex: "8FB8A0")) }
        let maxV = Double(max(1, rows.map(\.value).max() ?? 1))
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Preis im Vergleich")
            ForEach(rows) { r in
                HStack(spacing: 8) {
                    Text(r.label).font(.system(size: 12)).frame(width: 44, alignment: .leading)
                    GeometryReader { geo in
                        RoundedRectangle(cornerRadius: 5).fill(r.color)
                            .frame(width: max(10, geo.size.width * Double(r.value) / maxV), height: 10)
                            .frame(maxHeight: .infinity, alignment: .center)
                    }
                    .frame(height: 14)
                    Text(Fmt.baht(r.value)).font(.system(size: 12, weight: .bold)).frame(width: 52, alignment: .trailing)
                }
            }
        }
        .foregroundStyle(Theme.ink)
        .card(padding: 12)
    }
}

struct PriceRow: Identifiable {
    let label: String
    let value: Int
    let color: Color
    var id: String { label }
}
