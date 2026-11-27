import SwiftUI
import UIKit
import Observation

/// Dark neumorphic design tokens and components.
enum Neu {
    static let base = Color(red: 0.137, green: 0.149, blue: 0.176)       // #23262D
    static let baseDeep = Color(red: 0.118, green: 0.129, blue: 0.153)
    static let highlight = Color.white.opacity(0.075)
    static let shadow = Color.black.opacity(0.6)
    /// The user-chosen accent for UI chrome (buttons, selection, icons, charts).
    /// Reading it inside a view body subscribes that view to accent changes.
    static var accent: Color { AccentStore.shared.color }
    /// Fixed "good" colour for results (positive SG, on target, pass), independent of the accent.
    static let positive = Color(red: 0.30, green: 0.87, blue: 0.52)
    static let negative = Color(red: 1.0, green: 0.43, blue: 0.43)
    static let text = Color.white.opacity(0.92)
    static let textSecondary = Color.white.opacity(0.52)

    static func sgColor(_ v: Double) -> Color { v >= 0 ? positive : negative }
    static func sgText(_ v: Double, digits: Int = 2) -> String {
        String(format: "%@%.\(digits)f", v >= 0 ? "+" : "", v)
    }
}

// MARK: - Accent colour

/// Holds the accent colour, persisted as a hex string. Observable, so every view that reads
/// `Neu.accent` redraws as soon as the accent changes, with no app restart.
@Observable
final class AccentStore {
    static let shared = AccentStore()
    static let key = "accentColorHex"
    static let defaultHex = "4DDE85"

    /// Curated presets that read well on the dark surface. Red is left out so it never clashes with "bad" results.
    static let presets: [(name: String, hex: String)] = [
        ("Green", "4DDE85"), ("Mint", "3EE0C4"), ("Sky", "5AB0FF"), ("Indigo", "8C82FF"),
        ("Violet", "C77DFF"), ("Pink", "FF7AB8"), ("Orange", "FF9F43"), ("Gold", "F5C542"),
    ]

    private(set) var hex: String
    private(set) var color: Color

    private init() {
        let saved = UserDefaults.standard.string(forKey: Self.key) ?? Self.defaultHex
        hex = saved
        color = Color(hex: saved) ?? Color(hex: Self.defaultHex)!
    }

    func set(hex newHex: String) {
        guard let c = Color(hex: newHex) else { return }
        hex = newHex.uppercased()
        color = c
        UserDefaults.standard.set(hex, forKey: Self.key)
    }

    func set(color newColor: Color) { set(hex: newColor.hexString) }
}

extension Color {
    /// Parses "RRGGBB" (optionally prefixed with #).
    init?(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).uppercased()
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        func c(_ x: CGFloat) -> Int { Int((min(max(x, 0), 1) * 255).rounded()) }
        return String(format: "%02X%02X%02X", c(r), c(g), c(b))
    }
}

extension Font {
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

// MARK: - Surfaces

struct NeuRaised: ViewModifier {
    var radius: CGFloat
    var depth: CGFloat
    func body(content: Content) -> some View {
        content.background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(LinearGradient(colors: [Neu.base.opacity(1), Neu.baseDeep],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: Neu.shadow, radius: depth * 1.6, x: depth, y: depth)
                .shadow(color: Neu.highlight, radius: depth * 1.6, x: -depth, y: -depth)
        )
    }
}

struct NeuInset: ViewModifier {
    var radius: CGFloat
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content.background(
            shape.fill(Neu.baseDeep)
                .overlay(shape.stroke(Color.black.opacity(0.75), lineWidth: 6)
                    .blur(radius: 5).offset(x: 3, y: 3).mask(shape))
                .overlay(shape.stroke(Color.white.opacity(0.08), lineWidth: 6)
                    .blur(radius: 5).offset(x: -3, y: -3).mask(shape))
        )
    }
}

extension View {
    func neuRaised(radius: CGFloat = 22, depth: CGFloat = 6) -> some View {
        modifier(NeuRaised(radius: radius, depth: depth))
    }
    func neuInset(radius: CGFloat = 16) -> some View { modifier(NeuInset(radius: radius)) }
    func neuScreen() -> some View {
        self.frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Neu.base.ignoresSafeArea())
            .foregroundStyle(Neu.text)
    }
}

// MARK: - Components

struct NeuCard<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .neuRaised()
    }
}

struct NeuButtonStyle: ButtonStyle {
    var radius: CGFloat = 16
    var tint: Color = Neu.text
    func makeBody(configuration: Configuration) -> some View {
        Group {
            if configuration.isPressed {
                configuration.label.neuInset(radius: radius)
            } else {
                configuration.label.neuRaised(radius: radius, depth: 4)
            }
        }
        .foregroundStyle(tint)
        .scaleEffect(configuration.isPressed ? 0.98 : 1)
        .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Selectable chip: raised when off, inset + accent when on.
struct NeuChip: View {
    var title: String
    var selected: Bool
    var tint: Color = Neu.accent
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.rounded(15, .semibold))
                .lineLimit(1).minimumScaleFactor(0.7)
                .padding(.vertical, 12).padding(.horizontal, 8)
                .frame(maxWidth: .infinity)
                .foregroundStyle(selected ? tint : Neu.text)
                .modifier(ChipSurface(selected: selected))
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: selected)
    }
}

private struct ChipSurface: ViewModifier {
    var selected: Bool
    func body(content: Content) -> some View {
        if selected { content.neuInset(radius: 14) } else { content.neuRaised(radius: 14, depth: 3) }
    }
}

struct SectionTitle: View {
    var text: String
    var body: some View {
        Text(text.uppercased())
            .font(.rounded(12, .bold))
            .tracking(1.2)
            .foregroundStyle(Neu.textSecondary)
    }
}

struct StatTile: View {
    var title: String
    var value: String
    var color: Color = Neu.text
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.rounded(12, .medium)).foregroundStyle(Neu.textSecondary)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(value).font(.rounded(20, .bold)).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .neuInset(radius: 14)
    }
}
