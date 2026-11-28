import SwiftUI

/// Add or edit a series book. Mirrors EditBookComponent.
///
/// If any of the SortKey attributes change, the existing record must be
/// deleted and a new one inserted, since they comprise the compound key:
/// SortKey = 1 + 2-digit series number + 2-digit copy number + copyright year.
struct EditBookView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let collection: String
    let sortKey: Int?

    @State private var book: Book = Book()
    @State private var bookMetadata: BookMetadata = BookMetadata()
    @State private var listToFlapMetadata: BookMetadata = BookMetadata()
    @State private var listToInsideMetadata: BookMetadata = BookMetadata()
    @State private var listToBackMetadata: BookMetadata = BookMetadata()
    @State private var originalCollection = ""
    @State private var originalSortKey: Int?
    @State private var isSaving = false
    @State private var deleteIsDisabled = false
    @State private var isAddingNewBook = false
    @State private var showDeleteConfirm = false
    @State private var saveError: String?
    @State private var didLoad = false

    private var store: LibraryStore { model.store }
    private var router: AppRouter { model.router }

    private var bannerText: String {
        let name = store.currentCollectionMetadata?.CollectionName ?? collection
        return isAddingNewBook
            ? "Add a new book to the \(name) collection"
            : "Editing the \(name) collection"
    }

    private var conditions: [String] {
        store.libraryMetadata?.conditions ?? []
    }

    private var frontispieceTypes: [String] {
        store.libraryMetadata?.frontispiece ?? []
    }

    private var covers: [Cover] {
        store.currentCollectionMetadata?.Covers ?? []
    }

    private var endpapers: [Endpaper] {
        store.currentCollectionMetadata?.Endpapers ?? []
    }

    private var spines: [Spine] {
        store.currentCollectionMetadata?.Spines ?? []
    }

    var body: some View {
        ScrollView {
            Form {
                Text(bannerText).font(.title2)
                identitySection
                titleSection
                datesSection
                listsToSection
                coverSection
                physicalSection
                contentsSection
                flagsSection
                notesSection
                actionsSection
            }
            .padding()
        }
        .navigationTitle(isAddingNewBook ? "New book" : "Edit book")
        .navigationBarBackButtonHidden()
        .task(id: sortKey) { load() }
        .confirmationDialog("Are you sure you want to delete this book?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Yes", role: .destructive) { Task { await deleteBook() } }
            Button("No", role: .cancel) {}
        }
        .alert("Save failed", isPresented: Binding(
            get: { saveError != nil },
            set: { if !$0 { saveError = nil } }
        )) {
            Button("OK") { saveError = nil }
        } message: {
            Text(saveError ?? "")
        }
    }

    // MARK: - Form sections

    private var identitySection: some View {
        Section("Identity") {
            Text("Database ID: \(databaseSortKey())")
            OptionalIntField(label: "Series Number", value: $book.SeriesNumber)
                .onChange(of: book.SeriesNumber) { _, _ in
                    guard didLoad else { return }
                    setNextCopyNumber()
                    refreshBookMetadata()
                }
            OptionalIntField(label: "Copy", value: $book.BookCopy)
            TextField("ISBN", text: $book.Isbn)
        }
    }

    private var titleSection: some View {
        Section("Title") {
            Text(bookMetadata.Title ?? "")
                .font(.headline)
            if let version = book.Version {
                Text("by \(bookAuthor(version))")
            }
            if let coll = store.currentCollectionMetadata,
               let start = coll.StartingYear, let end = coll.EndingYear {
                Text("Series ran from \(start) to \(end)")
            }
            HStack(spacing: 8) {
                if store.isOriginalStory(book, bookMetadata) {
                    BadgeView(text: "O", color: .indigo)
                }
                if store.isFirstEdition(book, bookMetadata) {
                    BadgeView(text: "F", color: .purple)
                }
            }
        }
    }

    private var datesSection: some View {
        Section("Dates") {
            Picker("Copyright", selection: Binding(
                get: { book.Version },
                set: { book.Version = $0 }
            )) {
                ForEach(bookMetadata.Versions, id: \.Copyright) { version in
                    Text(version.Copyright.map { String($0) } ?? "").tag(version.Copyright)
                }
            }
            .onChange(of: book.Version) { _, _ in
                guard didLoad else { return }
                setNextCopyNumber()
                refreshBookMetadata()
                _ = databaseSortKey()
            }
            OptionalIntField(label: "Printed", value: $book.PrintYear)
            TextField("Print Run", text: Binding(
                get: { book.PrintRun ?? "" },
                set: { book.PrintRun = $0.isEmpty ? nil : $0 }
            ))
            Toggle("Override Print Date", isOn: $book.OverridePrintDate)
            Toggle("First Revised Edition", isOn: $book.FirstRevisedEdition)
        }
    }

    private var listsToSection: some View {
        Section("Lists To") {
            listToField("Lists To DJ Flap", value: $book.ListToFlap, metadata: listToFlapMetadata, which: .flap)
            TextField("Flap List URL", text: $book.FlapPhotoUrl)
            listToField("Lists To Inside", value: $book.ListToInside, metadata: listToInsideMetadata, which: .inside)
            TextField("Inside List URL", text: $book.InsidePhotoUrl)
            listToField("Lists To Back", value: $book.ListToBack, metadata: listToBackMetadata, which: .back)
            TextField("Back List URL", text: $book.BackPhotoUrl)
        }
    }

    private var coverSection: some View {
        Section("Cover") {
            Picker("Cover Color", selection: $book.CoverKey) {
                ForEach(covers, id: \.Key) { cover in
                    Text(cover.Cover ?? "").tag(cover.Key ?? "")
                }
            }
            Picker("Cover Condition", selection: $book.CoverCondition) {
                ForEach(conditions, id: \.self) { condition in
                    Text(condition).tag(condition)
                }
            }
            OptionalIntField(label: "Art Year", value: $book.DustJacketArtYear)
            TextField("Cover URL", text: $book.CoverUrl)
        }
    }

    private var physicalSection: some View {
        Section("Physical") {
            Picker("Endpaper", selection: $book.Endpaper) {
                ForEach(endpapers, id: \.Key) { endpaper in
                    Text(endpaper.Endpaper ?? "").tag(endpaper.Key ?? "")
                }
            }
            Picker("Spine", selection: $book.Spine) {
                ForEach(spines, id: \.Key) { spine in
                    Text(spine.Spine ?? "").tag(spine.Key ?? "")
                }
            }
            Toggle("Has Dust Jacket", isOn: $book.HasDustJacket)
            Picker("Dust Jacket Condition", selection: $book.DustJacketCondition) {
                ForEach(conditions, id: \.self) { condition in
                    Text(condition).tag(condition)
                }
            }
            .disabled(!book.HasDustJacket)
        }
    }

    private var contentsSection: some View {
        Section("Contents") {
            OptionalIntField(label: "Images", value: Binding(
                get: { book.ImageCount },
                set: { book.ImageCount = $0 ?? 1 }
            ))
            Picker("Image type", selection: $book.FrontispieceType) {
                ForEach(frontispieceTypes, id: \.self) { type in
                    Text(type).tag(type)
                }
            }
            OptionalIntField(label: "Chapters", value: Binding(
                get: { book.Chapters },
                set: { book.Chapters = $0 ?? 0 }
            ))
        }
    }

    private var flagsSection: some View {
        Section("Flags") {
            Toggle("Replace", isOn: $book.ReplaceBook)
            Toggle("Discard", isOn: $book.DiscardBook)
            Toggle("On Order", isOn: $book.OnOrder)
        }
    }

    private var notesSection: some View {
        Section("Notes") {
            TextField("Notes", text: $book.Notes, axis: .vertical)
                .lineLimit(3...8)
        }
    }

    private var actionsSection: some View {
        Section {
            HStack(spacing: 16) {
                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Label("Delete", systemImage: "bookmark.slash")
                }
                .disabled(deleteIsDisabled)
                Spacer()
                Button { cancel() } label: { Label("Cancel", systemImage: "xmark") }
                Button { Task { await save(returnToBook: true) } } label: {
                    Label("Save & book", systemImage: "bookmark.fill")
                }
                Button { Task { await save(returnToBook: false) } } label: {
                    Label("Save & list", systemImage: "list.bullet")
                }
                .disabled(isSaving)
            }
            if isSaving {
                HStack(spacing: 8) { Text("Updating..."); ProgressView().controlSize(.small) }
            }
        }
    }

    // MARK: - Logic

    private func load() {
        if store.libraryMetadata == nil {
            router.showDashboard(collection)
            return
        }
        if store.currentCollectionMetadata?.CollectionKey != collection {
            Task { await store.loadCollection(collection) }
        }
        if let sortKey,
           let found = store.booksInCurrentCollection.first(where: { $0.id == sortKey }) {
            book = found
            if book.Version == nil { book.Version = 0 }
        } else {
            book = Book()
            book.Collection = collection
        }
        isAddingNewBook = sortKey == nil
        deleteIsDisabled = isAddingNewBook
        originalCollection = book.Collection
        originalSortKey = book.CopyrightYearPrintYearSeriesNumberCopy
        refreshBookMetadata()
        if let flap = book.ListToFlap { listToFlapMetadata = store.bookMetadataForIndex(flap); book.ListToFlap = listToFlapMetadata.SeriesIndex }
        if let inside = book.ListToInside { listToInsideMetadata = store.bookMetadataForIndex(inside); book.ListToInside = listToInsideMetadata.SeriesIndex }
        if let back = book.ListToBack { listToBackMetadata = store.bookMetadataForIndex(back); book.ListToBack = listToBackMetadata.SeriesIndex }
        didLoad = true
    }

    private func listToField(_ label: String, value: Binding<Int?>, metadata: BookMetadata, which: ListTo) -> some View {
        VStack(alignment: .leading) {
            OptionalIntField(label: label, value: value)
                .onChange(of: value.wrappedValue) { _, newValue in
                    guard didLoad else { return }
                    getBookNameForIndex(newValue, which)
                }
            if let title = metadata.Title {
                Text(title).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func refreshBookMetadata() {
        bookMetadata = store.currentBookList.first { $0.SeriesIndex == book.SeriesNumber } ?? BookMetadata()
    }

    private func getBookNameForIndex(_ seriesIndex: Int?, _ which: ListTo) {
        guard let seriesIndex else { return }
        let meta = store.bookMetadataForIndex(seriesIndex)
        switch which {
        case .flap:
            listToFlapMetadata = meta
            book.ListToFlap = meta.SeriesIndex
        case .inside:
            listToInsideMetadata = meta
            book.ListToInside = meta.SeriesIndex
        case .back:
            listToBackMetadata = meta
            book.ListToBack = meta.SeriesIndex
        }
        setPrintDate()
    }

    /// Print date is the copyright date of the latest book listed on the flap,
    /// inside page or back cover.
    private func setPrintDate() {
        if book.OverridePrintDate { return }
        var metaData = [listToFlapMetadata, listToInsideMetadata, listToBackMetadata]
        metaData.sort { ($0.SeriesIndex ?? 0) > ($1.SeriesIndex ?? 0) }
        guard let latest = metaData.first, let latestIndex = latest.SeriesIndex, latestIndex != 0 else { return }
        if latestIndex > (book.SeriesNumber ?? 0) {
            if bookMetadata.Versions.count > 1 {
                let pos = bookMetadata.Versions.firstIndex { $0.Copyright == book.Version } ?? -1
                if pos >= 0, latest.Versions.count >= pos + 1 {
                    book.PrintYear = latest.Versions[pos].Copyright ?? 0
                } else {
                    book.PrintYear = latest.Versions.first?.Copyright ?? 0
                }
            } else {
                book.PrintYear = latest.Versions.first?.Copyright ?? 0
            }
        } else {
            book.PrintYear = book.Version
        }
    }

    /// DynamoDB SortKey: 1 + 2-digit series number + 2-digit copy number + copyright year.
    @discardableResult
    private func databaseSortKey() -> Int {
        var series = String(book.SeriesNumber ?? 0)
        if series.count == 1 { series = "0" + series }
        var copy = String(book.BookCopy ?? 1)
        if copy.count == 1 { copy = "0" + copy }
        let sk = Int("1" + series + copy + String(book.Version ?? 0)) ?? 0
        book.CopyrightYearPrintYearSeriesNumberCopy = sk
        return sk
    }

    /// Sets the next available copy number for the current series number.
    private func setNextCopyNumber() {
        guard let seriesNumber = book.SeriesNumber else {
            book.BookCopy = 1
            return
        }
        book.BookCopy = findNextCopyNumber(seriesNumber: seriesNumber, copy: 1)
    }

    private func findNextCopyNumber(seriesNumber: Int, copy: Int) -> Int {
        let exists = store.booksInCurrentCollection.contains {
            $0.SeriesNumber == seriesNumber && $0.BookCopy == copy
        }
        return exists ? findNextCopyNumber(seriesNumber: seriesNumber, copy: copy + 1) : copy
    }

    private func bookAuthor(_ version: Int) -> String {
        var result = bookMetadata.Versions.first { $0.Copyright == version }?.Author ?? ""
        let collAuthor = store.currentCollectionMetadata?.Author ?? ""
        if result != collAuthor {
            result += " as \(collAuthor)"
        }
        return result
    }

    private func save(returnToBook: Bool) async {
        isSaving = true
        saveError = nil
        defer { isSaving = false }
        _ = databaseSortKey()
        let selectedCollection = store.currentCollectionMetadata?.CollectionKey ?? collection
        do {
            // If the collection or sort key changed, insert a new record and delete the old one.
            if originalCollection != book.Collection || originalSortKey != book.CopyrightYearPrintYearSeriesNumberCopy {
                let inserted = try await store.insertBook(book)
                if !isAddingNewBook, let originalSortKey {
                    try await store.deleteBook(collection: originalCollection, sortKey: originalSortKey)
                }
                navigate(to: inserted, returnToBook: returnToBook, collection: selectedCollection)
            } else {
                let saved = try await store.saveBook(book)
                navigate(to: saved, returnToBook: returnToBook, collection: selectedCollection)
            }
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func deleteBook() async {
        guard let sortKey = book.CopyrightYearPrintYearSeriesNumberCopy ?? originalSortKey else { return }
        isSaving = true
        saveError = nil
        defer { isSaving = false }
        do {
            try await store.deleteBook(collection: book.Collection, sortKey: sortKey)
            router.showDashboard(store.currentCollectionMetadata?.CollectionKey ?? collection)
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func navigate(to book: Book, returnToBook: Bool, collection: String) {
        let key = book.CopyrightYearPrintYearSeriesNumberCopy ?? 0
        if returnToBook {
            router.path = [.dashboard(collection: collection), .book(collection: book.Collection, sortKey: key)]
        } else {
            router.showDashboard(collection)
        }
    }

    private func cancel() {
        if isAddingNewBook {
            router.showDashboard(store.currentCollectionMetadata?.CollectionKey ?? collection)
        } else if let sortKey {
            router.path = [.dashboard(collection: collection), .book(collection: collection, sortKey: sortKey)]
        } else {
            dismiss()
        }
    }
}
