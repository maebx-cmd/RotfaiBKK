import SwiftUI

enum Theme {
    static let ink = Color(hex: "15171A")
    static let inkSoft = Color(hex: "2A2D33")
    static let inkLine = Color(hex: "3A3E45")
    static let bg = Color(hex: "F4F2EE")
    static let card = Color.white
    static let separator = Color(hex: "EDEAE4")
    static let secondary = Color(hex: "5B6068")
    static let onInkSecondary = Color(hex: "B9BDC4")
    static let accent = Color(hex: "FF9F1C")
    static let accentDark = Color(hex: "C76A00")
    static let green = Color(hex: "1A7F4B")
    static let greenSoft = Color(hex: "E8F5EC")
    static let warning = Color(hex: "B3261E")
}

extension Color {
    init(hex: String) {
        var v: UInt64 = 0
        Scanner(string: hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255)
    }
}

/// Farbiges Linienkürzel, z. B. „ARL“ oder „E4“.
struct LineBadge: View {
    let text: String
    let line: Line
    var big = false

    var body: some View {
        Text(text)
            .font(.system(size: big ? 14 : 12, weight: .bold))
            .foregroundStyle(Color(hex: line.textColor))
            .padding(.horizontal, big ? 8 : 7)
            .padding(.vertical, big ? 4 : 3)
            .background(Color(hex: line.color), in: RoundedRectangle(cornerRadius: 6))
            .accessibilityLabel(line.name)
    }
}

struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 12, weight: .bold))
            .tracking(0.6)
            .foregroundStyle(Theme.secondary)
    }
}

struct CardBackground: ViewModifier {
    var padding: CGFloat = 14
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
    }
}

extension View {
    func card(padding: CGFloat = 14) -> some View { modifier(CardBackground(padding: padding)) }
}

enum Fmt {
    static func minutes(_ m: Double) -> String {
        let v = Int(m.rounded())
        if v < 60 { return "\(v) min" }
        return "\(v / 60) h \(v % 60) min"
    }

    static func time(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_AT")
        f.timeZone = Bangkok.timeZone
        f.dateFormat = "HH:mm"
        return f.string(from: d)
    }

    static func baht(_ v: Int) -> String { "฿\(v)" }

    static func bahtRange(_ lo: Int, _ hi: Int) -> String { lo == hi ? "฿\(lo)" : "฿\(lo)–\(hi)" }

    static func minuteRange(_ lo: Double, _ hi: Double) -> String {
        let a = Int(lo.rounded()), b = Int(hi.rounded())
        return a == b ? "\(a) min" : "\(a)–\(b) min"
    }

    static func meters(_ m: Double) -> String {
        m < 1000 ? "\(Int((m / 10).rounded() * 10)) m" : String(format: "%.1f km", m / 1000)
    }
}

enum Bangkok {
    static let timeZone = TimeZone(identifier: "Asia/Bangkok")!
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        return c
    }
}
