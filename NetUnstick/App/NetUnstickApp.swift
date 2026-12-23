import SwiftUI
import NetUnstickCore
import NetUnstickNetwork

@main
struct NetUnstickApp: App {
    @StateObject private var updates = AppUpdateStore()
    @Environment(\.dynamicTypeSize) private var systemTextSize
    // Stałe okno do testu wąskiego układu, niezależne od ostatniego rozmiaru zapisanego w macOS.
    private var compactTest: Bool { CompositionRoot.testOption("--ui-compact") }

    var body: some Scene {
        WindowGroup("NetUnstick") {
            ContentView()
                .frame(width: compactTest ? 820 : nil, height: compactTest ? 620 : nil)
                .environmentObject(updates)
                .preferredColorScheme(CompositionRoot.testOption("--ui-light") ? .light : CompositionRoot.testOption("--ui-dark") ? .dark : nil)
                .environment(\.dynamicTypeSize, CompositionRoot.testOption("--ui-large-text") ? .accessibility2 : systemTextSize)
                .transaction { transaction in
                    if CompositionRoot.testOption("--ui-reduce-motion") { transaction.disablesAnimations = true }
                }
        }
        .windowResizability(compactTest ? .contentSize : .automatic)
        .defaultSize(width: 1100, height: 710)
        .commands { NetUnstickHelpCommands() }
        Window(L10n.text("help_title"), id: "help") {
            HelpView()
        }.defaultSize(width: 820, height: 600)
    }
}
