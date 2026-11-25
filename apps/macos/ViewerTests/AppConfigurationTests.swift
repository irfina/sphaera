import Foundation
import Testing

// Guards the app's identity settings (phase-01 decision D2) against accidental project edits.
@Suite struct AppConfigurationTests {
    @Test func bundleIdentifier() {
        #expect(Bundle.main.bundleIdentifier == "io.github.irfina.sphaera")
    }

    @Test func productName() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String == "Sphaera")
    }
}
