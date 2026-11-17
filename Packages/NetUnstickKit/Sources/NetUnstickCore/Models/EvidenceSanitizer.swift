import Foundation

public enum EvidenceKey: String, Codable, Sendable, CaseIterable {
    case networkStatus, vpnStatus, checkStatus, interfaceType, count, airplayCount, raopCount, errorCode
    /// Per-address-family verdicts of a device test; values are closed reason codes, never addresses.
    case ipv4Result, ipv6Result
    /// Device test on port 445: outcome of this Mac's own SMB session attempt and the local filter state.
    case smbResult, firewallStatus, contentFilterStatus
    // Liczniki i zamknięte statusy; bez nazw interfejsów, adresów ani treści poleceń.
    case interfaceCount, physicalInterfaceCount, addressedPhysicalInterfaceCount
    case tunnelInterfaceCount, upTunnelInterfaceCount, linkLocalOnlyTunnelCount, unreferencedTunnelCount
    case routeCount, defaultRouteCount, physicalDefaultRouteCount, tunnelRouteCount, localRouteCount, inactiveTunnelRouteCount
    case resolverCount, tunnelResolverCount, searchDomainCount, gatewayCount
    case selectedTunnelCount, dynamicStoreTunnelCount, collectionErrorCount, snapshotDurationMilliseconds
    case vpnServiceStatus, vpnReason, collectionErrorCode, pathTransition, proxyStatus, pacStatus, ipv4Status, ipv6Status
}

public enum PublicStatus: String, Codable, Sendable {
    case available, unavailable, active, inactive, unknown, passed, failed
}

public enum InterfaceType: String, Codable, Sendable {
    case wifi, ethernet, cellular, loopback, other
}

public enum EvidenceValue: Sendable, Equatable {
    case status(PublicStatus)
    case count(Int)
    case interfaceType(InterfaceType)
    case errorCode(String)
    case sensitive(String)
}

public struct SafeEvidence: Codable, Sendable, Equatable {
    public let values: [EvidenceKey: String]
    public static let empty = SafeEvidence(values: [:])

    private init(values: [EvidenceKey: String]) { self.values = values }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let raw = try c.decode([String: String].self)
        var checked: [EvidenceKey: String] = [:]
        for (rawKey, value) in raw {
            guard let key = EvidenceKey(rawValue: rawKey) else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unknown evidence key")
            }
            switch key {
            case .count, .airplayCount, .raopCount,
                 .interfaceCount, .physicalInterfaceCount, .addressedPhysicalInterfaceCount,
                 .tunnelInterfaceCount, .upTunnelInterfaceCount, .linkLocalOnlyTunnelCount, .unreferencedTunnelCount,
                 .routeCount, .defaultRouteCount, .physicalDefaultRouteCount, .tunnelRouteCount, .localRouteCount, .inactiveTunnelRouteCount,
                 .resolverCount, .tunnelResolverCount, .searchDomainCount, .gatewayCount,
                 .selectedTunnelCount, .dynamicStoreTunnelCount, .collectionErrorCount, .snapshotDurationMilliseconds:
                guard let number = Int(value), number >= 0 else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "Invalid count") }
                checked[key] = String(number)
            case .interfaceType:
                guard InterfaceType(rawValue: value) != nil else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "Invalid interface type") }
                checked[key] = value
            case .errorCode, .ipv4Result, .ipv6Result, .smbResult, .vpnReason, .collectionErrorCode:
                guard key.acceptsCode(value) else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "Invalid error code") }
                checked[key] = value
            default:
                guard PublicStatus(rawValue: value) != nil else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "Invalid status") }
                checked[key] = value
            }
        }
        self.values = checked
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(Dictionary(uniqueKeysWithValues: values.map { ($0.key.rawValue, $0.value) }))
    }
}

public enum EvidenceSanitizer {
    public static func sanitize(_ input: [EvidenceKey: EvidenceValue]) -> SafeEvidence {
        var safe: [EvidenceKey: String] = [:]
        for (key, value) in input {
            switch (key, value) {
            case (.networkStatus, .status(let status)), (.vpnStatus, .status(let status)), (.checkStatus, .status(let status)),
                 (.firewallStatus, .status(let status)), (.contentFilterStatus, .status(let status)),
                 (.vpnServiceStatus, .status(let status)), (.pathTransition, .status(let status)),
                 (.proxyStatus, .status(let status)), (.pacStatus, .status(let status)),
                 (.ipv4Status, .status(let status)), (.ipv6Status, .status(let status)):
                safe[key] = status.rawValue
            case (let key, .count(let count)) where key.isCount && count >= 0:
                safe[key] = String(count)
            case (.interfaceType, .interfaceType(let type)):
                safe[key] = type.rawValue
            case (let key, .errorCode(let code)) where key.acceptsCode(code):
                safe[key] = code
            default:
                break
            }
        }
        return SafeEvidence.make(safe)
    }

    // Free-form strings, including stdout/stderr, are never published. Callers must map
    // observations to the typed allowlist above before crossing the logging boundary.
    public static func safeLabel(_ text: String) -> String {
        guard StableIdentifier.isValid(text), text.count <= 64 else { return "[redacted]" }
        return text
    }

    public static func safeNextStep(_ text: String) -> String {
        // A closed set prevents a caller or persisted record from embedding host names or secrets.
        NextStep(rawValue: text)?.rawValue ?? NextStep.reviewDetails.rawValue
    }
}

private extension EvidenceKey {
    func acceptsCode(_ value: String) -> Bool {
        switch self {
        case .vpnReason: EvidenceCodeAllowlist.vpnReasons.contains(value)
        case .collectionErrorCode: EvidenceCodeAllowlist.collectionErrors.contains(value)
        case .errorCode, .ipv4Result, .ipv6Result, .smbResult: StableIdentifier.isValid(value)
        default: false
        }
    }
    var isCount: Bool {
        switch self {
        case .count, .airplayCount, .raopCount,
             .interfaceCount, .physicalInterfaceCount, .addressedPhysicalInterfaceCount,
             .tunnelInterfaceCount, .upTunnelInterfaceCount, .linkLocalOnlyTunnelCount, .unreferencedTunnelCount,
             .routeCount, .defaultRouteCount, .physicalDefaultRouteCount, .tunnelRouteCount, .localRouteCount, .inactiveTunnelRouteCount,
             .resolverCount, .tunnelResolverCount, .searchDomainCount, .gatewayCount,
             .selectedTunnelCount, .dynamicStoreTunnelCount, .collectionErrorCount, .snapshotDurationMilliseconds: true
        default: false
        }
    }
}

private enum EvidenceCodeAllowlist {
    // Zamknięte kody granicy Network → Core. Nowy kod wymaga jawnej aktualizacji tej listy.
    static let vpnReasons: Set<String> = [
        "tunnelRoute", "tunnelDNS", "tunnelPath", "dynamicStoreTunnel", "noVPNSignals",
        "incompleteSnapshot", "partialReadFailure", "pathTransition", "conflictingSignals", "residualTunnel",
        "stabilizationPending", "stabilizationTimedOut", "stabilizationCancelled"
    ]
    static let collectionErrors: Set<String> = {
        var codes: Set<String> = [
            "network_path_cancelled", "network_path_timed_out", "network_interfaces_read_failed",
            "network_interface_address_read_failed", "network_dynamic_store_unavailable",
            "network_dynamic_store_value_unavailable", "network_dynamic_store_keys_unavailable",
            "network_proxy_read_failed", "network_collection_cancelled", "collection_cancelled", "collection_timed_out"
        ]
        for prefix in ["network_dns", "network_routes"] {
            for suffix in ["timed_out", "cancelled", "permission_denied", "output_too_large", "nonzero_exit",
                           "launch_failed", "invalid_encoding", "parse_failed", "read_failed"] {
                codes.insert(prefix + "_" + suffix)
            }
        }
        return codes
    }()
}

public enum NextStep: String, Codable, Sendable {
    case reviewDetails = "Review the operation details."
    case retryCheck = "Run the check again."
    case checkPermissions = "Check app permissions and retry."
    case waitForVPN = "Disconnect VPN and retry."
    case verifyVPN = "Verify that VPN is disconnected, then run the check again."
    case contactSupport = "Contact your network administrator."
    case registerHelper = "Zarejestruj helper jawnym przyciskiem przed naprawą."
    case approveHelper = "Zatwierdź helper w Elementach logowania."
    case reinstallApp = "Zainstaluj ponownie podpisany pakiet aplikacji."
    case retryHelper = "Sprawdź stan VPN i spróbuj później."
    case checkHelperPermissions = "Sprawdź uprawnienia helpera i zgodę systemową."
    case restartAppForHelper = "Uruchom ponownie aplikację i sprawdź status helpera."
    case restartVPNClient = "Quit and reopen the VPN client so it releases its leftover tunnel interfaces."
    case enableSMBAccount = "Enable your account for SMB in File Sharing options on this Mac, then connect again."
    case disableLocalFirewall = "Turn off the firewall on this Mac in System Settings › Network › Firewall, then run the test again."
    case connectAsAccount = "Use “Connect As…” with an account of the other computer."
    case limitSMBToVersion2 = "The other Mac’s SMB server drops this Mac’s SMB 3 negotiate: add protocol_vers_map=2 to /etc/nsmb.conf on this Mac or update the other Mac, then retry."
}

extension SafeEvidence {
    fileprivate static func make(_ values: [EvidenceKey: String]) -> Self { Self(values: values) }
}
