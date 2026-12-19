import SwiftUI

struct TripDetailView: View {
    @EnvironmentObject var trips: TripStore
    @Environment(\.dismiss) private var dismiss
    let tripID: UUID
    @State private var tab = 0
    @State private var editTrip = false
    @State private var editSight: Sight?
    @State private var newSight = false

    var body: some View {
        if let trip = trips.trip(tripID) {
            VStack(spacing: 0) {
                header(trip)
                switch tab {
                case 0: sightsList(trip)
                case 1: DayPlanView(tripID: tripID)
                default: TripMapView(trip: trip)
                }
            }
            .background(Theme.bg)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $editTrip) {
                TripEditorView(existing: trip) { t in
                    let datesChanged = t.startDay != trip.startDay || t.endDay != trip.endDay || t.destination != trip.destination
                    var u = t
                    if datesChanged { u.weather = TripWeather() }
                    trips.update(u)
                    if !u.plan.isEmpty { Task { await trips.plan(tripID, refreshWeather: datesChanged) } }
                }
            }
            .sheet(isPresented: $newSight) {
                SightEditorView(trip: trip, existing: nil) { s in
                    var t = trips.trip(tripID) ?? trip
                    t.sights.append(s)
                    trips.update(t)
                }
            }
            .sheet(item: $editSight) { s in
                SightEditorView(trip: trip, existing: s) { s2 in
                    var t = trips.trip(tripID) ?? trip
                    if let i = t.sights.firstIndex(where: { $0.id == s2.id }) { t.sights[i] = s2 }
                    trips.update(t)
                }
            }
            .alert("Hinweis", isPresented: Binding(get: { trips.message != nil }, set: { if !$0 { trips.message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(trips.message ?? "") }
        } else {
            Text("Reise nicht gefunden.").onAppear { dismiss() }
        }
    }

    private func header(_ t: Trip) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Zurück")
                Spacer()
                Button { editTrip = true } label: {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 18)).foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Reise bearbeiten")
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(t.name).font(.system(size: 28, weight: .bold)).foregroundStyle(.white)
                Text("\(DayKeys.label(t.startDay, style: "d. MMM"))–\(DayKeys.label(t.endDay, style: "d. MMM yyyy")) · \(t.days.count) Tage · \(t.sights.count) Orte")
                    .font(.system(size: 14)).foregroundStyle(Theme.onInkSecondary)
            }
            .padding(.horizontal, 4)
            Picker("Ansicht", selection: $tab) {
                Text("Orte").tag(0)
                Text("Plan").tag(1)
                Text("Karte").tag(2)
            }
            .pickerStyle(.segmented)
            .environment(\.colorScheme, .dark)
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 14)
        .background(Theme.ink.ignoresSafeArea(edges: .top))
    }

    // MARK: Orte

    private func sightsList(_ t: Trip) -> some View {
        VStack(spacing: 0) {
            List {
                if t.sights.isEmpty {
                    Text("Noch keine Orte. Tippe auf „Ort hinzufügen“.").foregroundStyle(Theme.secondary)
                }
                ForEach(t.sights) { s in
                    Button { editSight = s } label: { SightRow(sight: s, unplanned: t.unplanned.first { $0.sightID == s.id }) }
                        .swipeActions {
                            Button(role: .destructive) {
                                var u = t
                                u.sights.removeAll { $0.id == s.id }
                                u.unplanned.removeAll { $0.sightID == s.id }
                                for i in u.plan.indices { u.plan[i].items.removeAll { $0.sightID == s.id } }
                                trips.update(u)
                            } label: { Label("Löschen", systemImage: "trash") }
                            Button {
                                trips.setDone(s.id, in: t.id, !s.done)
                            } label: { Label(s.done ? "Offen" : "Erledigt", systemImage: "checkmark") }
                                .tint(Theme.green)
                        }
                }
                Button { newSight = true } label: { Label("Ort hinzufügen", systemImage: "plus.circle.fill") }
                Section {
                    EmptyView()
                } footer: {
                    Text("Öffnungszeiten kommen aus OpenStreetMap und lassen sich je Ort anpassen.")
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)

            Button {
                Task {
                    await trips.plan(t.id)
                    tab = 1
                }
            } label: {
                HStack(spacing: 8) {
                    if trips.busy.contains(t.id) { ProgressView().tint(Theme.ink) } else { Image(systemName: "sparkles") }
                    Text(t.plan.isEmpty ? "Tage automatisch planen" : "Neu planen")
                }
                .font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity).frame(height: 52)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14))
            }
            .disabled(t.sights.isEmpty || trips.busy.contains(t.id))
            .padding(.horizontal, 16).padding(.vertical, 10)
        }
    }
}

struct SightRow: View {
    let sight: Sight
    var unplanned: UnplannedSight?

    var body: some View {
        HStack(spacing: 12) {
            CategoryIcon(category: sight.category)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(sight.name).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                        .strikethrough(sight.done)
                    if sight.priority == .must {
                        Text("MUSS").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(Theme.accentDark, in: RoundedRectangle(cornerRadius: 4))
                    }
                    if sight.fixedDay != nil {
                        Image(systemName: "pin.fill").font(.system(size: 11)).foregroundStyle(Theme.secondary)
                    }
                }
                Text("\(sight.durationMinutes.durationText) · \(sight.openingHours.isEmpty ? "Zeiten unbekannt" : sight.hours.summary)")
                    .font(.system(size: 13)).foregroundStyle(Theme.secondary).lineLimit(1)
                if let unplanned {
                    Text("Nicht eingeplant: \(unplanned.reason)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.warning)
                }
            }
            Spacer(minLength: 0)
            if sight.done { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green) }
        }
        .foregroundStyle(Theme.ink)
    }
}
