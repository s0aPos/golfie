import SwiftUI

/// Lets you pick the app's accent colour from presets or a custom colour. Changes apply instantly everywhere.
struct AccentPickerCard: View {
    private var store: AccentStore { .shared }

    var body: some View {
        NeuCard {
            HStack {
                SectionTitle(text: "Accent colour")
                Spacer()
                Text(presetName ?? "Custom").font(.rounded(12, .semibold)).foregroundStyle(Neu.accent)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 14) {
                ForEach(AccentStore.presets, id: \.hex) { p in
                    swatch(p.name, hex: p.hex)
                }
            }

            HStack(spacing: 12) {
                ColorPicker(selection: Binding(get: { store.color }, set: { store.set(color: $0) }), supportsOpacity: false) {
                    Label("Custom colour", systemImage: "eyedropper").font(.rounded(15, .medium))
                }
            }
            .padding(12).neuInset(radius: 14)

            // Live preview of the main accent surfaces.
            HStack(spacing: 12) {
                Image(systemName: "flag.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(Neu.base)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(LinearGradient(colors: [Neu.accent, Neu.accent.opacity(0.75)],
                                                             startPoint: .topLeading, endPoint: .bottomTrailing)))
                NeuChip(title: "Selected", selected: true) {}
                    .allowsHitTesting(false)
                Text("Button").font(.rounded(14, .bold)).foregroundStyle(Neu.accent)
                    .padding(.horizontal, 14).padding(.vertical, 12).neuRaised(radius: 14, depth: 3)
            }
            .accessibilityHidden(true)

            Text("Results stay green for good and red for bad whatever accent you pick, so strokes gained and drill passes always read the same.")
                .font(.rounded(12)).foregroundStyle(Neu.textSecondary)

            if store.hex != AccentStore.defaultHex {
                Button { withAnimation(.easeInOut(duration: 0.2)) { store.set(hex: AccentStore.defaultHex) } } label: {
                    Text("Reset to green").font(.rounded(13, .semibold)).frame(maxWidth: .infinity).padding(.vertical, 10)
                }
                .buttonStyle(NeuButtonStyle(radius: 12, tint: Neu.text))
            }
        }
    }

    private var presetName: String? {
        AccentStore.presets.first { $0.hex == store.hex }?.name
    }

    private func swatch(_ name: String, hex: String) -> some View {
        let selected = store.hex == hex
        let color = Color(hex: hex) ?? .gray
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) { store.set(hex: hex) }
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    Circle().fill(color).frame(width: 30, height: 30)
                        .shadow(color: color.opacity(selected ? 0.6 : 0), radius: 6)
                    if selected {
                        Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(Neu.base)
                    }
                }
                .frame(width: 54, height: 54)
                .modifier(SwatchSurface(selected: selected))
                Text(name).font(.rounded(11, .semibold))
                    .foregroundStyle(selected ? Neu.text : Neu.textSecondary)
            }
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: selected)
        .accessibilityLabel("\(name) accent")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct SwatchSurface: ViewModifier {
    var selected: Bool
    func body(content: Content) -> some View {
        if selected { content.neuInset(radius: 27) } else { content.neuRaised(radius: 27, depth: 4) }
    }
}
