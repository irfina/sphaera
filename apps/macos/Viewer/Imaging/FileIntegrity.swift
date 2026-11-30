import Foundation
import UniformTypeIdentifiers
import zlib

/// Structural checks ImageIO doesn't make: it decodes truncated and corrupt files without an
/// error, filling what it can't read with grey (US-12 "cannot be decoded" must say so instead).
/// Uses only each format's own integrity markers; HEIC is left to ImageIO.
enum FileIntegrity {
    /// True when the file is structurally whole for its format, or the format isn't checked.
    static func isIntact(_ url: URL, type: UTType) -> Bool {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return false }
        if type.conforms(to: .png) { return isIntactPNG(data) }
        if type.conforms(to: .jpeg) { return isIntactJPEG(data) }
        return true
    }

    /// Every chunk's CRC matches and the file reaches IEND.
    static func isIntactPNG(_ data: Data) -> Bool {
        let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        guard data.count >= 8, Array(data.prefix(8)) == signature else { return false }
        return data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Bool in
            let bytes = raw.bindMemory(to: UInt8.self)
            func be32(_ i: Int) -> UInt32 {
                UInt32(bytes[i]) << 24 | UInt32(bytes[i + 1]) << 16 | UInt32(bytes[i + 2]) << 8 | UInt32(bytes[i + 3])
            }
            var i = 8
            while i + 12 <= bytes.count {
                let length = Int(be32(i))
                let end = i + 12 + length
                guard length >= 0, end <= bytes.count else { return false }
                // The CRC covers the type and the body.
                let crc = crc32(0, bytes.baseAddress! + i + 4, uInt(4 + length))
                guard UInt32(crc) == be32(i + 8 + length) else { return false }
                if bytes[i + 4] == 0x49, bytes[i + 5] == 0x45, bytes[i + 6] == 0x4E, bytes[i + 7] == 0x44 { return true }
                i = end
            }
            return false
        }
    }

    /// Starts with SOI and the main image's scan data reaches an EOI. Bytes after that EOI are
    /// ignored: cameras append zero padding, and DJI drones append a second JPEG and more data.
    /// The segment walk skips APPn segments, so an EXIF thumbnail's EOI doesn't count.
    static func isIntactJPEG(_ data: Data) -> Bool {
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Bool in
            let b = raw.bindMemory(to: UInt8.self)
            guard b.count >= 4, b[0] == 0xFF, b[1] == 0xD8 else { return false }
            // Walk the marker segments up to the first SOS.
            var i = 2
            while true {
                guard i + 4 <= b.count, b[i] == 0xFF else { return false }
                let marker = b[i + 1]
                if marker == 0xFF { i += 1; continue }                       // fill byte
                if (0xD0...0xD7).contains(marker) || marker == 0x01 { i += 2; continue }
                if marker == 0xD8 || marker == 0xD9 { return false }          // no image before
                let length = Int(b[i + 2]) << 8 | Int(b[i + 3])
                guard length >= 2 else { return false }
                i += 2 + length
                if marker == 0xDA { break }
            }
            // Scan data stuffs every 0xFF data byte as FF 00, so the first FF D9 ends the image;
            // progressive scans' own markers (DHT, SOS, RSTn) are never D9. An SOI first means
            // the main image was cut short.
            let base = b.baseAddress!
            while i + 1 < b.count {
                guard let hit = memchr(base + i, 0xFF, b.count - i - 1) else { return false }
                i = base.distance(to: hit.assumingMemoryBound(to: UInt8.self))
                if b[i + 1] == 0xD9 { return true }
                if b[i + 1] == 0xD8 { return false }                          // next file, no EOI
                i += 1
            }
            return false
        }
    }
}

/// The size a PNG or JPEG header declares, read without ImageIO. ImageIO reports no properties at
/// all once width × height passes about 2^29 pixels, which is exactly where US-12 must say
/// "too large" rather than "damaged". Stored size, before orientation.
enum DeclaredSize {
    static func read(_ url: URL, type: UTType) -> (width: Int, height: Int)? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        // SOF sits after the APPn segments; 1 MB covers large EXIF and XMP blocks.
        guard let head = try? handle.read(upToCount: 1 << 20) else { return nil }
        let bytes = [UInt8](head)
        if type.conforms(to: .png) { return png(bytes) }
        if type.conforms(to: .jpeg) { return jpeg(bytes) }
        return nil
    }

    static func png(_ b: [UInt8]) -> (width: Int, height: Int)? {
        // Signature, then IHDR first: length(4) "IHDR"(4) width(4) height(4).
        guard b.count >= 24, b[12...15].elementsEqual(Array("IHDR".utf8)) else { return nil }
        let w = b[16...19].reduce(0) { $0 << 8 | Int($1) }, h = b[20...23].reduce(0) { $0 << 8 | Int($1) }
        return w > 0 && h > 0 ? (w, h) : nil
    }

    static func jpeg(_ b: [UInt8]) -> (width: Int, height: Int)? {
        guard b.count >= 4, b[0] == 0xFF, b[1] == 0xD8 else { return nil }
        var i = 2
        while i + 9 < b.count {
            guard b[i] == 0xFF else { return nil }
            let marker = b[i + 1]
            if marker == 0xFF { i += 1; continue }                       // fill byte
            if marker == 0xD8 || (0xD0...0xD7).contains(marker) { i += 2; continue }
            let length = Int(b[i + 2]) << 8 | Int(b[i + 3])
            // SOF0–SOF15, except DHT (C4), JPG (C8) and DAC (CC).
            if (0xC0...0xCF).contains(marker), ![0xC4, 0xC8, 0xCC].contains(marker) {
                let h = Int(b[i + 5]) << 8 | Int(b[i + 6]), w = Int(b[i + 7]) << 8 | Int(b[i + 8])
                return w > 0 && h > 0 ? (w, h) : nil
            }
            if marker == 0xDA || length < 2 { return nil }                // scan data before any SOF
            i += 2 + length
        }
        return nil
    }
}
