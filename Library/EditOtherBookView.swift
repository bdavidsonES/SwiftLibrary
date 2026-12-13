import SwiftUI

/// Add or edit an "other" (library) book, including authors and tags.
/// Mirrors EditOtherBookComponent.
struct EditOtherBookView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let collection: String
    let sortKey: Int?

    @State private var book: Book = Book()
    @State private var originalCollection = ""
    @State private var originalSortKey: Int?
    @State private var isSaving = false
    @State private var deleteIsDisabled = false
    @State private var isAddingNewBook = false
    @State private var showDeleteConfirm = false
    @State private var showDuplicateConfirm = false
    @State private var duplicateBookTitle = ""
    @State private var pendingReturnToBook = false
    @State private var saveError: String?
    @State private var newTagName = ""

    private var store: LibraryStore { model.store }
    private var router: AppRouter { model.router }

    private var sortedBookTags: [Tag] {
        store.sortBookTagIds(book.Tags)
    }

    private var conditions: [String] {
        store.libraryMetadata?.conditions ?? []
    }

    private var masterTags: [Tag] {
        store.libraryMetadata?.tags ?? []
    }

    private var formIsInvalid: Bool {
        book.CopyrightYearPrintYearSeriesNumberCopy == nil ||
        book.Title.isEmpty ||
        book.Authors.isEmpty ||
        book.Authors[0].Last.isEmpty ||
        book.PrintYear == nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                identitySection
                titleSection
                seriesSection
                authorsSection
                publicationSection
                photosSection
                conditionSection
                notesSection
                tagsSection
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
        .confirmationDialog(
            "Book \"\(duplicateBookTitle)\" already exists with database ID \"\(book.CopyrightYearPrintYearSeriesNumberCopy ?? 0)\". Do you wish to replace this book?",
            isPresented: $showDuplicateConfirm,
            titleVisibility: .visible
        ) {
            Button("Yes") { Task { await processSave(returnToBook: pendingReturnToBook) } }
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
        #if os(iOS)
        .iosToolbar()
        #endif
    }

    // MARK: - Form sections

    /// Fixed-width, right-aligned label column shared by every row, so all
    /// labels (including "Author(s)") and all field left edges align.
    private let labelColumnWidth: CGFloat = 150

    private func formRow<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .frame(width: labelColumnWidth, alignment: .trailing)
            content()
        }
    }

    private var identitySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            formRow("Database ID (1+ISBN)") {
                OptionalIntField(label: "", value: $book.CopyrightYearPrintYearSeriesNumberCopy)
            }
            formRow("ISBN") {
                HStack(spacing: 8) {
                    TextField("", text: $book.Isbn)
                    Button {
                        generateIdFromIsbn()
                    } label: {
                        Image(systemName: "arrow.2.circlepath")
                    }
                    .disabled(book.Isbn.isEmpty)
                }
            }
            formRow("Publisher") {
                TextField("", text: Binding(
                    get: { book.Publisher ?? "" },
                    set: { book.Publisher = $0.isEmpty ? nil : $0 }
                ))
            }
        }
    }

    private var titleSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            formRow("Title") {
                TextField("", text: $book.Title)
            }
        }
    }

    private var seriesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            formRow("Series Number") {
                OptionalIntField(label: "", value: $book.SeriesNumber, withStepper: true, maxWidth: 120)
            }
            formRow("Series Name") {
                TextField("", text: $book.SeriesName)
            }
        }
    }

    private var authorsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            formRow("Author(s)") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach($book.Authors) { $author in
                        HStack(spacing: 8) {
                            TextField("First Name", text: $author.First)
                                .frame(maxWidth: 220)
                            TextField("Last Name", text: $author.Last)
                                .frame(maxWidth: 220)
                            Button(role: .destructive) {
                                if let index = book.Authors.firstIndex(where: { $0.id == author.id }) {
                                    book.Authors.remove(at: index)
                                }
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                        }
                    }
                    Button { book.Authors.append(Author()) } label: {
                        Label("Add Author", systemImage: "plus.circle")
                    }
                }
            }
        }
    }

    private var publicationSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            formRow("Printed") {
                OptionalIntField(label: "", value: $book.PrintYear, withStepper: true, maxWidth: 120)
            }
            formRow("Hardback Edition") {
                Toggle("", isOn: $book.isHardback)
            }
        }
    }

    private var photosSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            formRow("Cover URL") {
                TextField("", text: $book.CoverUrl)
            }
        }
    }

    private var conditionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            formRow("Has Dust Jacket") {
                Toggle("", isOn: $book.HasDustJacket)
            }
            formRow("Dust Jacket Condition") {
                Picker("", selection: $book.DustJacketCondition) {
                    ForEach(conditions, id: \.self) { condition in
                        Text(condition).tag(condition)
                    }
                }
                .disabled(!book.HasDustJacket)
            }
        }
    }

    private var notesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            formRow("Notes") {
                TextField("", text: $book.Notes, axis: .vertical)
                    .lineLimit(3...8)
            }
        }
    }

    private var tagsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            FlowLayout {
                ForEach(masterTags) { tag in
                    Button {
                        toggleTag(tag)
                    } label: {
                        Text(tag.tN)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(book.Tags.contains(tag.tId) ? Color.accentColor : Color.gray.opacity(0.2), in: Capsule())
                            .foregroundStyle(book.Tags.contains(tag.tId) ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack {
                TextField("New Tag...", text: $newTagName)
                Button("Add") { addNewTag() }
                    .disabled(newTagName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private var actionsSection: some View {
        VStack(alignment: .leading, spacing: 20) {
            #if os(iOS)
            // On iPhone: Save buttons on row 1, Delete/Cancel on row 2.
            HStack(spacing: 16) {
                Button {
                    pendingReturnToBook = true
                    trySave(returnToBook: true)
                } label: {
                    Label("Save & View Book", systemImage: "bookmark.fill")
                }
                .disabled(formIsInvalid || isSaving)
                Button {
                    pendingReturnToBook = false
                    trySave(returnToBook: false)
                } label: {
                    Label("Save & View List", systemImage: "list.bullet")
                }
                .disabled(formIsInvalid || isSaving)
            }
            HStack(spacing: 16) {
                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Label("Delete", systemImage: "bookmark.slash")
                }
                .disabled(deleteIsDisabled)
                Button { cancel() } label: { Label("Cancel", systemImage: "xmark") }
            }
            #else
            HStack(spacing: 16) {
                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Label("Delete", systemImage: "bookmark.slash")
                }
                .disabled(deleteIsDisabled)
                Spacer()
                Button { cancel() } label: { Label("Cancel", systemImage: "xmark") }
                Button {
                    pendingReturnToBook = true
                    trySave(returnToBook: true)
                } label: {
                    Label("Save & View Book", systemImage: "bookmark.fill")
                }
                .disabled(formIsInvalid || isSaving)
                Button {
                    pendingReturnToBook = false
                    trySave(returnToBook: false)
                } label: {
                    Label("Save & View List", systemImage: "list.bullet")
                }
                .disabled(formIsInvalid || isSaving)
            }
            #endif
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
        } else {
            book = Book()
            book.Collection = collection
        }
        isAddingNewBook = sortKey == nil
        deleteIsDisabled = isAddingNewBook
        originalCollection = book.Collection
        originalSortKey = book.CopyrightYearPrintYearSeriesNumberCopy
    }

    /// Convert ISBN to numeric db id: '1' + ISBN (X→10, dashes removed).
    private func generateIdFromIsbn() {
        let tIsbn = "1" + book.Isbn.replacingOccurrences(of: "X", with: "10", options: .caseInsensitive)
            .replacingOccurrences(of: "-", with: "")
        book.CopyrightYearPrintYearSeriesNumberCopy = Int(tIsbn)
    }

    // MARK: - Tags

    private func toggleTag(_ tag: Tag) {
        if let index = book.Tags.firstIndex(of: tag.tId) {
            book.Tags.remove(at: index)
        } else {
            book.Tags.append(tag.tId)
        }
    }

    /// Creates a brand-new tag in the master list (bumping tagCount) and
    /// applies it to the current book.
    private func addNewTag() {
        let name = newTagName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        // Ignore if the tag name already exists in the master list.
        if store.libraryMetadata?.tags.contains(where: { $0.tN.lowercased() == name.lowercased() }) == true {
            newTagName = ""
            return
        }
        let max = (store.libraryMetadata?.tagCount ?? 0) + 1
        let tag = Tag(tId: max, tN: name)
        store.libraryMetadata?.tags.append(tag)
        store.libraryMetadata?.tagCount = max
        book.Tags.append(max)
        Task {
            try? await store.updateMetadataTagCount(max)
            try? await store.updateMetadataTags()
        }
        newTagName = ""
    }

    // MARK: - Save / delete

    private func trySave(returnToBook: Bool) {
        // When inserting a brand-new book, check whether the db key already exists.
        if isAddingNewBook,
           let id = book.CopyrightYearPrintYearSeriesNumberCopy,
           let found = store.booksInCurrentCollection.first(where: { $0.id == id }) {
            duplicateBookTitle = found.Title
            pendingReturnToBook = returnToBook
            showDuplicateConfirm = true
            return
        }
        Task { await processSave(returnToBook: returnToBook) }
    }

    private func processSave(returnToBook: Bool) async {
        isSaving = true
        saveError = nil
        defer { isSaving = false }
        let selectedCollection = store.currentCollectionMetadata?.CollectionKey ?? collection
        do {
            if originalCollection != book.Collection || originalSortKey != book.CopyrightYearPrintYearSeriesNumberCopy {
                let inserted = try await store.insertLibraryBook(book)
                if !isAddingNewBook, let originalSortKey {
                    try await store.deleteBook(collection: originalCollection, sortKey: originalSortKey)
                }
                navigate(to: inserted, returnToBook: returnToBook, collection: selectedCollection)
            } else {
                let saved = try await store.saveOtherBook(book)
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
            router.path = [.dashboard(collection: collection), .otherBook(collection: book.Collection, sortKey: key)]
        } else {
            router.showDashboard(collection)
        }
    }

    private func cancel() {
        if isAddingNewBook {
            router.showDashboard(store.currentCollectionMetadata?.CollectionKey ?? collection)
        } else if let sortKey {
            router.path = [.dashboard(collection: collection), .otherBook(collection: collection, sortKey: sortKey)]
        } else {
            dismiss()
        }
    }
}
