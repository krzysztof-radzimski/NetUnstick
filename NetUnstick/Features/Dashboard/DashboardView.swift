import SwiftUI
import NetUnstickCore
import NetUnstickNetwork

struct DashboardView: View {
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject var store: PresentationStore
    @State private var expandedCheckIDs: Set<String> = []
    @State private var networkDetailsExpanded = false
    @State private var completion = 0
    @State private var observedDiagnosis = false
    @State private var reviewRoutesAfterDiagnosis = false
    let confirmingRepair: Bool
    let showRepair: () -> Void
    let dismissRepair: () -> Void
    let showDevice: () -> Void

    private enum Anchor: Hashable { case status, confirmation }

    var body: some View {
        ScrollViewReader { reader in
            dashboard
                .onChange(of: confirmingRepair ? store.selectedCandidateIndex : nil) { _, index in
                    guard index != nil else { return }
                    withAnimation(resultAnimation) {
                        reader.scrollTo(Anchor.confirmation)
                    }
                }
                .onChange(of: store.isRunning) { _, running in
                    guard running else { return }
                    withAnimation(resultAnimation) {
                        reader.scrollTo(Anchor.status, anchor: .top)
                    }
                }
        }
    }

    private var dashboard: some View {
        NetworkPage { width in
            VStack(alignment: .leading, spacing: 20) {
                statusBanner(width: width)
                    .id(Anchor.status)
                if width >= 790, !typeSize.isAccessibilitySize {
                    HStack(alignment: .top, spacing: 20) {
                        findings
                        VStack(spacing: 16) {
                            vpnPanel
                            deviceLink
                        }
                        .frame(width: width * 0.34)
                    }
                } else {
                    vpnPanel
                    findings
                    deviceLink
                }
            }
        }
        .navigationTitle(L10n.text("status"))
        .onChange(of: store.state, initial: true) { _, state in
            if store.isRunning, state == .investigating { observedDiagnosis = true }
        }
        .onChange(of: store.isRunning, initial: true) { wasRunning, isRunning in
            if isRunning {
                observedDiagnosis = store.state == .investigating
                networkDetailsExpanded = false
                expandedCheckIDs.removeAll()
                if confirmingRepair { dismissRepair() }
                return
            }
            networkDetailsExpanded = needsAttention
            guard wasRunning else { return }
            if reviewRoutesAfterDiagnosis {
                reviewRoutesAfterDiagnosis = false
                if store.progress == 1,
                   let index = store.candidates.firstIndex(where: \.allowsWhenResidualRoute) {
                    store.selectCandidate(index)
                    showRepair()
                }
            }
            // Wynik sprzed nieudanej naprawy nie może uruchomić animacji sukcesu.
            if observedDiagnosis, !reduceMotion, store.state == .healthy, store.progress == 1 {
                completion += 1
            }
            observedDiagnosis = false
        }
    }

    private var reduceMotion: Bool {
        systemReduceMotion || CompositionRoot.testOption("--ui-reduce-motion")
    }

    private var resultAnimation: Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.22)
    }

    private var ready: Bool { !store.isRunning && store.lastOperationEndedAt == nil }
    private var descriptionFont: Font { typeSize.isAccessibilitySize ? .system(size: 22) : .title3 }

    private var needsAttention: Bool {
        guard !ready else { return false }
        switch store.state {
        case .problem, .unknown, .serverNotReady: return true
        case .healthy, .investigating, .residual, .residualRoutes: return false
        }
    }

    private var statusTone: StatusTone {
        if store.isRunning { return .accent }
        if let outcome = store.unverifiedRepair { return outcome == .failure ? .failure : .attention }
        return ready ? .information : StatusTone(state: store.state)
    }

    private var statusSymbol: String {
        if store.isRunning { return store.repairPhase.isEmpty ? "waveform.path.ecg" : "wrench.adjustable" }
        if let outcome = store.unverifiedRepair { return outcome.statusSymbol }
        if ready { return "network" }
        switch store.state {
        case .healthy: return "checkmark"
        case .unknown: return "questionmark"
        default: return store.state.symbol
        }
    }

    private var statusTitle: String {
        if ready { return L10n.text("dashboard_ready") }
        if store.isRunning && !store.repairPhase.isEmpty { return store.repairPhase }
        if store.unverifiedRepair != nil { return L10n.text("repair_unverified") }
        return store.state.title
    }

    private func statusBanner(width: CGFloat) -> some View {
        NetworkBanner(width: width, tone: statusTone, symbol: statusSymbol,
                      working: store.isRunning, completion: completion) {
            VStack(alignment: .leading, spacing: 12) {
                if !store.isRunning, let ended = store.lastOperationEndedAt {
                    HStack(spacing: 7) {
                        Image(systemName: "clock")
                            .accessibilityHidden(true)
                        Text(L10n.text("last_result"))
                        Text(ended, format: .dateTime.day().month().hour().minute())
                            .monospacedDigit()
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .accessibilityElement(children: .combine)
                }
                HStack(spacing: 12) {
                    if typeSize.isAccessibilitySize {
                        StatusIcon(symbol: statusSymbol, tone: statusTone, isWorking: store.isRunning)
                    }
                    Text(statusTitle)
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.opacity)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier(store.isRunning && !store.repairPhase.isEmpty ? "repair.phase" : "dashboard.title")
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(statusTitle)
                .accessibilityIdentifier("dashboard.state")

                if store.isRunning {
                    operationProgress
                } else {
                    if ready {
                        Text(L10n.text("dashboard_intro"))
                            .font(descriptionFont)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        resultSummary
                    }
                    Button { store.startDiagnosis() } label: {
                        Label(L10n.text("run_diagnosis"), systemImage: "waveform.path.ecg")
                            .fontWeight(.semibold)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 3)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(store.historyClearRunning)
                    .accessibilityIdentifier("diagnosis.start")
                    .accessibilityHint(L10n.text("diagnosis_hint"))
                    .padding(.top, 8)
                }
            }
        }
        .animation(resultAnimation, value: store.isRunning)
    }

    @ViewBuilder private var operationProgress: some View {
        if store.state == .investigating {
            HStack {
                Text(L10n.text("diagnosis_running"))
                    .accessibilityIdentifier("operation.active")
                Spacer()
                if store.progress > 0 {
                    Text(store.progress, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                }
            }
            ProgressView(value: store.progress > 0 ? store.progress : nil)
                .progressViewStyle(.linear)
                .accessibilityIdentifier("diagnosis.progress")
                .animation(resultAnimation, value: store.progress)
        } else {
            // Procent poprzedniej diagnostyki nie mierzy postępu naprawy.
            ProgressView().controlSize(.small)
                .accessibilityLabel(store.repairPhase)
                .accessibilityIdentifier("diagnosis.progress")
        }
        Button(L10n.text("cancel")) { store.cancel() }
            .controlSize(.large)
            .accessibilityIdentifier("diagnosis.cancel")
            .padding(.top, 8)
    }

    private var resultSummary: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(store.lastResultText)
                .accessibilityIdentifier("dashboard.result")
            if !store.nextStep.isEmpty {
                Text(store.nextStep)
                    .foregroundStyle(.primary.opacity(0.8))
                    .accessibilityIdentifier("dashboard.nextStep")
            }
        }
        .font(descriptionFont)
        .lineSpacing(2)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var vpnPanel: some View {
        let paused = store.vpn.state != .inactive && store.candidate?.allowsWhenResidualRoute != true
        let tone: StatusTone = store.vpn.state == .inactive ? .information : .attention
        return HStack(alignment: .top, spacing: 14) {
            StatusIcon(symbol: paused ? "lock.shield" : "shield", tone: tone)
            VStack(alignment: .leading, spacing: 5) {
                if store.disconnectBanner && store.vpn.state == .inactive {
                    Text(L10n.text("dashboard_vpn_disconnected"))
                        .font(.headline)
                        .accessibilityIdentifier("dashboard.disconnect")
                } else {
                    Text("VPN").font(.headline)
                }
                Text(store.vpnStatus)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("dashboard.vpn")
                if paused {
                    Text(L10n.text("diagnosis_hint"))
                        .foregroundStyle(.secondary)
                        .accessibilityHint(L10n.text("dashboard_changes_paused"))
                        .accessibilityIdentifier("dashboard.repairGate")
                }
            }
        }
        .statusPanel(tone: tone == .attention ? .attention : .neutral)
    }

    private var deviceLink: some View {
        Button(action: showDevice) {
            HStack(alignment: .center, spacing: 14) {
                StatusIcon(symbol: "desktopcomputer", tone: .accent)
                VStack(alignment: .leading, spacing: 5) {
                    Text(L10n.text("device_tab")).font(.headline)
                    Text(L10n.text("dashboard_device_hint"))
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .statusPanel()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("dashboard.device")
    }

    private var findings: some View {
        VStack(alignment: .leading, spacing: 16) {
            repairCandidates
            if ready {
                scope
            } else {
                networkDetails
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var scope: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(L10n.text("checks")).font(.title3.bold())
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .leading),
                                     count: typeSize.isAccessibilitySize ? 1 : 2),
                      alignment: .leading, spacing: 20) {
                scopeItem("local_subnet_route", symbol: "point.3.connected.trianglepath.dotted")
                scopeItem("unicast_dns_resolution", symbol: "network")
                scopeItem("internet_path", symbol: "globe")
                scopeItem("bonjour_discovery", symbol: "desktopcomputer")
            }
        }
        .statusPanel()
        .accessibilityIdentifier("dashboard.scope")
    }

    private func scopeItem(_ name: String, symbol: String) -> some View {
        HStack(spacing: 10) {
            StatusIcon(symbol: symbol, size: 38)
            Text(L10n.operationTitle(name)).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var repairCandidates: some View {
        if store.routeRepairNeedsRecheck {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Label(L10n.operationTitle("removeStaleTunnelRoutes"), systemImage: "wrench.adjustable")
                        .labelStyle(StatusLabelStyle(tone: .attention))
                        .font(.headline)
                    Spacer(minLength: 8)
                    Button(L10n.operationTitle("retryCheck")) {
                        reviewRoutesAfterDiagnosis = true
                        store.startDiagnosis()
                    }
                    .disabled(store.historyClearRunning)
                    .accessibilityIdentifier("repair.routes.recheck")
                }
                Text(L10n.text("repair_routes_recheck")).foregroundStyle(.secondary)
            }
            .statusPanel(tone: .attention)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("repair.routes.pending")
        }
        ForEach(Array(store.candidates.enumerated()), id: \.offset) { index, candidate in
            if store.vpn.state == .inactive || candidate.allowsWhenResidualRoute {
                if confirmingRepair, store.selectedCandidateIndex == index {
                    RepairConfirmationView(store: store, dismiss: dismissRepair)
                        .id(Anchor.confirmation)
                } else {
                    HStack(spacing: 12) {
                        Label(candidate.change, systemImage: "wrench.adjustable")
                            .labelStyle(StatusLabelStyle(tone: .attention))
                            .fontWeight(.semibold)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Button(L10n.text("review_candidate")) {
                            store.selectCandidate(index)
                            showRepair()
                        }
                        .disabled(store.isRunning)
                        .accessibilityIdentifier(index == 0 ? "repair.open" : "repair.open.\(index)")
                    }
                    .statusPanel(tone: .attention)
                    .transition(.opacity)
                }
            }
        }
    }

    private var networkDetails: some View {
        let summary = DashboardSummary(checks: store.checks)
        return DisclosureGroup(isExpanded: $networkDetailsExpanded) {
            VStack(alignment: .leading, spacing: 0) {
                if store.checks.isEmpty {
                    Text(L10n.text("no_checks")).foregroundStyle(.secondary)
                } else {
                    ForEach(summary.orderedChecks) { check in
                        Divider()
                        checkRow(check)
                    }
                    if !store.isRunning, store.unverifiedRepair == nil, store.state.explanation != store.lastResultText {
                        Divider()
                        Text(store.state.explanation)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 14)
                    }
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    Text(L10n.text("dashboard_network_details")).font(.title3.bold())
                    Spacer(minLength: 4)
                    if !store.checks.isEmpty {
                        Text(store.checks.count.formatted())
                            .font(.headline.monospacedDigit())
                            .padding(.vertical, 3)
                            .padding(.horizontal, 8)
                            .background(.quaternary, in: Capsule())
                            .accessibilityLabel(Text(L10n.format("dashboard_check_count %lld", store.checks.count)))
                    }
                }
                if !networkDetailsExpanded && !summary.groups.isEmpty {
                    CheckOverview(summary: summary)
                }
            }
        }
        .disclosureGroupStyle(FullWidthDisclosureStyle(headerInsets: EdgeInsets(top: 20, leading: 20, bottom: 20, trailing: 20)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dashboard.details")
        .statusPanel(contentPadding: 0)
        .animation(resultAnimation, value: networkDetailsExpanded)
    }

    private func checkRow(_ check: CheckPresentation) -> some View {
        DisclosureGroup(isExpanded: Binding(
            get: { expandedCheckIDs.contains(check.id) },
            set: { expanded in
                if expanded { expandedCheckIDs.insert(check.id) }
                else { expandedCheckIDs.remove(check.id) }
            }
        )) {
            Text(check.technicalDetail)
                .font(.callout.monospaced())
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityIdentifier("check.\(check.id).detail")
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                OutcomeLabel(title: check.title, outcome: check.outcome, symbol: check.symbol, tone: check.tone)
                if let reason = check.reason {
                    Text(reason)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("check.\(check.id).reason")
                }
            }
            .padding(.vertical, 6)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("check.\(check.id)")
    }
}
