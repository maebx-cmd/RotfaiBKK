import SwiftUI

/// Ort hinzufügen oder bearbeiten
struct SightEditorView: View {
    @Environment(\.dismiss) private var dismiss
    let trip: Trip
    let existing: Sight?
    let onSave: (Sight) -> Void

    @State private var sight: Sight?
    @State private var searching = false
    @State private var loadingHours = false
    @State private var hoursNote: String?
    @State private var osmValue: String?
    @State private var fixedOn = false
    @State private var fixedTimeOn = false
    @State private var fixedDay: DayKey = ""
    @State private var fixedTime = Date()

    var body: some View {
        NavigationStack {
            Form {
                if let binding = Binding($sight) {
                    Section {
                        TextField("Name", text: binding.name)
                        if !binding.wrappedValue.address.isEmpty {
                            Text(binding.wrappedValue.address).font(.footnote).foregroundStyle(Theme.secondary)
                        }
                        Button("Anderen Ort suchen") { searching = true }
                    }
                    Section {
                        Picker("Art", selection: binding.category) {
                            ForEach(SightCategory.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    } header: { Text("Art des Orts") } footer: { Text(binding.wrappedValue.category.hint) }
                    Section {
                        Stepper("Dauer \(binding.wrappedValue.durationMinutes.durationText)", value: binding.durationMinutes, in: 15...600, step: 15)
                        Picker("Priorität", selection: binding.priority) {
                            ForEach(SightPriority.allCases) { Text($0.label).tag($0) }
                        }
                    }
                    Section {
                        HStack {
                            if !binding.wrappedValue.openingHours.isEmpty && binding.wrappedValue.openingHours == osmValue {
                                Text("aus OpenStreetMap").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.green)
                                    .padding(.horizontal, 6).padding(.vertical, 3)
                                    .background(Theme.greenSoft, in: RoundedRectangle(cornerRadius: 5))
                            }
                            Spacer()
                            if loadingHours { ProgressView() } else {
                                Button("Neu laden") { loadHours() }.font(.system(size: 14))
                            }
                        }
                        TextField("z. B. Mo-Fr 09:00-17:00; Sa,Su off", text: binding.openingHours, axis: .vertical)
                            .font(.system(.body, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Text(binding.wrappedValue.hours.summary).font(.system(size: 14))
                        if let hoursNote { Text(hoursNote).font(.footnote).foregroundStyle(Theme.secondary) }
                    } header: { Text("Öffnungszeiten") } footer: {
                        Text("Format wie in OpenStreetMap: Mo-Fr 08:30-15:30; Sa 10:00-14:00; Su off. Leer = ganztägig offen angenommen.")
                    }
                    Section {
                        Toggle("An fixem Tag", isOn: $fixedOn)
                        if fixedOn {
                            Picker("Tag", selection: $fixedDay) {
                                ForEach(trip.days, id: \.self) { Text(DayKeys.label($0)).tag($0) }
                            }
                            Toggle("Fixe Uhrzeit", isOn: $fixedTimeOn)
                            if fixedTimeOn {
                                DatePicker("Beginn", selection: $fixedTime, displayedComponents: .hourAndMinute)
                            }
                        }
                    } footer: { Text("Für Reservierungen oder Touren: wird zuerst eingeplant.") }
                    Section("Notiz") {
                        TextField("optional", text: binding.notes, axis: .vertical)
                    }
                } else {
                    Section {
                        Button { searching = true } label: { Label("Ort suchen", systemImage: "magnifyingglass") }
                    }
                }
            }
            .navigationTitle(existing == nil ? "Neuer Ort" : "Ort bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { save() }.disabled(sight == nil) }
            }
            .sheet(isPresented: $searching) {
                FinderSheet(title: "Ort suchen", mode: .place(near: trip.destination)) { r in
                    var s = sight ?? Sight(name: r.name, coord: r.coord)
                    s.name = r.name
                    s.address = r.subtitle
                    s.coord = r.coord
                    if let c = r.category { s.category = c }
                    s.openingHours = ""
                    sight = s
                    loadHours()
                }
            }
            .onAppear {
                guard sight == nil else { return }
                if let e = existing {
                    sight = e
                    if e.hoursFromOSM { osmValue = e.openingHours }
                    fixedOn = e.fixedDay != nil
                    fixedDay = e.fixedDay ?? trip.days.first ?? ""
                    if let m = e.fixedStartMinute {
                        fixedTimeOn = true
                        fixedTime = Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
                    }
                } else {
                    fixedDay = trip.days.first ?? ""
                    searching = true
                }
            }
        }
    }

    private func loadHours() {
        guard let s = sight else { return }
        loadingHours = true
        hoursNote = nil
        Task {
            let oh = await OSMHoursService.openingHours(name: s.name, near: s.coord)
            loadingHours = false
            guard sight?.id == s.id else { return }
            if let oh {
                osmValue = oh
                sight?.openingHours = oh
            } else {
                hoursNote = "In OpenStreetMap keine Öffnungszeiten gefunden – bei Bedarf selbst eintragen."
            }
        }
    }

    private func save() {
        guard var s = sight else { return }
        s.hoursFromOSM = !s.openingHours.isEmpty && s.openingHours == osmValue
        s.fixedDay = fixedOn ? fixedDay : nil
        if fixedOn && fixedTimeOn {
            let c = Calendar.current.dateComponents([.hour, .minute], from: fixedTime)
            s.fixedStartMinute = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        } else {
            s.fixedStartMinute = nil
        }
        onSave(s)
        dismiss()
    }
}
