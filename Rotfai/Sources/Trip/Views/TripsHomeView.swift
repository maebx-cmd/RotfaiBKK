import SwiftUI

/// Start-Tab: heutiger nächster Halt + alle Reisen
struct TripsHomeView: View {
    @EnvironmentObject var trips: TripStore
    @EnvironmentObject var location: LocationService
    @State private var newTrip = false
    @State private var editing: Trip?
    @State private var confirmDelete: Trip?
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 0) {
                    header
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Meine Reisen").font(.system(size: 18, weight: .bold))
                            Spacer()
                            Button { newTrip = true } label: {
                                Label("Neue Reise", systemImage: "plus").font(.system(size: 15, weight: .semibold))
                            }
                        }
                        if trips.trips.isEmpty {
                            Text("Noch keine Reise. Leg eine an, trag deine Wunsch-Sehenswürdigkeiten ein und lass die Tage planen.")
                                .font(.system(size: 14)).foregroundStyle(Theme.secondary).card()
                        }
                        ForEach(trips.trips.sorted { $0.startDay < $1.startDay }) { t in
                            NavigationLink(value: t.id) { TripCard(trip: t) }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button { editing = t } label: { Label("Bearbeiten", systemImage: "pencil") }
                                    Button(role: .destructive) { confirmDelete = t } label: { Label("Löschen", systemImage: "trash") }
                                }
                        }
                    }
                    .padding(16)
                }
            }
            .background(Theme.bg)
            .ignoresSafeArea(edges: .top)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: UUID.self) { id in TripDetailView(tripID: id) }
            .sheet(isPresented: $newTrip) {
                TripEditorView(existing: nil) { t in
                    trips.update(t)
                    path.append(t.id)
                }
            }
            .sheet(item: $editing) { t in TripEditorView(existing: t) { trips.update($0) } }
            .confirmationDialog("Reise löschen?", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
                                titleVisibility: .visible) {
                Button("„\(confirmDelete?.name ?? "")“ löschen", role: .destructive) {
                    if let t = confirmDelete { trips.delete(t.id) }
                    confirmDelete = nil
                }
            } message: { Text("Orte und Plan dieser Reise werden entfernt. Das lässt sich nicht rückgängig machen.") }
            .onAppear { location.start() }
        }
    }

    // MARK: Kopf mit „Heute“

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "suitcase.fill")
                    .font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.ink)
                    .frame(width: 34, height: 34)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 10))
                Text("Reiseplaner").font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(.white)
                Spacer()
            }
            if let t = trips.current {
                today(t)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 64)
        .padding(.bottom, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.ink)
    }

    @ViewBuilder private func today(_ t: Trip) -> some View {
        if t.isRunning, let dp = t.plan.first(where: { $0.day == t.todayKey }) {
            let now = DayKeys.nowMinute(in: t.timeZone)
            let next = dp.visits.first { it in !(t.sight(it.sightID)?.done ?? true) && it.endMinute > now }
            Text("HEUTE · \(DayKeys.label(t.todayKey).uppercased()) · TAG \(t.dayIndex(t.todayKey) + 1) VON \(t.days.count)")
                .font(.system(size: 12, weight: .bold)).tracking(0.6).foregroundStyle(Theme.onInkSecondary)
            if let next, let s = t.sight(next.sightID) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Nächster Halt").font(.system(size: 13)).foregroundStyle(Theme.onInkSecondary)
                        Spacer()
                        Text(next.startMinute.clockString).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.accent)
                    }
                    Text(s.name).font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
                    if let tr = next.travel {
                        HStack(spacing: 4) {
                            ForEach(tr.lines, id: \.self) { TagBadge(tag: $0) }
                            Text(tr.summary).font(.system(size: 13)).foregroundStyle(Theme.onInkSecondary).lineLimit(1)
                        }
                    }
                    routeButton(t, s)
                }
                .padding(14)
                .background(Theme.inkSoft, in: RoundedRectangle(cornerRadius: 16))
            } else {
                Text("Für heute ist alles erledigt.").font(.system(size: 15)).foregroundStyle(.white)
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.inkSoft, in: RoundedRectangle(cornerRadius: 16))
            }
        } else {
            Text("NÄCHSTE REISE · \(t.name.uppercased()) · AB \(DayKeys.label(t.startDay, style: "d. MMM").uppercased())")
                .font(.system(size: 12, weight: .bold)).tracking(0.6).foregroundStyle(Theme.onInkSecondary)
        }
    }

    @ViewBuilder private func routeButton(_ t: Trip, _ s: Sight) -> some View {
        let label = Text("Route dorthin").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity).frame(height: 44)
            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12))
        if t.isBangkok {
            NavigationLink { PlannerView(request: PlanRequest(from: nil, to: s.place)) } label: { label }
        } else if let url = MapsLink.apple(from: nil, to: s.coord, mode: t.travelMode) {
            Link(destination: url) { label }
        }
    }
}

struct TripCard: View {
    let trip: Trip

    var body: some View {
        let done = trip.sights.filter(\.done).count
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(trip.name).font(.system(size: 17, weight: .bold))
                Spacer()
                if trip.isRunning {
                    Text("LÄUFT").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.green)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Theme.greenSoft, in: RoundedRectangle(cornerRadius: 6))
                }
            }
            Text("\(DayKeys.label(trip.startDay, style: "d. MMM"))–\(DayKeys.label(trip.endDay, style: "d. MMM yyyy")) · \(trip.sights.count) Orte"
                 + (trip.plan.isEmpty ? " · noch nicht geplant" : " · \(done) erledigt"))
                .font(.system(size: 13)).foregroundStyle(Theme.secondary)
            if !trip.sights.isEmpty {
                ProgressView(value: Double(done), total: Double(trip.sights.count)).tint(Theme.accent)
            }
            Text(trip.isBangkok && trip.travelMode == .transit
                 ? "Bahnnetz Bangkok aktiv: genaue BTS/MRT-Zeiten im Plan"
                 : "Öffi-Zeiten geschätzt · Route über Apple oder Google Maps")
                .font(.system(size: 12, weight: trip.isBangkok ? .semibold : .regular))
                .foregroundStyle(trip.isBangkok ? Theme.green : Theme.secondary)
        }
        .foregroundStyle(Theme.ink)
        .card()
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(trip.isRunning ? Theme.accent : .clear, lineWidth: 2))
    }
}
