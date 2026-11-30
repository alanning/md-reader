# MDReader

A minimal, read-only Markdown viewer for macOS 14+ (built and tested on
macOS 26, Apple Silicon). Swift + Apple frameworks only: no third-party
dependencies, no network access, no page JavaScript.

What it renders: CommonMark + GFM headings, paragraphs, emphasis, strong,
strikethrough, inline code, fenced and indented code blocks, ordered /
unordered / nested lists, task lists, tables with alignment, block quotes,
thematic breaks, links and local images (png, jpg, gif, webp, svg).
Mermaid and math fences are shown as plain code blocks. Raw HTML in a
document is shown as literal text, never rendered.

Features: light/dark following the system, live reload when the file changes
on disk (scroll position kept), zoom (View > Zoom In / Zoom Out / Actual Size,
Cmd = / Cmd - / Cmd 0, 50%-300%, shared by all windows), Edit > Find (Cmd F,
Cmd G, Shift Cmd G).

## Build

Requires Xcode 16 or later (Swift 6 toolchain).

```sh
cd /Users/alanning/src/md-reader
swift build
swift test
```

Build the app bundle (release build, assembled and ad-hoc signed):

```sh
cd /Users/alanning/src/md-reader
scripts/build-app.sh
open -a "$PWD/build/MDReader.app" Fixtures/claude-sample.md
```

The bundle is `build/MDReader.app`.

## Install

```sh
cd /Users/alanning/src/md-reader
scripts/build-app.sh --install
```

This copies the bundle to `~/Applications/MDReader.app` (replacing an older
copy) and registers it with Launch Services. Nothing is installed anywhere
that needs sudo. To uninstall, delete `~/Applications/MDReader.app`.

## Set as the default app for .md files

The app declares itself an *Alternate* handler for Markdown, so installing it
does not take over `.md` files by itself. To make it the default:

1. In Finder, select any `.md` file and choose File > Get Info (Cmd I).
2. Under "Open with", pick MDReader (choose "Other..." and browse to
   `~/Applications/MDReader.app` if it is not listed).
3. Click "Change All..." and confirm.

Repeat for `.markdown` files if you use that extension.

## Links and safety

- `http`, `https` and `mailto` links open in your default browser / mail app.
- Links to other existing local Markdown files open in MDReader.
- `#fragment` links scroll within the page.
- Everything else (other local files, folders, apps, scripts, custom URL
  schemes, `javascript:`) is blocked with a beep.
- Remote images are never fetched; they show as a `[image: alt]` link you can
  open in the browser. Local images are inlined (10 MB per image, 50 MB per
  document). Files over 20 MB are not displayed.
- The page has a Content Security Policy of
  `default-src 'none'; style-src 'unsafe-inline'; img-src data:` and page
  JavaScript is disabled.

## Development

Render a Markdown file to PNG through the same web view setup as the app
(dev only, not bundled):

```sh
cd /Users/alanning/src/md-reader
swift run md-snapshot Fixtures/claude-sample.md /tmp/light.png
swift run md-snapshot Fixtures/claude-sample.md /tmp/dark.png --dark --width 1000
```

Layout:

```
Package.swift
Sources/MDReaderCore/   Markdown -> HTML, page shell + CSS, link policy,
                        local image inlining, file decoding, zoom steps
Sources/MDReader/       the SwiftUI app (DocumentGroup + WKWebView)
Sources/md-snapshot/    dev-only PNG renderer
Tests/MDReaderCoreTests/
Fixtures/claude-sample.md
Resources/Info.plist
scripts/build-app.sh
```

Live reload logs one line per re-render; to watch it:

```sh
log stream --level info --predicate 'subsystem == "local.mdreader.app"'
```
