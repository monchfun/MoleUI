import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case overview
    case disk
    case history
    case tools

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "系统概览"
        case .disk: return "磁盘空间"
        case .history: return "活动记录"
        case .tools: return "清理与工具"
        }
    }

    var subtitle: String {
        switch self {
        case .overview: return "实时健康状态"
        case .disk: return "可视化磁盘分析"
        case .history: return "清理与卸载足迹"
        case .tools: return "安全预览 CLI 命令"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "square.grid.2x2.fill"
        case .disk: return "internaldrive.fill"
        case .history: return "clock.arrow.circlepath"
        case .tools: return "wrench.and.screwdriver.fill"
        }
    }
}

struct AppBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(red: 0.055, green: 0.070, blue: 0.075), Color(red: 0.075, green: 0.075, blue: 0.070)]
                    : [Color(red: 0.93, green: 0.97, blue: 0.96), Color(red: 0.98, green: 0.96, blue: 0.93)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(Color.moleAccent.opacity(colorScheme == .dark ? 0.10 : 0.13))
                .frame(width: 520, height: 520)
                .blur(radius: 90)
                .offset(x: 420, y: -320)

            Circle()
                .fill(Color.moleAmber.opacity(colorScheme == .dark ? 0.05 : 0.08))
                .frame(width: 420, height: 420)
                .blur(radius: 100)
                .offset(x: 300, y: 400)
        }
        .ignoresSafeArea()
    }
}

struct PageTitle<Trailing: View>: View {
    let title: String
    let subtitle: String
    let trailing: () -> Trailing

    init(_ title: String, _ subtitle: String, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            trailing()
        }
        .padding(.top, 30)
    }
}

extension PageTitle where Trailing == EmptyView {
    init(_ title: String, _ subtitle: String) {
        self.init(title, subtitle) { EmptyView() }
    }
}

struct Panel<Content: View>: View {
    let title: String
    let symbol: String
    let tint: Color
    let content: () -> Content

    init(_ title: String, symbol: String, tint: Color = .moleAccent,
         @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.symbol = symbol
        self.tint = tint
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 24, height: 24)
                    .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 0)
            }
            content()
        }
        .padding(17)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.07), radius: 18, y: 7)
    }
}

struct Pill: View {
    let text: String
    let color: Color
    var symbol: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 9, weight: .bold))
            }
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(color.opacity(0.13), in: Capsule())
    }
}

struct MetricBar: View {
    let value: Double
    let tint: Color
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.09))
                Capsule()
                    .fill(LinearGradient(colors: [tint.opacity(0.65), tint],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(height, geometry.size.width * min(1, max(0, value / 100))))
            }
        }
        .frame(height: height)
    }
}

struct ScoreRing: View {
    let score: Int
    var size: CGFloat = 124
    var lineWidth: CGFloat = 12

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.08), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(min(100, max(0, score))) / 100)
                .stroke(
                    AngularGradient(colors: [scoreColor(score).opacity(0.55), scoreColor(score)],
                                    center: .center,
                                    startAngle: .degrees(-90),
                                    endAngle: .degrees(270)),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.5), value: score)
            VStack(spacing: 0) {
                Text("\(score)")
                    .font(.system(size: size * 0.36, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                Text("/ 100")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
    }
}

struct Sparkline: View {
    let values: [Double]
    let color: Color

    var body: some View {
        GeometryReader { geometry in
            let points = normalizedPoints(in: geometry.size)
            ZStack {
                if points.count > 1 {
                    Path { path in
                        path.move(to: CGPoint(x: points[0].x, y: geometry.size.height))
                        for point in points { path.addLine(to: point) }
                        path.addLine(to: CGPoint(x: points[points.count - 1].x, y: geometry.size.height))
                        path.closeSubpath()
                    }
                    .fill(LinearGradient(colors: [color.opacity(0.24), color.opacity(0.01)],
                                         startPoint: .top, endPoint: .bottom))

                    Path { path in
                        path.move(to: points[0])
                        for point in points.dropFirst() { path.addLine(to: point) }
                    }
                    .stroke(color, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                } else {
                    Rectangle().fill(color.opacity(0.2)).frame(height: 1)
                }
            }
        }
    }

    private func normalizedPoints(in size: CGSize) -> [CGPoint] {
        guard !values.isEmpty else { return [] }
        let maximum = max(values.max() ?? 0, 0.0001)
        let step = values.count > 1 ? size.width / CGFloat(values.count - 1) : 0
        return values.enumerated().map { index, value in
            CGPoint(
                x: CGFloat(index) * step,
                y: size.height - CGFloat(min(1, max(0, value / maximum))) * (size.height - 4) - 2
            )
        }
    }
}

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String
    var tint: Color = .moleAccent

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 64, height: 64)
                .background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            Text(title)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .frame(maxWidth: 380)
        }
        .padding(30)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = .moleAccent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Color.black.opacity(0.82))
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(tint.opacity(configuration.isPressed ? 0.7 : 1),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    var tint: Color = .primary

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.primary.opacity(configuration.isPressed ? 0.12 : 0.06),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1))
    }
}
