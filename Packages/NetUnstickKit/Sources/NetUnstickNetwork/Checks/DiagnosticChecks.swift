import Foundation
import Darwin
import Network
import NetUnstickCore

/// Closed reason codes. User-facing copy is kept beside each stable code.


public enum ProbeOutcome: Sendable { case reachable, nxdomain, timeout, serverUnavailable, noPath, failed }
public protocol NetworkConnectivityProbing: Sendable {
    func resolveFixedName() async -> ProbeOutcome
    func probeInternet() async -> ProbeOutcome
}

/// Controlled, read-only probes. Neither resolved addresses nor command output leave this type.
public struct SystemNetworkConnectivityProbe: NetworkConnectivityProbing {
    public init() {}
    public func resolveFixedName() async -> ProbeOutcome {
        await Task.detached(priority: .utility) {
            var hints = addrinfo(ai_flags: AI_ADDRCONFIG, ai_family: AF_UNSPEC, ai_socktype: SOCK_STREAM,
                                 ai_protocol: IPPROTO_TCP, ai_addrlen: 0, ai_canonname: nil,
                                 ai_addr: nil, ai_next: nil)
            var result: UnsafeMutablePointer<addrinfo>?
            let status = getaddrinfo("example.com", nil, &hints, &result)
            if let result { freeaddrinfo(result) }
            switch status {
            case 0: return ProbeOutcome.reachable
            case EAI_NONAME: return .nxdomain
            case EAI_AGAIN: return .timeout
            case EAI_FAIL: return .serverUnavailable
            default: return .failed
            }
        }.value
    }
    public func probeInternet() async -> ProbeOutcome {
        await withCheckedContinuation { continuation in
            let connection = NWConnection(host: "1.1.1.1", port: 443, using: .tcp)
            let gate = ProbeCompletion(continuation: continuation, connection: connection)
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: gate.finish(.reachable)
                case .failed: gate.finish(.noPath)
                case .cancelled: gate.finish(.failed)
                default: break
                }
            }
            connection.start(queue: DispatchQueue(label: "NetUnstick.InternetProbe"))
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3) { gate.finish(.timeout) }
        }
    }
}

private final class ProbeCompletion: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<ProbeOutcome, Never>?
    private let connection: NWConnection
    init(continuation: CheckedContinuation<ProbeOutcome, Never>, connection: NWConnection) {
        self.continuation = continuation; self.connection = connection
    }
    func finish(_ value: ProbeOutcome) {
        lock.lock(); let callback = continuation; continuation = nil; lock.unlock()
        guard let callback else { return }
        connection.cancel(); callback.resume(returning: value)
    }
}



public struct SnapshotDiagnosticCheck: DiagnosticCheck {
    public let kind: NetworkCheckKind
    public var id: String { kind.id }
    public var name: String { kind.id }
    private let snapshot: RawNetworkSnapshot
    private let probe: any NetworkConnectivityProbing
    private let limit: Duration
    public init(kind: NetworkCheckKind, snapshot: RawNetworkSnapshot,
                probe: any NetworkConnectivityProbing = SystemNetworkConnectivityProbe(), timeout: Duration? = nil) {
        self.kind = kind; self.snapshot = snapshot; self.probe = probe; self.limit = timeout ?? kind.timeout
    }
    public func run(context: OperationContext) async -> OperationResult {
        let start = context.clock.now()
        let reason: NetworkCheckReason
        if Task.isCancelled || (try? context.cancellation.checkCancellation()) == nil {
            reason = .cancelled
        } else {
            reason = await boundedDecision()
        }
        let finalReason = Task.isCancelled || (try? context.cancellation.checkCancellation()) == nil ? .cancelled : reason
        let outcome: OperationOutcome
        switch finalReason {
        case .healthy, .internetReachable: outcome = .success
        case .dataIncomplete, .environmentLimited, .internetUnavailable, .localRouteMissing, .orphanedTunnel: outcome = .skipped
        case .cancelled: outcome = .cancelled
        case .timedOut, .dnsTimeout: outcome = .timedOut
        default: outcome = .failure
        }
        var fields = NetworkEvidence.details(for: kind, in: snapshot)
        fields[.checkStatus] = .status(outcome == .success ? .passed : outcome == .failure ? .failed : .unknown)
        fields[.errorCode] = .errorCode(finalReason.rawValue)
        let evidence = EvidenceSanitizer.sanitize(fields)
        return try! OperationResult(operationID: id, name: name, kind: .diagnostic,
                                    startedAt: start, endedAt: max(start, context.clock.now()), outcome: outcome,
                                    before: NetworkEvidence.context(snapshot), after: evidence,
                                    error: outcome == .failure || outcome == .timedOut
                                        ? try? OperationError(domain: "network_diagnosis", code: finalReason.rawValue) : nil,
                                    nextStep: nextStep(for: finalReason).rawValue)
    }
    private func nextStep(for reason: NetworkCheckReason) -> NextStep {
        switch reason {
        case .healthy, .internetReachable: .reviewDetails
        case .orphanedTunnel: .restartVPNClient
        case .residualDefaultRoute, .localRouteViaTunnel, .residualScopedDNS, .resolverOrder,
             .residualSearchDomain, .routeViaInactiveTunnel, .routingConflict: .verifyVPN
        case .activePAC, .activeProxy: .contactSupport
        default: .retryCheck
        }
    }
    private func boundedDecision() async -> NetworkCheckReason {
        // The bounded race also handles probes that ignore task cancellation.
        let (stream, continuation) = AsyncStream.makeStream(of: NetworkCheckReason.self, bufferingPolicy: .bufferingNewest(1))
        let worker = Task { continuation.yield(await decide()); continuation.finish() }
        let timer = Task {
            try? await Task.sleep(for: limit)
            continuation.yield(.timedOut); continuation.finish()
        }
        var iterator = stream.makeAsyncIterator()
        let value = await withTaskCancellationHandler { await iterator.next() ?? .cancelled } onCancel: {
            continuation.yield(.cancelled); continuation.finish(); worker.cancel(); timer.cancel()
        }
        worker.cancel(); timer.cancel(); continuation.finish()
        return value
    }
    private func decide() async -> NetworkCheckReason {
        let s = snapshot
        guard s.endedAt >= s.startedAt else { return .dataIncomplete }
        let relevantErrors = s.errors.filter { error in
            switch kind {
            case .physicalLink, .interfaceConsistency: return error.code.contains("interface") || error.code.contains("path") || error.code.contains("collection")
            case .defaultRoute, .localSubnetRoute: return error.code.contains("route") || error.code.contains("collection")
            case .resolverConfiguration, .unicastDNSResolution: return error.code.contains("dns") || error.code.contains("path") || error.code.contains("collection")
            case .internetPath: return error.code.contains("path") || error.code.contains("collection")
            case .proxyConfiguration: return error.code.contains("proxy") || error.code.contains("collection")
            }
        }
        if relevantErrors.contains(where: { $0.code.contains("cancelled") }) { return .cancelled }
        if relevantErrors.contains(where: { $0.code.contains("timed_out") || $0.code.contains("timeout") }) { return .timedOut }
        if !relevantErrors.isEmpty { return .dataIncomplete }
        guard let path = s.path, !s.interfaces.isEmpty else { return .dataIncomplete }
        if path.status == "unsatisfied" { return .environmentLimited }
        let physical = s.interfaces.filter { $0.isUp && ($0.type == "wifi" || $0.type == "ethernet" || $0.type == "wired" || $0.type == "cellular") }
        let physicalNames = Set(physical.map(\.name))
        // System-internal utun devices (link-local only, unreferenced) are not VPN tunnels.
        let vpnTunnels = TunnelSignals.vpnTunnelNames(in: s)
        let upTunnels = TunnelSignals.upTunnelNames(in: s)
        let loopbacks = Set(s.interfaces.filter { $0.type == "loopback" || $0.name.hasPrefix("lo") }.map(\.name))
        switch kind {
        case .physicalLink:
            guard !physical.isEmpty else { return s.path?.status == "unsatisfied" ? .noPhysicalLink : .dataIncomplete }
            guard physical.contains(where: { $0.addresses.contains(where: Self.usableAddress) }) else { return .noAddressLease }
            return s.routes.contains(where: { $0.isDefault && $0.interfaceName.map(physicalNames.contains) == true && $0.gateway != nil }) || !(s.path?.gateways.isEmpty ?? true) ? .healthy : .noGateway
        case .defaultRoute:
            guard !s.routes.isEmpty else { return .dataIncomplete }
            let defaults = s.routes.filter(\.isDefault)
            guard !defaults.isEmpty else { return .noDefaultRoute }
            if defaults.contains(where: { $0.interfaceName.map(Self.isTunnel) == true && (s.path?.selectedInterfaces.contains($0.interfaceName ?? "") != true || !upTunnels.contains($0.interfaceName ?? "")) }) { return .residualDefaultRoute }
            let families = Dictionary(grouping: defaults, by: { $0.destination.contains(":") ? "ipv6" : "ipv4" })
            return families.values.contains(where: { $0.count > 1 }) ? .duplicateDefaultRoute : .healthy
        case .localSubnetRoute:
            guard !physical.isEmpty else { return .dataIncomplete }
            let hosts = physical.flatMap(\.addresses).compactMap { IPPrefix(address: $0) }
                .filter { !$0.isLinkLocal && !$0.isLoopback }
            // Every entry covering a physical address, without neighbour-cache clones or loopback delivery.
            let candidates = s.routes.compactMap { route -> (route: RawRoute, network: IPPrefix)? in
                guard !route.isDefault, !route.isCloned, route.interfaceName.map(loopbacks.contains) != true,
                      let network = IPPrefix(route.destination), !network.isLinkLocal, !network.isMulticast,
                      hosts.contains(where: network.contains) else { return nil }
                return (route, network)
            }
            guard !candidates.isEmpty else { return .localRouteMissing }
            let longest = candidates.map(\.network.prefix).max()!
            let best = candidates.filter { $0.network.prefix == longest }
            guard best.allSatisfy({ $0.route.interfaceName.map(physicalNames.contains) == true }) else { return .localRouteViaTunnel }
            // A more specific forwarding entry through another interface inside a directly connected
            // network diverts part of the LAN even though the host's own address still resolves physically.
            let connected = candidates.filter { $0.route.isLocal && $0.route.interfaceName.map(physicalNames.contains) == true }.map(\.network)
            let shadowed = s.routes.contains { route in
                guard !route.isDefault, TunnelSignals.isForwardingRoute(route), let name = route.interfaceName,
                      !physicalNames.contains(name), !loopbacks.contains(name),
                      let network = IPPrefix(route.destination) else { return false }
                return connected.contains { $0.prefix < network.prefix && $0.contains(network) }
            }
            return shadowed ? .localRouteViaTunnel : .healthy
        case .resolverConfiguration:
            guard !s.resolvers.isEmpty else { return .resolverMissing }
            guard s.resolvers.contains(where: { !$0.nameservers.isEmpty }) else { return .resolverMissing }
            let tunnelResolvers = s.resolvers.filter { $0.interfaceName.map(Self.isTunnel) == true }
            if !tunnelResolvers.isEmpty {
                if tunnelResolvers.contains(where: { !upTunnels.contains($0.interfaceName ?? "") }) { return .residualScopedDNS }
                if let first = s.resolvers.first, first.interfaceName.map(Self.isTunnel) == true,
                   s.resolvers.contains(where: { $0.interfaceName.map(physicalNames.contains) == true }) { return .resolverOrder }
                return .residualScopedDNS
            }
            // A global search domain is residual only when no physical interface's own DNS service declares it.
            let declaredByPhysical = Set(s.resolvers.filter { $0.interfaceName.map(physicalNames.contains) == true }
                .flatMap { ($0.domain.map { [$0] } ?? []) + $0.searchDomains })
            if !vpnTunnels.isEmpty, s.resolvers.contains(where: { resolver in
                resolver.interfaceName == nil && resolver.searchDomains.contains { !declaredByPhysical.contains($0) }
            }) { return .residualSearchDomain }
            return .healthy
        case .unicastDNSResolution:
            guard let path = s.path else { return .dataIncomplete }
            guard path.status == "satisfied" else { return .dnsNoPath }
            guard s.resolvers.contains(where: { !$0.nameservers.isEmpty }) else { return .dnsServerUnavailable }
            switch await probe.resolveFixedName() {
            case .reachable: return .healthy
            case .nxdomain: return .dnsNXDomain
            case .timeout: return .dnsTimeout
            case .serverUnavailable: return .dnsServerUnavailable
            case .noPath: return .dnsNoPath
            case .failed: return .dnsFailure
            }
        case .internetPath:
            guard let path = s.path else { return .dataIncomplete }
            guard path.status == "satisfied", !physical.isEmpty else { return .localPathUnavailable }
            return await probe.probeInternet() == .reachable ? .internetReachable : .internetUnavailable
        case .proxyConfiguration:
            guard let settings = s.proxy?.settings else { return .dataIncomplete }
            if settings["ProxyAutoConfigEnable"] == "1" || settings["ProxyAutoDiscoveryEnable"] == "1" { return .activePAC }
            if ["HTTPEnable", "HTTPSEnable", "SOCKSEnable", "FTPEnable"].contains(where: { settings[$0] == "1" }) { return .activeProxy }
            return .healthy
        case .interfaceConsistency:
            if s.path?.transitionObserved == true { return .unstableAfterDisconnect }
            let all = Set(s.interfaces.map(\.name))
            if s.routes.contains(where: { $0.interfaceName.map { !all.contains($0) } == true }) { return .expectedInterfaceMissing }
            if s.routes.contains(where: { $0.interfaceName.map(Self.isTunnel) == true && !upTunnels.contains($0.interfaceName ?? "") }) { return .routeViaInactiveTunnel }
            // Multicast, link-local and neighbour-cache entries legitimately repeat per interface, and
            // macOS keeps an interface-scoped copy of a connected network for every additional interface
            // on that network (Ethernet plus Wi-Fi). Only unscoped entries for one destination through
            // different interfaces, such as a connected network and a tunnel, are a conflict.
            let comparable = s.routes.filter { route in
                guard !route.isDefault, !route.isCloned, !route.isScoped else { return false }
                return IPPrefix(route.destination).map { !$0.isMulticast && !$0.isLinkLocal } ?? true
            }
            let grouped = Dictionary(grouping: comparable, by: \.destination)
            if grouped.values.contains(where: { Set($0.compactMap(\.interfaceName)).count > 1 }) { return .routingConflict }
            // Informacja dotyczy tylko tuneli bez żadnego odwołania do ruchu lub konfiguracji.
            // Pozostawienie takiego interfejsu nie potwierdza awarii ani zgody na naprawę.
            if !vpnTunnels.isEmpty, s.vpnServices != .connected, s.dynamicStoreVPNKeys.isEmpty,
               TunnelSignals.unreferencedVPNTunnelNames(in: s) == vpnTunnels { return .orphanedTunnel }
            return .healthy
        }
    }
    private static func isTunnel(_ name: String) -> Bool { TunnelSignals.isTunnelName(name) }
    private static func usableAddress(_ address: String) -> Bool {
        !address.hasPrefix("169.254.") && !address.hasPrefix("fe80:") && address != "0.0.0.0" && address != "::"
    }
}
