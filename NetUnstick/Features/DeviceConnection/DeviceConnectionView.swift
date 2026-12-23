import SwiftUI
import NetUnstickCore

struct DeviceConnectionView: View {
    @ObservedObject var store: PresentationStore
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NetworkPage { width in
            VStack(alignment: .leading, spacing: 20) {
                NetworkBanner(width: width, tone: .information, symbol: "desktopcomputer",
                              working: store.deviceTestRunning) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(L10n.text("device_test"))
                            .font(.system(.title, design: .rounded, weight: .bold))
                            .accessibilityAddTraits(.isHeader)
                        Text(L10n.text("device_test_hint"))
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: 18) {
                    let fields = width < 670 || typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
                        : AnyLayout(HStackLayout(alignment: .bottom, spacing: 18))
                    fields {
                        hostField
                        portPicker
                    }
                    .controlSize(.large)
                    HStack(spacing: 12) {
                        Button { store.testDeviceConnection() } label: {
                            Label(L10n.text("device_test_run"), systemImage: "arrow.left.arrow.right")
                                .fontWeight(.semibold)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(store.deviceTestRunning || store.historyClearRunning)
                        .accessibilityIdentifier("device.test")
                        if store.deviceTestRunning {
                            ProgressView().controlSize(.small)
                            Text(L10n.text("device_test_running"))
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("device.progress")
                        }
                    }
                }
                .statusPanel()
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("device.section")

                if let connection = store.deviceConnection {
                    result(connection)
                }
            }
        }
        .navigationTitle(L10n.text("device_tab"))
    }

    private func result(_ connection: DeviceConnectionPresentation) -> some View {
        let tone = StatusTone(outcome: connection.resultOutcome)
        return VStack(alignment: .leading, spacing: 12) {
            Label(connection.outcome, systemImage: connection.symbol)
                .font(.title3.bold())
                .labelStyle(StatusLabelStyle(tone: tone))
                .accessibilityIdentifier("device.outcome")
            Text(connection.reason)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("device.result")
            Divider()
            DisclosureGroup(L10n.text("dashboard_technical_details")) {
                Text(connection.technicalDetail)
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
                    .padding(.top, 6)
                    .accessibilityIdentifier("device.detail")
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("device.details")
        }
        .statusPanel(tone: tone)
    }

    private var hostField: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(L10n.text("device_host")).font(.headline)
            TextField("", text: $store.deviceHost)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(L10n.text("device_host"))
                .accessibilityIdentifier("device.host")
                .onSubmit { store.testDeviceConnection() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var portPicker: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(L10n.text("device_port")).font(.headline)
            Picker(L10n.text("device_port"), selection: $store.devicePort) {
                Text("SMB · 445").tag("445")
                Text("AFP · 548").tag("548")
                Text(L10n.text("device_screen_sharing_port")).tag("5900")
                Text("SSH · 22").tag("22")
                Text("HTTP · 80").tag("80")
            }
            .labelsHidden()
            .frame(minWidth: 214)
            .accessibilityIdentifier("device.port")
        }
    }
}
