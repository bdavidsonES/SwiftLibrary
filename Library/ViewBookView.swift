import SwiftUI

/// View a series book. Mirrors ViewBookComponent.
struct ViewBookView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme

    let collection: String
    let sortKey: Int

    @State private var book: Book = Book()
    @State private var bookMetadata: BookMetadata = BookMetadata()
    @State private var isLoading = true
    @State private var currentPhotoUrl: URL?
    @State private var showVolumes: Bool? = nil
    @State private var listToFlapMetadata: BookMetadata = BookMetadata()
    @State private var listToInsideMetadata: BookMetadata = BookMetadata()
    @State private var listToBackMetadata: BookMetadata = BookMetadata()

    private var store: LibraryStore { model.store }
    private let isbnLookupUrl = "https://openlibrary.org/isbn/"

    var body: some View {
        Backdrop(collectionKey: collection) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if isLoading {
                        HStack(spacing: 8) { Text("Retrieving book..."); ProgressView().controlSize(.small) }
                            .collectionPanel(cardColor)
                    } else {
                        headerSection
                        detailsSection
                        prevNextSection
                    }
                }
                .padding()
            }
        }
        .navigationBarBackButtonHidden()
        .task(id: sortKey) { await load() }
        .sheet(item: Binding(get: { showVolumes.map { VolumesSheetData(showMissing: $0) } },
                            set: { showVolumes = $0?.showMissing })) { data in
            MissingBooksSheet(showMissing: data.showMissing)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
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
        bookMetadata = store.currentBookList.first { $0.SeriesIndex == book.SeriesNumber } ?? BookMetadata()
        if let flap = book.ListToFlap { listToFlapMetadata = store.bookMetadataForIndex(flap) }
        if let inside = book.ListToInside { listToInsideMetadata = store.bookMetadataForIndex(inside) }
        if let back = book.ListToBack { listToBackMetadata = store.bookMetadataForIndex(back) }
        showPhoto(book.CoverUrl)
    }

    private var cardColor: Color {
        darkModeAdjusted(bookCardColor(for: collection), colorScheme)
    }

    /// Border/text color for the number circle and title: the collection's dark
    /// color in light mode, its light color in dark mode (so it stays readable
    /// on the darkened fill).
    private var accentColor: Color {
        colorScheme == .dark ? bookLightColor(for: collection) : bookDarkColor(for: collection)
    }

    /// The series number circle, mirroring the Angular .booknumber style:
    /// 3rem circle, card-color fill, 3px border, matching text.
    private func bookNumberCircle(_ value: Int?) -> some View {
        Text(value.map { String($0) } ?? "")
            .font(.title)
            .foregroundStyle(accentColor)
            .frame(width: 48, height: 48)
            .background(cardColor, in: Circle())
            .overlay(Circle().stroke(accentColor, lineWidth: 3))
    }

    private var headerSection: some View {
        #if os(iOS)
        // On iPhone: circle + action buttons on row 1, title on row 2, author on row 3.
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 8) {
                bookNumberCircle(book.SeriesNumber)
                if let alt = bookMetadata.AltSeriesIndex, alt > 0 {
                    bookNumberCircle(alt)
                }
                Spacer()
                headerActionButtons
            }
            HStack(spacing: 4) {
                Text(bookMetadata.Title ?? book.Title)
                    .font(.title2)
                    .foregroundStyle(accentColor)
                if model.auth.editMode {
                    Button { model.router.editBook(book) } label: { Image(systemName: "pencil") }
                        .buttonStyle(.plain)
                }
            }
            Text("by \(bookAuthor(book.Version ?? 0))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .background(darkModeAdjusted(headerColor(for: collection), colorScheme), in: RoundedRectangle(cornerRadius: 8))
        #else
        HStack(alignment: .top) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                bookNumberCircle(book.SeriesNumber)
                if let alt = bookMetadata.AltSeriesIndex, alt > 0 {
                    bookNumberCircle(alt)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(bookMetadata.Title ?? book.Title)
                            .font(.title2)
                            .foregroundStyle(accentColor)
                        if model.auth.editMode {
                            Button { model.router.editBook(book) } label: { Image(systemName: "pencil") }
                                .buttonStyle(.plain)
                        }
                    }
                    Text("by \(bookAuthor(book.Version ?? 0))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            headerActionButtons
        }
        .padding()
        .background(darkModeAdjusted(headerColor(for: collection), colorScheme), in: RoundedRectangle(cornerRadius: 8))
        #endif
    }

    /// Link menu + titles/Missing buttons shown on the right of the header.
    private var headerActionButtons: some View {
        Group {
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
                if let coll = store.currentCollectionMetadata {
                    Button("\(coll.TitleCount) titles") { showVolumes = false }
                    Button("Missing") { showVolumes = true }
                }
            }
        }
    }

    private var detailsSection: some View {
        #if os(iOS)
        VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .top, spacing: 24) {
                imageColumn
                firstInfoPanel
            }
            secondInfoPanel
        }
        #else
        HStack(alignment: .top, spacing: 24) {
            imageColumn
            firstInfoPanel
            secondInfoPanel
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
            Text(store.getCollectionName(book.Collection))
                .font(.headline)
            HStack(spacing: 8) {
                if store.isOriginalStory(book, bookMetadata) {
                    BadgeView(text: "O", color: .indigo)
                }
                if store.isFirstEdition(book, bookMetadata) {
                    BadgeView(text: "F", color: .purple)
                }
            }
            InfoRow(label: "Copyright", value: book.Version.map { String($0) } ?? "")
            InfoRow(label: "Printed", value: "\(book.PrintYear.map { String($0) } ?? "")\(book.PrintRun ?? "")")
            Divider()
            listToRow("Lists To DJ Flap", listToFlapMetadata)
            listToRow("Lists To Inside", listToInsideMetadata)
            listToRow("Lists To Back", listToBackMetadata)
        }
        .collectionPanel(cardColor)
    }

    private var secondInfoPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                if book.ReplaceBook { Image(systemName: "arrow.2.circlepath") }
                if book.DiscardBook { Image(systemName: "trash") }
                if book.OnOrder { Image(systemName: "cart") }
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
            InfoRow(label: "Cover:", value: "\(coverDescription(book.CoverKey)) - \(book.CoverCondition)")
            if book.HasDustJacket {
                InfoRow(label: "Dust Jacket:", value: book.DustJacketCondition)
            }
            if !book.Spine.isEmpty {
                InfoRow(label: "Spine:", value: spineDescription(book.Spine))
            }
            if let artYear = book.DustJacketArtYear {
                InfoRow(label: "Art Year:", value: String(artYear))
            }
            InfoRow(label: "Endpaper:", value: endpaperDescription(book.Endpaper))
            if book.ImageCount > 0 {
                InfoRow(label: "Images:", value: "\(book.ImageCount) \(book.FrontispieceType)")
            }
            if book.Chapters > 0 {
                InfoRow(label: "Chapters:", value: String(book.Chapters))
            }
            if !book.Notes.isEmpty {
                Divider()
                Text(book.Notes)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .collectionPanel(cardColor)
    }

    private var prevNextSection: some View {
        HStack(spacing: 12) {
            Button {
                if let prev = previousBook { model.router.openBook(collection: book.Collection, sortKey: prev, other: false) }
            } label: { Image(systemName: "chevron.left") }
            .disabled(previousBook == nil)
            Button {
                if let next = nextBook { model.router.openBook(collection: book.Collection, sortKey: next, other: false) }
            } label: { Image(systemName: "chevron.right") }
            .disabled(nextBook == nil)
        }
        .collectionPanel(cardColor)
    }

    // MARK: - Helpers

    private var previousBook: Int? {
        guard let index = store.booksInCurrentCollection.firstIndex(where: { $0.id == sortKey }), index > 0 else { return nil }
        return store.booksInCurrentCollection[index - 1].id
    }

    private var nextBook: Int? {
        guard let index = store.booksInCurrentCollection.firstIndex(where: { $0.id == sortKey }),
              index < store.booksInCurrentCollection.count - 1 else { return nil }
        return store.booksInCurrentCollection[index + 1].id
    }

    private func listToRow(_ label: String, _ metadata: BookMetadata) -> some View {
        Group {
            if let index = metadata.SeriesIndex {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(label).foregroundStyle(.secondary)
                        Text(String(index)).font(.caption)
                    }
                    Text(metadata.Title ?? "")
                        .font(.caption)
                }
            }
        }
    }

    private func showPhoto(_ photoUrl: String) {
        currentPhotoUrl = URL(string: ImageService.coverImagePath(photoUrl))
    }

    private func bookAuthor(_ version: Int) -> String {
        var result = bookMetadata.Versions.first { $0.Copyright == version }?.Author ?? ""
        let collAuthor = store.currentCollectionMetadata?.Author ?? ""
        if result != collAuthor {
            result += " as \(collAuthor)"
        }
        return result
    }

    private func coverDescription(_ key: String) -> String {
        store.currentCollectionMetadata?.Covers.first { $0.Key == key }?.Cover ?? ""
    }

    private func spineDescription(_ key: String) -> String {
        store.currentCollectionMetadata?.Spines.first { $0.Key == key }?.Spine ?? ""
    }

    private func endpaperDescription(_ key: String) -> String {
        store.currentCollectionMetadata?.Endpapers.first { $0.Key == key }?.Endpaper ?? ""
    }
}

private extension View {
    /// Panel background in the collection's (dark-mode-adjusted) card color,
    /// like Angular's mat-card background for the collection.
    func collectionPanel(_ color: Color) -> some View {
        padding(12)
            .background(color, in: RoundedRectangle(cornerRadius: 12))
    }
}
