import SwiftUI
import NetUnstickCore
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var updates: AppUpdateStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.openWindow) private var openWindow
    @StateObject private var store = CompositionRoot.makeStore()
    @State private var section = "status"
    @State private var repairConfirmation = false
    @State private var previewSheet = false
    @State private var exporter = false
    @State private var exportError = false
    @State private var report = TextReport(text: "")
    @State private var highContrast = CompositionRoot.testOption("--ui-contrast") || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast

    #if DEBUG
    init() {}

    // Testy widoku przekazują stan z symulacji bez otwierania okna aplikacji.
    init(store: PresentationStore, section: String) {
        _store = StateObject(wrappedValue: store)
        _section = State(initialValue: section)
    }
    #endif

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            Group {
                switch section {
                case "device": DeviceConnectionView(store: store)
                case "activity": ActivityView(store: store)
                case "settings": SettingsView(store: store)
                default: DashboardView(store: store, confirmingRepair: repairConfirmation,
                                       showRepair: { repairConfirmation = true }, dismissRepair: { repairConfirmation = false },
                                       showDevice: { section = "device" })
                }
            }
            .frame(minWidth: 560, minHeight: 500)
            .toolbar {
                if section == "status" || section == "activity" {
                    Button { previewSheet = true } label: {
                        Label(L10n.text("preview_report"), systemImage: "doc.text.magnifyingglass")
                    }
                    .labelStyle(.titleAndIcon)
                    .disabled(store.sessions.isEmpty)
                    .accessibilityIdentifier("report.preview.open")
                }
            }
        }
        .environment(\.statusHighContrast, highContrast)
        .safeAreaInset(edge: .top) {
            VStack(spacing: 0) {
                if store.isRunning, section != "status" {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(store.repairPhase.isEmpty ? L10n.text("diagnosis_running") : store.repairPhase)
                        Spacer()
                        Button(L10n.text("status")) { section = "status" }
                    }
                    .padding(12)
                    .background(.bar)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("diagnosis.running.banner")
                }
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

    private var sidebar: some View {
        List(selection: $section) {
            sidebarItem("status", title: "status", symbol: "waveform.path.ecg")
            sidebarItem("device", title: "device_tab", symbol: "desktopcomputer")
            sidebarItem("activity", title: "activity", symbol: "clock.arrow.circlepath")
            sidebarItem("settings", title: "settings", symbol: "gearshape")
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 9) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable().frame(width: 36, height: 36)
                    .accessibilityHidden(true)
                Text("NetUnstick").font(.title3.bold())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                HelpNavigation.shared.show(.gettingStarted, openWindow: openWindow)
            } label: {
                Label(L10n.text("help_title"), systemImage: "questionmark.circle")
                    .font(dynamicTypeSize.isAccessibilitySize ? .system(size: 18) : .body)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(12)
            .accessibilityIdentifier("nav.help")
        }
        .navigationTitle("NetUnstick")
        .navigationSplitViewColumnWidth(min: dynamicTypeSize.isAccessibilitySize ? 212 : 180, ideal: 212, max: 320)
    }

    private func sidebarItem(_ id: String, title: String, symbol: String) -> some View {
        Label(L10n.text(title), systemImage: symbol)
            .fontWeight(.medium)
            .padding(.vertical, 5)
            .tag(id)
            .accessibilityIdentifier("nav." + id)
    }
}
