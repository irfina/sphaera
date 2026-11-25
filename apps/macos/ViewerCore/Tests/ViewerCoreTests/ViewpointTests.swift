import Testing
@testable import ViewerCore

@Suite struct ViewpointTests {
    @Test func rejectsFovOutsideLimits() {
        #expect(throws: Viewpoint.Invalid.fovOutOfRange(29.9)) { try Viewpoint(yaw: 0, pitch: 0, fov: 29.9) }
        #expect(throws: Viewpoint.Invalid.fovOutOfRange(110.1)) { try Viewpoint(yaw: 0, pitch: 0, fov: 110.1) }
    }

    @Test func rejectsPitchPastThePoles() {
        #expect(throws: Viewpoint.Invalid.pitchOutOfRange(90.5)) { try Viewpoint(yaw: 0, pitch: 90.5, fov: 75) }
        #expect(throws: Viewpoint.Invalid.pitchOutOfRange(-91)) { try Viewpoint(yaw: 0, pitch: -91, fov: 75) }
    }

    @Test func rejectsNonFiniteValues() {
        #expect(throws: Viewpoint.Invalid.notFinite) { try Viewpoint(yaw: .nan, pitch: 0, fov: 75) }
        #expect(throws: Viewpoint.Invalid.notFinite) { try Viewpoint(yaw: 0, pitch: .infinity, fov: 75) }
    }

    @Test func acceptsTheLimitsThemselves() throws {
        _ = try Viewpoint(yaw: 0, pitch: 90, fov: 30)
        _ = try Viewpoint(yaw: 0, pitch: -90, fov: 110)
    }

    @Test(arguments: [
        (360.0, 0.0), (-10.0, 350.0), (725.0, 5.0), (-0.0, 0.0), (-1e-15, 0.0), (-360.0, 0.0),
    ])
    func normalisesYaw(input: Double, expected: Double) throws {
        let view = try Viewpoint(yaw: input, pitch: 0, fov: 75)
        #expect(view.yaw >= 0 && view.yaw < 360)
        #expect(abs(view.yaw - expected) < 1e-9)
        #expect(view.yaw.sign == .plus)
    }

    @Test func viewSizeRejectsEmptySizes() {
        #expect(ViewSize(width: 0, height: 100) == nil)
        #expect(ViewSize(width: 100, height: -1) == nil)
        #expect(ViewSize(width: .nan, height: 100) == nil)
        #expect(ViewSize(width: 1600, height: 900) != nil)
    }

    @Test func photoInfoRejectsEmptyPixelSize() {
        #expect(throws: PhotoInfo.Invalid.emptyPixelSize) {
            try PhotoInfo(fileName: "a.jpg", pixelWidth: 0, pixelHeight: 1024)
        }
    }
}
