import Foundation
import XCTest
import NetUnstickCore
import NetUnstickNetwork

final class NetworkEvidenceTests: XCTestCase {
    private func snapshot(routes: [RawRoute] = [], resolvers: [RawResolver] = [],
                          selectedTunnel: Bool = false, storeTunnel: Bool = false,
                          service: VPNServiceStatus = .disconnected,
                          errors: [NetworkCollectionError] = [], tunnelUp: Bool = true) -> RawNetworkSnapshot {
        let base = VPNFixtures.snapshot(.noVPN)
        let path = RawPathState(status: "satisfied", availableInterfaces: ["en0", "utun97"],
            selectedInterfaces: selectedTunnel ? ["utun97"] : ["en0"], supportsDNS: true,
            supportsIPv4: true, supportsIPv6: true, gateways: ["192.0.2.1"])
        return RawNetworkSnapshot(startedAt: base.startedAt, endedAt: base.endedAt,
            path: path, interfaces: base.interfaces + [RawInterface(name: "utun97", type: "tunnel", isUp: tunnelUp, addresses: ["10.91.27.3"])],
            routes: base.routes + [RawRoute(destination: "192.0.2.0/24", gateway: nil, interfaceName: "en0", isDefault: false, isLocal: true)] + routes,
            resolvers: base.resolvers + resolvers, proxy: RawProxy(settings: [:]), dynamicStoreVPNKeys: [],
            errors: errors, dynamicStoreTunnelInterfaces: storeTunnel ? ["utun97"] : [], vpnServices: service)
    }

    private func check(_ snapshot: RawNetworkSnapshot, kind: NetworkCheckKind = .interfaceConsistency) async -> OperationResult {
        await SnapshotDiagnosticCheck(kind: kind, snapshot: snapshot).run(context: .init())
    }

    func testUnreferencedTunnelIsInformationalAndDoesNotAuthorizeChanges() async {
        let raw = snapshot()
        let result = await check(raw)
        XCTAssertEqual(result.outcome, .skipped)
        XCTAssertEqual(result.after.values[.errorCode], "orphanedTunnel")
        XCTAssertNil(result.error)
        XCTAssertEqual(result.nextStep, NextStep.restartVPNClient.rawValue)
        XCTAssertEqual(result.before.values[.vpnStatus], "unknown")
        XCTAssertEqual(result.before.values[.vpnReason], "residualTunnel")
        XCTAssertEqual(result.before.values[.vpnServiceStatus], "inactive")
        XCTAssertEqual(result.after.values[.interfaceCount], "2")
        XCTAssertEqual(result.after.values[.unreferencedTunnelCount], "1")
        XCTAssertEqual(result.after.values[.tunnelRouteCount], "0")
        XCTAssertEqual(result.after.values[.tunnelResolverCount], "0")
        XCTAssertEqual(result.after.values[.selectedTunnelCount], "0")
        XCTAssertEqual(result.after.values[.dynamicStoreTunnelCount], "0")
        XCTAssertFalse(VPNStateDetector().assess(raw).permitsNetworkChange)
    }

    func testDNSPathDynamicStoreAndRoutesPreventUnreferencedTunnelClassification() async {
        let resolver = RawResolver(domain: "private.example", searchDomains: ["private.example"],
            nameservers: ["10.91.27.53"], interfaceName: "utun97")
        let route = RawRoute(destination: "10.12.0.0/16", gateway: "10.91.27.1", interfaceName: "utun97", isDefault: false)
        let cases = [snapshot(resolvers: [resolver]), snapshot(selectedTunnel: true),
                     snapshot(storeTunnel: true), snapshot(routes: [route])]
        for raw in cases {
            let result = await check(raw)
            XCTAssertNotEqual(result.after.values[.errorCode], "orphanedTunnel")
            XCTAssertEqual(result.after.values[.unreferencedTunnelCount], "0")
            XCTAssertFalse(VPNStateDetector().assess(raw).permitsNetworkChange)
        }
        let connected = await check(snapshot(service: .connected))
        XCTAssertNotEqual(connected.after.values[.errorCode], "orphanedTunnel")
        let dns = await check(snapshot(resolvers: [resolver]), kind: .resolverConfiguration)
        XCTAssertEqual(dns.outcome, .failure)
        XCTAssertEqual(dns.after.values[.tunnelResolverCount], "1")
    }

    func testInactiveTunnelRouteAndCollectionTimeoutStayDistinctFailures() async {
        let route = RawRoute(destination: "10.12.0.0/16", gateway: "10.91.27.1", interfaceName: "utun97", isDefault: false)
        let failed = await check(snapshot(routes: [route], tunnelUp: false))
        XCTAssertEqual(failed.outcome, .failure)
        XCTAssertEqual(failed.error?.code, "routeViaInactiveTunnel")
        XCTAssertEqual(failed.after.values[.inactiveTunnelRouteCount], "1")
        let timeout = await check(snapshot(errors: [.init(code: "network_path_timed_out")]))
        XCTAssertEqual(timeout.outcome, .timedOut)
        XCTAssertEqual(timeout.before.values[.collectionErrorCount], "1")
        XCTAssertEqual(timeout.before.values[.collectionErrorCode], "network_path_timed_out")
        XCTAssertEqual(timeout.before.values[.vpnStatus], "unknown")
        XCTAssertEqual(timeout.error?.code, "timedOut")
    }

    func testPerCheckCountersDescribeTheirOwnObservations() async {
        let raw = snapshot()
        let physical = await check(raw, kind: .physicalLink)
        let routes = await check(raw, kind: .defaultRoute)
        let resolvers = await check(raw, kind: .resolverConfiguration)
        let proxy = await check(raw, kind: .proxyConfiguration)
        XCTAssertEqual(physical.after.values[.physicalInterfaceCount], "1")
        XCTAssertEqual(physical.after.values[.addressedPhysicalInterfaceCount], "1")
        XCTAssertEqual(routes.after.values[.defaultRouteCount], "1")
        XCTAssertEqual(routes.after.values[.physicalDefaultRouteCount], "1")
        XCTAssertEqual(resolvers.after.values[.resolverCount], "1")
        XCTAssertEqual(resolvers.after.values[.tunnelResolverCount], "0")
        XCTAssertEqual(proxy.after.values[.proxyStatus], "inactive")
        XCTAssertEqual(proxy.after.values[.pacStatus], "inactive")
        for result in [physical, routes, resolvers, proxy] {
            XCTAssertNil(result.after.values[.count], "Ogólna liczba interfejsów nie opisuje wyniku każdej kontroli")
            XCTAssertFalse(result.before.values.isEmpty)
        }
    }

    func testDetailedEvidenceSurvivesPersistenceAndExportWithoutRawNetworkData() async throws {
        let raw = snapshot(resolvers: [RawResolver(domain: "private.example", searchDomains: ["private.example"],
            nameservers: ["10.91.27.53"], interfaceName: "utun97")], errors: [.init(code: "network_dns_permission_denied")])
        let result = await check(raw, kind: .resolverConfiguration)
        let session = ActivitySession(startedAt: raw.startedAt, appVersion: "0.4.2", macOSVersion: "14.0", entries: [result])
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("sessions.json")
        let store = try BoundedSessionStore(fileURL: url)
        try await store.startSession(session)
        try await store.append(result, to: session.id)
        let restored = try BoundedSessionStore(fileURL: url)
        let sessions = try await restored.sessions()
        XCTAssertEqual(sessions, [session])
        let report = ReportRenderer().render(session: try XCTUnwrap(sessions.first))
        let persisted = String(decoding: try Data(contentsOf: url), as: UTF8.self)
        let logged = ActivityLogRecord(session: session, result: result).text
        for secret in ["utun97", "en0", "192.0.2.10", "192.0.2.53", "10.91.27.3", "10.91.27.53", "private.example"] {
            XCTAssertFalse((report + persisted + logged).contains(secret), secret)
        }
        XCTAssertTrue(report.contains("collectionErrorCode=network_dns_permission_denied"))
        XCTAssertTrue(report.contains("tunnelResolverCount=1"))
        XCTAssertTrue(report.contains("vpnServiceStatus=inactive"))
    }

    func testNewEvidenceKeysRejectSensitiveAndMistypedValuesOnBothBoundaries() throws {
        let sensitive = "Corp-WiFi-Secret printer.corp.internal sk_test_secret 8.8.8.8"
        for key in EvidenceKey.allCases {
            XCTAssertTrue(EvidenceSanitizer.sanitize([key: .sensitive(sensitive)]).values.isEmpty)
        }
        XCTAssertTrue(EvidenceSanitizer.sanitize([.tunnelRouteCount: .count(-1), .vpnReason: .status(.active),
            .vpnServiceStatus: .errorCode("private.example")]).values.isEmpty)
        XCTAssertTrue(EvidenceSanitizer.sanitize([.vpnReason: .errorCode("8.8.8.8"),
            .collectionErrorCode: .errorCode("sk_test_secret")]).values.isEmpty)
        for json in [#"{"tunnelRouteCount":"-1"}"#, #"{"interfaceCount":"private.example"}"#,
                     #"{"vpnServiceStatus":"connected_to_private.example"}"#, #"{"vpnReason":"10.91.27.3"}"#] {
            XCTAssertThrowsError(try JSONDecoder().decode(SafeEvidence.self, from: Data(json.utf8)))
        }
        let legacy = try JSONDecoder().decode(SafeEvidence.self, from: Data(#"{"count":"29","errorCode":"orphanedTunnel"}"#.utf8))
        XCTAssertEqual(legacy.values[.count], "29", "Stare raporty pozostają czytelne bez dopisywania brakujących obserwacji")
    }
}
