import AppKit
import SwiftUI
import XCTest
import NetUnstickCore

// Ten test nie korzysta z uruchomionej aplikacji, pulpitu ani urządzeń wejściowych.
final class PublicationTests: XCTestCase {
    @MainActor
    func testNativeViews() async throws {
        let env = ProcessInfo.processInfo.environment
        let language = try XCTUnwrap(env["PUBLICATION_LANGUAGE"])
        let directory = URL(fileURLWithPath: try XCTUnwrap(env["PUBLICATION_DIRECTORY"]))
        let app = NSApplication.shared
        XCTAssertFalse(app.isActive)
        app.applicationIconImage = NSWorkspace.shared.icon(forFile: try XCTUnwrap(env["PUBLICATION_ICON"]))
        let locale = Locale(identifier: language)
        let healthy = PresentationStore(service: MockPresentationService(scenario: "healthy"))
        try await waitForResult(healthy)
        XCTAssertEqual(healthy.state, .healthy)
        let expected = try XCTUnwrap(env["PUBLICATION_TITLE"])
        guard healthy.state.title == expected else {
            return XCTFail("Oczekiwano \(expected), odczytano \(healthy.state.title)")
        }
        try await capture(healthy, locale, directory.appendingPathComponent("\(language).png"))
        if language == "pl" {
            try await capture(healthy, locale, directory.appendingPathComponent("dark-pl.png"), dark: true)
            let ready = PresentationStore(service: MockPresentationService(scenario: "default"))
            try await capture(ready, locale, directory.appendingPathComponent("ready-pl.png"))
            try await capture(ready, locale, directory.appendingPathComponent("device-pl.png"), section: "device")
            let route = PresentationStore(service: MockPresentationService(scenario: "route-recheck"))
            try await waitForResult(route)
            XCTAssertTrue(route.routeRepairNeedsRecheck)
            XCTAssertTrue(route.candidates.isEmpty)
            try await capture(route, locale, directory.appendingPathComponent("recheck-pl.png"))
        }
    }

    @MainActor
    private func waitForResult(_ store: PresentationStore) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while store.isRunning && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertFalse(store.isRunning)
        XCTAssertFalse(store.checks.isEmpty)
    }

    @MainActor
    private func capture(_ store: PresentationStore, _ locale: Locale, _ file: URL,
                         section: String = "status", dark: Bool = false) async throws {
        NSApplication.shared.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        // Dodatkowe ciemne ujęcie pokazuje sam widok wyników w pełnej szerokości.
        let view = Group {
            if dark {
                DashboardView(store: store, confirmingRepair: false, showRepair: {}, dismissRepair: {}, showDevice: {})
                    .disclosureGroupStyle(FullWidthDisclosureStyle())
            } else {
                ContentView(store: store, section: section)
            }
        }
            .environmentObject(AppUpdateStore())
            .environment(\.locale, locale)
            .environment(\.colorScheme, dark ? .dark : .light)
            .environment(\.controlActiveState, .key)
            .transaction { $0.disablesAnimations = true }
        let controller = NSHostingController(rootView: view)
        controller.sizingOptions = []
        let size = dark ? NSSize(width: 900, height: 650) : NSSize(width: 1080, height: 780)
        let bounds = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: bounds,
                              styleMask: dark ? .borderless : [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSApplication.shared.appearance
        window.contentViewController = controller
        window.setFrame(bounds, display: false)
        defer { window.close() }
        let frame = try XCTUnwrap(window.contentView?.superview)
        frame.wantsLayer = true
        frame.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(250))
        func sidebar(in view: NSView) -> NSOutlineView? {
            if let outline = view as? NSOutlineView { return outline }
            for subview in view.subviews {
                if let outline = sidebar(in: subview) { return outline }
            }
            return nil
        }
        let outline = dark ? nil : try XCTUnwrap(sidebar(in: frame))
        if let outline {
            XCTAssertEqual(outline.numberOfRows, 4)
            outline.appearance = window.appearance
            outline.backgroundColor = .windowBackgroundColor
            outline.enclosingScrollView?.drawsBackground = true
            outline.enclosingScrollView?.backgroundColor = .windowBackgroundColor
            for i in 0..<outline.numberOfRows {
                outline.rowView(atRow: i, makeIfNecessary: true)?.layoutSubtreeIfNeeded()
            }
        }
        frame.layoutSubtreeIfNeeded()
        frame.displayIfNeeded()
        CATransaction.flush()
        XCTAssertFalse(window.isVisible)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1800, pixelsHigh: 1300,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = frame.bounds.size
        frame.cacheDisplay(in: frame.bounds, to: bitmap)
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: bitmap))
        let cg = context.cgContext
        let scale = CGFloat(bitmap.pixelsWide) / frame.bounds.width
        cg.scaleBy(x: scale / cg.ctm.a, y: scale / cg.ctm.d)
        // Poza pulpitem przezroczyste materiały systemowe mają tło okna zamiast tapety.
        cg.setBlendMode(.destinationOver)
        window.effectiveAppearance.performAsCurrentDrawingAppearance {
            cg.setFillColor(NSColor.windowBackgroundColor.cgColor)
        }
        cg.fill(frame.bounds)
        cg.setBlendMode(.normal)
        // AppKit przechowuje listę w osobnej warstwie. Rysujemy ją w jej położeniu w oknie.
        if let outline {
            let rep = try XCTUnwrap(outline.bitmapImageRepForCachingDisplay(in: outline.bounds))
            outline.cacheDisplay(in: outline.bounds, to: rep)
            cg.draw(try XCTUnwrap(rep.cgImage), in: outline.convert(outline.bounds, to: frame))
        }
        cg.flush()
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: file)
    }
}
