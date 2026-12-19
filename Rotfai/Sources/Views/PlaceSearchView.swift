import SwiftUI
import MapKit

/// Manuelle Suche nach Station, Ort oder Adresse.
struct PlaceSearchView: View {
    @EnvironmentObject var store: NetworkStore
    @EnvironmentObject var location: LocationService
    @EnvironmentObject var saved: SavedStore
    @EnvironmentObject var trips: TripStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var search = PlaceSearch()
    @State private var direct: [Place] = []
    @State private var resolving = false
    @FocusState private var focused: Bool

    let title: String
    var allowCurrentLocation = false
    let onPick: (Place) -> Void

    var body: some View {
        NavigationStack {
            List {
                if search.query.isEmpty {
                    if allowCurrentLocation {
                        Button {
                            if let l = location.location { pick(.current(l.coordinate)) }
                        } label: {
                            Label(location.location == nil ? "Aktueller Standort (nicht verfügbar)" : "Aktueller Standort",
                                  systemImage: "location.fill")
                        }
                        .disabled(location.location == nil)
                    }
                    if let h = saved.home {
                        Section("Hotel / Zuhause") { placeRow(h, icon: "house.fill") }
                    }
                    if let tp = trips.bangkokTripPlaces, !tp.places.isEmpty {
                        Section("Reise: \(tp.name)") { ForEach(tp.places) { placeRow($0, icon: "suitcase.fill") } }
                    }
                    if !saved.places.isEmpty {
                        Section("Gemerkt") { ForEach(saved.places) { placeRow($0, icon: "star.fill") } }
                    }
                    if !saved.recents.isEmpty {
                        Section("Zuletzt") { ForEach(saved.recents) { placeRow($0, icon: "clock") } }
                    }
                } else {
                    let stations = store.search(search.query)
                    if !stations.isEmpty {
                        Section("Stationen") {
                            ForEach(stations.prefix(8)) { g in
                                Button { pick(.station(g)) } label: { StationRow(group: g) }
                            }
                        }
                    }
                    if !direct.isEmpty {
                        Section("Treffer") { ForEach(direct) { placeRow($0, icon: "mappin") } }
                    }
                    if !search.results.isEmpty {
                        Section("Orte und Adressen") {
                            ForEach(search.results, id: \.self) { c in
                                Button {
                                    Task {
                                        resolving = true
                                        if let p = await search.resolve(c) { pick(p) }
                                        resolving = false
                                    }
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(c.title).foregroundStyle(Theme.ink)
                                        if !c.subtitle.isEmpty {
                                            Text(c.subtitle).font(.footnote).foregroundStyle(Theme.secondary).lineLimit(1)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .overlay { if resolving { ProgressView().controlSize(.large) } }
            .searchable(text: $search.query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Station, Ort oder Adresse")
            .onSubmit(of: .search) {
                let q = search.query
                Task { direct = await search.searchDirect(q) }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
            }
        }
    }

    private func placeRow(_ p: Place, icon: String) -> some View {
        Button { pick(p) } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundStyle(Theme.secondary).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name).foregroundStyle(Theme.ink)
                    if !p.subtitle.isEmpty { Text(p.subtitle).font(.footnote).foregroundStyle(Theme.secondary).lineLimit(1) }
                }
            }
        }
    }

    private func pick(_ p: Place) {
        saved.addRecent(p)
        onPick(p)
        dismiss()
    }
}

struct StationRow: View {
    @EnvironmentObject var store: NetworkStore
    let group: StationGroup

    var body: some View {
        HStack(spacing: 8) {
            ForEach(group.stations) { s in
                if let l = store.line(s.line) { LineBadge(text: s.code, line: l) }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(group.name).foregroundStyle(Theme.ink).lineLimit(1)
                if let th = group.nameTh { Text(th).font(.footnote).foregroundStyle(Theme.secondary).lineLimit(1) }
            }
        }
    }
}
