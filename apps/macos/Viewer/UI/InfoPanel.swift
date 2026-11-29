import SwiftUI
import ViewerCore

/// View › Show Info (US-11): what the photo is and how it is shown. Follows the window's
/// photo, so it updates when browsing.
struct InfoPanel: View {
    let model: ViewerModel

    var body: some View {
        Group {
            if let photo = model.viewer.photo, let shownAs = model.viewer.shownAs {
                Form {
                    ForEach(InfoText.rows(for: photo.info, shownAs: shownAs), id: \.id) { row in
                        LabeledContent(row.label) {
                            Text(row.value)
                                .textSelection(.enabled)
                                .accessibilityIdentifier("info.\(row.id)")
                        }
                    }
                }
                .formStyle(.grouped)
            } else {
                Text("No photo open")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .inspectorColumnWidth(min: 220, ideal: 280, max: 400)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("infoPanel")
    }
}

/// The panel's wording, kept apart from the view so tests can check it.
enum InfoText {
    struct Row: Equatable {
        let id: String
        let label: String
        let value: String
    }

    /// Rows for the facts the file has: capture date and camera model only when present.
    static func rows(for info: PhotoInfo, shownAs: ShownAs) -> [Row] {
        var rows = [
            Row(id: "fileName", label: "Name", value: info.fileName),
            Row(id: "pixelSize", label: "Dimensions", value: "\(info.pixelWidth) × \(info.pixelHeight) pixels"),
        ]
        if let bytes = info.byteSize {
            rows.append(Row(id: "fileSize", label: "File size", value: fileSize(bytes)))
        }
        if let date = info.captureDate, let text = captureDate(date) {
            rows.append(Row(id: "captureDate", label: "Captured", value: text))
        }
        if let model = info.cameraModel {
            rows.append(Row(id: "cameraModel", label: "Camera", value: model))
        }
        rows.append(Row(id: "shownAs", label: "Shown as", value: label(shownAs)))
        return rows
    }

    /// detection.md §6.
    static func label(_ shownAs: ShownAs) -> String {
        switch shownAs {
        case .panorama: "Panorama"
        case .partialPanorama: "Partial panorama"
        case .flat: "Flat photo"
        case .panoramaByChoice: "Panorama (shown as panorama by choice)"
        }
    }

    static func fileSize(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    /// The camera's wall-clock time as recorded. Without a time zone in the file none is
    /// assumed: the time is shown as written, not converted to this Mac's zone.
    static func captureDate(_ components: DateComponents, locale: Locale = .current) -> String? {
        let zone = components.timeZone ?? TimeZone(secondsFromGMT: 0)!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        guard let date = calendar.date(from: components) else { return nil }
        var style = Date.FormatStyle(date: .abbreviated, time: .standard, locale: locale, timeZone: zone)
        style.calendar = calendar
        let text = date.formatted(style)
        guard let recorded = components.timeZone else { return text }
        return "\(text) (\(recorded.offsetText))"
    }
}

private extension TimeZone {
    /// "UTC+07:00", from the offset alone, since EXIF records no zone name.
    var offsetText: String {
        let seconds = secondsFromGMT()
        let sign = seconds < 0 ? "−" : "+"
        let minutes = abs(seconds) / 60
        return String(format: "UTC%@%02d:%02d", sign, minutes / 60, minutes % 60)
    }
}
