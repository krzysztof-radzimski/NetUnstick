import XCTest
import NetUnstickCore
@testable import NetUnstick

final class DashboardSummaryTests: XCTestCase {
    private func check(_ id: String, _ outcome: OperationOutcome, reason: String? = nil) -> CheckPresentation {
        CheckPresentation(id: id, title: id, outcome: "—", reason: nil, technicalDetail: "",
                          symbol: outcome.statusSymbol, resultOutcome: outcome, reasonCode: reason)
    }

    func testSummaryDistinguishesUnusedTunnelFromInconclusiveDiscovery() {
        let summary = DashboardSummary(checks: [
            check("physical_link", .success),
            check("interface_consistency", .skipped, reason: "orphanedTunnel"),
            check("bonjour_permission", .skipped, reason: "inconclusive"),
            check("internet_path", .success)
        ])

        XCTAssertEqual(summary.groups.count, 3)
        XCTAssertEqual(summary.groups.first { $0.example.isInformational }?.checks.map(\.id),
                       ["interface_consistency"])
        XCTAssertEqual(summary.groups.first { $0.example.id == "bonjour_permission" }?.checks.count, 1)
        XCTAssertEqual(summary.groups.first { $0.example.resultOutcome == .success }?.checks.count, 2)
    }

    func testIssuesComeFirstWithoutLosingPartialResultsOrCombiningDifferentOutcomes() {
        let checks = [
            check("local_subnet_route", .success), check("discovery", .cancelled),
            check("internet_path", .timedOut), check("physical_link", .failure),
            check("bonjour_permission", .permissionDenied), check("default_route", .failure)
        ]
        let summary = DashboardSummary(checks: checks)
        XCTAssertEqual(summary.groups.count, 5)
        XCTAssertEqual(summary.orderedChecks.map(\.id).sorted(), checks.map(\.id).sorted())
        XCTAssertEqual(summary.orderedChecks.prefix(2).map(\.id), ["physical_link", "default_route"])
        XCTAssertEqual(Set(summary.orderedChecks.prefix(4).map(\.resultOutcome)), [.failure, .permissionDenied, .timedOut])
        XCTAssertTrue(DashboardSummary(checks: []).groups.isEmpty)
    }
}
