import SwiftUI

@main
struct RetenioApp: App {
    @State private var call = LiveCall()

    #if DEBUG && targetEnvironment(simulator)
        init() {
            if let scenario = TestVoiceConnection.Scenario(rawValue: ProcessInfo.processInfo.environment["RETENIO_TEST_CALL"] ?? "") {
                _call = State(initialValue: LiveCall { TestVoiceConnection(scenario: scenario) })
            }
        }
    #endif

    var body: some Scene {
        WindowGroup {
            ContentView(call: call)
        }
    }
}
