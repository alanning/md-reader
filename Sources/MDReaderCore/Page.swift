import Foundation

/// Builds the complete HTML document shown in the viewer.
public enum Page {
    /// Content Security Policy: no scripts, no remote loads, images only
    /// from inlined `data:` URIs.
    public static let contentSecurityPolicy = "default-src 'none'; style-src 'unsafe-inline'; img-src data:"

    /// - Parameter dark: `true`/`false` forces a color scheme (md-snapshot);
    ///   `nil` follows the system via `prefers-color-scheme`.
    public static func html(markdown: String, title: String, documentURL: URL?, dark: Bool? = nil) -> String {
        let body = MarkdownHTML.render(markdown, documentURL: documentURL)
        return document(body: body, title: title, dark: dark)
    }

    /// A page showing a short message instead of a document (e.g. too large).
    public static func message(_ text: String, title: String, dark: Bool? = nil) -> String {
        document(body: "<p class=\"notice\">" + MarkdownHTML.escape(text) + "</p>\n", title: title, dark: dark)
    }

    static func document(body: String, title: String, dark: Bool?) -> String {
        let scheme: String
        switch dark {
        case .some(true): scheme = "dark"
        case .some(false): scheme = "light"
        case .none: scheme = "light dark"
        }
        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="\(contentSecurityPolicy)">
        <meta name="color-scheme" content="\(scheme)">
        <title>\(MarkdownHTML.escape(title))</title>
        <style>
        \(css(dark: dark))
        </style>
        </head>
        <body>
        <main class="markdown-body">
        \(body)</main>
        </body>
        </html>

        """
    }

    static let lightPalette = """
        --fg: #1f2328;
        --muted: #59636e;
        --bg: #ffffff;
        --border: #d1d9e0;
        --border-muted: #d1d9e0b3;
        --code-bg: #f6f8fa;
        --inline-code-bg: #818b981f;
        --zebra: #f6f8fa;
        --link: #0969da;
        --quote-border: #d1d9e0;
        --placeholder-bg: #fff8c5;
        --placeholder-fg: #6b5900;
        --task-done: #1a7f37;
      """

    static let darkPalette = """
        --fg: #e6edf3;
        --muted: #9198a1;
        --bg: #0d1117;
        --border: #3d444d;
        --border-muted: #3d444db3;
        --code-bg: #151b23;
        --inline-code-bg: #656c7633;
        --zebra: #151b23;
        --link: #4493f8;
        --quote-border: #3d444d;
        --placeholder-bg: #3b2e0080;
        --placeholder-fg: #e3b341;
        --task-done: #3fb950;
      """

    static func css(dark: Bool?) -> String {
        let palette: String
        switch dark {
        case .some(true):
            palette = ":root {\n  color-scheme: dark;\n\(darkPalette)\n}"
        case .some(false):
            palette = ":root {\n  color-scheme: light;\n\(lightPalette)\n}"
        case .none:
            palette = """
            :root {
              color-scheme: light dark;
            \(lightPalette)
            }
            @media (prefers-color-scheme: dark) {
              :root {
            \(darkPalette)
              }
            }
            """
        }
        return palette + "\n" + baseCSS
    }

    static let baseCSS = """
    html { background: var(--bg); }
    body {
      margin: 0;
      background: var(--bg);
      color: var(--fg);
      font-family: -apple-system, BlinkMacSystemFont, "Helvetica Neue", Helvetica, Arial, sans-serif;
      font-size: 16px;
      line-height: 1.6;
      -webkit-text-size-adjust: 100%;
      overflow-wrap: break-word;
    }
    .markdown-body {
      box-sizing: border-box;
      max-width: 880px;
      margin: 0 auto;
      padding: 32px 40px 64px;
    }
    .markdown-body > :first-child { margin-top: 0 !important; }
    .markdown-body > :last-child { margin-bottom: 0 !important; }
    p, blockquote, ul, ol, pre, .table-wrap, hr, .raw-html { margin: 0 0 16px; }
    h1, h2, h3, h4, h5, h6 {
      margin: 24px 0 16px;
      font-weight: 600;
      line-height: 1.25;
    }
    h1 { font-size: 2em; padding-bottom: .3em; border-bottom: 1px solid var(--border-muted); }
    h2 { font-size: 1.5em; padding-bottom: .3em; border-bottom: 1px solid var(--border-muted); }
    h3 { font-size: 1.25em; }
    h4 { font-size: 1em; }
    h5 { font-size: .875em; }
    h6 { font-size: .85em; color: var(--muted); }
    a { color: var(--link); text-decoration: none; }
    a:hover { text-decoration: underline; }
    strong { font-weight: 600; }
    del { color: var(--muted); }
    code, pre, .raw-html {
      font-family: ui-monospace, "SF Mono", SFMono-Regular, Menlo, Consolas, monospace;
    }
    code {
      font-size: 85%;
      padding: .2em .4em;
      margin: 0;
      border-radius: 6px;
      background: var(--inline-code-bg);
      white-space: break-spaces;
    }
    pre {
      font-size: 85%;
      line-height: 1.45;
      padding: 16px;
      overflow-x: auto;
      background: var(--code-bg);
      border-radius: 6px;
    }
    pre code {
      font-size: 100%;
      padding: 0;
      background: transparent;
      border-radius: 0;
      white-space: pre;
      word-break: normal;
      overflow-wrap: normal;
    }
    blockquote {
      padding: 0 1em;
      color: var(--muted);
      border-left: .25em solid var(--quote-border);
    }
    blockquote > :first-child { margin-top: 0; }
    blockquote > :last-child { margin-bottom: 0; }
    ul, ol { padding-left: 2em; }
    ul ul, ul ol, ol ol, ol ul { margin-top: 0; margin-bottom: 0; }
    li > p { margin: 0; }
    li > p + p, li > p + pre, li > pre, li > blockquote, li > .table-wrap { margin-top: 8px; }
    li + li { margin-top: .25em; }
    li.task-item { list-style-type: none; }
    li.task-item .task {
      display: inline-block;
      width: 1.4em;
      margin-left: -1.4em;
      color: var(--muted);
    }
    hr {
      height: .25em;
      padding: 0;
      margin: 24px 0;
      border: 0;
      background: var(--border);
    }
    .table-wrap { overflow-x: auto; }
    table { border-collapse: collapse; border-spacing: 0; }
    th, td { padding: 6px 13px; border: 1px solid var(--border); vertical-align: top; }
    th { font-weight: 600; }
    th.long, td.long { min-width: 11em; }
    th.longer, td.longer { min-width: 18em; }
    tbody tr:nth-child(2n) { background: var(--zebra); }
    td code, th code { white-space: nowrap; }
    img { max-width: 100%; box-sizing: content-box; background: transparent; }
    .img-placeholder {
      font-size: 85%;
      padding: .1em .4em;
      border-radius: 4px;
      background: var(--placeholder-bg);
      color: var(--placeholder-fg);
    }
    a.img-placeholder { text-decoration: underline; }
    .raw-html {
      font-size: 85%;
      white-space: pre-wrap;
      color: var(--muted);
    }
    .notice { color: var(--muted); font-size: 1.1em; margin-top: 2em; text-align: center; }
    """
}
