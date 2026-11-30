// md-snapshot: dev-only tool that renders a Markdown file to a PNG through
// an offscreen WKWebView configured like the app's viewer.
//
//   swift run md-snapshot <in.md> <out.png> [--dark] [--width 1000]

import AppKit
import MDReaderCore
import WebKit

struct Options {
    var input: URL
    var output: URL
    var dark = false
    var width = 1000
}

func usage() -> Never {
    FileHandle.standardError.write(Data("usage: md-snapshot <in.md> <out.png> [--dark] [--width 1000]\n".utf8))
    exit(2)
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("md-snapshot: \(message)\n".utf8))
    exit(1)
}

func parseOptions(_ arguments: [String]) -> Options {
    var positional: [String] = []
    var dark = false
    var width = 1000
    var index = 0
    while index < arguments.count {
        let argument = arguments[index]
        switch argument {
        case "--dark":
            dark = true
        case "--width":
            index += 1
            guard index < arguments.count, let value = Int(arguments[index]), (200...4000).contains(value) else { usage() }
            width = value
        case "-h", "--help":
            usage()
        default:
            if argument.hasPrefix("-") { usage() }
            positional.append(argument)
        }
        index += 1
    }
    guard positional.count == 2 else { usage() }
    let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
    return Options(
        input: URL(fileURLWithPath: positional[0], relativeTo: cwd).standardizedFileURL,
        output: URL(fileURLWithPath: positional[1], relativeTo: cwd).standardizedFileURL,
        dark: dark,
        width: width
    )
}

@MainActor
final class Snapshotter: NSObject, WKNavigationDelegate {
    let options: Options
    let window: NSWindow
    let webView: WKWebView

    init(options: Options) {
        self.options = options
        // Same preferences as the app's viewer (MarkdownWebView.makeConfiguration).
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.preferences.isElementFullscreenEnabled = false
        configuration.websiteDataStore = .nonPersistent()
        configuration.suppressesIncrementalRendering = true

        let frame = NSRect(x: 0, y: 0, width: options.width, height: 800)
        webView = WKWebView(frame: frame, configuration: configuration)
        webView.appearance = NSAppearance(named: options.dark ? .darkAqua : .aqua)
        window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = webView
        super.init()
        webView.navigationDelegate = self
    }

    func start() {
        let markdown: String
        switch DocumentText.load(options.input) {
        case .text(let text): markdown = text
        case .tooLarge(let bytes): fail(DocumentText.tooLargeMessage(bytes: bytes))
        case .unreadable(let reason): fail("cannot read \(options.input.path): \(reason)")
        }
        let html = Page.html(
            markdown: markdown,
            title: options.input.lastPathComponent,
            documentURL: options.input,
            dark: options.dark
        )
        webView.loadHTMLString(html, baseURL: options.input)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
    ) {
        // Only our own load; nothing else may navigate.
        decisionHandler(navigationAction.navigationType == .other ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { await capture() }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        fail("load failed: \(error.localizedDescription)")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        fail("load failed: \(error.localizedDescription)")
    }

    func contentHeight() async throws -> CGFloat {
        let value = try await webView.evaluateJavaScript(
            "Math.ceil(document.documentElement.scrollHeight)",
            in: nil,
            contentWorld: .defaultClient
        )
        guard let number = value as? NSNumber else { fail("could not measure the page height") }
        return CGFloat(number.doubleValue)
    }

    func capture() async {
        do {
            // Grow the view to the full content height, then re-measure once
            // the new size has been laid out.
            var height = try await contentHeight()
            for _ in 0..<3 {
                resize(to: height)
                try await Task.sleep(for: .milliseconds(250))
                let measured = try await contentHeight()
                if measured == height { break }
                height = measured
            }
            let configuration = WKSnapshotConfiguration()
            configuration.rect = CGRect(x: 0, y: 0, width: CGFloat(options.width), height: height)
            configuration.afterScreenUpdates = true
            let image = try await webView.takeSnapshot(configuration: configuration)
            try writePNG(image, to: options.output)
            print("wrote \(options.output.path) (\(options.width)x\(Int(height)) pt)")
            exit(0)
        } catch {
            fail("snapshot failed: \(error.localizedDescription)")
        }
    }

    func resize(to height: CGFloat) {
        let frame = NSRect(x: 0, y: 0, width: CGFloat(options.width), height: max(height, 1))
        window.setFrame(frame, display: false)
        webView.frame = frame
        webView.layoutSubtreeIfNeeded()
    }

    func writePNG(_ image: NSImage, to url: URL) throws {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            fail("snapshot produced no bitmap")
        }
        let bitmap = NSBitmapImageRep(cgImage: cgImage)
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            fail("PNG encoding failed")
        }
        try data.write(to: url, options: .atomic)
    }
}

let options = parseOptions(Array(CommandLine.arguments.dropFirst()))
let application = NSApplication.shared
application.setActivationPolicy(.accessory)
let snapshotter = Snapshotter(options: options)
snapshotter.start()
DispatchQueue.main.asyncAfter(deadline: .now() + 60) {
    fail("timed out waiting for the page to render")
}
application.run()
