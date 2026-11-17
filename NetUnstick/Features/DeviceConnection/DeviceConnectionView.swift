import SwiftUI
import NetUnstickCore

struct DeviceConnectionView: View {
    @ObservedObject var store: PresentationStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 16) {
                    Label(L10n.text("device_test"), systemImage: "point.3.connected.trianglepath.dotted")
                        .font(.title2.bold()).labelStyle(StatusLabelStyle())
                    Text(L10n.text("device_test_hint")).foregroundStyle(.secondary)
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 10) {
                            hostField
                            portPicker
                        }
                        VStack(alignment: .leading, spacing: 10) {
                            hostField
                            portPicker
                        }
                    }
                    HStack(spacing: 12) {
                        Button(L10n.text("device_test_run")) { store.testDeviceConnection() }
                            .buttonStyle(.borderedProminent)
                            .disabled(store.deviceTestRunning || store.historyClearRunning)
                            .accessibilityIdentifier("device.test")
                        if store.deviceTestRunning {
                            ProgressView().controlSize(.small)
                            Text(L10n.text("device_test_running")).foregroundStyle(.secondary)
                                .accessibilityIdentifier("device.progress")
                        }
                    }
                }
                .statusPanel()
                .accessibilityIdentifier("device.section")

                if let connection = store.deviceConnection {
                    VStack(alignment: .leading, spacing: 12) {
                        Label(connection.outcome, systemImage: connection.symbol).bold()
                            .labelStyle(StatusLabelStyle(tone: StatusTone(outcome: connection.resultOutcome)))
                            .accessibilityIdentifier("device.outcome")
                        Text(connection.reason).foregroundStyle(.secondary)
                            .accessibilityIdentifier("device.result")
                        DisclosureGroup(L10n.text("dashboard_technical_details")) {
                            Text(connection.technicalDetail).font(.caption.monospaced()).textSelection(.enabled)
                                .padding(.top, 6)
                                .accessibilityIdentifier("device.detail")
                        }
                        .accessibilityIdentifier("device.details")
                    }
                    .statusPanel(tone: StatusTone(outcome: connection.resultOutcome))
                }
            }
            .padding(28)
            .frame(maxWidth: 800, alignment: .leading)
        }
        .navigationTitle(L10n.text("device_tab"))
    }

    private var hostField: some View {
        TextField(L10n.text("device_host"), text: $store.deviceHost)
            .textFieldStyle(.roundedBorder)
            .frame(minWidth: 180, idealWidth: 320)
            .accessibilityIdentifier("device.host")
            .onSubmit { store.testDeviceConnection() }
    }

    private var portPicker: some View {
        Picker(L10n.text("device_port"), selection: $store.devicePort) {
            Text("SMB · 445").tag("445")
            Text("AFP · 548").tag("548")
            Text(L10n.text("device_screen_sharing_port")).tag("5900")
            Text("SSH · 22").tag("22")
            Text("HTTP · 80").tag("80")
        }
        .labelsHidden()
        .frame(width: 190)
        .accessibilityIdentifier("device.port")
    }
}
