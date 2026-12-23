import SwiftUI

/// Motyw trzech węzłów z ikony aplikacji. Łuki są dekoracyjne, nie przedstawiają pomiarów.
struct NetworkBanner<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.statusHighContrast) private var contrastOverride
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    let width: CGFloat
    let tone: StatusTone
    let symbol: String
    var working = false
    var completion = 0
    @ViewBuilder let content: () -> Content

    private var highContrast: Bool { contrastOverride || contrast == .increased }
    private var reduceMotion: Bool { systemReduceMotion || CompositionRoot.testOption("--ui-reduce-motion") }

    var body: some View {
        let inset: CGFloat = width < 610 ? 22 : width < 900 ? 30 : 40
        let span = typeSize.isAccessibilitySize ? 0 : min(width * 0.37, 452)
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let colors = palette
        HStack(spacing: 0) {
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(inset)
            if span > 0 {
                emblem(colors)
                    .frame(width: span)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: min(282, width * 0.18 + 112))
        .background {
            ZStack {
                Color(nsColor: .controlBackgroundColor)
                LinearGradient(colors: [colors.deep.opacity(scheme == .dark ? 0.18 : 0.055),
                                        colors.light.opacity(scheme == .dark ? 0.2 : 0.38)],
                               startPoint: .leading, endPoint: .trailing)
                if span > 0 && !highContrast {
                    SignalWaves(colors: colors, span: span)
                        .mask(LinearGradient(stops: [
                            .init(color: .clear, location: 0.4),
                            .init(color: .black.opacity(0.08), location: 0.58),
                            .init(color: .black, location: 0.72)
                        ], startPoint: .leading, endPoint: .trailing))
                }
            }
            .accessibilityHidden(true)
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(highContrast ? .primary : colors.deep.opacity(0.22),
                               lineWidth: highContrast ? 2 : 1)
                .allowsHitTesting(false)
        }
    }

    private func emblem(_ colors: SignalPalette) -> some View {
        let diameter = min(112, max(76, width * 0.127))
        return ZStack {
            ForEach(1...3, id: \.self) { ring in
                let size = diameter * (1 + CGFloat(ring) * 0.46)
                Circle()
                    .fill(colors.light.opacity(0.09))
                    .stroke(.white.opacity(highContrast ? 0 : 0.46), lineWidth: 1)
                    .frame(width: size, height: size)
            }
            Circle()
                .fill(LinearGradient(colors: [colors.light, colors.deep, colors.ink],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay {
                    Circle().strokeBorder(.white.opacity(0.85), lineWidth: 2)
                }
                .shadow(color: colors.deep.opacity(0.33), radius: 16, y: 8)
                .frame(width: diameter, height: diameter)
            Image(systemName: symbol)
                .font(.system(size: diameter * 0.48, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .symbolEffect(.pulse, options: .speed(0.7), isActive: working && !reduceMotion)
                .symbolEffect(.bounce, options: .nonRepeating, value: completion)
                .symbolEffectsRemoved(reduceMotion)
        }
        .frame(width: diameter, height: diameter)
    }

    private var palette: SignalPalette {
        switch tone {
        case .success:
            SignalPalette(light: .mint, deep: Color(red: 0.01, green: 0.53, blue: 0.4), ink: .teal)
        case .failure:
            SignalPalette(light: .orange, deep: Color(red: 0.81, green: 0.2, blue: 0.19), ink: .pink)
        case .attention:
            SignalPalette(light: .yellow, deep: Color(red: 0.78, green: 0.4, blue: 0.04), ink: .orange)
        case .accent:
            SignalPalette(light: .cyan, deep: .blue, ink: .indigo)
        case .information, .neutral:
            SignalPalette(light: .mint, deep: Color(red: 0, green: 0.44, blue: 0.52),
                          ink: Color(red: 0, green: 0.23, blue: 0.31))
        }
    }
}

private struct SignalPalette {
    let light, deep, ink: Color
}

private struct SignalWaves: View {
    let colors: SignalPalette
    let span: CGFloat

    var body: some View {
        Canvas { context, size in
            let x = size.width - span / 2
            let y = size.height / 2
            let unit = min(span, size.height * 1.65)
            let left = CGPoint(x: x - unit * 0.40, y: y + unit * 0.15)
            let right = CGPoint(x: x + unit * 0.35, y: y - unit * 0.16)
            let center = CGPoint(x: x, y: y)

            // Wiązka krzywych przechodzi przez środkowy węzeł niezależnie od proporcji okna.
            for index in -14...14 {
                let shift = CGFloat(index) * unit * 0.018
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height))
                path.addCurve(to: left.offsetBy(dy: shift * 0.54),
                              control1: CGPoint(x: x * 0.36, y: y + shift * 2),
                              control2: CGPoint(x: x - unit * 0.66, y: y - shift))
                path.addCurve(to: center,
                              control1: CGPoint(x: left.x + unit * 0.19, y: left.y + shift),
                              control2: CGPoint(x: x - unit * 0.13, y: y - shift * 0.52))
                path.addCurve(to: right.offsetBy(dy: shift * 0.75),
                              control1: CGPoint(x: x + unit * 0.16, y: y + shift * 0.8),
                              control2: CGPoint(x: right.x - unit * 0.15, y: right.y + shift * 0.36))
                path.addCurve(to: CGPoint(x: size.width, y: y + shift * 1.6),
                              control1: CGPoint(x: right.x + unit * 0.1, y: right.y + shift),
                              control2: CGPoint(x: size.width, y: y + shift * 1.2 - unit * 0.08))
                let main = index == 0
                context.stroke(path, with: .color(colors.deep.opacity(main ? 0.85 : 0.25)),
                               lineWidth: main ? 2.5 : 0.8)
            }
            for point in [left, right] {
                let dot = Path(ellipseIn: CGRect(x: point.x - 6, y: point.y - 6, width: 12, height: 12))
                context.fill(dot, with: .color(.white))
                context.stroke(dot, with: .color(colors.deep), lineWidth: 3)
            }
        }
    }
}

private extension CGPoint {
    func offsetBy(dy: CGFloat) -> CGPoint { CGPoint(x: x, y: y + dy) }
}
