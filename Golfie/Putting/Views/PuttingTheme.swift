import SwiftUI
import UIKit

/// PuttLab's design names, mapped onto Golfie's neumorphic system.
enum Theme {
    static var accent: Color { Neu.accent }
    static let radius: CGFloat = 16
}

/// Buttons over the live camera step down slightly when pressed.
struct PressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

enum Haptics {
    static func pass() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func miss() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func captured() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
}

/// Score colouring used across the putting screens.
func puttScoreColor(_ s: Double) -> Color { s > 80 ? Neu.positive : (s > 55 ? .orange : Neu.negative) }

// MARK: - Controls

/// Segmented control built from neumorphic chips.
struct NeuSegmented<T: Hashable>: View {
    @Binding var selection: T
    var options: [(T, String)]
    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, opt in
                NeuChip(title: opt.1, selected: selection == opt.0) { selection = opt.0 }
            }
        }
    }
}

/// A labelled row inside a neumorphic card.
struct NeuRow<Trailing: View>: View {
    var title: String
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack {
            Text(title).font(.rounded(15, .medium))
            Spacer()
            trailing
        }
        .padding(.vertical, 4)
    }
}

/// Footnote text in the secondary colour.
struct NeuNote: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.rounded(12)).foregroundStyle(Neu.textSecondary).fixedSize(horizontal: false, vertical: true)
    }
}

extension View {
    /// Dark frosted surface for controls drawn over the live camera, where raised shadows would be lost.
    func neuGlass<S: Shape>(_ shape: S = Capsule()) -> some View {
        background(shape.fill(Neu.base.opacity(0.82)))
            .overlay(shape.stroke(Color.white.opacity(0.07), lineWidth: 1))
            .shadow(color: .black.opacity(0.45), radius: 8, x: 3, y: 3)
    }
}

// MARK: - Orientation

/// Golfie is portrait; the putting section (camera pointing down at the mat) runs landscape.
enum OrientationLock {
    @MainActor static func set(_ mask: UIInterfaceOrientationMask) {
        AppDelegate.orientationLock = mask
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    static var orientationLock: UIInterfaceOrientationMask = .portrait
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.orientationLock
    }
}
