import SwiftUI

@main
struct RetenioApp: App {
    @State private var call = LiveCall()

    var body: some Scene {
        WindowGroup {
            ContentView(call: call)
        }
    }
}
