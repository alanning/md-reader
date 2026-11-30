import Foundation
import Testing
@testable import MDReaderCore

@Suite("LocalImages")
struct LocalImagesTests {
    @Test func resolvesRelativeAbsoluteAndFileURLs() throws {
        let dir = try TempDir()
        let png = try dir.write("img/a.png", Data([1, 2, 3]))
        var images = LocalImages(documentURL: dir.url.appendingPathComponent("doc.md"))
        let expected = ImageResolution.inline(dataURI: "data:image/png;base64,AQID")
        #expect(images.resolve(URL(string: "img/a.png")!) == expected)
        #expect(images.resolve(URL(string: png.path)!) == expected)
        #expect(images.resolve(png) == expected)
    }

    @Test func mimeTypes() throws {
        let dir = try TempDir()
        var images = LocalImages(documentURL: dir.url.appendingPathComponent("doc.md"))
        for (ext, mime) in [("png", "image/png"), ("jpg", "image/jpeg"), ("JPEG", "image/jpeg"), ("gif", "image/gif"), ("webp", "image/webp"), ("svg", "image/svg+xml")] {
            try dir.write("x.\(ext)", Data([0]))
            #expect(images.resolve(URL(string: "x.\(ext)")!) == .inline(dataURI: "data:\(mime);base64,AA=="))
        }
    }

    @Test func unsupportedMissingRemote() throws {
        let dir = try TempDir()
        try dir.write("x.tiff", Data([0]))
        try dir.makeDirectory("folder.png")
        var images = LocalImages(documentURL: dir.url.appendingPathComponent("doc.md"))
        #expect(images.resolve(URL(string: "x.tiff")!) == .unsupported)
        #expect(images.resolve(URL(string: "missing.png")!) == .missing)
        #expect(images.resolve(URL(string: "folder.png")!) == .missing)
        #expect(images.resolve(URL(string: "data:image/png;base64,AA==")!) == .unsupported)
        #expect(images.resolve(URL(string: "//cdn.example.com/x.png")!) == .missing)
        let remote = URL(string: "https://example.com/a.png")!
        #expect(images.resolve(remote) == .remote(remote))
    }

    @Test func relativeImageWithoutDocumentIsMissing() {
        var images = LocalImages(documentURL: nil)
        #expect(images.resolve(URL(string: "a.png")!) == .missing)
    }

    @Test func perImageCap() throws {
        let dir = try TempDir()
        try dir.writeSparse("big.png", size: LocalImages.perImageLimit + 1)
        try dir.writeSparse("ok.png", size: 16)
        var images = LocalImages(documentURL: dir.url.appendingPathComponent("doc.md"))
        #expect(images.resolve(URL(string: "big.png")!) == .tooLarge)
        if case .inline = images.resolve(URL(string: "ok.png")!) {} else { Issue.record("small image not inlined") }
    }

    @Test func perDocumentCap() throws {
        let dir = try TempDir()
        try dir.write("a.png", Data(count: 60))
        try dir.write("b.png", Data(count: 60))
        var images = LocalImages(documentURL: dir.url.appendingPathComponent("doc.md"), perImageLimit: 100, perDocumentLimit: 100)
        if case .inline = images.resolve(URL(string: "a.png")!) {} else { Issue.record("first image not inlined") }
        #expect(images.resolve(URL(string: "b.png")!) == .tooLarge)
        #expect(images.bytesUsed == 60)
    }

    @Test func renderUsesPlaceholderWhenTooLarge() throws {
        let dir = try TempDir()
        try dir.writeSparse("big.png", size: LocalImages.perImageLimit + 1)
        let html = MarkdownHTML.render("![huge](big.png)", documentURL: dir.url.appendingPathComponent("doc.md"))
        #expect(html.contains("<span class=\"img-placeholder\">[image: huge]</span>"))
        #expect(!html.contains("<img"))
    }
}

@Suite("Page")
struct PageTests {
    @Test func documentShell() {
        let html = Page.html(markdown: "# Hi", title: "a<b>.md", documentURL: nil)
        #expect(html.hasPrefix("<!DOCTYPE html>"))
        #expect(html.contains("<meta charset=\"utf-8\">"))
        #expect(html.contains("<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; style-src 'unsafe-inline'; img-src data:\">"))
        #expect(html.contains("<title>a&lt;b&gt;.md</title>"))
        #expect(html.contains("<h1 id=\"hi\">Hi</h1>"))
        #expect(!html.contains("<script"))
    }

    @Test func colorSchemes() {
        let system = Page.html(markdown: "x", title: "t", documentURL: nil)
        #expect(system.contains("@media (prefers-color-scheme: dark)"))
        #expect(system.contains("color-scheme: light dark"))

        let dark = Page.html(markdown: "x", title: "t", documentURL: nil, dark: true)
        #expect(!dark.contains("prefers-color-scheme"))
        #expect(dark.contains("--bg: #0d1117"))
        #expect(!dark.contains("--bg: #ffffff"))

        let light = Page.html(markdown: "x", title: "t", documentURL: nil, dark: false)
        #expect(!light.contains("prefers-color-scheme"))
        #expect(light.contains("--bg: #ffffff"))
        #expect(!light.contains("--bg: #0d1117"))
    }

    @Test func cssEssentials() {
        let css = Page.css(dark: nil)
        #expect(css.contains("-apple-system"))
        #expect(css.contains("ui-monospace, \"SF Mono\""))
        #expect(css.contains("max-width: 880px"))
        #expect(css.contains("tbody tr:nth-child(2n)"))
        #expect(css.contains("overflow-x: auto"))
    }
}

@Suite("DocumentText")
struct DocumentTextTests {
    @Test func utf8AndBOM() {
        #expect(DocumentText.decode(Data("caf\u{00E9}".utf8)) == "caf\u{00E9}")
        #expect(DocumentText.decode(Data([0xEF, 0xBB, 0xBF]) + Data("# T".utf8)) == "# T")
    }

    @Test func invalidUTF8FallsBackToLossy() {
        let text = DocumentText.decode(Data([0x61, 0xFF, 0x62]))
        #expect(text == "a\u{FFFD}b")
    }

    @Test func sizeLimit() throws {
        let dir = try TempDir()
        let big = try dir.writeSparse("big.md", size: DocumentText.maxBytes + 1)
        #expect(DocumentText.load(big) == .tooLarge(bytes: DocumentText.maxBytes + 1))
        let ok = try dir.write("ok.md", Data("# ok".utf8))
        #expect(DocumentText.load(ok) == .text("# ok"))
        if case .unreadable = DocumentText.load(dir.url.appendingPathComponent("gone.md")) {} else {
            Issue.record("missing file should be unreadable")
        }
        #expect(DocumentText.load(URL(string: "https://example.com/a.md")!) == .unreadable("not a local file"))
    }
}

@Suite("Zoom")
struct ZoomTests {
    @Test func stepsAndClamps() {
        #expect(Zoom.zoomIn(1.0) == 1.1)
        #expect(Zoom.zoomOut(1.0) == 0.9)
        #expect(Zoom.zoomIn(2.95) == 3.0)
        #expect(Zoom.zoomIn(3.0) == 3.0)
        #expect(Zoom.zoomOut(0.5) == 0.5)
        var value = 1.0
        for _ in 0..<7 { value = Zoom.zoomIn(value) }
        #expect(value == 1.7)
        #expect(Zoom.normalized(0) == 1.0)
        #expect(Zoom.normalized(.nan) == 1.0)
        #expect(Zoom.normalized(9) == 3.0)
    }
}
