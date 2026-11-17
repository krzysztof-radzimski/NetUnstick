import SwiftUI
import NetUnstickCore
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var updates: AppUpdateStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @StateObject private var store = CompositionRoot.makeStore()
    @State private var section = "status"
    @State private var repairConfirmation = false
    @State private var previewSheet = false
    @State private var exporter = false
    @State private var exportError = false
    @State private var report = TextReport(text: "")
    @State private var highContrast = CompositionRoot.testOption("--ui-contrast") || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast

    var body: some View {
        NavigationSplitView {
            List(selection: $section) {
                Label(L10n.text("status"), systemImage: "waveform.path").tag("status").accessibilityIdentifier("nav.status")
                Label(L10n.text("device_tab"), systemImage: "point.3.connected.trianglepath.dotted").tag("device").accessibilityIdentifier("nav.device")
                Label(L10n.text("activity"), systemImage: "clock.arrow.circlepath").tag("activity").accessibilityIdentifier("nav.activity")
                Label(L10n.text("settings"), systemImage: "gearshape").tag("settings").accessibilityIdentifier("nav.settings")
            }.navigationTitle("NetUnstick").frame(minWidth: 180)
        } detail: {
            Group {
                switch section {
                case "device": DeviceConnectionView(store: store)
                case "activity": ActivityView(store: store) { previewSheet = true }
                case "settings": SettingsView(store: store)
                default: DashboardView(store: store, confirmingRepair: repairConfirmation,
                                       showRepair: { repairConfirmation = true }, dismissRepair: { repairConfirmation = false },
                                       showReport: { previewSheet = true })
                }
            }.frame(minWidth: 560, minHeight: 500)
        }
        .environment(\.statusHighContrast, highContrast)
        .safeAreaInset(edge: .top) {
            VStack(spacing: 0) {
                if store.deviceTestRunning, section != "device" {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(L10n.text("device_test_running"))
                        Spacer()
                        Button(L10n.text("device_tab")) { section = "device" }
                    }
                    .padding(12)
                    .background(.bar)
                    .accessibilityIdentifier("device.running.banner")
                }
                if updates.hasUpdate, section != "settings" {
                    HStack {
                        Label(L10n.format("updates_available %@", updates.release.map { "\($0.version) (\($0.build))" } ?? ""),
                              systemImage: "arrow.down.circle")
                        Spacer()
                        Button(L10n.text("updates_details")) { section = "settings" }
                    }
                    .padding(12)
                    .background(.bar)
                    .accessibilityIdentifier("updates.banner")
                }
            }
        }
        .task { updates.checkAtStartup() }
        .disclosureGroupStyle(FullWidthDisclosureStyle())
        .font(dynamicTypeSize.isAccessibilitySize ? .system(size: 22) : .body)
        .sheet(isPresented: $previewSheet) { ReportPreviewView(store: store, dismiss: { previewSheet = false }) {
            report = TextReport(text: store.reportText)
            previewSheet = false
            DispatchQueue.main.async { exporter = true }
        } }
        .fileExporter(isPresented: $exporter, document: report, contentType: .plainText, defaultFilename: "NetUnstick-report") { result in
            if case .failure(let error) = result {
                let ns = error as NSError
                if !(ns.domain == NSCocoaErrorDomain && ns.code == NSUserCancelledError) { exportError = true }
            }
        }
        .alert(L10n.text("export_failed"), isPresented: $exportError) {
            Button(L10n.text("ok"), role: .cancel) { }
        } message: { Text(L10n.text("export_failed_detail")) }
        .background {
            Button("") { store.startDiagnosis() }.keyboardShortcut("d", modifiers: .command).hidden()
            Button("") { store.cancel() }.keyboardShortcut(.escape, modifiers: []).hidden()
            Button("") { if !store.sessions.isEmpty { previewSheet = true } }.keyboardShortcut("e", modifiers: [.command, .shift]).hidden()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)) { _ in
            highContrast = CompositionRoot.testOption("--ui-contrast") || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        }
    }

}
