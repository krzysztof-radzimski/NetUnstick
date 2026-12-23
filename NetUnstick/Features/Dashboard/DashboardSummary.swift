import SwiftUI
import NetUnstickCore

/// Grupowanie dotyczy tylko listy kontroli. Nagłówek korzysta z niezależnej oceny sieci.
struct DashboardSummary {
    struct Group: Identifiable {
        let checks: [CheckPresentation]
        let example: CheckPresentation
        var id: String { example.id }

        init?(_ checks: [CheckPresentation]) {
            guard let first = checks.first else { return nil }
            self.checks = checks
            self.example = first
        }
    }

    let groups: [Group]
    var orderedChecks: [CheckPresentation] { groups.flatMap(\.checks) }

    init(checks: [CheckPresentation]) {
        let ordered: [OperationOutcome] = [.failure, .permissionDenied, .timedOut, .cancelled, .skipped]
        let other = checks.filter { !$0.isInformational }
        var sections = ordered.map { outcome in other.filter { $0.resultOutcome == outcome } }
        sections.append(checks.filter(\.isInformational))
        sections.append(other.filter { $0.resultOutcome == .success })
        groups = sections.compactMap(Group.init)
    }
}

extension CheckPresentation {
    var tone: StatusTone { isInformational ? .information : StatusTone(outcome: resultOutcome) }
}

struct CheckOverview: View {
    let summary: DashboardSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 4) {
                ForEach(summary.orderedChecks) { check in
                    Capsule().fill(check.tone.color.gradient).frame(height: 7)
                }
            }
            .accessibilityHidden(true)
            ForEach(summary.groups) { group in
                HStack(spacing: 10) {
                    Image(systemName: group.example.symbol)
                        .font(.title3)
                        .foregroundStyle(group.example.tone.color)
                        .accessibilityHidden(true)
                    Text(group.example.outcome)
                    Spacer(minLength: 4)
                    Text(group.checks.count.formatted())
                        .font(.headline.monospacedDigit())
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
