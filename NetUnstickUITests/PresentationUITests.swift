import XCTest
import AppKit

final class PresentationUITests: XCTestCase {
    private func ensureForeground(_ app: XCUIApplication) {
        if app.state != .runningForeground { app.activate() }
    }

    private func ensureWindow(_ app: XCUIApplication) {
        if !app.windows.firstMatch.waitForExistence(timeout: 2) {
            app.typeKey("n", modifierFlags: .command)
            XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 5), "A standard window must open")
        }
        ensureForeground(app)
    }

    private func launch(_ scenario: String, appearance: String? = nil, contrast: Bool = false,
                        compact: Bool = false, pasteboard: NSPasteboard? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["NETUNSTICK_TEST_PASTEBOARD"] = pasteboard?.name.rawValue
        app.launchArguments = ["--scenario=\(scenario)"]
        if compact { app.launchArguments.append("--ui-compact") }
        if let appearance { app.launchArguments += [appearance == "Dark" ? "--ui-dark" : "--ui-light"] }
        if contrast { app.launchArguments += ["--ui-light", "--ui-contrast"] }
        app.launch()
        ensureWindow(app)
        return app
    }

    private func launchIntegration(_ scenario: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--integration-scenario=\(scenario)"]
        app.launch()
        ensureWindow(app)
        return app
    }

    private func checkDisclosure(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.groups["check.\(id)"].disclosureTriangles.firstMatch
    }

    private func expandSummary(_ app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["dashboard.result"].waitForExistence(timeout: 10))
        ensureForeground(app)
        app.groups["dashboard.details"].disclosureTriangles.firstMatch.click()
    }

    func testRealCompositionWithFakeSystemBoundary() {
        let healthy = launchIntegration("healthy")
        healthy.buttons["diagnosis.start"].click()
        expandSummary(healthy)
        XCTAssertTrue(checkDisclosure("unicast_dns_resolution", in: healthy).waitForExistence(timeout: 5))
        XCTAssertFalse(healthy.buttons["repair.open"].exists)
        healthy.terminate()

        for (scenario, verified) in [("verified", true), ("unresolved", false)] {
            let app = launchIntegration(scenario)
            app.buttons["diagnosis.start"].click()
            let privileged = app.buttons["repair.open"]
            XCTAssertTrue(privileged.waitForExistence(timeout: 10))
            privileged.click()
            XCTAssertTrue(app.buttons["repair.confirm"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["repair.confirm"].isEnabled)
            app.buttons["repair.confirm"].click()
            let result = app.staticTexts["dashboard.result"]
            let fragment = verified ? "Naprawiono" : "recheck_failed"
            let predicate = NSPredicate(format: "value CONTAINS %@", fragment)
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: result)], timeout: 10), .completed)
            app.buttons["report.preview.open"].click()
            let preview = app.descendants(matching: .any)["report.preview.text"]
            XCTAssertTrue(preview.waitForExistence(timeout: 5))
            let report = preview.staticTexts.firstMatch.value as? String ?? ""
            XCTAssertTrue(report.contains("NetUnstick session report"))
            XCTAssertFalse(report.contains("secret.corp"))
            XCTAssertFalse(report.contains("192.0.2.53"))
            app.buttons["report.cancel"].click()
            app.terminate()
        }

        for scenario in ["vpn-active", "vpn-unknown"] {
            let app = launchIntegration(scenario)
            app.buttons["diagnosis.start"].click()
            XCTAssertTrue(checkDisclosure("unicast_dns_resolution", in: app).waitForExistence(timeout: 10))
            XCTAssertFalse(app.buttons["repair.open"].exists)
            app.terminate()
        }
    }

    func testNavigationDetailsRepairAndReport() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let app = launch("dns-residue", compact: true, pasteboard: board)
        XCTAssertTrue(app.buttons["diagnosis.start"].waitForExistence(timeout: 10))
        let state = app.descendants(matching: .any)["dashboard.state"]
        XCTAssertTrue(state.exists)
        let dns = checkDisclosure("mock.dns", in: app)
        XCTAssertTrue(dns.waitForExistence(timeout: 10))
        let dashboardScroll = app.scrollViews.element(boundBy: 1)
        for _ in 0..<3 where !dns.isHittable { dashboardScroll.swipeUp() }
        XCTAssertTrue(dns.isHittable)
        dns.click()
        let technicalDetail = app.staticTexts["check.mock.dns.detail"]
        XCTAssertTrue(technicalDetail.waitForExistence(timeout: 5))
        let detailText = technicalDetail.value as? String ?? technicalDetail.label
        XCTAssertFalse(detailText.contains("secret.corp"))
        XCTAssertFalse(detailText.contains("192.0.2.53"))
        app.buttons["repair.open"].click()
        XCTAssertTrue(app.buttons["repair.confirm"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["repair.cancel"].isHittable)
        captureWindow(app, "repair-confirmation")
        app.buttons["repair.cancel"].click()
        app.descendants(matching: .any)["nav.activity"].click()
        XCTAssertTrue(app.buttons["report.preview.open"].exists)
        app.buttons["report.preview.open"].click()
        XCTAssertTrue(app.buttons["report.save"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["report.preview.text"].exists)
        let preview = app.descendants(matching: .any)["report.preview.text"]
        let expectedReport = preview.staticTexts.firstMatch.value as? String ?? ""
        XCTAssertFalse(expectedReport.isEmpty)
        captureWindow(app, "report-preview")
        app.buttons["report.copy"].click()
        XCTAssertEqual(board.string(forType: .string), expectedReport)
        XCTAssertTrue(app.buttons["report.copy"].label.contains("Skopiowano") || app.buttons["report.copy"].label.contains("Copied"))
        XCTAssertTrue(app.buttons["report.save"].exists, "Kopiowanie pozostawia podgląd otwarty")
        app.buttons["report.save"].click()
        let fileName = app.textFields.matching(NSPredicate(format: "value BEGINSWITH %@", "NetUnstick-report")).firstMatch
        XCTAssertTrue(fileName.waitForExistence(timeout: 5), "The standard save dialog must open after the preview")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(fileName.waitForNonExistence(timeout: 5), "Cancelling the save dialog must close it without saving")
    }

    func testRepairConfirmationReplacesCandidateRowUntilCancelled() {
        let app = launch("route-blocked")
        let review = app.buttons["repair.open"]
        let confirm = app.buttons["repair.confirm"]
        XCTAssertTrue(review.waitForExistence(timeout: 10))

        review.click()
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertFalse(review.exists)

        app.buttons["repair.cancel"].click()
        XCTAssertTrue(review.waitForExistence(timeout: 5))
        XCTAssertFalse(confirm.exists)
    }

    func testRouteRecheckOnlyOffersDiagnosisWhilePlanIsMissing() {
        let app = launch("route-recheck", appearance: "Aqua")
        let recheck = app.buttons["repair.routes.recheck"]
        XCTAssertTrue(recheck.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["repair.confirm"].exists)
        captureWindow(app, "route-recheck-Aqua")
        recheck.click()
        XCTAssertTrue(recheck.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["repair.confirm"].exists)
        XCTAssertFalse(app.buttons["repair.open"].exists)
    }

    func testCancelAndKeyboardShortcut() {
        let app = launch("operation-progress")
        let cancel = app.buttons["diagnosis.cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.click()
        XCTAssertFalse(app.buttons["diagnosis.cancel"].exists)
        app.typeKey("d", modifierFlags: .command)
        XCTAssertTrue(app.buttons["diagnosis.cancel"].waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertFalse(app.buttons["diagnosis.cancel"].exists)
    }

    func testProgressCanBeFoundFromAnotherTab() {
        let app = launch("operation-progress")
        XCTAssertTrue(app.buttons["diagnosis.cancel"].waitForExistence(timeout: 5))
        app.descendants(matching: .any)["nav.device"].click()
        let banner = app.groups["diagnosis.running.banner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 3))
        banner.buttons.firstMatch.click()
        XCTAssertTrue(app.buttons["diagnosis.cancel"].waitForExistence(timeout: 3))
        app.buttons["diagnosis.cancel"].click()
        XCTAssertTrue(app.staticTexts["dashboard.result"].waitForExistence(timeout: 3))
    }

    func testConfirmedRepairRequiresSuccessfulRecheck() {
        let verifiedResult = NSPredicate(format: "value CONTAINS %@", "Naprawiono")
        let success = launch("repair-success")
        XCTAssertTrue(success.buttons["repair.open"].waitForExistence(timeout: 10))
        ensureForeground(success)
        success.buttons["repair.open"].click()
        XCTAssertTrue(success.buttons["repair.confirm"].waitForExistence(timeout: 5))
        ensureForeground(success)
        success.buttons["repair.confirm"].click()
        XCTAssertTrue(success.buttons["diagnosis.cancel"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(success.staticTexts.matching(verifiedResult)["dashboard.result"].waitForExistence(timeout: 5))
        success.terminate()

        let failed = launch("repair-failure")
        XCTAssertTrue(failed.buttons["repair.open"].waitForExistence(timeout: 10))
        ensureForeground(failed)
        failed.buttons["repair.open"].click()
        XCTAssertTrue(failed.buttons["repair.confirm"].waitForExistence(timeout: 5))
        ensureForeground(failed)
        failed.buttons["repair.confirm"].click()
        XCTAssertTrue(failed.buttons["diagnosis.cancel"].waitForNonExistence(timeout: 10))
        let failedPredicate = NSPredicate(format: "value CONTAINS %@", "recheck_failed")
        XCTAssertTrue(failed.staticTexts.matching(failedPredicate)["dashboard.result"].waitForExistence(timeout: 5))
        let title = "Nie potwierdzono poprawy"
        let unverified = NSPredicate(format: "label == %@ OR value == %@", title, title)
        XCTAssertTrue(failed.descendants(matching: .any).matching(unverified).firstMatch.waitForExistence(timeout: 3))
        captureWindow(failed, "repair-unverified")
        XCTAssertFalse(failed.staticTexts["repair.phase"].exists, "No raw phase name stays on screen after a repair")
        XCTAssertFalse(failed.staticTexts.matching(verifiedResult).firstMatch.exists)
    }

    func testActiveAndUnknownVPNExplainBlockedChange() {
        for scenario in ["vpn-active", "vpn-unknown"] {
            let app = launch(scenario)
            XCTAssertTrue(app.staticTexts["dashboard.result"].waitForExistence(timeout: 10))
            XCTAssertTrue(app.staticTexts["dashboard.vpn"].waitForExistence(timeout: 10))
            XCTAssertFalse(app.buttons["repair.open"].exists)
            app.terminate()
        }
    }

    func testHelperApprovalAndLimitedEnvironmentRemainUsable() {
        let app = launch("helper-approval")
        app.descendants(matching: .any)["nav.settings"].click()
        XCTAssertTrue(app.buttons["helper.register"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["helper.settings"].exists)
        captureWindow(app, "settings")
        app.descendants(matching: .any)["nav.status"].click()
        XCTAssertTrue(app.buttons["diagnosis.start"].exists)
        app.terminate()

        let timedOut = launch("timeout")
        let timeoutResult = timedOut.staticTexts.matching(NSPredicate(format: "value CONTAINS %@ OR value CONTAINS %@", "czasie", "time")).firstMatch
        XCTAssertTrue(timeoutResult.waitForExistence(timeout: 10))
    }

    func testDeniedBonjourAndMissingReceiverAreEnvironmentOutcomes() {
        let denied = launch("bonjour-denied")
        let permission = denied.staticTexts.matching(NSPredicate(format: "value CONTAINS %@ OR value CONTAINS %@", "odmówił", "denied")).firstMatch
        XCTAssertTrue(permission.waitForExistence(timeout: 10))
        XCTAssertFalse(denied.buttons["repair.open"].exists)
        denied.terminate()

        let absent = launch("no-receiver")
        expandSummary(absent)
        let bonjour = checkDisclosure("mock.bonjour", in: absent)
        XCTAssertTrue(bonjour.waitForExistence(timeout: 10))
        XCTAssertTrue(bonjour.label.contains("niejednoznaczny") || bonjour.label.contains("Not conclusive"))
        XCTAssertFalse(absent.buttons["repair.open"].exists)
    }

    func testKeyboardNavigationAndIdentifiers() {
        let app = launch("healthy")
        let status = app.descendants(matching: .any)["nav.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        status.click()
        app.typeKey(.downArrow, modifierFlags: [])
        XCTAssertTrue(app.textFields["device.host"].waitForExistence(timeout: 5))
        app.typeKey(.downArrow, modifierFlags: [])
        XCTAssertTrue(app.buttons["report.preview.open"].waitForExistence(timeout: 5))
        app.typeKey(.downArrow, modifierFlags: [])
        XCTAssertTrue(app.descendants(matching: .any)["settings.helper"].waitForExistence(timeout: 5))
    }

    func testDeviceTabKeepsInputAndResultWhileSwitchingSections() {
        let app = launch("healthy")
        XCTAssertFalse(app.textFields["device.host"].exists)
        app.descendants(matching: .any)["nav.device"].click()
        let host = app.textFields["device.host"]
        XCTAssertTrue(host.waitForExistence(timeout: 5))
        host.click()
        host.typeText("invalid host")
        app.buttons["device.test"].click()
        XCTAssertTrue(app.staticTexts["device.result"].waitForExistence(timeout: 5))
        let result = app.staticTexts["device.result"].value as? String
        ensureForeground(app)
        app.groups["device.details"].disclosureTriangles.firstMatch.click()
        XCTAssertTrue(app.staticTexts["device.detail"].waitForExistence(timeout: 5))
        app.descendants(matching: .any)["nav.activity"].click()
        app.descendants(matching: .any)["nav.device"].click()
        XCTAssertEqual(app.textFields["device.host"].value as? String, "invalid host")
        XCTAssertEqual(app.staticTexts["device.result"].value as? String, result)
        app.descendants(matching: .any)["nav.status"].click()
        XCTAssertFalse(app.textFields["device.host"].exists)
    }

    func testDashboardBeforeFirstCheckAndDeviceShortcut() {
        let app = launch("default", appearance: "Aqua")
        XCTAssertTrue(app.buttons["diagnosis.start"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["dashboard.result"].exists)
        XCTAssertTrue(app.staticTexts["dashboard.vpn"].exists)
        captureWindow(app, "ready-Aqua")

        app.buttons["dashboard.device"].click()
        XCTAssertTrue(app.textFields["device.host"].waitForExistence(timeout: 5))
        captureWindow(app, "device-Aqua")
        app.descendants(matching: .any)["nav.status"].click()
        app.buttons["diagnosis.start"].click()
        XCTAssertTrue(app.staticTexts["dashboard.result"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["dashboard.nextStep"].exists)
        XCTAssertTrue(app.staticTexts["dashboard.vpn"].exists)
        app.descendants(matching: .any)["nav.activity"].click()
        XCTAssertTrue(app.descendants(matching: .any)["activity.filter"].waitForExistence(timeout: 5))
        captureWindow(app, "activity-Aqua")
    }

    func testSidebarOpensHelpInItsOwnWindow() {
        let app = launch("default")
        app.buttons["nav.help"].click()
        let topic = app.descendants(matching: .any)["help.topic.gettingStarted"]
        let help = app.windows.containing(.any, identifier: "help.topic.gettingStarted").firstMatch
        guard help.waitForExistence(timeout: 5) else {
            return XCTFail("Brak okna pomocy z pierwszym tematem.")
        }
        XCTAssertTrue(app.buttons["diagnosis.start"].exists)
        captureWindow(app, "help", window: help)
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(topic.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["diagnosis.start"].isHittable)
    }

    private func captureWindow(_ app: XCUIApplication, _ name: String, window: XCUIElement? = nil) {
        // Zrzut XCUITest obejmuje prostokąt ekranu, także gdy okno testowe zostanie zasłonięte.
        ensureForeground(app)
        guard app.wait(for: .runningForeground, timeout: 3) else {
            return XCTFail("Okno aplikacji jest zasłonięte.")
        }
        let image = XCTAttachment(screenshot: (window ?? app.windows.firstMatch).screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    func testCompactWindowShowsControlsAndDisclosure() {
        let app = launch("healthy", appearance: "Dark", compact: true)
        XCTAssertTrue(app.staticTexts["dashboard.result"].waitForExistence(timeout: 5))
        XCTAssertLessThan(app.windows.firstMatch.frame.width, 900)
        ensureForeground(app)
        XCTAssertTrue(app.buttons["diagnosis.start"].isHittable)
        XCTAssertTrue(app.staticTexts["dashboard.vpn"].isHittable)
        captureWindow(app, "compact-Dark")
        expandSummary(app)
        let dns = checkDisclosure("mock.dns", in: app)
        XCTAssertTrue(dns.waitForExistence(timeout: 5))
        dns.click()
        XCTAssertTrue(app.staticTexts["check.mock.dns.detail"].waitForExistence(timeout: 5))
        app.descendants(matching: .any)["nav.device"].click()
        XCTAssertTrue(app.textFields["device.host"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["device.test"].isHittable)
        captureWindow(app, "compact-device-Dark")
    }

    func testScreenshotMatrix() {
        for scenario in ["healthy", "dns-residue", "vpn-unknown", "operation-progress"] {
            for style in ["Aqua", "Dark"] {
                let app = launch(scenario, appearance: style)
                XCTAssertTrue(app.descendants(matching: .any)["dashboard.state"].waitForExistence(timeout: 10))
                if scenario != "operation-progress" {
                    XCTAssertTrue(app.staticTexts["dashboard.result"].waitForExistence(timeout: 5))
                }
                captureWindow(app, "\(scenario)-\(style)")
                app.terminate()
            }
        }
        let app = launch("dns-residue", contrast: true)
        XCTAssertTrue(app.descendants(matching: .any)["dashboard.state"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["dashboard.result"].waitForExistence(timeout: 5))
        captureWindow(app, "dns-residue-increased-contrast")
        app.terminate()

        let variant = XCUIApplication()
        variant.launchArguments = ["--scenario=dns-residue", "--ui-large-text"]
        variant.launch()
        ensureWindow(variant)
        XCTAssertTrue(variant.descendants(matching: .any)["dashboard.state"].waitForExistence(timeout: 10))
        XCTAssertTrue(variant.staticTexts["dashboard.result"].waitForExistence(timeout: 5))
        captureWindow(variant, "dns-residue-large-text")
        variant.terminate()

        let reduced = XCUIApplication()
        reduced.launchArguments = ["--scenario=dns-residue", "--ui-reduce-motion"]
        reduced.launch()
        ensureWindow(reduced)
        XCTAssertTrue(reduced.descendants(matching: .any)["dashboard.state"].waitForExistence(timeout: 10))
        XCTAssertTrue(reduced.staticTexts["dashboard.result"].waitForExistence(timeout: 5))
        captureWindow(reduced, "dns-residue-reduce-motion")
        reduced.terminate()
    }
}
