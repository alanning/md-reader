import Foundation
import Testing
@testable import MDReaderCore

private func render(_ markdown: String, documentURL: URL? = nil) -> String {
    MarkdownHTML.render(markdown, documentURL: documentURL)
}

@Suite("Block types")
struct BlockTests {
    @Test func headingsAllLevels() {
        let html = render("# One\n## Two\n### Three\n#### Four\n##### Five\n###### Six")
        #expect(html.contains("<h1 id=\"one\">One</h1>"))
        #expect(html.contains("<h2 id=\"two\">Two</h2>"))
        #expect(html.contains("<h3 id=\"three\">Three</h3>"))
        #expect(html.contains("<h4 id=\"four\">Four</h4>"))
        #expect(html.contains("<h5 id=\"five\">Five</h5>"))
        #expect(html.contains("<h6 id=\"six\">Six</h6>"))
    }

    @Test func paragraphs() {
        let html = render("First para.\n\nSecond para.")
        #expect(html == "<p>First para.</p>\n<p>Second para.</p>\n")
    }

    @Test func unorderedList() {
        let html = render("- a\n- b")
        #expect(html == "<ul>\n<li><p>a</p>\n</li>\n<li><p>b</p>\n</li>\n</ul>\n")
    }

    @Test func orderedListStartingAtOne() {
        let html = render("1. a\n2. b")
        #expect(html.hasPrefix("<ol>\n<li>"))
        #expect(!html.contains("start="))
    }

    @Test func orderedListStart() {
        #expect(render("3. three\n4. four").hasPrefix("<ol start=\"3\">\n"))
        #expect(render("7) paren style").hasPrefix("<ol start=\"7\">\n"))
    }

    @Test func nestedLists() {
        let html = render("- outer\n  - inner\n    1. deep\n- second")
        let expected = """
        <ul>
        <li><p>outer</p>
        <ul>
        <li><p>inner</p>
        <ol>
        <li><p>deep</p>
        </li>
        </ol>
        </li>
        </ul>
        </li>
        <li><p>second</p>
        </li>
        </ul>

        """
        #expect(html == expected)
    }

    @Test func siblingListsStaySeparate() {
        let html = render("* a\n\n+ b")
        #expect(html.components(separatedBy: "<ul>").count == 3)
    }

    @Test func blockQuote() {
        let html = render("> quoted\n>\n> > nested")
        #expect(html == "<blockquote>\n<p>quoted</p>\n<blockquote>\n<p>nested</p>\n</blockquote>\n</blockquote>\n")
    }

    @Test func codeBlockWithLanguage() {
        let html = render("```swift\nlet x = 1\n\nprint(x)\n```")
        #expect(html == "<pre><code class=\"language-swift\">let x = 1\n\nprint(x)</code></pre>\n")
    }

    @Test func codeBlockWithoutLanguageAndIndented() {
        #expect(render("```\nplain\n```") == "<pre><code>plain</code></pre>\n")
        #expect(render("    indented") == "<pre><code>indented</code></pre>\n")
    }

    @Test func mermaidFenceIsPlainCode() {
        let html = render("```mermaid\ngraph TD\n  A-->B\n```")
        #expect(html == "<pre><code class=\"language-mermaid\">graph TD\n  A--&gt;B</code></pre>\n")
    }

    @Test func languageHintIsSanitized() {
        let html = render("```c\"><script>\nx\n```")
        #expect(!html.contains("<script>"))
        #expect(html.hasPrefix("<pre><code class=\"language-c\">"))
        #expect(render("``` js extra\ny\n```").hasPrefix("<pre><code class=\"language-js\">"))
    }

    @Test func thematicBreakDropsItsText() {
        let html = render("above\n\n---\n\nbelow")
        #expect(html == "<p>above</p>\n<hr>\n<p>below</p>\n")
        #expect(!html.contains("\u{2E3B}"))
    }

    @Test func tableStructure() {
        let html = render("| A | B |\n|---|---|\n| 1 | 2 |\n| 3 | 4 |")
        #expect(html.hasPrefix("<div class=\"table-wrap\"><table>\n<thead>\n<tr><th"))
        #expect(html.contains("</thead>\n<tbody>\n"))
        #expect(html.contains("<td style=\"text-align:left\">4</td></tr>\n</tbody>\n</table></div>\n"))
        #expect(html.components(separatedBy: "<tr>").count == 4)
    }

    @Test func tableAlignment() {
        let html = render("| L | C | R | N |\n|:--|:-:|--:|---|\n| a | b | c | d |")
        #expect(html.contains("<th style=\"text-align:left\">L</th>"))
        #expect(html.contains("<th style=\"text-align:center\">C</th>"))
        #expect(html.contains("<th style=\"text-align:right\">R</th>"))
        #expect(html.contains("<td style=\"text-align:center\">b</td>"))
        #expect(html.contains("<td style=\"text-align:right\">c</td>"))
        #expect(html.contains("<td style=\"text-align:left\">d</td>"))
    }

    @Test func emptyCellsAndRowsArePadded() {
        let html = render("| A | B | C |\n|---|---|---|\n|   | x |   |\n|   |   |   |\n| y |   |   |")
        // Every row keeps three cells, including the all-empty middle row.
        let rows = html.components(separatedBy: "<tr>").dropFirst()
        #expect(rows.count == 4)
        for row in rows {
            let cells = row.components(separatedBy: "<td").count + row.components(separatedBy: "<th").count - 2
            #expect(cells == 3, "row: \(row)")
        }
        #expect(html.contains("<tr><td style=\"text-align:left\"></td><td style=\"text-align:left\">x</td><td style=\"text-align:left\"></td></tr>"))
        #expect(html.contains("<tr><td style=\"text-align:left\">y</td>"))
    }

    @Test func inlineFormattingInTableCells() {
        let html = render("| A |\n|---|\n| **b** `c` |")
        #expect(html.contains("<td style=\"text-align:left\"><strong>b</strong> <code>c</code></td>"))
    }

    @Test func listItemCanHoldCodeBlock() {
        let html = render("1. step:\n\n   ```sh\n   make\n   ```\n2. next")
        #expect(html.contains("<li><p>step:</p>\n<pre><code class=\"language-sh\">make</code></pre>\n</li>"))
    }
}

@Suite("Inline")
struct InlineTests {
    @Test func emphasisStrongCodeStrike() {
        let html = render("*em* **strong** `code` ~~gone~~ ***both***")
        #expect(html == "<p><em>em</em> <strong>strong</strong> <code>code</code> <del>gone</del> <strong><em>both</em></strong></p>\n")
    }

    @Test func softBreakIsNewlineHardBreakIsBr() {
        let html = render("one\ntwo  \nthree\\\nfour")
        #expect(html == "<p>one\ntwo<br>\nthree<br>\nfour</p>\n")
    }

    @Test func linkTextIsOneAnchor() {
        // Foundation's parser drops emphasis/code inside link text, so the
        // whole label arrives as plain text; it must still be one anchor.
        let html = render("[a **b** `c`](https://example.com) after")
        #expect(html == "<p><a href=\"https://example.com\">a b c</a> after</p>\n")
    }

    @Test func adjacentLinksStaySeparate() {
        let html = render("[one](https://a.example)[two](https://b.example)")
        #expect(html == "<p><a href=\"https://a.example\">one</a><a href=\"https://b.example\">two</a></p>\n")
    }

    @Test func allowedLinkKinds() {
        #expect(render("[x](http://e.com)").contains("<a href=\"http://e.com\">"))
        #expect(render("[x](https://e.com/a?b=1&c=2)").contains("<a href=\"https://e.com/a?b=1&amp;c=2\">"))
        #expect(render("[x](mailto:a@b.c)").contains("<a href=\"mailto:a@b.c\">"))
        #expect(render("[x](#section)").contains("<a href=\"#section\">"))
        #expect(render("[x](other.md)").contains("<a href=\"other.md\">"))
        #expect(render("[x](../dir/file.md#frag)").contains("<a href=\"../dir/file.md#frag\">"))
        #expect(render("[x](file:///tmp/a.md)").contains("<a href=\"file:///tmp/a.md\">"))
    }

    @Test func javascriptLinkHasNoAnchor() {
        let html = render("[click](javascript:alert(1))")
        #expect(html == "<p>click</p>\n")
        #expect(!html.contains("<a"))
        #expect(!html.contains("javascript"))
    }

    @Test func otherSchemesHaveNoAnchor() {
        for link in ["JavaScript:alert(1)", "data:text/html,hi", "vbscript:x", "myapp://open", "ftp://e.com/x", "file://evil.com/x.md", "//evil.com/x.md"] {
            let html = render("[t](\(link))")
            #expect(!html.contains("<a"), "link \(link) produced \(html)")
            #expect(html.contains("t"))
        }
    }

    @Test func autolinks() {
        let html = render("<https://swift.org> and https://bare.example.com")
        #expect(html.contains("<a href=\"https://swift.org\">https://swift.org</a>"))
        #expect(html.contains("<a href=\"https://bare.example.com\">https://bare.example.com</a>"))
    }

    @Test func entitiesAreDecodedThenEscaped() {
        let html = render("&copy; &lt;b&gt; AT&amp;T \"q\" 'a'")
        #expect(html == "<p>\u{00A9} &lt;b&gt; AT&amp;T &quot;q&quot; &#39;a&#39;</p>\n")
    }
}

@Suite("Task lists")
struct TaskListTests {
    @Test func checkedAndUnchecked() {
        let html = render("- [ ] todo\n- [x] done\n- [X] also done\n- plain")
        #expect(html.contains("<li class=\"task-item\"><p><span class=\"task\">\u{2610}</span>todo</p>"))
        #expect(html.contains("<li class=\"task-item\"><p><span class=\"task\">\u{2611}</span>done</p>"))
        #expect(html.contains("<li class=\"task-item\"><p><span class=\"task\">\u{2611}</span>also done</p>"))
        #expect(html.contains("<li><p>plain</p>"))
        #expect(!html.contains("[ ]"))
        #expect(!html.contains("[x]"))
    }

    @Test func taskWithFormattingAfterMarker() {
        let html = render("- [ ] **bold** task")
        #expect(html.contains("<li class=\"task-item\"><p><span class=\"task\">\u{2610}</span><strong>bold</strong> task</p>"))
    }

    @Test func nestedTaskList() {
        let html = render("- parent\n  - [x] child")
        #expect(html.contains("<li><p>parent</p>\n<ul>\n<li class=\"task-item\">"))
    }

    @Test func bracketsElsewhereAreNotTasks() {
        #expect(!render("- see [x] here").contains("task"))
        #expect(!render("[ ] not in a list").contains("task"))
        #expect(!render("- `[ ] ` code").contains("task-item"))
    }
}

@Suite("Heading slugs")
struct SlugTests {
    @Test func githubStyle() {
        #expect(MarkdownHTML.slug("Hello, World & Friends!") == "hello-world--friends")
        #expect(MarkdownHTML.slug("snake_case and-dash") == "snake_case-and-dash")
        #expect(MarkdownHTML.slug("Caf\u{00E9} 2.0") == "caf\u{00E9}-20")
    }

    @Test func slugUsesInlineText() {
        #expect(render("## Hello, `World` & *Friends*!").contains("<h2 id=\"hello-world--friends\">"))
    }

    @Test func deduplication() {
        let html = render("# Notes\n## Notes\n### Notes\n# Notes-1")
        #expect(html.contains("<h1 id=\"notes\">"))
        #expect(html.contains("<h2 id=\"notes-1\">"))
        #expect(html.contains("<h3 id=\"notes-2\">"))
        // An explicit "Notes-1" heading after the generated one still gets a unique id.
        #expect(html.contains("<h1 id=\"notes-1-1\">"))
    }

    @Test func emptySlugFallsBack() {
        #expect(render("# !!!").contains("<h1 id=\"section\">"))
    }
}

@Suite("Escaping")
struct EscapingTests {
    @Test func scriptInParagraph() {
        let html = render("Hello <script>alert(1)</script> world")
        #expect(!html.contains("<script>"))
        #expect(html.contains("&lt;script&gt;alert(1)&lt;/script&gt;"))
    }

    @Test func scriptInInlineCode() {
        let html = render("Use `<script>alert(1)</script>` carefully")
        #expect(!html.contains("<script>"))
        #expect(html.contains("<code>&lt;script&gt;alert(1)&lt;/script&gt;</code>"))
    }

    @Test func scriptInCodeBlock() {
        let html = render("```html\n<script>alert(\"x\")</script>\n```")
        #expect(!html.contains("<script>"))
        #expect(html.contains("&lt;script&gt;alert(&quot;x&quot;)&lt;/script&gt;"))
    }

    @Test func rawBlockHTMLIsEscaped() {
        let html = render("<div onclick=\"x()\">hi</div>\n\n<script>alert(1)</script>")
        #expect(!html.contains("<div onclick"))
        #expect(!html.contains("<script>"))
        // Adjacent HTML blocks arrive as one run; both stay escaped text.
        #expect(html.hasPrefix("<div class=\"raw-html\">&lt;div onclick=&quot;x()&quot;&gt;hi&lt;/div&gt;"))
        #expect(html.contains("&lt;script&gt;alert(1)&lt;/script&gt;</div>"))
        #expect(render("<div>block</div>") == "<div class=\"raw-html\">&lt;div&gt;block&lt;/div&gt;</div>\n")
        #expect(render("<b>inline</b>") == "<p>&lt;b&gt;inline&lt;/b&gt;</p>\n")
    }

    @Test func rawHTMLInsideContainers() {
        let html = render("> <iframe src=x></iframe>\n\n- item\n  <img src=x onerror=y>")
        #expect(!html.contains("<iframe"))
        #expect(!html.contains("<img src=x"))
        #expect(html.contains("&lt;iframe src=x&gt;&lt;/iframe&gt;"))
    }

    @Test func inlineHTMLIsEscaped() {
        let html = render("press <kbd>Cmd</kbd> or <img src=x onerror=alert(1)>")
        #expect(!html.contains("<kbd>"))
        #expect(!html.contains("<img"))
        #expect(html.contains("&lt;kbd&gt;Cmd&lt;/kbd&gt;"))
    }

    @Test func attributeBreakoutInLinkIsEscaped() {
        let html = render("[x](https://e.com/\"onmouseover=alert(1))")
        #expect(!html.contains("\"onmouseover"))
    }

    @Test func escapeFunction() {
        #expect(MarkdownHTML.escape("& < > \" '") == "&amp; &lt; &gt; &quot; &#39;")
    }
}

@Suite("Images")
struct ImageTests {
    @Test func remoteImageIsNotAnImg() {
        let html = render("![badge](https://example.com/badge.png)")
        #expect(!html.contains("<img"))
        #expect(html.contains("<a class=\"img-placeholder\" href=\"https://example.com/badge.png\">[image: badge]</a>"))
    }

    @Test func missingImageIsPlaceholder() throws {
        let dir = try TempDir()
        let html = render("![shot](nope.png)", documentURL: dir.url.appendingPathComponent("doc.md"))
        #expect(html.contains("<span class=\"img-placeholder\">[image: shot]</span>"))
        #expect(!html.contains("<img"))
    }

    @Test func localImageIsInlined() throws {
        let dir = try TempDir()
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        try dir.write("pics/dot.png", png)
        let html = render("![a \"dot\"](pics/dot.png)", documentURL: dir.url.appendingPathComponent("doc.md"))
        #expect(html.contains("<img src=\"data:image/png;base64,\(png.base64EncodedString())\" alt=\"a &quot;dot&quot;\">"))
    }

    @Test func imageAltWithFormattingIsOneImage() throws {
        let dir = try TempDir()
        try dir.write("x.svg", Data("<svg xmlns=\"http://www.w3.org/2000/svg\"/>".utf8))
        let html = render("![a *b* c](x.svg)", documentURL: dir.url.appendingPathComponent("doc.md"))
        #expect(html.components(separatedBy: "<img").count == 2)
        #expect(html.contains("data:image/svg+xml;base64,"))
        #expect(html.contains("alt=\"a b c\""))
    }

    @Test func dataAndScriptImageURLsAreNotInlined() {
        let html = render("![x](data:image/png;base64,AAAA) ![y](javascript:alert(1))")
        #expect(!html.contains("<img"))
        #expect(html.contains("[image: x]"))
        #expect(html.contains("[image: y]"))
    }
}
