import Foundation
import Observation

/// Talks to the same AWS API Gateway endpoints as the Angular app
/// (Lambda-backed DynamoDB) and holds the shared library state.
/// Mirrors the Angular LibraryService.
@Observable
@MainActor
final class LibraryStore {
    enum APIError: Error, LocalizedError {
        case http(Int)
        case decoding(String)
        case noData
        var errorDescription: String? {
            switch self {
            case .http(let code): return "Server error (HTTP \(code))."
            case .decoding(let m): return "Could not decode server response: \(m)"
            case .noData: return "No data returned."
            }
        }
    }

    /// API Gateway (non-proxy) wraps Lambda results as { statusCode, body }.
    /// `body` is usually an object but can be a JSON-encoded string.
    private struct Envelope<T: Decodable>: Decodable {
        let statusCode: Int?
        let body: T?

        enum CodingKeys: String, CodingKey { case statusCode, body }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            statusCode = c.decodeFlexibleInt(forKey: .statusCode)
            if let direct = try? c.decode(T.self, forKey: .body) {
                body = direct
            } else if let s = try? c.decode(String.self, forKey: .body),
                      let data = s.data(using: .utf8),
                      let decoded = try? JSONDecoder().decode(T.self, from: data) {
                body = decoded
            } else {
                body = nil
            }
        }
    }

    private static let baseUrl = "https://qfq9hzbll5.execute-api.eusc-de-east-1.amazonaws.eu/prod/"
    private static let timeout: TimeInterval = 10

    private let auth: AuthService
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    // MARK: - State (mirrors LibraryService)

    var libraryMetadata: LibraryMetadata?
    var currentCollectionMetadata: CollectionMetadata?
    private var booklists: [String: [BookMetadata]] = [:]
    var currentBookList: [BookMetadata] = []
    var booksInCurrentCollection: [Book] = []
    var currentBook: Book?
    var isLoadingCollection = false
    var lastError: String?

    var selectedCollection: String = ""

    // Filter state, retained when navigating to/from book views
    var presetFilter: PresetFilter = .none
    var filterValue: String = ""

    var langTags: [Tag] = []
    var firstEditionTagId: Int = -1

    init(auth: AuthService) {
        self.auth = auth
    }

    /// Clears all cached state (called on logout).
    func clear() {
        libraryMetadata = nil
        currentCollectionMetadata = nil
        booklists.removeAll()
        currentBookList = []
        booksInCurrentCollection = []
        currentBook = nil
        selectedCollection = ""
        isLoadingCollection = false
        presetFilter = .none
        filterValue = ""
        langTags = []
        firstEditionTagId = -1
        lastError = nil
    }

    // MARK: - HTTP

    private func postRaw(_ path: String, _ body: some Encodable) async throws -> Data {
        guard let url = URL(string: Self.baseUrl + path) else { throw APIError.noData }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = Self.timeout
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Attach the bearer token to our own API only (mirrors auth.interceptor).
        if url.absoluteString.contains("execute-api"), let token = await auth.bearerToken() {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = try encoder.encode(body)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw APIError.noData }
        guard (200..<300).contains(http.statusCode) else { throw APIError.http(http.statusCode) }
        return data
    }

    private func postEnvelope<T: Decodable>(_ path: String, _ body: some Encodable, as type: T.Type) async throws -> T {
        let data = try await postRaw(path, body)
        // Try the {statusCode, body} envelope first...
        if let env = try? decoder.decode(Envelope<T>.self, from: data), let body = env.body {
            return body
        }
        // ...some endpoints (e.g. books-by-collection) return the bare payload,
        // which makes the envelope decode throw, so fall back to decoding directly.
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError.decoding(error.localizedDescription)
        }
    }

    // MARK: - Metadata

    /// Gets metadata for the whole library (Collection = "Metadata").
    func fetchLibraryMetadata() async throws {
        let meta: LibraryMetadata = try await postEnvelope("metadata", ["Collection": "Metadata"], as: LibraryMetadata.self)
        libraryMetadata = meta
        sortAllTags()
        langTags = meta.tags.filter { $0.tN.hasPrefix("Lang:") }
        firstEditionTagId = meta.tags.first { $0.tN == "First Edition" }?.tId ?? -1
    }

    func sortAllTags() {
        libraryMetadata?.tags.sort { $0.tN.lowercased().localizedCompare($1.tN.lowercased()) == .orderedAscending }
    }

    func sortBookTags(_ tags: [Tag]) -> [Tag] {
        tags.sorted { $0.tN.lowercased().localizedCompare($1.tN.lowercased()) == .orderedAscending }
    }

    /// Maps a book's tag IDs to full tags from the master list, sorted by name.
    func sortBookTagIds(_ tagIds: [Int]) -> [Tag] {
        guard let master = libraryMetadata?.tags else { return [] }
        return tagIds.compactMap { id in master.first { $0.tId == id } }
            .sorted { $0.tN.lowercased().localizedCompare($1.tN.lowercased()) == .orderedAscending }
    }

    func hasFirstEditionTag(_ book: Book) -> Bool {
        firstEditionTagId > -1 && book.Tags.contains(firstEditionTagId)
    }

    // MARK: - Booklists and collections

    /// Gets the master booklist for a collection (cached per collection).
    func fetchBookList(_ collectionKey: String) async throws {
        if let cached = booklists[collectionKey] {
            currentBookList = cached
            return
        }
        let list: BookList = try await postEnvelope("metadata", ["Collection": collectionKey], as: BookList.self)
        booklists[collectionKey] = list.Series
        currentBookList = list.Series
    }

    /// Gets the books I own in a collection, plus the collection's metadata.
    func loadCollection(_ collectionKey: String) async {
        isLoadingCollection = true
        defer { isLoadingCollection = false }
        lastError = nil
        do {
            if libraryMetadata == nil {
                try await fetchLibraryMetadata()
            }
            try await fetchBookList(collectionKey)
            currentCollectionMetadata = libraryMetadata?.collections.first { $0.CollectionKey == collectionKey }
            var books: [Book] = try await postEnvelope("books-by-collection", ["collection": collectionKey], as: [Book].self)
            if collectionKey == "O" {
                // Sort by first author's Last, First, SeriesName, padded SeriesNumber, Title
                books.sort { a, b in
                    sortKeyOther(a).localizedCompare(sortKeyOther(b)) == .orderedAscending
                }
                for i in books.indices {
                    books[i].tempAuthors = authorsString(books[i])
                }
            } else {
                // Sort by series number, version (copyright), print year, book copy
                books.sort { a, b in
                    sortKeySeries(a) < sortKeySeries(b)
                }
            }
            booksInCurrentCollection = books
        } catch {
            lastError = error.localizedDescription
            print("[library] loadCollection failed:", error)
        }
    }

    private func sortKeyOther(_ b: Book) -> String {
        let author = b.Authors.first
        let series = b.SeriesNumber.map { $0 < 10 ? "0\($0)" : "\($0)" } ?? "0"
        return (author?.Last ?? "") + (author?.First ?? "") + (b.SeriesName) + series + b.Title
    }

    private func sortKeySeries(_ b: Book) -> String {
        let series = b.SeriesNumber.map { $0 < 10 ? "0\($0)" : "\($0)" } ?? ""
        return series + "\(b.Version ?? 0)" + "\(b.PrintYear ?? 0)" + "\(b.BookCopy ?? 0)"
    }

    func getCollectionName(_ collectionKey: String) -> String {
        libraryMetadata?.collections.first { $0.CollectionKey == collectionKey }?.CollectionName ?? ""
    }

    // MARK: - Single book

    private struct BookKeyRequest: Encodable {
        var PrimaryKey: String
        var SortKey: Int
    }

    private struct DeleteRequest: Encodable {
        var Collection: String
        var CopyrightYearPrintYearSeriesNumberCopy: Int
    }

    /// Gets a book from the db (SortKey = CopyrightYearPrintYearSeriesNumberCopy).
    func fetchBook(collection: String, sortKey: Int) async throws -> Book {
        let response: Envelope<ItemWrapper> = try await postRawEnvelope(
            "book-by-id",
            BookKeyRequest(PrimaryKey: collection, SortKey: sortKey)
        )
        guard let item = response.body?.Item else { throw APIError.noData }
        currentBook = item
        return item
    }

    private struct ItemWrapper: Decodable {
        var Item: Book?
    }

    private func postRawEnvelope<T: Decodable>(_ path: String, _ body: some Encodable) async throws -> Envelope<T> {
        let data = try await postRaw(path, body)
        return try decoder.decode(Envelope<T>.self, from: data)
    }

    // MARK: - Save / insert / delete

    /// Strips the Cloudinary URL prefix before saving (mirrors normalizeCloudinaryUrls).
    private func normalizeCloudinaryUrls(_ book: inout Book) {
        for keyPath in [\Book.CoverUrl, \Book.FlapPhotoUrl, \Book.InsidePhotoUrl, \Book.BackPhotoUrl] {
            let url = book[keyPath: keyPath]
            if url.hasPrefix("https:"), url.count > 50 {
                book[keyPath: keyPath] = String(url.dropFirst(50))
            }
        }
    }

    /// Update an existing book. Returns the saved book (server attributes merged in).
    func saveBook(_ book: Book) async throws -> Book {
        var b = book
        normalizeCloudinaryUrls(&b)
        let data = try await postRaw("updatebook", b)
        let merged = (try? decoder.decode(Envelope<Book>.self, from: data).body) ?? b
        currentBook = merged
        if let i = booksInCurrentCollection.firstIndex(where: { $0.id == merged.id }) {
            booksInCurrentCollection[i] = merged
        }
        return merged
    }

    /// Update an existing "other" (library) book.
    func saveOtherBook(_ book: Book) async throws -> Book {
        var b = book
        normalizeCloudinaryUrls(&b)
        let data = try await postRaw("updatelibrarybook", b)
        let merged = (try? decoder.decode(Envelope<Book>.self, from: data).body) ?? b
        currentBook = merged
        if let i = booksInCurrentCollection.firstIndex(where: { $0.id == merged.id }) {
            booksInCurrentCollection[i] = merged
        }
        return merged
    }

    /// Insert a new book into the db.
    func insertBook(_ book: Book) async throws -> Book {
        var b = book
        normalizeCloudinaryUrls(&b)
        _ = try await postRaw("insertBook", b)
        currentBook = b
        booksInCurrentCollection.append(b)
        return b
    }

    /// Insert a new library ("other") book into the db.
    func insertLibraryBook(_ book: Book) async throws -> Book {
        var b = book
        normalizeCloudinaryUrls(&b)
        _ = try await postRaw("insertlibrarybook", b)
        currentBook = b
        booksInCurrentCollection.append(b)
        return b
    }

    /// Delete a book from the db.
    func deleteBook(collection: String, sortKey: Int) async throws {
        _ = try await postRaw("deleteBook", DeleteRequest(
            Collection: collection,
            CopyrightYearPrintYearSeriesNumberCopy: sortKey
        ))
        booksInCurrentCollection.removeAll { $0.Collection == collection && $0.id == sortKey }
        currentBook = nil
    }

    // MARK: - Tag metadata maintenance

    /// Updates the max tag index in the library metadata.
    func updateMetadataTagCount(_ count: Int) async throws {
        _ = try await postRaw("updateTagCount", ["tagCount": count])
    }

    /// Updates the master list of tags in the library metadata.
    func updateMetadataTags() async throws {
        guard let tags = libraryMetadata?.tags else { return }
        _ = try await postRaw("updateMetdataTags", ["tags": tags])
        sortAllTags()
    }

    // MARK: - Domain helpers (mirror LibraryService)

    /// Checks if a book is the original story vs. a revised story based on copyright date.
    func isOriginalStory(_ book: Book, _ bookMetadata: BookMetadata) -> Bool {
        if bookMetadata.Versions.count == 1 {
            return true
        } else if let version = book.Version, version == bookMetadata.Versions.first?.Copyright {
            return true
        }
        return false
    }

    /// Checks if a book is a first edition based on print run ("A-1") / flag.
    func isFirstEdition(_ book: Book, _ bookMetadata: BookMetadata) -> Bool {
        if let printRun = book.PrintRun,
           printRun.lowercased().trimmingCharacters(in: .whitespaces) == "a-1" || book.FirstRevisedEdition {
            return true
        }
        return false
    }

    /// Metadata for the current book from the master booklist.
    func bookMetadata(for book: Book) -> BookMetadata {
        currentBookList.first { $0.SeriesIndex == book.SeriesNumber } ?? BookMetadata()
    }

    func bookMetadataForIndex(_ seriesIndex: Int) -> BookMetadata {
        currentBookList.first { $0.SeriesIndex == seriesIndex } ?? BookMetadata()
    }

    func authorsString(_ b: Book) -> String {
        b.Authors.map { $0.First + $0.Last }.joined()
    }

    /// "Last, First; Last, First"
    func authorsDisplay(_ b: Book) -> String {
        var a = ""
        for author in b.Authors {
            a += author.Last + (author.First.isEmpty ? "" : ", " + author.First) + "; "
        }
        if !a.isEmpty { a = String(a.dropLast(2)) }
        return a
    }
}
