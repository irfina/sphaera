/// The camera.md §2 constant table: the only copy in Swift code (ARCHITECTURE.md §4).
/// `shared/fixtures/core-cases/camera.json` repeats these values, and a test checks the two agree.
public enum CameraConstants {
    public static let fovMin = 30.0
    public static let fovMax = 110.0
    public static let fovDefault = 75.0
    public static let pitchMin = -90.0
    public static let pitchMax = 90.0
    public static let wheelNotchesPerHalving = 6.0
    public static let preciseScrollPointsPerNotch = 40.0
    /// Web adapter conversions (camera.md §6). Unused by the macOS app; kept so every core holds the one table.
    public static let webPixelsPerNotch = 100.0
    public static let webLinesPerNotch = 3.0
    public static let webPinchPixelsPerE = 100.0
    public static let velocityWindow = 0.10
    public static let stillTime = 0.05
    public static let inertiaMinStartSpeed = 5.0
    public static let inertiaMaxStartSpeed = 720.0
    public static let inertiaTau = 0.15
    public static let inertiaStopSpeed = 1.0
    public static let inertiaMaxDuration = 1.0
    public static let keyTurnRate = 90.0
    public static let keyZoomStep = 10.0
}
