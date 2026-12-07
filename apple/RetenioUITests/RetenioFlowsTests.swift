import XCTest

@MainActor final class RetenioFlowsTests: XCTestCase {
    func testMicrophonePermissionGrantAndCancelConnecting() {
        let app = launch(scenario: "connecting", resetMicrophone: true)
        let call = app.buttons["call-toggle"]
        XCTAssertEqual(call.label, "Allow Microphone")
        XCTAssertFalse(app.buttons["call-settings"].exists)
        answerMicrophonePrompt(in: app, allow: true)

        XCTAssertTrue(app.buttons["call-settings"].waitForExistence(timeout: 5))
        call.tap()
        XCTAssertEqual(call.label, "Cancel call")
        XCTAssertFalse(app.buttons["call-settings"].exists)
        XCTAssertFalse(app.buttons["call-mute"].exists)
        call.tap()
        XCTAssertTrue(app.buttons["call-settings"].waitForExistence(timeout: 5))
        XCTAssertEqual(call.label, "Start call")
        XCTAssertTrue(call.isEnabled)
    }

    func testMicrophonePermissionDeniedOffersSystemSettings() {
        let app = launch(resetMicrophone: true)
        defer {
            app.terminate()
            app.resetAuthorizationStatus(for: .microphone)
        }
        answerMicrophonePrompt(in: app, allow: false)
        let call = app.buttons["call-toggle"]
        XCTAssertEqual(call.label, "Open Microphone Settings")
        XCTAssertFalse(app.buttons["call-settings"].exists)
        call.tap()
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        XCTAssertTrue(settings.wait(for: .runningForeground, timeout: 8))
    }

    func testSettingsDefaultsSelectionPersistenceAndSwipeDismissal() {
        let app = launch()
        grantMicrophoneIfNeeded(in: app)
        openSettings(in: app)
        let options = app.buttons["voice-options"]
        XCTAssertEqual(options.value as? String, "Marin")
        XCTAssertTrue(app.buttons["theme-evergreen"].isSelected)

        app.buttons["theme-midnight"].tap()
        XCTAssertTrue(app.buttons["theme-midnight"].isSelected)
        app.buttons["theme-plum"].tap()
        XCTAssertTrue(app.buttons["theme-plum"].isSelected)

        for voice in ["Cedar", "Coral"] {
            options.tap()
            let choice = app.buttons[voice]
            XCTAssertTrue(choice.waitForExistence(timeout: 5))
            choice.tap()
            XCTAssertTrue(choice.waitForNonExistence(timeout: 5))
            XCTAssertEqual(options.value as? String, voice)
        }
        XCTAssertFalse(app.staticTexts["Couldn’t play the voice preview."].exists)

        for title in ["Your Speech", "Retenio’s Speech", "Start on Speaker"] {
            let toggle = setting(title, in: app)
            if !toggle.isHittable { app.swipeUp() }
            XCTAssertEqual(toggle.value as? String, "1")
            toggle.tap()
            XCTAssertEqual(toggle.value as? String, "0")
        }
        dismissSettings(in: app)
        app.terminate()
        app.launch()
        openSettings(in: app)
        XCTAssertTrue(app.buttons["theme-plum"].isSelected)
        XCTAssertEqual(options.value as? String, "Coral")
        for title in ["Your Speech", "Retenio’s Speech", "Start on Speaker"] {
            XCTAssertEqual(setting(title, in: app).value as? String, "0")
        }
    }

    func testRetenioHangsUpAfterTheFarewell() {
        let app = launch(scenario: "farewell")
        startCall(in: app)
        XCTAssertTrue(app.staticTexts["Bye for now!"].waitForExistence(timeout: 4))
        let call = app.buttons["call-toggle"]
        XCTAssertEqual(call.label, "End call")
        XCTAssertTrue(call.wait(for: \.label, toEqual: "Start call", timeout: 5))
        XCTAssertTrue(call.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        XCTAssertTrue(app.buttons["call-settings"].exists)
    }

    func testConnectedCallShowsStatusAndCaptionPlacementThenExpiresCaptions() {
        let app = launch(scenario: "conversation")
        startCall(in: app)
        let status = app.staticTexts["Searching the web…"]
        let assistant = app.staticTexts["Try explaining a topic aloud."]
        let user = app.staticTexts["How can I practice?"]
        let meter = app.descendants(matching: .any)["Your microphone"]
        XCTAssertTrue(assistant.waitForExistence(timeout: 4))
        XCTAssertTrue(user.exists)
        XCTAssertLessThan(status.frame.midY, assistant.frame.midY)
        XCTAssertLessThan(assistant.frame.midY, user.frame.midY)
        XCTAssertLessThan(user.frame.midY, meter.frame.midY)
        XCTAssertTrue(app.staticTexts["call-timer"].exists)
        XCTAssertEqual(app.descendants(matching: .any)["Voice Conversation"].value as? String, "Retenio is speaking")
        XCTAssertEqual(meter.value as? String, "Receiving audio")
        XCTAssertTrue(app.buttons["call-audio"].isEnabled)
        XCTAssertFalse(app.buttons["call-settings"].exists)

        XCTAssertTrue(assistant.waitForNonExistence(timeout: 8))
        XCTAssertFalse(user.exists)
        XCTAssertTrue(status.exists)

        let mute = app.buttons["call-mute"]
        mute.tap()
        XCTAssertTrue(app.staticTexts["Microphone muted"].waitForExistence(timeout: 4))
        XCTAssertEqual(mute.value as? String, "Muted")
        mute.tap()
        XCTAssertTrue(app.staticTexts["Microphone muted"].waitForNonExistence(timeout: 4))
        XCTAssertEqual(mute.value as? String, "Microphone on")
        hangUp(in: app)
    }

    func testCaptionTogglesAreRespectedDuringCalls() {
        let app = launch(scenario: "conversation")
        grantMicrophoneIfNeeded(in: app)
        openSettings(in: app)
        setting("Your Speech", in: app).tap()
        dismissSettings(in: app)
        startCall(in: app)
        XCTAssertTrue(app.staticTexts["Try explaining a topic aloud."].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["How can I practice?"].exists)
        hangUp(in: app)

        openSettings(in: app)
        setting("Your Speech", in: app).tap()
        setting("Retenio’s Speech", in: app).tap()
        dismissSettings(in: app)
        startCall(in: app)
        XCTAssertTrue(app.staticTexts["How can I practice?"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["Try explaining a topic aloud."].exists)
        hangUp(in: app)
        XCTAssertFalse(app.staticTexts["How can I practice?"].exists)
    }

    func testRejectedSessionShowsAnErrorAndCanBeDismissed() {
        assertCallError(scenario: "rejected", message: "The test server rejected the call.")
    }

    func testDisconnectedSessionShowsAnErrorAndCanBeDismissed() {
        assertCallError(scenario: "disconnected", message: "The voice connection was lost.")
    }

    func testWebCompanionOpensFromCallControls() {
        let app = launch()
        grantMicrophoneIfNeeded(in: app)
        let companion = app.buttons["call-companion"]
        let call = app.buttons["call-toggle"]
        let settings = app.buttons["call-settings"]
        let sheet = app.navigationBars["Companion"]

        XCTAssertTrue(companion.waitForExistence(timeout: 5))
        XCTAssertLessThan(companion.frame.midX, call.frame.midX)
        XCTAssertLessThan(call.frame.midX, settings.frame.midX)
        XCTAssertEqual(companion.frame.midY, call.frame.midY, accuracy: 2)
        companion.tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(sheet.frame.minY, app.frame.minY + app.frame.height * 0.35)
        XCTAssertTrue(app.staticTexts["QR scanning is unavailable on this device."].waitForExistence(timeout: 5))
        XCTAssertFalse(sheet.buttons["Done"].exists)
        swipeDownOnSheet(sheet, in: app)
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))

        startCall(in: app)
        XCTAssertFalse(companion.exists)
        hangUp(in: app)
        XCTAssertTrue(companion.waitForExistence(timeout: 5))
    }

    private func launch(scenario: String = "conversation", resetMicrophone: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        if resetMicrophone { app.resetAuthorizationStatus(for: .microphone) }
        app.launchEnvironment["RETENIO_TEST_DEFAULTS_SUITE"] = "RetenioUITests.\(UUID())"
        app.launchEnvironment["RETENIO_TEST_CALL"] = scenario
        addTeardownBlock { @MainActor in
            app.terminate()
            app.launchEnvironment["RETENIO_TEST_RESET_PREFERENCES"] = "1"
            app.launch()
            app.terminate()
        }
        app.launch()
        XCTAssertTrue(app.buttons["call-toggle"].waitForExistence(timeout: 8))
        return app
    }

    private func grantMicrophoneIfNeeded(in app: XCUIApplication) {
        let call = app.buttons["call-toggle"]
        if call.label == "Open Microphone Settings" {
            app.terminate()
            app.resetAuthorizationStatus(for: .microphone)
            app.launch()
        }
        if call.label == "Allow Microphone" { answerMicrophonePrompt(in: app, allow: true) }
        XCTAssertTrue(app.buttons["call-settings"].waitForExistence(timeout: 5))
    }

    private func answerMicrophonePrompt(in app: XCUIApplication, allow: Bool) {
        let call = app.buttons["call-toggle"]
        let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts["kTCCServiceMicrophone-alert"].firstMatch
        if !alert.exists { call.tap() }
        if alert.exists || !allow || call.label != "Start call" {
            XCTAssertTrue(alert.waitForExistence(timeout: 8))
            alert.buttons[allow ? "kTCCServiceMicrophone-allow-button" : "kTCCServiceMicrophone-deny-button"].firstMatch.tap()
        }
        let expected = allow ? "Start call" : "Open Microphone Settings"
        XCTAssertTrue(call.wait(for: \.label, toEqual: expected, timeout: 5))
    }

    private func openSettings(in app: XCUIApplication) {
        let button = app.buttons["call-settings"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
        XCTAssertTrue(app.buttons["voice-options"].waitForExistence(timeout: 5), app.debugDescription)
    }

    private func setting(_ title: String, in app: XCUIApplication) -> XCUIElement {
        let row = app.switches[title]
        let toggle = row.switches.firstMatch
        return toggle.exists ? toggle : row
    }

    private func dismissSettings(in app: XCUIApplication) {
        swipeDownOnSheet(app.navigationBars["Settings"], in: app)
        XCTAssertTrue(app.buttons["voice-options"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["call-settings"].exists)
    }

    private func swipeDownOnSheet(_ navigationBar: XCUIElement, in app: XCUIApplication) {
        let start = navigationBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    private func startCall(in app: XCUIApplication) {
        grantMicrophoneIfNeeded(in: app)
        let call = app.buttons["call-toggle"]
        call.tap()
        XCTAssertTrue(call.wait(for: \.label, toEqual: "End call", timeout: 8))
    }

    private func hangUp(in app: XCUIApplication) {
        let call = app.buttons["call-toggle"]
        call.tap()
        XCTAssertTrue(app.staticTexts["call-timer"].waitForNonExistence(timeout: 2))
        XCTAssertTrue(call.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        XCTAssertEqual(call.label, "Start call")
        XCTAssertFalse(app.buttons["call-mute"].exists)
    }

    private func assertCallError(scenario: String, message: String) {
        let app = launch(scenario: scenario)
        grantMicrophoneIfNeeded(in: app)
        app.buttons["call-toggle"].tap()
        let alert = app.alerts["Call issue"]
        XCTAssertTrue(alert.waitForExistence(timeout: 8))
        XCTAssertTrue(alert.staticTexts[message].exists)
        alert.buttons["OK"].tap()
        XCTAssertTrue(app.buttons["call-settings"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["call-toggle"].isEnabled)
    }
}
