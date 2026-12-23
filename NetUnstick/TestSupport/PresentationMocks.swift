#if DEBUG
import Foundation
import SwiftUI
import NetUnstickCore
import NetUnstickNetwork

@MainActor struct MockPresentationService: PresentationService {
    let scenario: String
    var helper: HelperPresentationState {
        switch scenario {
        case "permission-denied": .denied
        case "helper-approval": .approvalRequired
        case "healthy": .available
        default: .unavailable
        }
    }
    var vpnServices: VPNServiceStatus {
        switch scenario {
        case "vpn-active": .connected
        case "vpn-unknown", "default": .unknown
        default: .disconnected
        }
    }
    static func fromLaunchArguments() -> Self {
        let value = ProcessInfo.processInfo.arguments.first { $0.hasPrefix("--scenario=") }?.replacingOccurrences(of: "--scenario=", with: "") ?? "default"
        return Self(scenario: value)
    }
    func repairCandidate() -> RepairCandidatePresentation? {
        guard ["dns-residue", "route-blocked", "repair-success", "repair-failure"].contains(scenario) else { return nil }
        return RepairCandidatePresentation(change: L10n.text("candidate_change"), reason: L10n.text("candidate_reason"), resource: L10n.text("candidate_resource"), impact: L10n.text("candidate_impact"), permission: L10n.text("candidate_permission"), verification: L10n.text("candidate_verification"))
    }
    func diagnose() async throws -> [OperationResult] {
        try await Task.sleep(for: scenario == "operation-progress" ? .seconds(8) : .milliseconds(450))
        try Task.checkCancellation()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        if scenario == "vpn-residual" {
            return NetworkCheckKind.allCases.map { kind in
                let informational = kind == .interfaceConsistency
                return try! OperationResult(operationID: kind.id, name: kind.id, kind: .diagnostic,
                    startedAt: now, endedAt: now, outcome: informational ? .skipped : .success,
                    after: EvidenceSanitizer.sanitize([
                        .errorCode: .errorCode(informational ? "orphanedTunnel" : "healthy"),
                        .checkStatus: .status(informational ? .unknown : .passed)
                    ]))
            }
        }
        if scenario == "route-recheck" {
            return [("default_route", "residualDefaultRoute"), ("local_subnet_route", "localRouteViaTunnel"),
                    ("interface_consistency", "unstableAfterDisconnect")].map { id, code in
                try! OperationResult(operationID: id, name: id, kind: .diagnostic,
                    startedAt: now, endedAt: now, outcome: .failure,
                    after: EvidenceSanitizer.sanitize([.errorCode: .errorCode(code)]),
                    error: try! OperationError(domain: "network_diagnosis", code: code))
            }
        }
        let names = [("network", "physical_link"), ("dns", "unicast_dns_resolution"),
                     ("route", "local_subnet_route"), ("bonjour", "bonjour_discovery")]
        return names.map { name, operation in
            let bad = (scenario == "dns-residue" && name == "dns") || (scenario == "route-blocked" && name == "route") || (scenario == "bonjour-denied" && name == "bonjour") || (scenario == "permission-denied" && name == "bonjour") || (scenario == "timeout" && name == "network") || (scenario == "no-receiver" && name == "bonjour")
            let outcome: OperationOutcome = bad ? (scenario == "no-receiver" ? .skipped : scenario == "permission-denied" || scenario == "bonjour-denied" ? .permissionDenied : scenario == "timeout" ? .timedOut : .failure) : .success
            return try! OperationResult(operationID: "mock.\(name)", name: operation, kind: .diagnostic, startedAt: now, endedAt: now.addingTimeInterval(0.2), outcome: outcome, error: bad ? try! OperationError(domain: "Mock", code: scenario.replacingOccurrences(of: "-", with: "_")) : nil, nextStep: bad ? "Run a new diagnosis or contact your administrator." : nil)
        }
    }
    func executeRepair(onPhase: @escaping @Sendable (String, OperationOutcome) -> Void) async -> OperationResult? {
        guard repairCandidate() != nil else { return nil }
        for phase in ["before_snapshot", "read_only_retry", "after_snapshot", "recheck"] {
            onPhase(phase, .success)
            try? await Task.sleep(for: .milliseconds(70))
        }
        let now = Date(timeIntervalSince1970: 1_700_000_001)
        let outcome: OperationOutcome = scenario == "repair-success" ? .success : .failure
        return try? OperationResult(operationID: "fake.repair", name: "retryCheck", kind: .repair,
            startedAt: now, endedAt: now.addingTimeInterval(0.3), outcome: outcome,
            error: outcome == .failure ? OperationError(domain: "repair", code: "recheck_failed") : nil,
            nextStep: outcome == .success ? NextStep.reviewDetails.rawValue : NextStep.contactSupport.rawValue)
    }
}

#endif
