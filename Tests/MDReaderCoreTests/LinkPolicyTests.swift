import Foundation
import Testing
@testable import MDReaderCore

@Suite("LinkPolicy")
struct LinkPolicyTests {
    let dir: TempDir
    let document: URL

    init() throws {
        dir = try TempDir()
        document = try dir.write("doc.md")
    }

    private func decide(_ url: URL) -> LinkPolicy.Decision {
        LinkPolicy.decide(url: url, documentURL: document)
    }

    private func decide(_ string: String) -> LinkPolicy.Decision {
        decide(URL(string: string)!)
    }

    // allowInPage

    @Test func sameDocumentWithFragment() {
        #expect(decide(URL(string: document.absoluteString + "#section")!) == .allowInPage)
    }

    @Test func sameDocumentWithoutFragment() {
        #expect(decide(document) == .allowInPage)
    }

    @Test func bareFragmentResolvesToSameDocument() {
        #expect(decide("#section") == .allowInPage)
    }

    @Test func sameDocumentThroughDotSegments() {
        let url = dir.url.appendingPathComponent("sub/../doc.md")
        #expect(decide(url) == .allowInPage)
    }

    // openExternally

    @Test func httpHttpsMailtoOpenExternally() {
        for link in ["http://example.com", "https://example.com/a#b", "HTTPS://EXAMPLE.COM", "mailto:someone@example.com"] {
            let url = URL(string: link)!
            #expect(decide(url) == .openExternally(url), "link \(link)")
        }
    }

    // openInApp

    @Test func existingMarkdownFileOpensInApp() throws {
        for name in ["other.md", "b.markdown", "c.mdown", "d.mkd", "e.mkdn", "UPPER.MD"] {
            let file = try dir.write(name)
            #expect(decide(file) == .openInApp(file.standardizedFileURL), "file \(name)")
        }
    }

    @Test func markdownFileWithFragmentOpensWithoutFragment() throws {
        let file = try dir.write("other.md")
        let url = URL(string: file.absoluteString + "#part")!
        #expect(decide(url) == .openInApp(file.standardizedFileURL))
    }

    @Test func relativeMarkdownLinkResolvesAgainstDocument() throws {
        let file = try dir.write("notes/next.md")
        #expect(decide("notes/next.md") == .openInApp(file.standardizedFileURL))
    }

    // block

    @Test func missingMarkdownFileIsBlocked() {
        #expect(decide(dir.url.appendingPathComponent("missing.md")) == .block)
    }

    @Test func otherLocalFilesAreBlocked() throws {
        for name in ["notes.txt", "run.command", "script.sh", "page.html", "image.png", "noext"] {
            let file = try dir.write(name)
            #expect(decide(file) == .block, "file \(name)")
        }
    }

    @Test func foldersAreBlocked() throws {
        #expect(decide(try dir.makeDirectory("folder")) == .block)
        // A folder whose name looks like Markdown is still a folder.
        #expect(decide(try dir.makeDirectory("trap.md")) == .block)
    }

    @Test func appBundlesAreBlocked() throws {
        let app = try dir.makeDirectory("Evil.app")
        try dir.write("Evil.app/Contents/MacOS/Evil", Data("#!/bin/sh\n".utf8))
        #expect(decide(app) == .block)
    }

    @Test func customAndDangerousSchemesAreBlocked() {
        for link in ["javascript:alert(1)", "data:text/html,hi", "myapp://do-something", "ftp://example.com/x.md", "x-apple-helpviewer://x", "ssh://host", "vnc://host", "smb://host/share"] {
            #expect(decide(link) == .block, "link \(link)")
        }
    }

    @Test func fileURLOnRemoteHostIsBlocked() throws {
        let file = try dir.write("other.md")
        var components = URLComponents(url: file, resolvingAgainstBaseURL: false)!
        components.host = "evil.example.com"
        #expect(decide(components.url!) == .block)
    }
}
