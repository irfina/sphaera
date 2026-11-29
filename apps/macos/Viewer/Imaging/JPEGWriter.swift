import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Why an export couldn't be written (US-15 "Export cannot be written").
enum ExportError: Error, Equatable {
    /// The chosen file is the open photo itself, which is never written (PRODUCT.md C-6).
    case wouldReplaceOriginal
    case noPermission
    case readOnlyVolume
    case outOfSpace
    /// The view couldn't be rendered or encoded.
    case renderFailed
    /// Any other write failure, with the system's wording.
    case other(String)

    var message: String {
        switch self {
        case .wouldReplaceOriginal:
            "That is the open photo. Sphaera never changes the photos it shows; choose another name."
        case .noPermission:
            "You don't have permission to save in that folder."
        case .readOnlyVolume:
            "The disk is read-only."
        case .outOfSpace:
            "There isn't enough space on the disk."
        case .renderFailed:
            "The view couldn't be rendered."
        case let .other(reason):
            reason
        }
    }
}

/// Writes a rendered view as a JPEG (US-15): quality 0.9, sRGB, no metadata from the original.
enum JPEGWriter {
    static let quality = 0.9

    static func encode(_ image: PixelBuffer) throws(ExportError) -> Data {
        guard let provider = CGDataProvider(data: image.bytes as CFData),
              let cgImage = CGImage(
                width: image.width, height: image.height, bitsPerComponent: 8,
                bitsPerPixel: 8 * PixelBuffer.bytesPerPixel, bytesPerRow: image.bytesPerRow,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { throw .renderFailed }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw .renderFailed }
        CGImageDestinationAddImage(destination, cgImage, [
            kCGImageDestinationLossyCompressionQuality: quality,
        ] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw .renderFailed }
        return data as Data
    }

    /// Encodes and writes off the main thread. Atomic, so a failed write leaves no partial file.
    static func write(_ image: PixelBuffer, to url: URL, original: URL) async throws(ExportError) {
        if isSameFile(url, original) { throw .wouldReplaceOriginal }
        let result: Result<Void, ExportError> = await Task.detached(priority: .userInitiated) {
            do throws(ExportError) {
                let data = try encode(image)
                do {
                    try data.write(to: url, options: .atomic)
                } catch {
                    throw map(error)
                }
                return .success(())
            } catch {
                return .failure(error)
            }
        }.value
        try result.get()
    }

    /// Compares by file identity where the file exists, so a symlink or a differently spelled
    /// path to the photo is caught too.
    static func isSameFile(_ a: URL, _ b: URL) -> Bool {
        if a.standardizedFileURL.resolvingSymlinksInPath() == b.standardizedFileURL.resolvingSymlinksInPath() {
            return true
        }
        let key = URLResourceKey.fileResourceIdentifierKey
        guard let ia = try? a.resourceValues(forKeys: [key]).fileResourceIdentifier,
              let ib = try? b.resourceValues(forKeys: [key]).fileResourceIdentifier
        else { return false }
        return ia.isEqual(ib)
    }

    private static func map(_ error: any Error) -> ExportError {
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain {
            switch CocoaError.Code(rawValue: ns.code) {
            case .fileWriteNoPermission: return .noPermission
            case .fileWriteVolumeReadOnly: return .readOnlyVolume
            case .fileWriteOutOfSpace: return .outOfSpace
            default: break
            }
        }
        if let posix = ns.userInfo[NSUnderlyingErrorKey] as? NSError, posix.domain == NSPOSIXErrorDomain {
            switch Int32(posix.code) {
            case EACCES, EPERM: return .noPermission
            case EROFS: return .readOnlyVolume
            case ENOSPC: return .outOfSpace
            default: break
            }
        }
        return .other(ns.localizedDescription)
    }
}
