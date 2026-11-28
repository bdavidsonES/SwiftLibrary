import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Parses the simple HTML used in collection/book notes (the Angular app binds
/// them with [innerHTML]) into an AttributedString so tags render as formatting.
func attributedHTML(_ html: String) -> AttributedString {
    let data = Data(html.utf8)
    let options: [NSAttributedString.DocumentReadingOptionKey: Any] = [
        .documentType: NSAttributedString.DocumentType.html,
        .characterEncoding: String.Encoding.utf8.rawValue
    ]
    let nsAttr = try? NSAttributedString(data: data, options: options, documentAttributes: nil)
    var attr = AttributedString(nsAttr ?? NSAttributedString(string: html))
    attr.font = .body   // HTML reader defaults to a small serif; use the app font
    return attr
}

/// Payload for the titles/missing-volumes sheet.
struct VolumesSheetData: Identifiable {
    let id = UUID()
    let showMissing: Bool
}

/// Shows a note in a sheet. Mirrors NoteComponent.
struct NoteSheet: View {
    @Environment(\.dismiss) private var dismiss
    let text: String

    var body: some View {
        NavigationStack {
            ScrollView {
                // Glass card, matching the web app's .pageframe around the note.
                Text(attributedHTML(text))
                    .textSelection(.enabled)
                    .padding(12)
                    .pageFrame()
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Sensible intrinsic size so the sheet presents as a native panel
            // on macOS (where presentationDetents don't apply) and iOS.
            .frame(minWidth: 340, idealWidth: 400, minHeight: 220, idealHeight: 300)
            .navigationTitle("Note")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}

#if os(macOS)
/// Native macOS window that shows a note (collection or per-book). Opened via
/// openWindow(id: "note"); as a real window it has the traffic-light buttons.
struct NoteWindow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            Text(attributedHTML(model.noteText ?? ""))
                .textSelection(.enabled)
                .padding()
        }
        .frame(minWidth: 340, idealWidth: 400, minHeight: 220, idealHeight: 300)
        .background(NoteWindowConfigurator())
    }
}

/// Disables the yellow (miniaturize) and green (zoom) traffic-light buttons on
/// the note window, leaving only the red close button active.
private struct NoteWindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { configure(view) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { configure(nsView) }
    }

    private func configure(_ view: NSView) {
        guard let win = view.window else { return }
        win.standardWindowButton(.miniaturizeButton)?.isEnabled = false
        win.standardWindowButton(.zoomButton)?.isEnabled = false
        win.styleMask.remove(.resizable)   // dialog is fixed-size, not resizable
        win.level = .modalPanel             // modal: blocks the main window while open
        // Force the dialog to 400x300 regardless of the content's ideal size.
        let size = NSSize(width: 400, height: 300)
        win.minSize = size
        win.maxSize = size
        win.setFrame(NSRect(origin: win.frame.origin, size: size), display: true)
    }
}
#endif

/// Shows all volumes in the collection, or the ones missing from my
/// collection. Mirrors MissingBooksComponent.
struct MissingBooksSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let showMissing: Bool

    @State private var missingBooks: [MissingBook] = []

    private var store: LibraryStore { model.store }

    private var dialogTitle: String {
        let name = (store.currentCollectionMetadata?.CollectionName ?? "").lowercased()
        let article = name.hasPrefix("the") ? "" : "the "
        if showMissing {
            return "Missing \(missingBooks.count) volumes from \(article)\(name) collection"
        }
        return "All volumes in \(article)\(name) collection"
    }

    var body: some View {
        NavigationStack {
            List {
                if showMissing {
                    ForEach(missingBooks) { mb in
                        missingRow(mb)
                    }
                    if missingBooks.isEmpty {
                        Text("There are no books missing in this collection.")
                    }
                } else {
                    ForEach(store.currentBookList, id: \.SeriesIndex) { bm in
                        allVolumesRow(bm)
                    }
                }
            }
            .navigationTitle(dialogTitle)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Close") { dismiss() }
                }
            }
            // Without an explicit size the List reports ~zero ideal height in a
            // macOS sheet, so the dialog opens with no visible rows.
            .frame(minWidth: 480, idealWidth: 560, minHeight: 300, idealHeight: 440)
        }
        .task {
            if showMissing { computeMissingBooks() }
        }
    }

    private func missingRow(_ mb: MissingBook) -> some View {
        HStack(spacing: 16) {
            Text(indexText(mb.SeriesIndex, mb.AltSeriesIndex))
                .frame(minWidth: 50, alignment: .leading)
            Text(mb.Title ?? "")
            Spacer()
            Text(mb.Published ?? "")
        }
    }

    private func allVolumesRow(_ bm: BookMetadata) -> some View {
        HStack(spacing: 16) {
            Text(indexText(bm.SeriesIndex, bm.AltSeriesIndex))
                .frame(minWidth: 50, alignment: .leading)
            Text(bm.Title ?? "")
            Spacer()
            if bm.Versions.count <= 1 {
                Text(bm.Versions.first?.Copyright.map { String($0) } ?? "")
            } else {
                Text("\(bm.Versions.first?.Copyright.map { String($0) } ?? "") \(bm.Versions[1].Copyright.map { String($0) } ?? "")")
            }
        }
    }

    private func indexText(_ seriesIndex: Int?, _ altSeriesIndex: Int?) -> String {
        var text = seriesIndex.map { String($0) } ?? ""
        if let alt = altSeriesIndex, alt > 0 {
            text += " [\(alt)]"
        }
        return text
    }

    /// Finds master-list volumes I don't own (books marked Replace or Discard
    /// don't count as owned).
    private func computeMissingBooks() {
        let bookList = store.currentBookList
        let owned = store.booksInCurrentCollection
        var result: [MissingBook] = []
        for b in bookList {
            if b.Versions.count > 1 {
                for version in b.Versions {
                    let found = owned.contains { myBook in
                        (!myBook.ReplaceBook || !myBook.DiscardBook) &&
                        myBook.SeriesNumber == b.SeriesIndex &&
                        myBook.Version == version.Copyright
                    }
                    if !found {
                        result.append(MissingBook(
                            Title: b.Title,
                            SeriesIndex: b.SeriesIndex,
                            AltSeriesIndex: b.AltSeriesIndex,
                            Published: version.Copyright.map { String($0) }
                        ))
                    }
                }
            } else {
                let found = owned.contains { myBook in
                    (!myBook.ReplaceBook || !myBook.DiscardBook) &&
                    myBook.SeriesNumber == b.SeriesIndex
                }
                if !found {
                    result.append(MissingBook(
                        Title: b.Title,
                        SeriesIndex: b.SeriesIndex,
                        AltSeriesIndex: b.AltSeriesIndex,
                        Published: b.Versions.first?.Copyright.map { String($0) }
                    ))
                }
            }
        }
        missingBooks = result
    }
}
