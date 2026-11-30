import Foundation

/// How an image reference in a document is rendered.
public enum ImageResolution: Equatable, Sendable {
    /// A local image that was found and is inlined as a `data:` URI.
    case inline(dataURI: String)
    /// An http(s) image. Never fetched; rendered as a link placeholder.
    case remote(URL)
    /// A local path that does not exist, is a folder, or cannot be read.
    case missing
    /// Over the per-image or per-document byte cap.
    case tooLarge
    /// An extension or scheme we do not inline (data:, javascript:, .tiff, ...).
    case unsupported
}

/// Resolves image references against the document's directory and inlines
/// local images as base64 `data:` URIs. Nothing is ever fetched remotely.
///
/// One instance is used per rendered document so the per-document budget
/// accumulates across images.
public struct LocalImages {
    public static let perImageLimit = 10 * 1024 * 1024
    public static let perDocumentLimit = 50 * 1024 * 1024

    static let mimeTypes: [String: String] = [
        "png": "image/png",
        "jpg": "image/jpeg",
        "jpeg": "image/jpeg",
        "gif": "image/gif",
        "webp": "image/webp",
        "svg": "image/svg+xml",
    ]

    public let documentURL: URL?
    public private(set) var bytesUsed = 0
    let perImageLimit: Int
    let perDocumentLimit: Int

    public init(
        documentURL: URL?,
        perImageLimit: Int = LocalImages.perImageLimit,
        perDocumentLimit: Int = LocalImages.perDocumentLimit
    ) {
        self.documentURL = documentURL
        self.perImageLimit = perImageLimit
        self.perDocumentLimit = perDocumentLimit
    }

    /// The local file an image reference points at, or nil when it is not a
    /// local reference (remote, other scheme, or relative with no document).
    public func fileURL(for reference: URL) -> URL? {
        switch reference.scheme?.lowercased() {
        case "file":
            guard Self.isLocalHost(reference.host) else { return nil }
            return reference.standardizedFileURL
        case nil:
            // A network-path reference ("//host/x.png") is not a local path.
            if let host = reference.host, !host.isEmpty { return nil }
            let path = reference.path
            guard !path.isEmpty else { return nil }
            if path.hasPrefix("/") {
                return URL(fileURLWithPath: path).standardizedFileURL
            }
            guard let documentURL else { return nil }
            return documentURL.deletingLastPathComponent()
                .appendingPathComponent(path).standardizedFileURL
        default:
            return nil
        }
    }

    public mutating func resolve(_ reference: URL) -> ImageResolution {
        let scheme = reference.scheme?.lowercased()
        if scheme == "http" || scheme == "https" {
            return .remote(reference)
        }
        guard let file = fileURL(for: reference) else {
            return scheme == nil || scheme == "file" ? .missing : .unsupported
        }
        guard let mime = Self.mimeTypes[file.pathExtension.lowercased()] else {
            return .unsupported
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: file.path, isDirectory: &isDirectory),
              !isDirectory.boolValue
        else { return .missing }
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
              let size = (attributes[.size] as? NSNumber)?.intValue
        else { return .missing }
        if size > perImageLimit || bytesUsed + size > perDocumentLimit {
            return .tooLarge
        }
        guard let data = try? Data(contentsOf: file) else { return .missing }
        // The file may have grown between stat and read.
        if data.count > perImageLimit || bytesUsed + data.count > perDocumentLimit {
            return .tooLarge
        }
        bytesUsed += data.count
        return .inline(dataURI: "data:\(mime);base64,\(data.base64EncodedString())")
    }

    static func isLocalHost(_ host: String?) -> Bool {
        guard let host, !host.isEmpty else { return true }
        return host.lowercased() == "localhost"
    }
}
