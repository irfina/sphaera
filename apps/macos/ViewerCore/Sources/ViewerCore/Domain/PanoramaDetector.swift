import Foundation

/// detection.md §2–§3: decides from metadata alone whether a photo is a panorama, and how.
public enum PanoramaDetector {
    public enum Result: Equatable, Hashable, Sendable {
        case panorama(Panorama)
        case flat(FlatPhoto)
    }

    public static func detect(_ photo: Photo) -> Result {
        let info = photo.info
        if let type = info.gpano?.projectionType {
            let trimmed = type.trimmingCharacters(in: .whitespacesAndNewlines)
            // Rule 1: marked equirectangular. Rule 2: marked as anything else.
            guard trimmed.caseInsensitiveCompare("equirectangular") == .orderedSame else {
                return .flat(FlatPhoto(photo: photo))
            }
            return .panorama(Panorama(photo: photo, projection: projection(info.gpano!)))
        }
        // Rule 3: 2:1 ± 1%, in integers so both cores agree at the boundary.
        let w = info.pixelWidth, h = info.pixelHeight
        if 100 * abs(w - 2 * h) <= 2 * h {
            return .panorama(Panorama(photo: photo, projection: .full))
        }
        return .flat(FlatPhoto(photo: photo))
    }

    static func projection(_ gpano: GPano) -> Projection {
        guard let crop = CropArea(gpano: gpano), !crop.isWholeSphere else { return .full }
        return .partial(crop)
    }
}
