# MDReader -- spec

A minimal, read-only Markdown viewer for macOS (Apple Silicon, macOS 26),
for reading the .md files Claude writes. Built from scratch in Swift with
Apple frameworks only. Not a fork of rmdv.

## Goals and non-goals

Goals: render CommonMark + GFM (headings, paragraphs, emphasis, strong,
strikethrough, inline code, fenced code blocks, ordered/unordered/nested
lists, task lists, tables with alignment, block quotes, thematic breaks,
links, local images); light/dark following the system; live reload when the
file changes on disk; safe link handling; zoom.

Non-goals: editing, PDF, math, Mermaid rendering (Mermaid/math fences show as
plain code blocks), syntax highlighting, export, plugins, auto-update,
telemetry, any network access.

## Hard constraints

- Zero third-party dependencies. `Package.swift` has an empty `dependencies`
  list. Frameworks: Foundation, SwiftUI, AppKit, WebKit, UniformTypeIdentifiers.
- Nothing is downloaded at build time or run time.
- Markdown parsing uses Foundation:
  `AttributedString(markdown:options: .init(interpretedSyntax: .full))`.
  A probe of its output is at
  `/private/tmp/claude-501/-Users-alanning-src/0996260c-de10-4517-ba33-a741095db166/scratchpad/probe/probe.swift`
  (compile with `swiftc` and run to see run-by-run intents).
- The web view never runs page JavaScript and never loads anything remote.
- Source files are ASCII; write non-ASCII glyphs as Swift escapes (`"\u{2610}"`).

## Layout

Project root: `/Users/alanning/src/md-reader`

```
Package.swift                 swift-tools-version 6.x, platforms .macOS(.v14)
Sources/MDReaderCore/         pure library, no AppKit/WebKit
  MarkdownHTML.swift          AttributedString runs -> HTML body
  Page.swift                  full HTML document: CSP meta, CSS, body
  LinkPolicy.swift            pure link decision function
  LocalImages.swift           resolve + inline local images as data: URIs
Sources/MDReader/             the SwiftUI app (executable target)
Sources/md-snapshot/          dev-only CLI: render a .md to PNG via WKWebView
Tests/MDReaderCoreTests/      unit tests (Swift Testing or XCTest)
Fixtures/claude-sample.md     exercises every supported construct
Resources/Info.plist          app bundle plist (copied by the build script)
scripts/build-app.sh          builds + assembles + ad-hoc signs the .app
README.md                     build, install, set-as-default steps
```

If Swift 6 strict concurrency makes the WebKit delegate code painful, setting
`swiftLanguageModes: [.v5]` on the app target is acceptable; say so in the
report.

## MDReaderCore

### MarkdownHTML.render(_ markdown: String) -> String

Converts the parsed AttributedString to an HTML fragment.

- `PresentationIntent.components` is innermost-first; reverse it to get the
  outermost-first block path for each run. Keep a stack of open blocks keyed
  by component `identity`; for each run, close blocks not shared with the new
  path and open the new ones. Sibling blocks of the same kind differ by
  identity.
- Block mapping: header(level) -> `<hN id="slug">`; paragraph -> `<p>`
  (omit the `<p>` wrapper inside tight list items is optional);
  unorderedList -> `<ul>`; orderedList -> `<ol start="N">` where N is the
  first listItem's ordinal (omit when 1); listItem -> `<li>`; blockQuote ->
  `<blockquote>`; codeBlock(languageHint) ->
  `<pre><code class="language-X">` with the text escaped, newlines kept,
  one trailing newline trimmed; thematicBreak -> `<hr>` (drop its text run);
  table(columns) -> `<table>` with `<thead>` for tableHeaderRow and `<tbody>`
  for tableRow; tableCell(columnIndex) -> `<th>`/`<td>` with
  `style="text-align:left|center|right"` from the column alignment.
- Inline: `InlinePresentationIntent` emphasized -> `<em>`, stronglyEmphasized
  -> `<strong>`, code -> `<code>`, strikethrough -> `<del>`, softBreak ->
  newline (renders as a space), lineBreak -> `<br>`, inlineHTML/blockHTML ->
  emitted as escaped text (never as markup).
- Every text run is HTML-escaped (`& < > " '`). No path lets document text
  become markup.
- Links: emit `<a href>` only for http, https, mailto, a bare `#fragment`, or a
  relative / `file:` path. Any other scheme (javascript:, data:, custom app
  schemes) renders as the link text with no anchor.
- Task lists: a list item whose first text begins `[ ] `, `[x] ` or `[X] `
  renders a checkbox glyph (U+2610 / U+2611) in a `<span class="task">` and
  drops the bracket text; add `class="task-item"` to the `<li>`.
- Heading slugs: GitHub style (lowercase, spaces to `-`, drop punctuation
  except `-` and `_`), de-duplicated with `-1`, `-2`...
- Images (`run.imageURL`): resolved by LocalImages (below). Local and found ->
  `<img src="data:..." alt="...">`. Remote, missing, too large or unsupported
  -> a plain text placeholder `[image: alt]` (remote ones as a normal link
  to the URL, so the user can choose to open it in the browser).

### LocalImages

Resolve relative paths against the document's directory (and `file:` URLs).
Inline as base64 `data:` URIs for png, jpg/jpeg, gif, webp, svg. Cap 10 MB per
image and 50 MB per document; over the cap -> placeholder.

### Page.html(markdown:, title:, documentURL:, dark: Bool? = nil) -> String

Full document: `<meta charset="utf-8">`, CSP meta
`default-src 'none'; style-src 'unsafe-inline'; img-src data:`, embedded CSS,
the rendered body. CSS: GitHub-like, `-apple-system` body font,
`ui-monospace, SF Mono` code font, max-width ~880px centered with padding,
bordered tables with zebra rows, code blocks with background and horizontal
scroll, `prefers-color-scheme: dark` palette. `dark` forces a scheme (used by
md-snapshot); nil follows the system.

### LinkPolicy.decide(url: URL, documentURL: URL) -> Decision

`enum Decision { case allowInPage, openExternally(URL), openInApp(URL), block }`

- Same document (url minus fragment == documentURL) -> allowInPage.
- http, https, mailto -> openExternally.
- `file:` URL with a Markdown extension (md, markdown, mdown, mkd, mkdn)
  that exists -> openInApp.
- Everything else -> block. This includes other local files, folders, `.app`
  bundles, `.command`/scripts and custom schemes. Never hand those to
  NSWorkspace.

## The app (Sources/MDReader)

- SwiftUI `DocumentGroup(viewing:)` with a read-only `FileDocument`
  (readableContentTypes: `UTType(importedAs: "net.daringfireball.markdown")`).
  Fall back to an AppKit NSDocument app only if DocumentGroup blocks a
  requirement; report that as a deviation.
- The viewer is a `WKWebView` in an `NSViewRepresentable`:
  - `defaultWebpagePreferences.allowsContentJavaScript = false`.
  - Content via `loadHTMLString(html, baseURL: documentURL)` so `#fragment`
    links scroll in-page and relative links resolve against the file.
  - `WKNavigationDelegate.decidePolicyFor`: allow the initial load and
    allowInPage; for openExternally call `NSWorkspace.shared.open`; for
    openInApp call `NSDocumentController.shared.openDocument(withContentsOf:
    display:)`; cancel everything else (beep on block). Also cancel form
    submissions and any non-user navigation after the initial load.
- Live reload: poll the document's file URL once per second (modification
  date + size, by path so atomic rename-writes are caught). On change, re-read
  and re-render, keeping the scroll position (save/restore `window.scrollY`
  with app-side `evaluateJavaScript`/`callAsyncJavaScript` in
  `WKContentWorld.defaultClient`; this works with page JS disabled). If the
  file disappears, keep showing the last content.
- Zoom: View menu items Zoom In (Cmd =), Zoom Out (Cmd -), Actual Size
  (Cmd 0) adjusting `pageZoom` in 10% steps (50%-300%), persisted in
  UserDefaults and applied to all windows.
- Read files as UTF-8, falling back to lossy decoding. Refuse files over
  20 MB with a short message in the window.
- Stretch (skip if it takes more than modest effort, and say so): Cmd-F find.

## Bundle (scripts/build-app.sh)

- `#!/bin/bash`, must run on macOS /bin/bash 3.2 (no mapfile, no assoc
  arrays), `set -euo pipefail`.
- `swift build -c release --product MDReader`, then assemble
  `build/MDReader.app/Contents/{MacOS/MDReader,Info.plist}`. The app name
  has no space anywhere: bundle `MDReader.app`, menu/Dock name `MDReader`.
- Info.plist: CFBundleName and CFBundleDisplayName "MDReader", CFBundleIdentifier
  `local.mdreader.app`, CFBundleExecutable MDReader, LSMinimumSystemVersion
  14.0, NSHighResolutionCapable, CFBundleDocumentTypes with
  LSItemContentTypes `net.daringfireball.markdown`, CFBundleTypeRole
  Viewer, LSHandlerRank Alternate; UTImportedTypeDeclarations for
  `net.daringfireball.markdown` (conforms to public.plain-text, extensions md,
  markdown, mdown, mkd, mkdn).
- Ad-hoc sign: `codesign --force --sign - build/MDReader.app`.
- `--install` flag copies the bundle to `~/Applications/` (replacing an
  older copy) and runs
  `/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f` on it.
  Never install anywhere needing sudo.

## md-snapshot (dev only, not bundled)

`swift run md-snapshot <in.md> <out.png> [--dark] [--width 1000]`: renders
`Page.html` in an offscreen WKWebView with the same preferences as the app,
waits for load, `takeSnapshot` of the full content height, writes PNG.

## Acceptance checks

1. `swift build` and `swift test` pass from the project root; no warnings in
   project sources.
2. Tests cover: each block type above; nested lists; ordered list start;
   table alignment; task lists; heading slug de-dup; soft vs hard breaks;
   `<script>` in a paragraph, in inline code and in a code block all appear
   escaped; raw HTML escaped; `javascript:` link has no anchor; remote image
   is not an `<img>`; every LinkPolicy branch.
3. `Fixtures/claude-sample.md` looks like a typical Claude answer and
   exercises every construct, including a mermaid fence and a wide table.
4. `md-snapshot` PNGs of the fixture in light and dark render correctly
   (inspect them visually).
5. `scripts/build-app.sh` produces the bundle; `plutil -lint` passes on its
   Info.plist; `codesign --verify --verbose build/MDReader.app` passes;
   `open -a <abs path>/build/MDReader.app Fixtures/claude-sample.md`
   launches and opens a window (check the process is running, then quit it).
6. No network APIs (URLSession etc.) anywhere in Sources/.
