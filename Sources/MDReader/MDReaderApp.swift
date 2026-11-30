import MDReaderCore
import SwiftUI

@main
struct MDReaderApp: App {
    @AppStorage(Zoom.defaultsKey) private var zoom = 1.0

    var body: some Scene {
        DocumentGroup(viewing: MarkdownDocument.self) { file in
            DocumentView(document: file.document, fileURL: file.fileURL)
        }
        .defaultSize(width: 960, height: 820)
        .commands {
            CommandGroup(after: .toolbar) {
                Divider()
                Button("Zoom In") { zoom = Zoom.zoomIn(zoom) }
                    .keyboardShortcut("=", modifiers: .command)
                    .disabled(Zoom.normalized(zoom) >= Zoom.maximum)
                Button("Zoom Out") { zoom = Zoom.zoomOut(zoom) }
                    .keyboardShortcut("-", modifiers: .command)
                    .disabled(Zoom.normalized(zoom) <= Zoom.minimum)
                Button("Actual Size") { zoom = 1.0 }
                    .keyboardShortcut("0", modifiers: .command)
                Divider()
            }
            CommandGroup(replacing: .textEditing) {
                FindCommands()
            }
        }
    }
}

/// Edit > Find items, routed to the key window's document view.
struct FindCommands: View {
    @FocusedValue(\.findActions) private var actions

    var body: some View {
        Button("Find\u{2026}") { actions?.show() }
            .keyboardShortcut("f", modifiers: .command)
            .disabled(actions == nil)
        Button("Find Next") { actions?.next() }
            .keyboardShortcut("g", modifiers: .command)
            .disabled(actions == nil)
        Button("Find Previous") { actions?.previous() }
            .keyboardShortcut("g", modifiers: [.command, .shift])
            .disabled(actions == nil)
    }
}
