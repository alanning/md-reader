import Foundation

/// Decides what happens when the user activates a link in a document.
/// Pure: the only side effect is checking whether a Markdown file exists.
public enum LinkPolicy {
    public enum Decision: Equatable, Sendable {
        /// Same document: let the web view scroll to the fragment.
        case allowInPage
        /// http, https, mailto: hand to the default handler.
        case openExternally(URL)
        /// An existing local Markdown file: open it in this app.
        case openInApp(URL)
        /// Everything else. Never handed to NSWorkspace.
        case block
    }

    public static let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkd", "mkdn"]

    public static func decide(url: URL, documentURL: URL) -> Decision {
        let url = url.scheme == nil ? URL(string: url.relativeString, relativeTo: documentURL)?.absoluteURL ?? url : url
        let scheme = url.scheme?.lowercased()

        if isSameDocument(url, documentURL) {
            return .allowInPage
        }
        switch scheme {
        case "http", "https", "mailto":
            return .openExternally(url)
        case "file":
            guard LocalImages.isLocalHost(url.host) else { return .block }
            let file = withoutFragment(url).standardizedFileURL
            guard markdownExtensions.contains(file.pathExtension.lowercased()) else { return .block }
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: file.path, isDirectory: &isDirectory),
                  !isDirectory.boolValue
            else { return .block }
            return .openInApp(file)
        default:
            return .block
        }
    }

    static func isSameDocument(_ url: URL, _ documentURL: URL) -> Bool {
        let a = withoutFragment(url)
        let b = withoutFragment(documentURL)
        if a.isFileURL && b.isFileURL {
            guard LocalImages.isLocalHost(a.host) else { return false }
            let pathA = a.standardizedFileURL.path
            let pathB = b.standardizedFileURL.path
            if pathA == pathB { return true }
            return a.standardizedFileURL.resolvingSymlinksInPath().path
                == b.standardizedFileURL.resolvingSymlinksInPath().path
        }
        return a.absoluteString == b.absoluteString
    }

    static func withoutFragment(_ url: URL) -> URL {
        guard url.fragment != nil,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: true)
        else { return url }
        components.fragment = nil
        return components.url ?? url
    }
}
