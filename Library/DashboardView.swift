import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Landing page: select a collection in the toolbar, see the books I own.
/// Mirrors DashboardComponent (both the series and the "other" library tables).
struct DashboardView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif

    let collectionKey: String

    @State private var filterValue = ""
    @State private var preset: PresetFilter = .none
    @State private var selectedTags: Set<Int> = []
    @State private var tagIsAnd = false
    @State private var showVolumes: Bool? = nil       // sheet: false = all titles, true = missing
    @State private var noteToShow: String? = nil      // sheet: collection note
    @State private var noteBook: Book? = nil          // sheet: per-book note
    @State private var filterTask: Task<Void, Never>?
    #if os(iOS)
    /// On iPhone the filter area can be collapsed to give the list more room.
    @State private var filterExpanded = true
    #endif

    private var store: LibraryStore { model.store }
    private var router: AppRouter { model.router }
    private var isOther: Bool { collectionKey == "O" }

    /// Shows a note: as a native window on macOS, as a sheet on iOS.
    private func showNote(_ text: String) {
        #if os(macOS)
        model.noteText = text
        openWindow(id: "note")
        #else
        noteToShow = text
        #endif
    }

    private func showBookNote(_ book: Book) {
        #if os(macOS)
        showNote(book.Notes)
        #else
        noteBook = book
        #endif
    }

    var body: some View {
        Backdrop(collectionKey: collectionKey) {
            if store.isLoadingCollection {
                loadingView("Retrieving collection...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if collectionKey.isEmpty {
                Text("Select a collection at the upper right.")
                    .font(.title2)
                    .pageFrame()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding()
            } else {
                // List is the top-level scroll container (a List nested inside a
                // ScrollView collapses/misreports its height on macOS, which made
                // the last row impossible to scroll fully into view).
                VStack(spacing: 0) {
                    headerSection
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                    List {
                    Section(header: tableHeader) {
                        ForEach(visibleBooks) { book in
                            Group {
                                if isOther {
                                    otherRow(book)
                                } else {
                                    seriesRow(book)
                                }
                            }
                            .padding(.vertical, 6)
                            .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8))
                            .listRowBackground(adaptiveCardBackground.opacity(0.6))
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .refreshable {
                    if !collectionKey.isEmpty {
                        await store.loadCollection(collectionKey)
                    }
                }
                }
            }
        }
        .navigationBarBackButtonHidden()
        .task(id: collectionKey) {
            // Restore filter/preset retained in the store, then load the collection.
            preset = store.presetFilter
            filterValue = store.filterValue
            if collectionKey.isEmpty { return }
            if store.libraryMetadata == nil {
                try? await store.fetchLibraryMetadata()
            }
            await store.loadCollection(collectionKey)
        }
        .sheet(item: Binding(get: { showVolumes.map { VolumesSheetData(showMissing: $0) } }, set: { showVolumes = $0?.showMissing })) { data in
            MissingBooksSheet(showMissing: data.showMissing)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sheet(item: Binding(get: { noteToShow.map { NoteSheetData(text: $0) } }, set: { noteToShow = $0?.text })) { data in
            NoteSheet(text: data.text)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sheet(item: Binding(get: { noteBook.map { BookNoteData(book: $0) } }, set: { noteBook = $0?.book })) { data in
            NoteSheet(text: data.book.Notes)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onChange(of: filterValue) { _, _ in debounceFilter() }
        #if os(iOS)
        .navigationTitle("Brian's Library")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { iosToolbar }
        #endif
    }

    #if os(iOS)
    /// Toolbar items for iOS nav bar.
    @ToolbarContentBuilder
    private var iosToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                model.store.selectedCollection = model.router.rootCollection
                model.router.showDashboard(model.router.rootCollection)
            } label: {
                Image(systemName: "book")
                    .font(.system(size: 18, weight: .bold))
            }
        }
        if let collections = store.libraryMetadata?.collections, !collections.isEmpty {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Select a collection") {
                        model.store.selectedCollection = ""
                        model.router.showDashboard("")
                    }
                    .disabled(model.store.selectedCollection.isEmpty)
                    ForEach(collections) { coll in
                        Button(coll.CollectionName) {
                            model.store.selectedCollection = coll.CollectionKey
                            model.router.showDashboard(coll.CollectionKey)
                        }
                    }
                } label: {
                    Label(
                        model.store.selectedCollection.isEmpty
                            ? "Collection"
                            : (collections.first { $0.CollectionKey == model.store.selectedCollection }?.CollectionName ?? "Collection"),
                        systemImage: "folder"
                    )
                }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                model.auth.toggleEditing()
            } label: {
                Image(systemName: model.auth.editMode ? "pencil" : "pencil.slash")
                    .font(.system(size: 18, weight: .bold))
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            if model.auth.isAuthenticated {
                Button {
                    Task { await model.signOut() }
                } label: {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .font(.system(size: 18, weight: .bold))
                }
            } else {
                Button {
                    Task { await model.signIn() }
                } label: {
                    Image(systemName: "rectangle.portrait.and.arrow.left")
                        .font(.system(size: 18, weight: .bold))
                }
            }
        }
    }
    #endif

    // MARK: - Filter field (shown in the header, left of the Presets picker)

    private var filterField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Filter", text: $filterValue)
                .textFieldStyle(.plain)
            if !filterValue.isEmpty {
                Button {
                    filterValue = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        #if os(macOS)
        .background(Color(nsColor: .textBackgroundColor))
        #else
        .background(Color(uiColor: .secondarySystemBackground))
        #endif
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    // MARK: - Header (filter, presets/tags, links, counts, actions)

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 8) {
                        filterField
                            .frame(maxWidth: 240)
                        if isOther {
                            Toggle(isOn: $tagIsAnd) {
                                Text(tagIsAnd ? "&" : "||")
                            }
                            .toggleStyle(.button)
                            .frame(maxWidth: 80)
                        }
                        #if os(iOS)
                        if isOther {
                            Button {
                                withAnimation { filterExpanded.toggle() }
                            } label: {
                                Image(systemName: filterExpanded ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 14, weight: .bold))
                            }
                            .buttonStyle(.plain)
                        }
                        #endif
                        if !isOther {
                            // Menu with a custom label: "Presets" sits 4pt from
                            // the current selection, 8pt from the filter box.
                            Menu {
                                ForEach(PresetFilter.allCases) { p in
                                    Button(p.label) { preset = p }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text("Presets")
                                        .foregroundStyle(.secondary)
                                    Text(preset.label)
                                }
                            }
                            .onChange(of: preset) { _, _ in store.presetFilter = preset }
                        }
                    }
                    #if os(iOS)
                    if isOther && filterExpanded {
                        tagFilterSection
                    }
                    #else
                    if isOther {
                        tagFilterSection
                    }
                    #endif
                }
                Spacer()
                if let coll = store.currentCollectionMetadata, !coll.Urls.isEmpty {
                    Menu {
                        ForEach(coll.Urls, id: \.urlHref) { link in
                            if let href = link.urlHref, let url = URL(string: href) {
                                Link(link.urlName ?? href, destination: url)
                            }
                        }
                    } label: {
                        Image(systemName: "link")
                    }
                }
            }

            if let coll = store.currentCollectionMetadata {
                #if os(iOS)
                // On iPhone stack text and buttons vertically to avoid overlap.
                // Missing is pushed to the trailing edge via Spacer.
                // When collapsed, hide this entire block.
                if filterExpanded {
                    VStack(alignment: .leading, spacing: 8) {
                        headerInfoText(coll)
                        HStack(spacing: 8) {
                            headerActionButtons(coll, missingTrailing: true)
                        }
                    }
                }
                #else
                // Buttons bottom-aligned with the More button to save vertical space.
                HStack(alignment: .bottom, spacing: 16) {
                    headerInfoText(coll)
                    Spacer()
                    HStack(spacing: 8) {
                        headerActionButtons(coll)
                    }
                }
                #endif
            }
        }
        .padding()
        .background(darkModeAdjusted(headerColor(for: collectionKey), colorScheme), in: RoundedRectangle(cornerRadius: 8))
    }

    /// Info text block in the header (author, counts, More button).
    private func headerInfoText(_ coll: CollectionMetadata) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if !isOther {
                Text("Author:  \(coll.Author)").foregroundStyle(.secondary)
                if let start = coll.StartingYear, let end = coll.EndingYear {
                    Text("Series ran from \(start) to \(end)").foregroundStyle(.secondary)
                }
                if let start = coll.StartingRevisionYear, let end = coll.EndingRevisionYear {
                    Text("Original stories revised from \(start) to \(end).").foregroundStyle(.secondary)
                }
            }
            Text("\(store.booksInCurrentCollection.count) book\(store.booksInCurrentCollection.count == 1 ? "" : "s") in my collection \(visibleRowsText)")
                .foregroundStyle(.secondary)
            if isOther {
                Text("\(firstEditionCount) first editions").foregroundStyle(.secondary)
            } else {
                Text("\(originalStoryCount) original stories, \(firstEditionCount) first editions").foregroundStyle(.secondary)
            }
            if !coll.Note.isEmpty {
                Button("More") { showNote(coll.Note) }
            }
        }
    }

    /// Action buttons in the header (Add, titles count, Missing).
    private func headerActionButtons(_ coll: CollectionMetadata, missingTrailing: Bool = false) -> some View {
        Group {
            if model.auth.editMode {
                Button {
                    store.presetFilter = preset
                    store.filterValue = filterValue
                    router.addBook(collection: collectionKey)
                } label: { Label("Add", systemImage: "plus") }
            }
            if !isOther {
                Button("\(coll.TitleCount) titles") { showVolumes = false }
                if missingTrailing { Spacer() }
                Button("Missing") { showVolumes = true }
            }
        }
    }

    private var tagFilterSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let tags = store.libraryMetadata?.tags {
                FlowLayout {
                    ForEach(tags) { tag in
                        Button {
                            if selectedTags.contains(tag.tId) {
                                selectedTags.remove(tag.tId)
                            } else {
                                selectedTags.insert(tag.tId)
                            }
                        } label: {
                            Text(tag.tN)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(selectedTags.contains(tag.tId) ? Color.accentColor : Color.gray.opacity(0.2), in: Capsule())
                                .foregroundStyle(selectedTags.contains(tag.tId) ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Book list

    /// Column header row, mirroring the mat-table header row in the Angular
    /// dashboard (sticky). Columns line up with seriesRow/otherRow.
    private var tableHeader: some View {
        VStack(spacing: 0) {
            Group {
                if isOther {
                    // Other table: Author 30%, Series 30%, Title 40% of the
                    // flexible width; No./Pub/icons fixed.
                    WeightedHStack(spacing: 12, weights: otherColumnWeights) {
                        Text("No.")
                            .frame(width: 30, alignment: .leading)
                        Text("Author")
                        Text("Series")
                        Text("Title")
                        Text("Pub")
                            .frame(width: 50, alignment: .trailing)
                        Color.clear.frame(width: 30)          // notes column
                        if model.auth.editMode {
                            Color.clear.frame(width: 30)      // edit column
                        }
                    }
                } else {
                    HStack(alignment: .center, spacing: 12) {
                        Text("No.")
                            .frame(width: 30, alignment: .leading)
                        Text("Title")
                            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                        Text("Pub(Rev) | Printed")
                            .frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing)
                        Image(systemName: "arrow.trianglehead.2.clockwise.rotate.90")  // replace book
                            .frame(width: 30)
                        Image(systemName: "trash.fill")      // discard book
                            .frame(width: 30)
                        Color.clear.frame(width: 30)          // notes column
                        if model.auth.editMode {
                            Image(systemName: "pencil")       // edit column
                                .frame(width: 30)
                        }
                    }
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.vertical, 4)
            .padding(.horizontal, 8)
            Divider()
        }
        .background(adaptiveCardBackground.opacity(0.95))
    }

    /// Symbols shown after the title in series rows.
    private func seriesSymbols(_ book: Book) -> some View {
        Group {
            if !book.CoverUrl.isEmpty { Image(systemName: "photo").foregroundStyle(.brown).help("Has cover photo") }
            if book.HasDustJacket { Image(systemName: "book.closed").foregroundStyle(.brown).help("Has dust jacket") }
            if book.OnOrder { Image(systemName: "cart").foregroundStyle(.brown).help("Ordered") }
            if store.isOriginalStory(book, store.bookMetadata(for: book)) {
                BadgeView(text: "O", color: .indigo).help("Original story")
            }
            if store.isFirstEdition(book, store.bookMetadata(for: book)) {
                BadgeView(text: "F", color: .purple).help("First edition")
            }
        }
    }

    /// Symbols shown after the title in "other" rows.
    private func otherSymbols(_ book: Book) -> some View {
        Group {
            if book.HasDustJacket { Image(systemName: "book.closed").foregroundStyle(.brown).help("Has dust jacket") }
            if !book.isHardback { Image(systemName: "doc.plaintext").foregroundStyle(.brown).help("Paperback edition") }
            if store.hasFirstEditionTag(book) { BadgeView(text: "F", color: .purple).help("First edition") }
            Text(language(of: book)).foregroundStyle(.brown).font(.caption).help("Language")
        }
    }

    private func seriesRow(_ book: Book) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(seriesNumberText(book))
                .frame(width: 30, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                #if os(iOS)
                Button { openBook(book) } label: {
                    Text(bookTitle(book))
                        .foregroundStyle(.primary)
                        .fontWeight(.medium)
                }
                .buttonStyle(.plain)
                HStack(spacing: 8) {
                    seriesSymbols(book)
                }
                #else
                HStack(spacing: 8) {
                    Button { openBook(book) } label: {
                        Text(bookTitle(book))
                            .foregroundStyle(.primary)
                            .fontWeight(.medium)
                    }
                    .buttonStyle(.plain)
                    seriesSymbols(book)
                }
                #endif
            }
            // Title is the only flexible column; Col3 and the icon columns are
            // fixed width so every column starts at the same x in every row.
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            // Col3 flexible like Col2: plain Text (not a Button) so the cell
            // wraps within its share of the flexible space.
            Text("\(bookVersions(book)) | \(book.PrintYear.map { String($0) } ?? "")\(book.PrintRun ?? "")")
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing)
                .onTapGesture { openBook(book) }
            // Fixed-width columns (30pt each) — the base Color.clear is always
            // present so the slot reserves its space even when there is no icon;
            // the icon/button is overlaid only when it exists.
            Color.clear
                .frame(width: 30, height: 18)
                .overlay(alignment: .center) {
                    if book.ReplaceBook { Image(systemName: "checkmark") }
                }
            Color.clear
                .frame(width: 30, height: 18)
                .overlay(alignment: .center) {
                    if book.DiscardBook { Image(systemName: "trash") }
                }
            Color.clear
                .frame(width: 30, height: 18)
                .overlay(alignment: .center) {
                    if !book.Notes.isEmpty {
                        Button { showBookNote(book) } label: { Image(systemName: "doc.text") }
                            .buttonStyle(.plain)
                    }
                }
            if model.auth.editMode {
                Color.clear
                    .frame(width: 30, height: 18)
                    .overlay(alignment: .center) {
                        Button { router.editBook(book) } label: { Image(systemName: "pencil") }
                            .buttonStyle(.plain)
                    }
            }
        }
    }

    /// Column weights for the Other table: No. and Pub/icons fixed (0),
    /// Author 30%, Series 30%, Title 40% of the flexible width.
    private var otherColumnWeights: [CGFloat] {
        model.auth.editMode ? [0, 0.30, 0.30, 0.40, 0, 0, 0] : [0, 0.30, 0.30, 0.40, 0, 0]
    }

    private func otherRow(_ book: Book) -> some View {
        WeightedHStack(spacing: 12, weights: otherColumnWeights) {
            Text(book.SeriesNumber.map { String($0) } ?? "")
                .frame(width: 30, alignment: .leading)
            Button { openOtherBook(book) } label: {
                Text(store.authorsDisplay(book)).foregroundStyle(.primary)
            }
            .buttonStyle(.plain)
            Button { openOtherBook(book) } label: {
                Text(book.SeriesName).foregroundStyle(.primary)
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 2) {
                #if os(iOS)
                Button { openOtherBook(book) } label: {
                    Text(bookTitle(book)).foregroundStyle(.primary).fontWeight(.medium)
                }
                .buttonStyle(.plain)
                HStack(spacing: 8) {
                    otherSymbols(book)
                }
                #else
                HStack(spacing: 8) {
                    Button { openOtherBook(book) } label: {
                        Text(bookTitle(book)).foregroundStyle(.primary).fontWeight(.medium)
                    }
                    .buttonStyle(.plain)
                    otherSymbols(book)
                }
                #endif
            }
            Text(book.PrintYear.map { String($0) } ?? "")
                .frame(width: 50, alignment: .trailing)
            // Fixed-width icon columns — always reserved, icon overlaid when present.
            Color.clear
                .frame(width: 30, height: 18)
                .overlay(alignment: .center) {
                    if !book.Notes.isEmpty {
                        Button { showBookNote(book) } label: { Image(systemName: "doc.text") }
                            .buttonStyle(.plain)
                    }
                }
            if model.auth.editMode {
                Color.clear
                    .frame(width: 30, height: 18)
                    .overlay(alignment: .center) {
                        Button { router.editOtherBook(book) } label: { Image(systemName: "pencil") }
                            .buttonStyle(.plain)
                    }
            }
        }
    }

    // MARK: - Filtering / presets

    private var visibleBooks: [Book] {
        var result = store.booksInCurrentCollection
        if isOther {
            if !selectedTags.isEmpty {
                result = result.filter { book in
                    if book.Tags.isEmpty { return false }
                    if tagIsAnd {
                        return selectedTags.allSatisfy { book.Tags.contains($0) }
                    }
                    return selectedTags.contains { book.Tags.contains($0) }
                }
            }
        } else {
            switch preset {
            case .none: break
            case .original:
                result = result.filter { store.isOriginalStory($0, store.bookMetadata(for: $0)) }
            case .firstEdition:
                result = result.filter { isFirstEdition($0) }
            case .replaceBook:
                result = result.filter { $0.ReplaceBook }
            case .discardBook:
                result = result.filter { $0.DiscardBook }
            case .onOrder:
                result = result.filter { $0.OnOrder }
            }
        }
        let f = filterValue.trimmingCharacters(in: .whitespaces).lowercased()
        if !f.isEmpty {
            result = result.filter { searchable($0).contains(f) }
        }
        return result
    }

    private var visibleRowsText: String {
        let f = filterValue.trimmingCharacters(in: .whitespaces)
        let count = visibleBooks.count
        if f.isEmpty && preset == .none && selectedTags.isEmpty { return "" }
        if count == 0 { return "" }
        return "(\(count) match\(count == 1 ? "es" : "") the filter)"
    }

    private func debounceFilter() {
        filterTask?.cancel()
        filterTask = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            store.filterValue = filterValue
        }
    }

    // MARK: - Computed display helpers

    private var originalStoryCount: Int {
        store.booksInCurrentCollection.filter { store.isOriginalStory($0, store.bookMetadata(for: $0)) }.count
    }

    private var firstEditionCount: Int {
        if isOther {
            let feId = store.firstEditionTagId
            return store.booksInCurrentCollection.filter { $0.Tags.contains(feId) }.count
        }
        return store.booksInCurrentCollection.filter { isFirstEdition($0) }.count
    }

    private func isFirstEdition(_ book: Book) -> Bool {
        if isOther { return book.isFirstEdition }
        return store.isFirstEdition(book, store.bookMetadata(for: book))
    }

    private func bookTitle(_ book: Book) -> String {
        if !book.Title.isEmpty { return book.Title }
        return store.bookMetadata(for: book).Title ?? ""
    }

    private func seriesNumberText(_ book: Book) -> String {
        var text = book.SeriesNumber.map { String($0) } ?? ""
        let alt = store.bookMetadata(for: book).AltSeriesIndex ?? 0
        if alt > 0 { text += " [\(alt)]" }
        return text
    }

    private func bookVersions(_ book: Book) -> String {
        let bm = store.bookMetadata(for: book)
        var versions = bm.Versions.first?.Copyright.map { String($0) } ?? ""
        if bm.Versions.count > 1, let second = bm.Versions[1].Copyright {
            versions += "(\(second))"
        }
        return versions
    }

    private func language(of book: Book) -> String {
        for tagId in book.Tags {
            if let tag = store.langTags.first(where: { $0.tId == tagId }), tag.tN.hasPrefix("Lang:") {
                return String(tag.tN.dropFirst(5))
            }
        }
        return ""
    }

    private func searchable(_ b: Book) -> String {
        let bm = store.bookMetadata(for: b)
        return [
            b.Title, bm.Title ?? "", b.SeriesName, b.tempAuthors, store.authorsDisplay(b),
            b.Isbn, b.Publisher ?? "", b.Notes,
            b.PrintYear.map { String($0) } ?? "", b.SeriesNumber.map { String($0) } ?? "",
            bookVersions(b),
        ].joined(separator: " ").lowercased()
    }

    private func openBook(_ book: Book) {
        store.presetFilter = preset
        store.filterValue = filterValue
        router.openBook(book)
    }

    private func openOtherBook(_ book: Book) {
        store.presetFilter = preset
        store.filterValue = filterValue
        router.openOtherBook(book)
    }

    private func loadingView(_ message: String) -> some View {
        HStack(spacing: 8) {
            Text(message)
            ProgressView()
                .controlSize(.small)
        }
        .pageFrame()
    }
}

// MARK: - Sheet payloads

private struct NoteSheetData: Identifiable {
    let id = UUID()
    let text: String
}

private struct BookNoteData: Identifiable {
    let id: Int
    var book: Book
    init(book: Book) { self.id = book.id; self.book = book }
}
