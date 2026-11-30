import Foundation

/// Converts Markdown to an HTML fragment using Foundation's parser.
///
/// Every piece of document text goes through `escape`, so no input can
/// become markup. Raw HTML in the source is shown as text.
public enum MarkdownHTML {
    static let parsingOptions = AttributedString.MarkdownParsingOptions(
        interpretedSyntax: .full,
        failurePolicy: .returnPartiallyParsedIfPossible
    )

    /// Renders `markdown` to an HTML body fragment. `documentURL` is used to
    /// resolve relative image paths; without it only absolute local paths
    /// and `file:` URLs can be inlined.
    public static func render(_ markdown: String, documentURL: URL? = nil) -> String {
        guard let parsed = try? AttributedString(markdown: markdown, options: parsingOptions) else {
            return "<pre><code>" + escape(markdown) + "</code></pre>\n"
        }
        var renderer = Renderer(text: parsed, images: LocalImages(documentURL: documentURL))
        return renderer.render()
    }

    /// HTML-escapes `& < > " '`.
    public static func escape(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.utf8.count)
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "'": result += "&#39;"
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    /// GitHub-style heading slug: lowercase, spaces to `-`, letters, digits,
    /// `-` and `_` kept, everything else dropped. Not de-duplicated.
    public static func slug(_ text: String) -> String {
        var result = ""
        for character in text.lowercased() {
            if character == " " {
                result.append("-")
            } else if character.isLetter || character.isNumber || character == "-" || character == "_" {
                result.append(character)
            }
        }
        return result
    }

    /// The `href` to emit for a link, or nil when the link must render as
    /// plain text: only http, https, mailto, a bare `#fragment`, a relative
    /// path or a local `file:` URL get an anchor.
    public static func href(for url: URL) -> String? {
        switch url.scheme?.lowercased() {
        case "http", "https", "mailto":
            return url.absoluteString
        case "file":
            return LocalImages.isLocalHost(url.host) ? url.absoluteString : nil
        case nil:
            // "//host/path" is a network reference, not a relative path.
            if let host = url.host, !host.isEmpty { return nil }
            return url.absoluteString
        default:
            return nil
        }
    }

    static let uncheckedBox = "\u{2610}"
    static let checkedBox = "\u{2611}"

    /// If `text` starts with a task marker (`[ ] `, `[x] `, `[X] `), returns
    /// whether it is checked and the text after the marker.
    static func taskMarker(_ text: String) -> (checked: Bool, rest: String)? {
        for (marker, checked) in [("[ ] ", false), ("[x] ", true), ("[X] ", true)] where text.hasPrefix(marker) {
            return (checked, String(text.dropFirst(marker.count)))
        }
        return nil
    }

    static func languageClass(_ hint: String?) -> String? {
        guard let hint else { return nil }
        // The leading run of identifier-ish characters: "js extra" -> "js",
        // "c\"><x>" -> "c".
        let cleaned = hint.prefix { $0.isASCII && ($0.isLetter || $0.isNumber || "-_+.#".contains($0)) }
        return cleaned.isEmpty ? nil : "language-" + cleaned
    }
}

// MARK: - Renderer

private struct Renderer {
    struct OpenBlock {
        let identity: Int
        let kind: PresentationIntent.Kind
        var closeTag = ""
        // Tables and rows.
        var alignments: [String] = []
        var nextRowIndex = 1
        var headerEmitted = false
        var tbodyOpen = false
        var isHeaderRow = false
        var nextColumn = 0
    }

    let text: AttributedString
    var images: LocalImages
    var out = ""
    var stack: [OpenBlock] = []
    var slugs: [Int: String] = [:]
    var cellLengths: [Int: Int] = [:]
    // Inline state, reset at every block boundary.
    var currentLink: URL?
    var anchorOpen = false
    var pendingImage: (url: URL, alt: String)?

    init(text: AttributedString, images: LocalImages) {
        self.text = text
        self.images = images
    }

    mutating func render() -> String {
        slugs = Self.headingSlugs(in: text)
        cellLengths = Self.tableCellLengths(in: text)
        for run in text.runs {
            var content = String(text[run.range].characters)
            let intent = run.inlinePresentationIntent ?? []
            let path = Array((run.presentationIntent?.components ?? []).reversed())

            var shared = 0
            while shared < stack.count, shared < path.count, stack[shared].identity == path[shared].identity {
                shared += 1
            }
            var taskChecked: Bool?
            if shared < stack.count || shared < path.count {
                endInline()
                while stack.count > shared { closeTop() }
                for index in shared..<path.count {
                    let next = index + 1 < path.count ? path[index + 1] : nil
                    var isTask = false
                    if case .listItem = path[index].kind, let next, case .paragraph = next.kind,
                       !intent.contains(.code), run.imageURL == nil,
                       let marker = MarkdownHTML.taskMarker(content) {
                        isTask = true
                        taskChecked = marker.checked
                        content = marker.rest
                    }
                    open(path[index], next: next, isTask: isTask)
                }
            }
            if let taskChecked {
                let glyph = taskChecked ? MarkdownHTML.checkedBox : MarkdownHTML.uncheckedBox
                out += "<span class=\"task\">\(glyph)</span>"
            }
            emit(content, intent: intent, link: run.link, imageURL: run.imageURL)
        }
        endInline()
        while !stack.isEmpty { closeTop() }
        return out
    }

    // MARK: Blocks

    mutating func open(_ component: PresentationIntent.IntentType, next: PresentationIntent.IntentType?, isTask: Bool) {
        var block = OpenBlock(identity: component.identity, kind: component.kind)
        switch component.kind {
        case .paragraph:
            out += "<p>"
            block.closeTag = "</p>\n"
        case .header(let level):
            let level = min(max(level, 1), 6)
            let id = MarkdownHTML.escape(slugs[component.identity] ?? "section")
            out += "<h\(level) id=\"\(id)\">"
            block.closeTag = "</h\(level)>\n"
        case .orderedList:
            var start = 1
            if let next, case .listItem(let ordinal) = next.kind { start = ordinal }
            out += start == 1 ? "<ol>\n" : "<ol start=\"\(start)\">\n"
            block.closeTag = "</ol>\n"
        case .unorderedList:
            out += "<ul>\n"
            block.closeTag = "</ul>\n"
        case .listItem:
            out += isTask ? "<li class=\"task-item\">" : "<li>"
            block.closeTag = "</li>\n"
        case .blockQuote:
            out += "<blockquote>\n"
            block.closeTag = "</blockquote>\n"
        case .codeBlock(let hint):
            if let cls = MarkdownHTML.languageClass(hint) {
                out += "<pre><code class=\"\(MarkdownHTML.escape(cls))\">"
            } else {
                out += "<pre><code>"
            }
            block.closeTag = "</code></pre>\n"
        case .thematicBreak:
            out += "<hr>\n"
        case .table(let columns):
            block.alignments = columns.map(Self.alignment)
            out += "<div class=\"table-wrap\"><table>\n"
            block.closeTag = "</table></div>\n"
        case .tableHeaderRow:
            if let table = stack.indices.last {
                stack[table].headerEmitted = true
                block.alignments = stack[table].alignments
            }
            block.isHeaderRow = true
            out += "<thead>\n<tr>"
            block.closeTag = "</tr>\n</thead>\n"
        case .tableRow(let rowIndex):
            if let table = stack.indices.last {
                block.alignments = stack[table].alignments
                if !stack[table].headerEmitted {
                    out += "<thead>\n" + emptyRow(block.alignments, header: true) + "</thead>\n"
                    stack[table].headerEmitted = true
                }
                if !stack[table].tbodyOpen {
                    out += "<tbody>\n"
                    stack[table].tbodyOpen = true
                }
                // Rows whose cells are all empty produce no runs.
                if stack[table].nextRowIndex < rowIndex {
                    for _ in stack[table].nextRowIndex..<rowIndex {
                        out += emptyRow(block.alignments, header: false)
                    }
                }
                stack[table].nextRowIndex = rowIndex + 1
            }
            out += "<tr>"
            block.closeTag = "</tr>\n"
        case .tableCell(let column):
            if let row = stack.indices.last {
                // Empty cells produce no runs; fill the gap.
                while stack[row].nextColumn < column {
                    out += emptyCell(stack[row].nextColumn, row: stack[row])
                    stack[row].nextColumn += 1
                }
                stack[row].nextColumn = column + 1
                let tag = stack[row].isHeaderRow ? "th" : "td"
                out += "<\(tag)\(widthClass(component.identity))\(alignStyle(column, stack[row].alignments))>"
                block.closeTag = "</\(tag)>"
            } else {
                out += "<td>"
                block.closeTag = "</td>"
            }
        @unknown default:
            out += "<div>"
            block.closeTag = "</div>\n"
        }
        stack.append(block)
    }

    mutating func closeTop() {
        let block = stack.removeLast()
        switch block.kind {
        case .codeBlock:
            if out.hasSuffix("\n") { out.removeLast() }
        case .tableHeaderRow, .tableRow:
            var column = block.nextColumn
            while column < block.alignments.count {
                out += emptyCell(column, row: block)
                column += 1
            }
        case .table:
            if block.tbodyOpen { out += "</tbody>\n" }
        default:
            break
        }
        out += block.closeTag
    }

    func emptyRow(_ alignments: [String], header: Bool) -> String {
        let tag = header ? "th" : "td"
        var row = "<tr>"
        for column in alignments.indices {
            row += "<\(tag)\(alignStyle(column, alignments))></\(tag)>"
        }
        return row + "</tr>\n"
    }

    func emptyCell(_ column: Int, row: OpenBlock) -> String {
        let tag = row.isHeaderRow ? "th" : "td"
        return "<\(tag)\(alignStyle(column, row.alignments))></\(tag)>"
    }

    /// Cells with long text get a minimum width so that, when a table is
    /// too wide and has to scroll, prose columns are not squeezed to one
    /// word per line.
    func widthClass(_ cell: Int) -> String {
        let length = cellLengths[cell] ?? 0
        if length >= 80 { return " class=\"longer\"" }
        if length >= 30 { return " class=\"long\"" }
        return ""
    }

    func alignStyle(_ column: Int, _ alignments: [String]) -> String {
        guard alignments.indices.contains(column) else { return "" }
        return " style=\"text-align:\(alignments[column])\""
    }

    static func alignment(_ column: PresentationIntent.TableColumn) -> String {
        switch column.alignment {
        case .left: return "left"
        case .center: return "center"
        case .right: return "right"
        @unknown default: return "left"
        }
    }

    // MARK: Inline

    mutating func emit(_ content: String, intent: InlinePresentationIntent, link: URL?, imageURL: URL?) {
        if let top = stack.last {
            switch top.kind {
            case .codeBlock:
                out += MarkdownHTML.escape(content)
                return
            case .thematicBreak:
                return
            default:
                break
            }
        }
        if intent.contains(.blockHTML) {
            endInline()
            var raw = content
            if raw.hasSuffix("\n") { raw.removeLast() }
            out += "<div class=\"raw-html\">" + MarkdownHTML.escape(raw) + "</div>\n"
            return
        }
        if let imageURL {
            closeAnchor()
            if pendingImage?.url == imageURL {
                pendingImage?.alt += content
            } else {
                flushImage()
                pendingImage = (imageURL, content)
            }
            return
        }
        flushImage()
        updateAnchor(link)
        if intent.contains(.lineBreak) {
            out += "<br>\n"
            return
        }
        if intent.contains(.softBreak) {
            out += "\n"
            return
        }
        // inlineHTML falls through as ordinary escaped text.
        var html = MarkdownHTML.escape(content)
        if intent.contains(.code) { html = "<code>" + html + "</code>" }
        if intent.contains(.strikethrough) { html = "<del>" + html + "</del>" }
        if intent.contains(.emphasized) { html = "<em>" + html + "</em>" }
        if intent.contains(.stronglyEmphasized) { html = "<strong>" + html + "</strong>" }
        out += html
    }

    mutating func updateAnchor(_ link: URL?) {
        if link == currentLink { return }
        closeAnchor()
        currentLink = link
        if let link, let href = MarkdownHTML.href(for: link) {
            out += "<a href=\"\(MarkdownHTML.escape(href))\">"
            anchorOpen = true
        }
    }

    mutating func closeAnchor() {
        if anchorOpen { out += "</a>" }
        anchorOpen = false
        currentLink = nil
    }

    mutating func flushImage() {
        guard let image = pendingImage else { return }
        pendingImage = nil
        let alt = MarkdownHTML.escape(image.alt)
        switch images.resolve(image.url) {
        case .inline(let dataURI):
            // A data URI is base64 plus a fixed MIME type; nothing to escape.
            out += "<img src=\"\(dataURI)\" alt=\"\(alt)\">"
        case .remote(let url):
            out += "<a class=\"img-placeholder\" href=\"\(MarkdownHTML.escape(url.absoluteString))\">[image: \(alt)]</a>"
        case .missing, .tooLarge, .unsupported:
            out += "<span class=\"img-placeholder\">[image: \(alt)]</span>"
        }
    }

    mutating func endInline() {
        flushImage()
        closeAnchor()
    }

    // MARK: Slugs

    static func tableCellLengths(in text: AttributedString) -> [Int: Int] {
        var lengths: [Int: Int] = [:]
        for run in text.runs {
            guard let components = run.presentationIntent?.components else { continue }
            for component in components {
                guard case .tableCell = component.kind else { continue }
                lengths[component.identity, default: 0] += text[run.range].characters.count
            }
        }
        return lengths
    }

    static func headingSlugs(in text: AttributedString) -> [Int: String] {
        var order: [Int] = []
        var texts: [Int: String] = [:]
        for run in text.runs {
            guard let components = run.presentationIntent?.components else { continue }
            for component in components {
                guard case .header = component.kind else { continue }
                if texts[component.identity] == nil { order.append(component.identity) }
                texts[component.identity, default: ""] += String(text[run.range].characters)
            }
        }
        var occurrences: [String: Int] = [:]
        var result: [Int: String] = [:]
        for identity in order {
            var base = MarkdownHTML.slug(texts[identity] ?? "")
            if base.isEmpty { base = "section" }
            var candidate = base
            // github-slugger: bump the base's counter until the name is free.
            while occurrences[candidate] != nil {
                occurrences[base, default: 0] += 1
                candidate = base + "-" + String(occurrences[base] ?? 0)
            }
            occurrences[candidate] = 0
            result[identity] = candidate
        }
        return result
    }
}
