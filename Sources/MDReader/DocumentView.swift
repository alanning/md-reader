import MDReaderCore
import Observation
import OSLog
import SwiftUI

private let log = Logger(subsystem: "local.mdreader.app", category: "reload")

/// One document window: the rendered page, a find bar, and live reload.
struct DocumentView: View {
    let document: MarkdownDocument
    let fileURL: URL?

    @AppStorage(Zoom.defaultsKey) private var zoom = 1.0
    @State private var model = ViewerModel()
    @State private var find = FindState()

    var body: some View {
        Group {
            if let message = model.message {
                ContentUnavailableView("Cannot Display File", systemImage: "doc.text", description: Text(message))
            } else {
                MarkdownWebView(
                    html: model.html,
                    baseURL: fileURL,
                    zoom: Zoom.normalized(zoom),
                    findRequest: find.request
                )
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if find.isVisible {
                FindBar(find: find)
            }
        }
        .frame(minWidth: 420, minHeight: 300)
        .focusedSceneValue(\.findActions, FindActions(
            show: { find.isVisible = true; find.focusToken += 1 },
            next: { find.search(backwards: false) },
            previous: { find.search(backwards: true) }
        ))
        .task(id: fileURL) {
            await model.run(initial: document.content, fileURL: fileURL)
        }
    }
}

// MARK: - Live reload

/// Renders the document and polls its path once per second. A change in
/// modification date or size (atomic rename-writes included) re-reads and
/// re-renders. If the file disappears, the last content stays on screen.
@MainActor
@Observable
final class ViewerModel {
    private(set) var html = ""
    private(set) var message: String?

    struct FileStamp: Equatable {
        let modified: Date?
        let size: Int?
    }

    private enum Rendered: Sendable {
        case page(String)
        case message(String)
        case keepCurrent
    }

    func run(initial: DocumentText.Content, fileURL: URL?) async {
        var stamp = fileURL.flatMap(Self.stamp)
        apply(await Self.render(initial, fileURL: fileURL))
        guard let fileURL else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled { return }
            guard let current = Self.stamp(fileURL) else { continue }
            if current == stamp { continue }
            stamp = current
            let content = await Task.detached(priority: .userInitiated) { DocumentText.load(fileURL) }.value
            if case .unreadable = content {
                // Probably caught mid-write; try again on the next tick.
                stamp = nil
                continue
            }
            log.notice("file changed on disk; re-rendering (\(current.size ?? -1, privacy: .public) bytes)")
            apply(await Self.render(content, fileURL: fileURL))
        }
    }

    private func apply(_ rendered: Rendered) {
        switch rendered {
        case .page(let page):
            message = nil
            html = page
        case .message(let text):
            message = text
        case .keepCurrent:
            break
        }
    }

    private static func render(_ content: DocumentText.Content, fileURL: URL?) async -> Rendered {
        let title = fileURL?.lastPathComponent ?? "Untitled"
        return await Task.detached(priority: .userInitiated) { () -> Rendered in
            switch content {
            case .text(let text):
                return .page(Page.html(markdown: text, title: title, documentURL: fileURL))
            case .tooLarge(let bytes):
                return .message(DocumentText.tooLargeMessage(bytes: bytes))
            case .unreadable:
                return .keepCurrent
            }
        }.value
    }

    nonisolated static func stamp(_ url: URL) -> FileStamp? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        return FileStamp(
            modified: attributes[.modificationDate] as? Date,
            size: (attributes[.size] as? NSNumber)?.intValue
        )
    }
}

// MARK: - Find

/// A find request handed to the web view; `serial` changes for each search.
struct FindRequest: Equatable {
    var query = ""
    var backwards = false
    var serial = 0
}

@MainActor
@Observable
final class FindState {
    var isVisible = false
    var query = ""
    var focusToken = 0
    private(set) var request = FindRequest()

    func search(backwards: Bool) {
        guard !query.isEmpty else {
            isVisible = true
            focusToken += 1
            return
        }
        request = FindRequest(query: query, backwards: backwards, serial: request.serial + 1)
    }

    func close() {
        isVisible = false
    }
}

struct FindBar: View {
    @Bindable var find: FindState
    @FocusState private var fieldFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Find", text: $find.query)
                .textFieldStyle(.roundedBorder)
                .focused($fieldFocused)
                .onSubmit { find.search(backwards: false) }
                .frame(maxWidth: 320)
            Button { find.search(backwards: true) } label: { Image(systemName: "chevron.left") }
                .help("Find Previous")
            Button { find.search(backwards: false) } label: { Image(systemName: "chevron.right") }
                .help("Find Next")
            Spacer()
            Button("Done") { find.close() }
                .keyboardShortcut(.cancelAction)
        }
        .controlSize(.small)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
        .onAppear { fieldFocused = true }
        .onChange(of: find.focusToken) { fieldFocused = true }
    }
}

struct FindActions {
    let show: @MainActor () -> Void
    let next: @MainActor () -> Void
    let previous: @MainActor () -> Void
}

struct FindActionsKey: FocusedValueKey {
    typealias Value = FindActions
}

extension FocusedValues {
    var findActions: FindActions? {
        get { self[FindActionsKey.self] }
        set { self[FindActionsKey.self] = newValue }
    }
}
