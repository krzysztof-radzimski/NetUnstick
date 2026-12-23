#if DEBUG
import Foundation
import NetUnstickCore
import NetUnstickNetwork
import NetUnstickRepair

private struct FixtureNetworkCollector: NetworkStateCollecting {
    let snapshot: RawNetworkSnapshot
    func collect() async -> RawNetworkSnapshot { snapshot }
}

private struct FixtureConnectivityProbe: NetworkConnectivityProbing {
    let failsDNS: Bool
    func resolveFixedName() async -> ProbeOutcome { failsDNS ? .failed : .reachable }
    func probeInternet() async -> ProbeOutcome { .reachable }
}

private struct FixtureContentFilterProbe: ContentFilterProbing {
    func observe() async -> ContentFilterObservation {
        .init(activeFilters: 0, attachedSockets: 0, firewallEnabled: false, blockAllIncoming: false)
    }
}

private struct FixtureFileSharingProbe: FileSharingProbing {
    func observe() async -> FileSharingObservation {
        .init(smbListening: true, accountEnabledForSMB: true, sharedFolderCount: 1, guestFolderCount: 1)
    }
}

private struct FixtureBonjourBrowser: BonjourBrowsing {
    func browse(_ service: BonjourService, timeout: Duration) async -> BonjourObservation {
        .init(count: 1, reason: .servicesFound)
    }
}

private actor FixtureRepairCheckRunner: RepairCheckRunning {
    let resolves: Bool
    private var calls = 0
    init(resolves: Bool) { self.resolves = resolves }
    func run(_ id: String, snapshot: RawNetworkSnapshot, context: OperationContext) async -> OperationResult? {
        calls += 1
        let fixed = calls > 1 && resolves
        let now = Date()
        let reason = id == "physical_link" ? "noAddressLease" : "dnsFailure"
        return try? OperationResult(operationID: id, name: id, kind: .diagnostic,
            startedAt: now, endedAt: now, outcome: fixed ? .success : .failure,
            after: EvidenceSanitizer.sanitize([.errorCode: .errorCode(fixed ? "healthy" : reason)]),
            error: fixed ? nil : OperationError(domain: "fixture", code: reason))
    }
}

private struct FixturePrivilegedHelper: RepairHelperCalling {
    func perform(_ action: PrivilegedAction) async -> PrivilegedReply {
        let now = Date()
        return .init(code: .success, result: try! OperationResult(operationID: "fixture.helper", name: "fixture_helper",
            kind: .repair, startedAt: now, endedAt: now, outcome: .success))
    }
}

private struct FixtureWait: RepairWaiting {
    func settle() async throws {}
}

/// Scenariusze UI używają tego samego symulowanego pomocnika przy prezentacji i wykonaniu.
/// Nie sprawdzają ani nie odświeżają rejestracji prawdziwego demona na komputerze testowym.
@MainActor struct IntegrationFixture: PresentationService {
    private let environment: AppEnvironment
    var scenario: String { environment.scenario }
    var vpnServices: VPNServiceStatus { environment.vpnServices }
    let helper = HelperPresentationState.available

    func verifyHelper() async -> HelperHandshakePresentation { .responding(version: PrivilegedProtocol.version) }
    func diagnose() async throws -> [OperationResult] { try await environment.diagnose() }
    func diagnose(onCheck: @escaping @Sendable (OperationResult, Int, Int) -> Void) async throws -> [OperationResult] {
        try await environment.diagnose(onCheck: onCheck)
    }
    func repairCandidate() -> RepairCandidatePresentation? { environment.repairCandidate() }
    func repairCandidates() -> [RepairCandidatePresentation] { environment.repairCandidates() }
    func selectRepairCandidate(_ index: Int) { environment.selectRepairCandidate(index) }
    func executeRepair(onPhase: @escaping @Sendable (String, OperationOutcome) -> Void) async -> OperationResult? {
        await environment.executeRepair(onPhase: onPhase)
    }
    func refreshVPN(stabilize: Bool) async -> VPNAssessment { await environment.refreshVPN(stabilize: stabilize) }
    func recordCancellation() async { await environment.recordCancellation() }
    func loadSessions() async throws -> [ActivitySession] { try await environment.loadSessions() }
    func clearHistory() async throws { try await environment.clearHistory() }
    func preview(_ session: ActivitySession) -> String { environment.preview(session) }
    func testDeviceConnection(host: String, port: UInt16) async -> OperationResult? {
        await environment.testDeviceConnection(host: host, port: port)
    }

    static func make(scenario: String) throws -> Self {
        guard ["healthy", "fault", "verified", "unresolved", "vpn-active", "vpn-unknown"].contains(scenario)
        else { throw SessionStoreError.ioFailure }
        let leaseFailure = scenario == "verified" || scenario == "unresolved"
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let file = root.appendingPathComponent("DerivedData/UITestSessions/\(UUID().uuidString)/sessions.json")
        let environment = try AppEnvironment(collector: FixtureNetworkCollector(snapshot: snapshot(vpn: scenario, leaseFailure: leaseFailure)),
            probe: FixtureConnectivityProbe(failsDNS: ["fault", "vpn-active", "vpn-unknown"].contains(scenario)),
            bonjour: FixtureBonjourBrowser(), store: BoundedSessionStore(fileURL: file),
            fileSharing: FixtureFileSharingProbe(), filters: FixtureContentFilterProbe(),
            repairChecks: FixtureRepairCheckRunner(resolves: scenario == "verified"),
            repairHelper: FixturePrivilegedHelper(), repairWait: FixtureWait(),
            dhcpInterfaces: { leaseFailure ? ["en0"] : [] })
        return Self(environment: environment)
    }

    private static func snapshot(vpn: String, leaseFailure: Bool) -> RawNetworkSnapshot {
        let now = Date()
        let active = vpn == "vpn-active", unknown = vpn == "vpn-unknown"
        let tunnel = active || unknown ? [RawInterface(name: "utun1", type: "other", isUp: active, addresses: [])] : []
        let route = active ? [RawRoute(destination: "10.0.0.0/8", gateway: nil, interfaceName: "utun1", isDefault: false)] : []
        return RawNetworkSnapshot(startedAt: now, endedAt: now,
            path: RawPathState(status: "satisfied", availableInterfaces: ["en0"], selectedInterfaces: ["en0"],
                supportsDNS: true, supportsIPv4: true, supportsIPv6: false, gateways: ["192.0.2.1"]),
            interfaces: [RawInterface(name: "en0", type: "wifi", isUp: true, addresses: [leaseFailure ? "169.254.1.2/16" : "192.0.2.2/24"])] + tunnel,
            routes: [RawRoute(destination: "0.0.0.0/0", gateway: "192.0.2.1", interfaceName: "en0", isDefault: true),
                RawRoute(destination: "192.0.2.0/24", gateway: nil, interfaceName: "en0", isDefault: false, isLocal: true)] + route,
            resolvers: [RawResolver(domain: "secret.corp", searchDomains: ["secret.corp"],
                nameservers: ["192.0.2.53"], interfaceName: "en0")],
            proxy: nil, dynamicStoreVPNKeys: [], errors: [])
    }
}
#endif
