import SwiftUI

@main
struct SphaeraApp: App {
    var body: some Scene {
        // One window per photo (US-14). File › New Window (⌘N) opens one with no value: empty.
        WindowGroup(for: WindowOpen.self) { $open in
            ViewerWindow(initialOpen: open)
        }
        .commands {
            ViewerCommands()
        }
    }
}

/// What a new window opens with. The id makes each open its own window: SwiftUI brings an
/// existing window forward instead when the value is equal, and a window that has since
/// browsed elsewhere would then come forward for a photo it no longer shows.
struct WindowOpen: Codable, Hashable {
    var id = UUID()
    let url: URL
}
