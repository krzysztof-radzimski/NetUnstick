import SwiftUI
import NetUnstickCore

/// Opis zmiany i decyzja pozostają razem w głównym oknie.
struct RepairConfirmationView: View {
    @ObservedObject var store: PresentationStore
    @Environment(\.dynamicTypeSize) private var typeSize
    let dismiss: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(L10n.text("repair_candidate"), systemImage: "wrench.adjustable")
                .labelStyle(StatusLabelStyle(tone: .attention))
                .font(.system(.title2, design: .rounded, weight: .bold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("repair.confirmation")
            if let item = store.candidate {
                Grid(alignment: .topLeading, horizontalSpacing: 18, verticalSpacing: 10) {
                    field("change", value: item.change)
                    field("why", value: item.reason)
                    field("resource", value: item.resource)
                    field("impact", value: item.impact)
                    field("permission", value: item.permission)
                    field("verification", value: item.verification)
                }
                if item.requiresHelper {
                    Divider()
                    VStack(alignment: .leading, spacing: 10) {
                        Label(store.helper.title, systemImage: store.helper.symbol)
                            .fontWeight(.semibold)
                            .accessibilityIdentifier("repair.helper.status")
                        Text(store.helperSetupGuidance).foregroundStyle(.secondary)
                            .accessibilityIdentifier("repair.helper.guidance")
                        if store.helperSetupRunning {
                            ProgressView(L10n.text("helper_checking")).controlSize(.small)
                                .accessibilityIdentifier("repair.helper.progress")
                        } else if store.helper == .available {
                            Button(L10n.text("helper_verify")) { store.verifyHelper() }
                                .disabled(store.isRunning)
                                .accessibilityIdentifier("repair.helper.verify")
                        }
                        if store.helper != .available {
                            if store.helper != .approvalRequired {
                                Button(L10n.text("helper_register")) { store.registerHelper() }
                                    .disabled(store.isRunning || store.helperSetupRunning)
                                    .accessibilityIdentifier("repair.helper.register")
                            }
                            Button(L10n.text("helper_open_settings")) { store.openHelperSettings() }
                                .accessibilityIdentifier("repair.helper.settings")
                        }
                    }
                }
            }
            Divider()
            Text(store.candidate?.allowsWhenResidualRoute == true ?
                 L10n.text("repair_confirm_routes") :
                 L10n.text("repair_confirm_generic"))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(L10n.text("cancel")) { dismiss() }
                    .accessibilityIdentifier("repair.cancel")
                Button(L10n.text("repair_confirm")) {
                    store.confirmRepair()
                    if store.isRunning { dismiss() }
                }
                    .buttonStyle(.borderedProminent)
                    .disabled(!store.canConfirmRepair)
                    .accessibilityIdentifier("repair.confirm")
            }
            .controlSize(.large)
        }
        .statusPanel(tone: .attention, emphasized: true)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func field(_ key: String, value: String) -> some View {
        let label = Text(L10n.text(key)).fontWeight(.semibold)
        let detail = Text(value).fixedSize(horizontal: false, vertical: true)
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                label
                detail
            }
        } else {
            GridRow {
                label
                detail
            }
        }
    }
}
