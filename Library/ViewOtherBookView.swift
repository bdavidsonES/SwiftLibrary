import SwiftUI

/// View an "other" (library) book. Mirrors ViewOtherBookComponent.
struct ViewOtherBookView: View {
    @Environment(AppModel.self) private var model

    let collection: String
    let sortKey: Int

    @State private var book: Book = Book()
    @State private var isLoading = true
    @State private var currentPhotoUrl: URL?
    @State private var sortedBookTags: [Tag] = []

    private var store: LibraryStore { model.store }
    private let isbnLookupUrl = "https://openlibrary.org/isbn/"

    var body: some View {
        Backdrop(collectionKey: collection) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if isLoading {
                        HStack(spacing: 8) { Text("Retrieving book..."); ProgressView().controlSize(.small) }
                            .pageFrame()
                    } else {
                        headerSection
                        detailsSection
                        tagsSection
                        prevNextSection
                    }
                }
                .padding()
            }
        }
        .navigationTitle(book.Title)
        .navigationBarBackButtonHidden()
        .task(id: sortKey) { await load() }
        #if os(iOS)
        .iosToolbar()
        #endif
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        if store.libraryMetadata == nil {
            try? await store.fetchLibraryMetadata()
        }
        if store.booksInCurrentCollection.isEmpty || store.currentCollectionMetadata?.CollectionKey != collection {
            await store.loadCollection(collection)
        }
        if let found = store.booksInCurrentCollection.first(where: { $0.id == sortKey }) {
            book = found
        } else if let fetched = try? await store.fetchBook(collection: collection, sortKey: sortKey) {
            book = fetched
        } else {
            book = Book()
        }
        sortedBookTags = store.sortBookTagIds(book.Tags)
        showPhoto(book.CoverUrl)
    }

    private var headerSection: some View {
        #if os(iOS)
        // On iPhone: number on row 1, title on row 2, author on row 3.
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 8) {
                if let seriesNumber = book.SeriesNumber {
                    Text(String(seriesNumber)).font(.largeTitle)
                } else {
                    Image(systemName: "bookmark").font(.largeTitle)
                }
                Spacer()
            }
            HStack(spacing: 4) {
                Text(book.Title).font(.title2)
                if model.auth.editMode {
                    Button { model.router.editOtherBook(book) } label: { Image(systemName: "pencil") }
                        .buttonStyle(.plain)
                }
            }
            Text("by \(store.authorsDisplay(book))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .background(headerColor(for: collection), in: RoundedRectangle(cornerRadius: 8))
        #else
        HStack(alignment: .top) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let seriesNumber = book.SeriesNumber {
                    Text(String(seriesNumber)).font(.largeTitle)
                } else {
                    Image(systemName: "bookmark").font(.largeTitle)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(book.Title).font(.title2)
                        if model.auth.editMode {
                            Button { model.router.editOtherBook(book) } label: { Image(systemName: "pencil") }
                                .buttonStyle(.plain)
                        }
                    }
                    Text("by \(store.authorsDisplay(book))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding()
        .background(headerColor(for: collection), in: RoundedRectangle(cornerRadius: 8))
        #endif
    }

    private var detailsSection: some View {
        #if os(iOS)
        VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .top, spacing: 24) {
                imageColumn
                firstInfoPanel
            }
            notesPanel
        }
        #else
        HStack(alignment: .top, spacing: 24) {
            imageColumn
            firstInfoPanel
            notesPanel
        }
        #endif
    }

    private var imageColumn: some View {
        VStack(spacing: 8) {
            AsyncImage(url: currentPhotoUrl) { phase in
                if let image = phase.image {
                    image.resizable().aspectRatio(contentMode: .fit)
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: 294)
            HStack(spacing: 16) {
                if !book.FlapPhotoUrl.isEmpty || !book.InsidePhotoUrl.isEmpty || !book.BackPhotoUrl.isEmpty {
                    Button { showPhoto(book.CoverUrl) } label: { Circle().fill(Color.primary.opacity(0.4)).frame(width: 10, height: 10) }
                        .buttonStyle(.plain)
                }
                if !book.FlapPhotoUrl.isEmpty {
                    Button { showPhoto(book.FlapPhotoUrl) } label: { Circle().fill(Color.primary.opacity(0.4)).frame(width: 10, height: 10) }
                        .buttonStyle(.plain)
                }
                if !book.InsidePhotoUrl.isEmpty {
                    Button { showPhoto(book.InsidePhotoUrl) } label: { Circle().fill(Color.primary.opacity(0.4)).frame(width: 10, height: 10) }
                        .buttonStyle(.plain)
                }
                if !book.BackPhotoUrl.isEmpty {
                    Button { showPhoto(book.BackPhotoUrl) } label: { Circle().fill(Color.primary.opacity(0.4)).frame(width: 10, height: 10) }
                        .buttonStyle(.plain)
                }
            }
        }
    }

    private var firstInfoPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !book.SeriesName.isEmpty {
                Text(book.SeriesName).font(.headline)
                Divider()
            }
            HStack(spacing: 8) {
                if store.hasFirstEditionTag(book) {
                    BadgeView(text: "F", color: .purple)
                }
                if book.HasDustJacket { Image(systemName: "book.closed").foregroundStyle(.brown) }
                if !book.isHardback { Image(systemName: "doc.plaintext").foregroundStyle(.brown) }
            }
            if !book.Isbn.isEmpty {
                HStack(spacing: 8) {
                    Text("ISBN:").foregroundStyle(.secondary)
                    if let url = URL(string: isbnLookupUrl + book.Isbn) {
                        Link(book.Isbn, destination: url)
                    } else {
                        Text(book.Isbn)
                    }
                }
            }
            InfoRow(label: "Printed:", value: book.PrintYear.map { String($0) } ?? "")
            InfoRow(label: "Publisher:", value: book.Publisher ?? "")
            if book.HasDustJacket {
                InfoRow(label: "Dust Jacket:", value: book.DustJacketCondition)
            }
        }
        .pageFrame()
    }

    private var notesPanel: some View {
        Group {
            if !book.Notes.isEmpty {
                Text(book.Notes)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .pageFrame()
            }
        }
    }

    private var tagsSection: some View {
        HStack(spacing: 8) {
            ForEach(sortedBookTags) { tag in
                Text(tag.tN)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.accentColor, in: Capsule())
                    .foregroundStyle(.white)
            }
        }
        .pageFrame()
    }

    private var prevNextSection: some View {
        HStack(spacing: 12) {
            Button {
                if let prev = previousBook { model.router.openBook(collection: book.Collection, sortKey: prev, other: true) }
            } label: { Image(systemName: "chevron.left") }
            .disabled(previousBook == nil)
            Button {
                if let next = nextBook { model.router.openBook(collection: book.Collection, sortKey: next, other: true) }
            } label: { Image(systemName: "chevron.right") }
            .disabled(nextBook == nil)
        }
        .pageFrame()
    }

    private var previousBook: Int? {
        guard let index = store.booksInCurrentCollection.firstIndex(where: { $0.id == sortKey }), index > 0 else { return nil }
        return store.booksInCurrentCollection[index - 1].id
    }

    private var nextBook: Int? {
        guard let index = store.booksInCurrentCollection.firstIndex(where: { $0.id == sortKey }),
              index < store.booksInCurrentCollection.count - 1 else { return nil }
        return store.booksInCurrentCollection[index + 1].id
    }

    private func showPhoto(_ photoUrl: String) {
        currentPhotoUrl = URL(string: ImageService.coverImagePath(photoUrl))
    }
}
