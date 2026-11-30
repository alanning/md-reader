import Foundation

/// Reading a Markdown file into a String, with the app's size limit.
public enum DocumentText {
    /// Files larger than this are refused with a message in the window.
    public static let maxBytes = 20 * 1024 * 1024

    public enum Content: Equatable, Sendable {
        case text(String)
        case tooLarge(bytes: Int)
        case unreadable(String)
    }

    /// UTF-8, falling back to lossy decoding (invalid bytes become U+FFFD).
    /// A leading byte-order mark is dropped.
    public static func decode(_ data: Data) -> String {
        var text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        if text.unicodeScalars.first == "\u{FEFF}" {
            text.unicodeScalars.removeFirst()
        }
        return text
    }

    public static func content(of data: Data) -> Content {
        data.count > maxBytes ? .tooLarge(bytes: data.count) : .text(decode(data))
    }

    /// Reads the file at `url`, checking the size before reading.
    public static func load(_ url: URL) -> Content {
        // Data(contentsOf:) would happily fetch an http URL; only ever read files.
        guard url.isFileURL else { return .unreadable("not a local file") }
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            if let size = (attributes[.size] as? NSNumber)?.intValue, size > maxBytes {
                return .tooLarge(bytes: size)
            }
            return content(of: try Data(contentsOf: url))
        } catch {
            return .unreadable(error.localizedDescription)
        }
    }

    public static func tooLargeMessage(bytes: Int) -> String {
        let megabytes = Double(bytes) / 1_048_576
        return String(format: "This file is too large to display (%.1f MB; the limit is 20 MB).", megabytes)
    }
}

/// Zoom steps for the viewer: 10% increments between 50% and 300%.
public enum Zoom {
    public static let defaultsKey = "pageZoom"
    public static let minimum = 0.5
    public static let maximum = 3.0
    public static let step = 0.1

    public static func zoomIn(_ value: Double) -> Double { clamp(percent(value) + 10) }
    public static func zoomOut(_ value: Double) -> Double { clamp(percent(value) - 10) }
    public static func normalized(_ value: Double) -> Double {
        value.isFinite && value > 0 ? clamp(percent(value)) : 1.0
    }

    static func percent(_ value: Double) -> Int { Int((value * 100).rounded()) }
    static func clamp(_ percent: Int) -> Double { Double(min(300, max(50, percent))) / 100 }
}
