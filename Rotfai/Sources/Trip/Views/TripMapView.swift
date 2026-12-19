import SwiftUI
import MapKit

struct TripMapView: View {
    let trip: Trip
    @State private var filter: DayKey?
    @State private var position: MapCameraPosition = .automatic

    private struct Pin: Identifiable {
        let id: UUID
        let name: String
        let coord: CLLocationCoordinate2D
        let color: Color
        let number: String
        let day: DayKey?
    }

    private var pins: [Pin] {
        var out: [Pin] = []
        var planned = Set<UUID>()
        for dp in trip.plan {
            let i = trip.dayIndex(dp.day)
            for (n, it) in dp.visits.enumerated() {
                guard let s = trip.sight(it.sightID) else { continue }
                planned.insert(s.id)
                out.append(Pin(id: s.id, name: s.name, coord: s.coord.cl, color: Color(hex: DayColors.hex(i)), number: "\(n + 1)", day: dp.day))
            }
        }
        for s in trip.sights where !planned.contains(s.id) {
            out.append(Pin(id: s.id, name: s.name, coord: s.coord.cl, color: Color(hex: "9AA0A8"), number: "–", day: nil))
        }
        return out
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Map(position: $position) {
                ForEach(pins.filter { filter == nil || $0.day == filter }) { p in
                    Annotation(p.name, coordinate: p.coord) {
                        Text(p.number)
                            .font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(p.color, in: Circle())
                            .overlay(Circle().stroke(.white, lineWidth: 2))
                            .shadow(radius: 2)
                    }
                }
                if let b = trip.base {
                    Annotation(trip.baseName.isEmpty ? "Unterkunft" : trip.baseName, coordinate: b.cl) {
                        Image(systemName: "house.fill").font(.system(size: 12)).foregroundStyle(.white)
                            .frame(width: 24, height: 24).background(Theme.ink, in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
            .mapControls { MapUserLocationButton(); MapCompass() }

            legend
                .padding(12)
                .background(.white, in: RoundedRectangle(cornerRadius: 16))
                .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                .padding(12)
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    chip("Alle", color: Theme.ink, on: filter == nil) { filter = nil }
                    ForEach(Array(trip.days.enumerated()), id: \.element) { i, d in
                        chip(DayKeys.label(d, style: "EE d."), color: Color(hex: DayColors.hex(i)), on: filter == d) { filter = d }
                    }
                }
            }
            if let f = filter, let dp = trip.plan.first(where: { $0.day == f }) {
                Text(DayKeys.label(f)).font(.system(size: 16, weight: .bold))
                Text(dp.visits.compactMap { trip.sight($0.sightID)?.name }.joined(separator: " · "))
                    .font(.system(size: 13)).foregroundStyle(Theme.secondary).lineLimit(2)
            } else if trip.plan.isEmpty {
                Text("Noch nicht geplant – Pins grau.").font(.system(size: 13)).foregroundStyle(Theme.secondary)
            }
        }
    }

    private func chip(_ text: String, color: Color, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(text).font(.system(size: 12, weight: on ? .bold : .regular))
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 10).frame(height: 32)
            .background(on ? Theme.separator : .white, in: Capsule())
            .overlay(Capsule().stroke(Theme.separator))
        }
    }
}
