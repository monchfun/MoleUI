import AppKit
import SwiftUI

enum MoleTheme {
    static let canvas = Color(nsColor: .windowBackgroundColor)
    static let canvasDeep = Color(nsColor: .quaternaryLabelColor)
    static let surface = Color(nsColor: .controlBackgroundColor)
    static let surfaceMuted = Color.primary.opacity(0.06)
    static let ink = Color.primary
    static let muted = Color.secondary
    static let hairline = Color(nsColor: .separatorColor)
    static let neutral = Color.primary.opacity(0.72)
    static let neutralSoft = Color.primary.opacity(0.07)
    static let selection = Color.primary.opacity(0.065)
    static let sidebarSelection = Color.primary.opacity(0.075)
    static let selectionHover = Color.primary.opacity(0.045)
    static let segmentSelection = Color.primary.opacity(0.11)
    static let positive = Color.green
    static let warning = Color(nsColor: .systemYellow)
    static let danger = Color.red
}

struct MoleCardModifier: ViewModifier {
    var padding: CGFloat = 20
    var radius: CGFloat = 20
    var fill: Color = MoleTheme.surface

    @ViewBuilder
    func body(content: Content) -> some View {
        let prepared = content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)

        if #available(macOS 26.0, *) {
            prepared
                .glassEffect(.regular, in: .rect(cornerRadius: radius))
        } else {
            prepared
                .background(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(fill)
                        .overlay(
                            RoundedRectangle(cornerRadius: radius, style: .continuous)
                                .strokeBorder(MoleTheme.hairline.opacity(0.45), lineWidth: 0.5)
                        )
                )
        }
    }
}

struct MoleGlassContainer<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

extension View {
    func moleCard(padding: CGFloat = 20, radius: CGFloat = 20, fill: Color = MoleTheme.surface) -> some View {
        modifier(MoleCardModifier(padding: padding, radius: radius, fill: fill))
    }

    // Use SwiftUI's native macOS control style. Toolbar items and buttons
    // receive the system capsule, hover, focus and contrast treatment.
    @ViewBuilder
    func moleAction(prominent: Bool = false) -> some View {
        if prominent {
            buttonStyle(.automatic)
                .tint(MoleTheme.ink)
        } else {
            buttonStyle(.automatic)
        }
    }

    func moleForm() -> some View {
        formStyle(.grouped).scrollContentBackground(.hidden)
    }

    func moleSearch(_ query: Binding<String>, prompt: String) -> some View {
        searchable(text: query, placement: .toolbar, prompt: Text(prompt))
    }

    func moleToolbar<Actions: View>(@ViewBuilder actions: () -> Actions) -> some View {
        let controls = actions()
        return toolbar {
            ToolbarItemGroup(placement: .primaryAction) { controls }
        }
    }
}

/// Native AppKit segmented control used by macOS system utilities.
struct MoleNativeSegmentedControl<Value: Hashable>: NSViewRepresentable {
    struct Segment: Identifiable {
        let value: Value
        let title: String
        var id: Value { value }
    }

    let segments: [Segment]
    @Binding var selection: Value

    final class Coordinator: NSObject {
        var parent: MoleNativeSegmentedControl

        init(_ parent: MoleNativeSegmentedControl) {
            self.parent = parent
        }

        @objc func changed(_ sender: NSSegmentedControl) {
            let index = sender.selectedSegment
            guard segmentsIndexIsValid(index), index < parent.segments.count else { return }
            parent.selection = parent.segments[index].value
        }

        private func segmentsIndexIsValid(_ index: Int) -> Bool {
            index >= 0
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl(
            labels: segments.map(\.title),
            trackingMode: .selectOne,
            target: context.coordinator,
            action: #selector(Coordinator.changed(_:))
        )
        control.segmentStyle = .capsule
        control.controlSize = .large
        control.sizeToFit()
        return control
    }

    func updateNSView(_ nsView: NSSegmentedControl, context: Context) {
        context.coordinator.parent = self
        if let index = segments.firstIndex(where: { $0.value == selection }) {
            nsView.setSelected(true, forSegment: index)
        }
        if nsView.segmentCount == segments.count {
            for (index, segment) in segments.enumerated() {
                nsView.setLabel(segment.title, forSegment: index)
            }
        }
    }
}

struct MoleSectionHeader: View {
    let title: String
    let symbol: String
    var trailing: String?
    var trailingColor: Color = MoleTheme.muted

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol)
                .font(.callout.weight(.semibold))
                .foregroundStyle(MoleTheme.neutral)
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(MoleTheme.ink)
            Spacer(minLength: 8)
            if let trailing {
                Text(trailing)
                    .font(.caption)
                    .foregroundStyle(trailingColor)
            }
        }
    }
}

struct MolePill: View {
    let title: String
    var symbol: String?
    var tint: Color = MoleTheme.neutralSoft

    var body: some View {
        HStack(spacing: 5) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.caption2.weight(.semibold))
            }
            Text(title)
                .font(.caption.weight(.medium))
                .lineLimit(1)
        }
        .foregroundStyle(MoleTheme.ink.opacity(0.82))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(tint, in: Capsule())
    }
}

struct MoleProgressBar: View {
    let value: Double
    var tint: Color = MoleTheme.neutral
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(MoleTheme.canvasDeep)
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [tint.opacity(0.82), tint],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(0, proxy.size.width * min(1, max(0, value / 100))))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

struct MoleMetricRow: View {
    let label: String
    let value: String
    var valueColor: Color = MoleTheme.ink

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.callout)
                .foregroundStyle(MoleTheme.muted)
            Spacer(minLength: 8)
            Text(value)
                .font(.callout.weight(.medium))
                .foregroundStyle(valueColor)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
    }
}
