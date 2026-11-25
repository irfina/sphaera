import Foundation

/// Decoded pixels ready to copy into a GPU texture without conversion.
///
/// Layout: 8-bit RGBA in memory order R, G, B, A; sRGB; premultiplied alpha; rows top to bottom
/// with no padding. Metal uploads it as `.rgba8Unorm_srgb`.
struct PixelBuffer: Sendable {
    let width: Int
    let height: Int
    let bytesPerRow: Int
    let bytes: Data

    static let bytesPerPixel = 4
}
