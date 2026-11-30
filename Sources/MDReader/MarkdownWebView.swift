import AppKit
import MDReaderCore
import SwiftUI
import WebKit

/// The rendered page. Page JavaScript is disabled; the only scripts that
/// ever run are the app's own scroll save/restore calls, evaluated in the
/// `.defaultClient` content world.
struct MarkdownWebView: NSViewRepresentable {
    let html: String
    let baseURL: URL?
    let zoom: Double
    let findRequest: FindRequest

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> ReaderWebView {
        let webView = ReaderWebView(frame: .zero, configuration: Self.makeConfiguration())
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = false
        webView.allowsLinkPreview = false
        webView.pageZoom = zoom
        return webView
    }

    func updateNSView(_ webView: ReaderWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.documentURL = baseURL
        if webView.pageZoom != zoom {
            webView.pageZoom = zoom
        }
        coordinator.show(html: html, baseURL: baseURL, in: webView)
        coordinator.find(findRequest, in: webView)
    }

    static func makeConfiguration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.preferences.isElementFullscreenEnabled = false
        configuration.websiteDataStore = .nonPersistent()
        configuration.suppressesIncrementalRendering = true
        return configuration
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var documentURL: URL?
        private var currentHTML: String?
        private var pendingScrollY: Double?
        /// Set while one of our own `loadHTMLString` calls is in flight; the
        /// only navigation of type `.other` that is ever allowed.
        private var expectingLoad = false
        private var lastFindSerial = 0

        func show(html: String, baseURL: URL?, in webView: WKWebView) {
            guard !html.isEmpty, html != currentHTML else { return }
            let isReload = currentHTML != nil
            currentHTML = html
            guard isReload else {
                load(html, baseURL: baseURL, in: webView)
                return
            }
            webView.evaluateJavaScript("window.scrollY", in: nil, in: .defaultClient) { [weak self, weak webView] result in
                guard let self, let webView, self.currentHTML == html else { return }
                if case .success(let value) = result, let y = (value as? NSNumber)?.doubleValue {
                    self.pendingScrollY = y
                }
                self.load(html, baseURL: baseURL, in: webView)
            }
        }

        private func load(_ html: String, baseURL: URL?, in webView: WKWebView) {
            expectingLoad = true
            webView.loadHTMLString(html, baseURL: baseURL)
        }

        func find(_ request: FindRequest, in webView: WKWebView) {
            guard request.serial != lastFindSerial, !request.query.isEmpty else { return }
            lastFindSerial = request.serial
            let configuration = WKFindConfiguration()
            configuration.backwards = request.backwards
            configuration.caseSensitive = false
            configuration.wraps = true
            webView.find(request.query, configuration: configuration) { result in
                if !result.matchFound { NSSound.beep() }
            }
        }

        // MARK: WKNavigationDelegate

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            switch navigationAction.navigationType {
            case .other where expectingLoad && navigationAction.targetFrame?.isMainFrame == true:
                expectingLoad = false
                decisionHandler(.allow)
            case .linkActivated:
                guard let url = navigationAction.request.url, let documentURL else {
                    decisionHandler(.cancel)
                    NSSound.beep()
                    return
                }
                handleLink(url, documentURL: documentURL, in: webView, decisionHandler: decisionHandler)
            default:
                // Form submissions, reloads, back/forward, drops and any other
                // navigation we did not start ourselves.
                decisionHandler(.cancel)
            }
        }

        private func handleLink(
            _ url: URL,
            documentURL: URL,
            in webView: WKWebView,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            switch LinkPolicy.decide(url: url, documentURL: documentURL) {
            case .allowInPage:
                if let fragment = url.fragment, !fragment.isEmpty {
                    decisionHandler(.allow)
                } else {
                    // A link to this file without a fragment would load the
                    // raw Markdown; scroll to the top instead.
                    decisionHandler(.cancel)
                    webView.evaluateJavaScript("window.scrollTo(0, 0)", in: nil, in: .defaultClient)
                }
            case .openExternally(let target):
                decisionHandler(.cancel)
                NSWorkspace.shared.open(target)
            case .openInApp(let target):
                decisionHandler(.cancel)
                NSDocumentController.shared.openDocument(withContentsOf: target, display: true) { _, _, error in
                    if error != nil { NSSound.beep() }
                }
            case .block:
                decisionHandler(.cancel)
                NSSound.beep()
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            expectingLoad = false
            guard let y = pendingScrollY else { return }
            pendingScrollY = nil
            webView.evaluateJavaScript("window.scrollTo(0, \(y))", in: nil, in: .defaultClient)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            expectingLoad = false
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            expectingLoad = false
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            // Re-render from scratch if the content process dies.
            if let html = currentHTML {
                currentHTML = nil
                show(html: html, baseURL: documentURL, in: webView)
            }
        }
    }
}

/// WKWebView with context-menu items that would navigate, open windows or
/// download removed. Copy, Look Up and similar items stay.
final class ReaderWebView: WKWebView {
    private static let blockedMenuItemMarkers = [
        "OpenLink", "NewWindow", "Download", "Reload", "GoBack", "GoForward",
        "OpenImage", "OpenMedia", "OpenFrame", "SearchWeb", "ShareMenu",
    ]

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        for item in menu.items.reversed() {
            let identifier = item.identifier?.rawValue ?? ""
            if Self.blockedMenuItemMarkers.contains(where: { identifier.contains($0) }) {
                menu.removeItem(item)
            }
        }
        // Drop separators left dangling at the ends or doubled up.
        while let first = menu.items.first, first.isSeparatorItem { menu.removeItem(first) }
        while let last = menu.items.last, last.isSeparatorItem { menu.removeItem(last) }
        var previousWasSeparator = false
        for item in menu.items.reversed() {
            if item.isSeparatorItem && previousWasSeparator { menu.removeItem(item) }
            previousWasSeparator = item.isSeparatorItem
        }
        super.willOpenMenu(menu, with: event)
    }
}
