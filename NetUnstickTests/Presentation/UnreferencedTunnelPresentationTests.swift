import XCTest
import NetUnstickCore
import NetUnstickNetwork
@testable import NetUnstick

@MainActor private final class UnreferencedTunnelService: PresentationService {
    let scenario = "fixture"
    let helper = HelperPresentationState.available
    let vpnServices: VPNServiceStatus
    let results: [OperationResult]
    init(vpnServices: VPNServiceStatus = .disconnected, results: [OperationResult]? = nil) {
        self.vpnServices = vpnServices
        self.results = results ?? Self.completeResults()
    }
    static func result(_ kind: NetworkCheckKind, outcome: OperationOutcome, reason: String) -> OperationResult {
        let now = Date()
        return try! OperationResult(operationID: kind.id, name: kind.id, kind: .diagnostic,
            startedAt: now, endedAt: now, outcome: outcome,
            after: EvidenceSanitizer.sanitize([.errorCode: .errorCode(reason)]),
            error: [.failure, .permissionDenied, .timedOut].contains(outcome) ?
                try! OperationError(domain: "network_diagnosis", code: reason) : nil)
    }
    static func completeResults() -> [OperationResult] {
        NetworkCheckKind.allCases.map {
            result($0, outcome: $0 == .interfaceConsistency ? .skipped : .success,
                   reason: $0 == .interfaceConsistency ? "orphanedTunnel" : "healthy")
        }
    }
    func diagnose() async throws -> [OperationResult] { results }
    func repairCandidate() -> RepairCandidatePresentation? { nil }
    func refreshVPN(stabilize: Bool) async -> VPNAssessment { .init(state: .unknown, reasonCode: .residualTunnel) }
}

@MainActor final class UnreferencedTunnelPresentationTests: XCTestCase {
    private func diagnose(_ service: UnreferencedTunnelService) async throws -> PresentationStore {
        let store = PresentationStore(service: service)
        store.startDiagnosis()
        for _ in 0..<50 where store.isRunning { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(store.isRunning)
        return store
    }

    func testUnusedTunnelHasInformationLabelAndNeverUnlocksRepair() async throws {
        let store = try await diagnose(UnreferencedTunnelService())
        XCTAssertEqual(store.state, .residual)
        let check = try XCTUnwrap(store.checks.first { $0.id == "interface_consistency" })
        XCTAssertTrue(check.isInformational)
        XCTAssertEqual(check.outcome, L10n.text("check_information"))
        XCTAssertEqual(check.resultOutcome, .skipped)
        XCTAssertEqual(check.symbol, "info.circle")
        XCTAssertFalse(store.vpn.permitsNetworkChange)
        XCTAssertNil(store.candidate)
        XCTAssertFalse(store.canConfirmRepair)
    }

    func testUnknownOrConnectedVPNServicesCannotBeCalledWorkingNetworkAfterDisconnect() async throws {
        for services in [VPNServiceStatus.unknown, .connected] {
            let store = try await diagnose(UnreferencedTunnelService(vpnServices: services))
            XCTAssertEqual(store.state, .unknown)
            XCTAssertFalse(store.vpn.permitsNetworkChange)
            XCTAssertNil(store.candidate)
        }
    }

    func testMissingOrInconclusiveBasicCheckPreventsWorkingNetworkSummary() async throws {
        for kind in NetworkCheckKind.allCases where kind != .interfaceConsistency {
            let missing = UnreferencedTunnelService.completeResults().filter { $0.operationID != kind.id }
            let absent = try await diagnose(UnreferencedTunnelService(results: missing))
            XCTAssertNotEqual(absent.state, .residual, kind.id)
            for outcome in [OperationOutcome.skipped, .failure, .cancelled, .timedOut] {
                let results = UnreferencedTunnelService.completeResults().map {
                    $0.operationID == kind.id ? UnreferencedTunnelService.result(kind, outcome: outcome, reason: "dataIncomplete") : $0
                }
                let store = try await diagnose(UnreferencedTunnelService(results: results))
                XCTAssertNotEqual(store.state, .residual, "\(kind.id): \(outcome)")
                XCTAssertFalse(store.vpn.permitsNetworkChange)
            }
        }
    }

    func testOtherInterfaceFindingsAreNotRelabeledAsInformation() async throws {
        for (outcome, reason) in [(OperationOutcome.failure, "routeViaInactiveTunnel"), (.skipped, "dataIncomplete")] {
            let results = UnreferencedTunnelService.completeResults().map {
                $0.operationID == "interface_consistency" ? UnreferencedTunnelService.result(.interfaceConsistency,
                    outcome: outcome, reason: reason) : $0
            }
            let store = try await diagnose(UnreferencedTunnelService(results: results))
            XCTAssertEqual(store.state, .unknown)
            let check = try XCTUnwrap(store.checks.first { $0.id == "interface_consistency" })
            XCTAssertFalse(check.isInformational)
            XCTAssertEqual(check.resultOutcome, outcome)
        }
    }
}
