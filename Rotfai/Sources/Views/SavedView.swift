import SwiftUI

struct SavedView: View {
    @EnvironmentObject var store: NetworkStore
    @EnvironmentObject var saved: SavedStore
    @State private var plan: PlanRequest?
    @State private var pickHome = false
    @State private var addPlace = false

    var body: some View {
        NavigationStack {
            List {
                Section("Hotel / Zuhause") {
                    if let h = saved.home {
                        Button { plan = PlanRequest(from: nil, to: h) } label: { row(h, icon: "house.fill") }
                            .swipeActions { Button("Entfernen", role: .destructive) { saved.home = nil } }
                    }
                    Button(saved.home == nil ? "Festlegen" : "Ändern") { pickHome = true }
                }
                Section("Orte") {
                    ForEach(saved.places) { p in
                        Button { plan = PlanRequest(from: nil, to: p) } label: { row(p, icon: "star.fill") }
                    }
                    .onDelete { saved.places.remove(atOffsets: $0) }
                    Button("Ort hinzufügen") { addPlace = true }
                }
                Section("Stationen") {
                    let groups = saved.stationGroups.compactMap { id in store.groups.first { $0.id == id } }
                    if groups.isEmpty {
                        Text("Stationen über den Stern auf der Stationsseite merken.").font(.footnote).foregroundStyle(Theme.secondary)
                    }
                    ForEach(groups) { g in
                        NavigationLink(value: g) { StationRow(group: g) }
                    }
                    .onDelete { idx in
                        let ids = idx.map { groups[$0].id }
                        saved.stationGroups.removeAll { ids.contains($0) }
                    }
                }
                if !saved.recents.isEmpty {
                    Section("Zuletzt gesucht") {
                        ForEach(saved.recents) { p in
                            Button { plan = PlanRequest(from: nil, to: p) } label: { row(p, icon: "clock") }
                        }
                        Button("Verlauf löschen", role: .destructive) { saved.recents = [] }
                    }
                }
            }
            .navigationTitle("Gemerkt")
            .navigationDestination(item: $plan) { PlannerView(request: $0) }
            .navigationDestination(for: StationGroup.self) { StationView(group: $0) }
            .sheet(isPresented: $pickHome) { PlaceSearchView(title: "Hotel / Zuhause") { saved.home = $0 } }
            .sheet(isPresented: $addPlace) {
                PlaceSearchView(title: "Ort merken") { p in if !saved.isSaved(place: p) { saved.places.append(p) } }
            }
        }
    }

    private func row(_ p: Place, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Theme.accentDark).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).foregroundStyle(Theme.ink)
                if !p.subtitle.isEmpty { Text(p.subtitle).font(.footnote).foregroundStyle(Theme.secondary).lineLimit(1) }
            }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var store: NetworkStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    stepper("Grundpreis", value: $settings.carBase, step: 5, unit: "฿")
                    stepper("pro km", value: $settings.carPerKm, step: 0.5, unit: "฿")
                    stepper("Maut (wenn Expressway)", value: $settings.tollEstimate, step: 5, unit: "฿")
                    stepper("Flughafenzuschlag", value: $settings.airportSurcharge, step: 10, unit: "฿")
                } header: { Text("Grab Car") }
                Section {
                    stepper("Grundpreis", value: $settings.bikeBase, step: 5, unit: "฿")
                    stepper("pro km", value: $settings.bikePerKm, step: 0.5, unit: "฿")
                } header: { Text("Grab Bike") }
                Section {
                    stepper("Aufschlag oberer Wert", value: $settings.surgeHigh, step: 0.1, unit: "×")
                    Button("Grab-Werte zurücksetzen") { settings.resetGrab() }
                } footer: {
                    Text("Grab hat keine öffentliche Preis-API. Die App zeigt eine Spanne aus diesen Sätzen; die Fahrzeit kommt von Apple Maps mit Verkehr. Vergleiche ab und zu mit der Grab-App und passe die Werte an.")
                }
                Section {
                    stepper("Gehtempo", value: $settings.walkSpeedKmh, step: 0.5, unit: "km/h")
                    stepper("Max. Fußweg zur Station", value: $settings.maxWalkMeters, step: 250, unit: "m")
                } header: { Text("Zu Fuß") }
                Section {
                    LabeledContent("Netzdaten", value: store.file?.version ?? "–")
                    LabeledContent("Stationen", value: "\(store.file?.stations.count ?? 0)")
                    Text(store.file?.source ?? store.loadError ?? "").font(.footnote).foregroundStyle(Theme.secondary)
                    Text("Ortssuche, Fußwege und Autofahrzeiten: Apple Maps. Abfahrten sind aus Takten berechnet, keine Echtzeit.")
                        .font(.footnote).foregroundStyle(Theme.secondary)
                } header: { Text("Daten") }
            }
            .navigationTitle("Einstellungen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }
    }

    private func stepper(_ title: String, value: Binding<Double>, step: Double, unit: String) -> some View {
        Stepper(value: value, in: 0...5000, step: step) {
            HStack {
                Text(title)
                Spacer()
                Text(step < 1 ? String(format: "%.1f %@", value.wrappedValue, unit) : "\(Int(value.wrappedValue)) \(unit)")
                    .foregroundStyle(Theme.secondary)
            }
        }
    }
}
