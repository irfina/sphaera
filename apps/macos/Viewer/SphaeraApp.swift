import SwiftUI

@main
struct SphaeraApp: App {
    var body: some Scene {
        // WindowGroup, so multiple windows (US-14, phase-02) need no rework.
        WindowGroup {
            ViewerWindow()
        }
        .commands {
            ViewerCommands()
        }
    }
}
