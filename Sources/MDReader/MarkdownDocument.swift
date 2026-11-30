import MDReaderCore
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let markdownText = UTType(importedAs: "net.daringfireball.markdown")
}

/// A read-only Markdown document. Writing is never offered: the app only
/// uses `DocumentGroup(viewing:)`.
struct MarkdownDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.markdownText]
    static let writableContentTypes: [UTType] = []

    let content: DocumentText.Content

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        content = DocumentText.content(of: data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        throw CocoaError(.fileWriteNoPermission)
    }
}
