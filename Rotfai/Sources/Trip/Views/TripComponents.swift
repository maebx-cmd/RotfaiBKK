import SwiftUI
import UIKit

/// Linienabzeichen aus einer gespeicherten Verbindung
struct TagBadge: View {
    let tag: LineTag
    var body: some View {
        Text(tag.text)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(Color(hex: tag.textColor))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Color(hex: tag.color), in: RoundedRectangle(cornerRadius: 5))
    }
}

struct CategoryIcon: View {
    let category: SightCategory
    var size: CGFloat = 36

    var tint: (fg: Color, bg: Color) {
        switch category {
        case .outdoor: return (Color(hex: "C2410C"), Color(hex: "FFEDD5"))
        case .indoor: return (Color(hex: "0369A1"), Color(hex: "E0F2FE"))
        case .evening: return (Color(hex: "6D28D9"), Color(hex: "EDE9FE"))
        case .flexible: return (Theme.secondary, Theme.separator)
        }
    }

    var body: some View {
        Image(systemName: category.symbol)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(tint.fg)
            .frame(width: size, height: size)
            .background(tint.bg, in: RoundedRectangle(cornerRadius: size * 0.25))
            .accessibilityLabel(category.label)
    }
}

/// Stündliche gefühlte Temperatur als Balken
struct WeatherBars: View {
    let temps: [Double]
    let fromHour: Int
    let toHour: Int
    let threshold: Double
    var onDark = true

    var body: some View {
        let slice = Array(temps[max(0, fromHour)..<min(24, max(fromHour + 1, toHour))])
        let lo = (slice.min() ?? 20) - 3
        let hi = max((slice.max() ?? 30), lo + 6)
        VStack(spacing: 3) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(slice.enumerated()), id: \.offset) { _, t in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(t >= threshold ? Theme.accent : (onDark ? Theme.inkLine : Color(hex: "D8D3CA")))
                        .frame(height: max(4, CGFloat((t - lo) / (hi - lo)) * 34))
                }
            }
            .frame(height: 34, alignment: .bottom)
            HStack {
                Text(String(format: "%02d", fromHour))
                Spacer()
                Text(String(format: "%02d", (fromHour + toHour) / 2))
                Spacer()
                Text(String(format: "%02d", toHour))
            }
            .font(.system(size: 10)).foregroundStyle(onDark ? Theme.onInkSecondary : Theme.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Temperaturverlauf bis \(Int(slice.max() ?? 0)) Grad")
    }
}

enum MapsLink {
    /// Apple Karten mit Route (Öffis, zu Fuß oder Auto)
    static func apple(from: Coord?, to: Coord, mode: TripTravelMode) -> URL? {
        let flag = mode == .driving ? "d" : (mode == .walking ? "w" : "r")
        var s = "http://maps.apple.com/?daddr=\(to.lat),\(to.lon)&dirflg=\(flag)"
        if let from { s += "&saddr=\(from.lat),\(from.lon)" }
        return URL(string: s)
    }

    static func google(from: Coord?, to: Coord, mode: TripTravelMode) -> URL? {
        let m = mode == .driving ? "driving" : (mode == .walking ? "walking" : "transit")
        var s = "comgooglemaps://?daddr=\(to.lat),\(to.lon)&directionsmode=\(m)"
        if let from { s += "&saddr=\(from.lat),\(from.lon)" }
        guard let u = URL(string: s), UIApplication.shared.canOpenURL(u) else { return nil }
        return u
    }
}

extension Int {
    var durationText: String {
        self < 60 ? "\(self) min" : (self % 60 == 0 ? "\(self / 60) h" : "\(self / 60) h \(String(format: "%02d", self % 60))")
    }
}
