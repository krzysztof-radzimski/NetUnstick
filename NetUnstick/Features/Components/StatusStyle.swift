import SwiftUI
import NetUnstickCore

private struct StatusHighContrastKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Uwzględnia zmiany kontrastu w macOS oraz wymuszenie wyglądu w testach.
    var statusHighContrast: Bool {
        get { self[StatusHighContrastKey.self] }
        set { self[StatusHighContrastKey.self] = newValue }
    }
}

/// Kolor uzupełnia tekst i symbol wyniku.
enum StatusTone {
    case accent, information, success, attention, failure, neutral

    init(state: NetworkPresentationState) {
        switch state {
        case .healthy, .residual, .residualRoutes: self = .success
        case .problem: self = .failure
        case .investigating: self = .accent
        case .unknown, .serverNotReady: self = .attention
        }
    }

    init(outcome: OperationOutcome) {
        switch outcome {
        case .success: self = .success
        case .failure: self = .failure
        case .permissionDenied, .timedOut: self = .attention
        case .skipped, .cancelled: self = .neutral
        }
    }

    var color: Color {
        switch self {
        case .accent: .accentColor
        case .information: .teal
        case .success: .green
        case .attention: .orange
        case .failure: .red
        case .neutral: .secondary
        }
    }
}

extension OperationOutcome {
    var statusSymbol: String {
        switch self {
        case .success: "checkmark.circle"
        case .failure: "exclamationmark.triangle"
        case .permissionDenied: "hand.raised"
        case .timedOut: "clock.badge.exclamationmark"
        case .skipped: "minus.circle"
        case .cancelled: "stop.circle"
        }
    }
}

struct StatusIcon: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.statusHighContrast) private var highContrast
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    let symbol: String
    var tone: StatusTone = .information
    var size: CGFloat = 38
    var isWorking = false
    var completion = 0

    private var reduceMotion: Bool {
        systemReduceMotion || CompositionRoot.testOption("--ui-reduce-motion")
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(highContrast || contrast == .increased ? Color.primary : tone.color)
            .symbolEffect(.pulse, options: .speed(0.7), isActive: isWorking && !reduceMotion)
            .symbolEffect(.bounce, options: .nonRepeating, value: completion)
            .symbolEffectsRemoved(reduceMotion)
            .frame(width: size, height: size)
            .background(tone.color.opacity(0.12), in: RoundedRectangle(cornerRadius: size * 0.30))
            .accessibilityHidden(true)
    }
}

/// Kolor dotyczy tylko ikony. Tekst zachowuje kontrast systemowy.
struct StatusLabelStyle: LabelStyle {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.statusHighContrast) private var highContrast
    var tone: StatusTone = .information

    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            configuration.icon
                .foregroundStyle(highContrast || contrast == .increased ? Color.primary : tone.color)
                .accessibilityHidden(true)
            configuration.title
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct StatusPanel: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.statusHighContrast) private var contrastOverride
    let tone: StatusTone
    let emphasized: Bool
    let contentPadding: CGFloat?

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let accent = tone == .neutral ? Color.primary : tone.color
        content
            .padding(contentPadding ?? (emphasized ? 24 : 20))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                shape.fill(Color(nsColor: .controlBackgroundColor))
                    .overlay { shape.fill(accent.opacity(tintOpacity)) }
                    .shadow(color: .black.opacity(highContrast ? 0 : 0.045), radius: 5, y: 2)
            }
            .overlay {
                shape.strokeBorder(highContrast ? Color.primary : accent.opacity(tone == .neutral ? 0.105 : 0.28),
                                   lineWidth: highContrast ? 2 : 1)
                    .allowsHitTesting(false)
            }
    }

    private var tintOpacity: Double {
        if highContrast { return 0 }
        if tone == .neutral { return colorScheme == .dark ? 0.035 : 0 }
        return colorScheme == .dark ? 0.1 : 0.045
    }

    private var highContrast: Bool { contrastOverride || contrast == .increased }
}

extension View {
    func statusPanel(tone: StatusTone = .neutral, emphasized: Bool = false, contentPadding: CGFloat? = nil) -> some View {
        modifier(StatusPanel(tone: tone, emphasized: emphasized, contentPadding: contentPadding))
    }
}

/// Na szerokim ekranie ogranicza długość wierszy tekstu, w małym oknie oddaje miejsce treści.
struct NetworkPage<Content: View>: View {
    @ViewBuilder let content: (CGFloat) -> Content

    var body: some View {
        GeometryReader { proxy in
            let margin: CGFloat = proxy.size.width < 700 ? 20 : 32
            let width = min(1160, max(0, proxy.size.width - 2 * margin))
            ScrollView {
                content(width)
                    .frame(width: width, alignment: .leading)
                    .padding(.top, 20)
                    .padding(.bottom, 32)
                    .frame(maxWidth: .infinity)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct OutcomeLabel: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    let outcome: String
    let symbol: String
    let tone: StatusTone

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                Text(title).fontWeight(.medium)
                Spacer(minLength: 8)
                verdict
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(title).fontWeight(.medium)
                verdict
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var verdict: some View {
        Label(outcome, systemImage: symbol)
            .labelStyle(StatusLabelStyle(tone: tone))
            .font(typeSize.isAccessibilitySize ? .system(size: 18, weight: .medium) : .callout.weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(tone.color.opacity(0.1), in: Capsule())
    }
}
