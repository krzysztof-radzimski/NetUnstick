import Foundation
import NetUnstickCore

/// Do historii trafiają wyłącznie agregaty. Surowy snapshot pozostaje w pamięci operacji.
enum NetworkEvidence {
    static func context(_ snapshot: RawNetworkSnapshot) -> SafeEvidence {
        let vpn = VPNStateDetector().assess(snapshot)
        let pathStatus: PublicStatus = snapshot.path.map {
            $0.status == "satisfied" ? .available : $0.status == "unsatisfied" ? .unavailable : .unknown
        } ?? .unknown
        let vpnStatus: PublicStatus = vpn.state == .active ? .active : vpn.state == .inactive ? .inactive : .unknown
        let services: PublicStatus = snapshot.vpnServices == .connected ? .active : snapshot.vpnServices == .disconnected ? .inactive : .unknown
        var fields: [EvidenceKey: EvidenceValue] = [
            .networkStatus: .status(pathStatus), .vpnStatus: .status(vpnStatus),
            .vpnServiceStatus: .status(services), .vpnReason: .errorCode(vpn.reasonCode.rawValue),
            .interfaceCount: .count(snapshot.interfaces.count), .routeCount: .count(snapshot.routes.count),
            .resolverCount: .count(snapshot.resolvers.count), .collectionErrorCount: .count(snapshot.errors.count),
            .pathTransition: .status(snapshot.path.map { $0.transitionObserved ? .active : .inactive } ?? .unknown)
        ]
        if let error = snapshot.errors.first { fields[.collectionErrorCode] = .errorCode(error.code) }
        let milliseconds = snapshot.endedAt.timeIntervalSince(snapshot.startedAt) * 1_000
        if milliseconds.isFinite, milliseconds >= 0, milliseconds < Double(Int.max) {
            fields[.snapshotDurationMilliseconds] = .count(Int(milliseconds))
        }
        return EvidenceSanitizer.sanitize(fields)
    }

    static func details(for kind: NetworkCheckKind, in snapshot: RawNetworkSnapshot) -> [EvidenceKey: EvidenceValue] {
        let physical = snapshot.interfaces.filter {
            $0.isUp && ["wifi", "ethernet", "wired", "cellular"].contains($0.type.lowercased())
        }
        let physicalNames = Set(physical.map(\.name))
        let tunnels = snapshot.interfaces.filter { TunnelSignals.isTunnelName($0.name) }
        let tunnelRoutes = snapshot.routes.filter {
            $0.interfaceName.map(TunnelSignals.isTunnelName) == true && TunnelSignals.isForwardingRoute($0)
        }
        let tunnelResolvers = snapshot.resolvers.filter { $0.interfaceName.map(TunnelSignals.isTunnelName) == true }
        switch kind {
        case .physicalLink:
            return [
                .physicalInterfaceCount: .count(physical.count),
                .addressedPhysicalInterfaceCount: .count(physical.filter { interface in
                    interface.addresses.contains { value in
                        guard let address = IPPrefix(address: value) else { return false }
                        return !address.isLinkLocal && !address.isLoopback && value != "0.0.0.0" && value != "::"
                    }
                }.count),
                .gatewayCount: .count(snapshot.path?.gateways.count ?? 0),
                .ipv4Status: .status(snapshot.path.map { $0.supportsIPv4 ? .available : .unavailable } ?? .unknown),
                .ipv6Status: .status(snapshot.path.map { $0.supportsIPv6 ? .available : .unavailable } ?? .unknown)
            ]
        case .defaultRoute:
            return [
                .defaultRouteCount: .count(snapshot.routes.filter(\.isDefault).count),
                .physicalDefaultRouteCount: .count(snapshot.routes.filter {
                    $0.isDefault && $0.interfaceName.map(physicalNames.contains) == true
                }.count),
                .tunnelRouteCount: .count(tunnelRoutes.count)
            ]
        case .localSubnetRoute:
            return [
                .localRouteCount: .count(snapshot.routes.filter {
                    $0.isLocal && !$0.isCloned && !$0.isDefault && $0.interfaceName.map(physicalNames.contains) == true &&
                        IPPrefix($0.destination).map { !$0.isLinkLocal && !$0.isMulticast } == true
                }.count),
                .tunnelRouteCount: .count(tunnelRoutes.count)
            ]
        case .resolverConfiguration, .unicastDNSResolution:
            return [
                .resolverCount: .count(snapshot.resolvers.count), .tunnelResolverCount: .count(tunnelResolvers.count),
                .searchDomainCount: .count(Set(snapshot.resolvers.flatMap(\.searchDomains)).count)
            ]
        case .internetPath:
            return [.physicalInterfaceCount: .count(physical.count),
                    .selectedTunnelCount: .count(Set((snapshot.path?.selectedInterfaces ?? []).filter(TunnelSignals.isTunnelName)).count)]
        case .proxyConfiguration:
            guard let settings = snapshot.proxy?.settings else { return [.proxyStatus: .status(.unknown), .pacStatus: .status(.unknown)] }
            let manual = ["HTTPEnable", "HTTPSEnable", "SOCKSEnable", "FTPEnable"].contains { settings[$0] == "1" }
            let automatic = ["ProxyAutoConfigEnable", "ProxyAutoDiscoveryEnable"].contains { settings[$0] == "1" }
            return [.proxyStatus: .status(manual ? .active : .inactive), .pacStatus: .status(automatic ? .active : .inactive)]
        case .interfaceConsistency:
            let up = TunnelSignals.upTunnelNames(in: snapshot)
            return [
                .interfaceCount: .count(snapshot.interfaces.count), .tunnelInterfaceCount: .count(tunnels.count),
                .upTunnelInterfaceCount: .count(up.count),
                .linkLocalOnlyTunnelCount: .count(tunnels.filter { TunnelSignals.isSystemInternalTunnel($0, in: snapshot) }.count),
                .unreferencedTunnelCount: .count(TunnelSignals.unreferencedVPNTunnelNames(in: snapshot).count),
                .tunnelRouteCount: .count(tunnelRoutes.count), .tunnelResolverCount: .count(tunnelResolvers.count),
                .inactiveTunnelRouteCount: .count(snapshot.routes.filter {
                    $0.interfaceName.map { TunnelSignals.isTunnelName($0) && !up.contains($0) } == true
                }.count),
                .selectedTunnelCount: .count(Set((snapshot.path?.selectedInterfaces ?? []).filter(TunnelSignals.isTunnelName)).count),
                .dynamicStoreTunnelCount: .count(Set(snapshot.dynamicStoreTunnelInterfaces).count)
            ]
        }
    }
}
