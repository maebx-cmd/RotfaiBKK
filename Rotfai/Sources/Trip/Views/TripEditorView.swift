import SwiftUI

/// Suche nach Reiseziel oder Ort (Apple Maps)
struct FinderSheet: View {
    enum Mode { case destination, place(near: Coord) }
    let title: String
    let mode: Mode
    let onPick: (FoundPlace) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [FoundPlace] = []
    @State private var searching = false

    var body: some View {
        NavigationStack {
            List {
                if searching { HStack { ProgressView(); Text("Suche …").foregroundStyle(Theme.secondary) } }
                if !searching && results.isEmpty && !query.isEmpty {
                    Text("Mit der Eingabetaste suchen.").foregroundStyle(Theme.secondary)
                }
                ForEach(results) { r in
                    Button {
                        onPick(r)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.name).foregroundStyle(Theme.ink)
                            if !r.subtitle.isEmpty { Text(r.subtitle).font(.footnote).foregroundStyle(Theme.secondary) }
                        }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: promptText)
            .onSubmit(of: .search) { run() }
            .onChange(of: query) { _, q in
                guard q.count >= 3 else { return }
                let snapshot = q
                Task {
                    try? await Task.sleep(nanoseconds: 450_000_000)
                    if snapshot == query { run() }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
        }
    }

    private var promptText: String {
        if case .destination = mode { return "Stadt oder Region" }
        return "Sehenswürdigkeit, Ort, Adresse"
    }

    private func run() {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        searching = true
        Task {
            switch mode {
            case .destination: results = await PlaceFinder.destinations(q)
            case .place(let c): results = await PlaceFinder.places(q, near: c)
            }
            searching = false
        }
    }
}

/// Reise anlegen oder bearbeiten
struct TripEditorView: View {
    @EnvironmentObject var saved: SavedStore
    @Environment(\.dismiss) private var dismiss
    let existing: Trip?
    let onSave: (Trip) -> Void

    @State private var name = ""
    @State private var dest: FoundPlace?
    @State private var destName = ""
    @State private var destCoord: Coord?
    @State private var tzID = TimeZone.current.identifier
    @State private var from = Date()
    @State private var to = Date().addingTimeInterval(3 * 86400)
    @State private var startHour = 8
    @State private var endHour = 22
    @State private var baseName = ""
    @State private var base: Coord?
    @State private var heat: Double = 31
    @State private var mode: TripTravelMode = .transit
    @State private var picking: PickWhat?

    enum PickWhat: String, Identifiable { case dest, base; var id: String { rawValue } }

    var body: some View {
        NavigationStack {
            Form {
                Section("Ziel") {
                    TextField("Name der Reise", text: $name)
                    Button { picking = .dest } label: {
                        HStack {
                            Image(systemName: "mappin.circle.fill").foregroundStyle(Theme.accentDark)
                            Text(destName.isEmpty ? "Reiseziel suchen …" : destName).foregroundStyle(destName.isEmpty ? Theme.secondary : Theme.ink)
                            Spacer()
                            if destCoord != nil { Text("Ändern").foregroundStyle(Theme.accentDark) }
                        }
                    }
                }
                Section {
                    DatePicker("Von", selection: $from, displayedComponents: .date)
                    DatePicker("Bis", selection: $to, in: from..., displayedComponents: .date)
                    Stepper("Tag beginnt \(startHour):00", value: $startHour, in: 5...12)
                    Stepper("Tag endet \(endHour):00", value: $endHour, in: 16...24)
                } header: { Text("Reisezeitraum") } footer: {
                    Text("\(dayCount) Tage. Ziel-Zeitzone: \(tzID)")
                }
                Section {
                    Button { picking = .base } label: {
                        HStack {
                            Image(systemName: "house.fill").foregroundStyle(Theme.accentDark)
                            Text(baseName.isEmpty ? "Hotel suchen …" : baseName).foregroundStyle(baseName.isEmpty ? Theme.secondary : Theme.ink)
                            Spacer()
                        }
                    }
                    .disabled(destCoord == nil)
                    if base != nil {
                        Button("Unterkunft entfernen", role: .destructive) { base = nil; baseName = "" }
                    }
                } header: { Text("Unterkunft (optional)") } footer: { Text("Start und Ende jedes Tages.") }
                Section {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("Zu heiß für draußen ab")
                            Spacer()
                            Text("\(Int(heat)) °C gefühlt").foregroundStyle(Theme.accentDark).bold()
                        }
                        Slider(value: $heat, in: 24...40, step: 1)
                    }
                    Picker("Unterwegs mit", selection: $mode) {
                        ForEach(TripTravelMode.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                } header: { Text("Planung") } footer: {
                    if let c = destCoord, Coord(lat: 13.76, lon: 100.56).distance(to: c) < 60_000 {
                        Text("Bangkok: Wege werden mit dem Bahnnetz (BTS, MRT, ARL, SRT) genau berechnet.")
                    } else {
                        Text("Öffi-Zeiten werden geschätzt; jede Etappe lässt sich in Apple oder Google Maps öffnen.")
                    }
                }
            }
            .navigationTitle(existing == nil ? "Neue Reise" : "Reise bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") { save() }.disabled(destCoord == nil)
                }
            }
            .sheet(item: $picking) { p in
                switch p {
                case .dest:
                    FinderSheet(title: "Reiseziel", mode: .destination) { r in
                        destName = [r.name, r.subtitle].filter { !$0.isEmpty }.joined(separator: ", ")
                        destCoord = r.coord
                        if let tz = r.timeZoneID { tzID = tz }
                        if name.isEmpty { name = r.name }
                    }
                case .base:
                    FinderSheet(title: "Unterkunft", mode: .place(near: destCoord ?? Coord(lat: 0, lon: 0))) { r in
                        baseName = r.name
                        base = r.coord
                    }
                }
            }
            .onAppear(perform: load)
        }
    }

    private var dayCount: Int {
        max(1, (Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: from),
                                                to: Calendar.current.startOfDay(for: to)).day ?? 0) + 1)
    }

    private func load() {
        guard let t = existing, destCoord == nil else { return }
        name = t.name
        destName = t.destinationName
        destCoord = t.destination
        tzID = t.timeZoneID
        from = localDate(t.startDay)
        to = localDate(t.endDay)
        startHour = t.dayStartMinute / 60
        endHour = t.dayEndMinute / 60
        baseName = t.baseName
        base = t.base
        heat = t.heatThreshold
        mode = t.travelMode
    }

    private func localDate(_ k: DayKey) -> Date {
        let p = k.split(separator: "-").compactMap { Int($0) }
        return Calendar.current.date(from: DateComponents(year: p.first, month: p.count > 1 ? p[1] : 1, day: p.count > 2 ? p[2] : 1)) ?? Date()
    }

    private func save() {
        guard let c = destCoord else { return }
        var t = existing ?? Trip(name: name, destinationName: destName, destination: c, startDay: "", endDay: "")
        t.name = name.isEmpty ? destName : name
        t.destinationName = destName
        t.destination = c
        t.timeZoneID = tzID
        t.startDay = DayKeys.key(from)
        t.endDay = max(t.startDay, DayKeys.key(to))
        t.dayStartMinute = startHour * 60
        t.dayEndMinute = min(24 * 60, endHour * 60)
        t.baseName = baseName
        t.base = base
        t.heatThreshold = heat
        t.travelMode = mode
        // Bangkok: Hotel auch als „Hotel / Zuhause“ für die Routensuche übernehmen
        if t.isBangkok, saved.home == nil, let b = t.basePlace { saved.home = b }
        onSave(t)
        dismiss()
    }
}
