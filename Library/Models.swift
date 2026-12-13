import Foundation

// MARK: - Flexible decoding helpers
// DynamoDB-unmarshalled numbers occasionally arrive as doubles or strings,
// so decode ints/bools leniently.
extension KeyedDecodingContainer {
    func decodeFlexibleInt(forKey key: Key) -> Int? {
        if let i = try? decode(Int.self, forKey: key) { return i }
        if let d = try? decode(Double.self, forKey: key) { return Int(d) }
        if let s = try? decode(String.self, forKey: key) { return Int(s) }
        return nil
    }

    func decodeFlexibleBool(forKey key: Key) -> Bool? {
        if let b = try? decode(Bool.self, forKey: key) { return b }
        if let i = decodeFlexibleInt(forKey: key) { return i != 0 }
        if let s = try? decode(String.self, forKey: key) { return s == "true" }
        return nil
    }
}

// MARK: - Models (mirror the Angular TypeScript models in src/app/model)

struct Author: Codable, Hashable, Identifiable {
    var id = UUID()
    var First: String = ""
    var Last: String = ""

    enum CodingKeys: String, CodingKey { case First, Last }

    init(First: String = "", Last: String = "") {
        self.First = First
        self.Last = Last
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        First = try c.decodeIfPresent(String.self, forKey: .First) ?? ""
        Last = try c.decodeIfPresent(String.self, forKey: .Last) ?? ""
    }
}

/// A version (copyright year) of a book in the master booklist.
struct BookVersion: Codable, Hashable {
    var Copyright: Int?
    var Author: String?

    enum CodingKeys: String, CodingKey { case Copyright, Author }

    init(Copyright: Int? = nil, Author: String? = nil) {
        self.Copyright = Copyright
        self.Author = Author
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        Copyright = c.decodeFlexibleInt(forKey: .Copyright)
        Author = try c.decodeIfPresent(String.self, forKey: .Author)
    }
}

/// Metadata for a specific book in the master booklist.
struct BookMetadata: Codable, Hashable {
    var Title: String?
    var SeriesIndex: Int?
    var AltSeriesIndex: Int?
    var Versions: [BookVersion] = []

    enum CodingKeys: String, CodingKey { case Title, SeriesIndex, AltSeriesIndex, Versions }

    init(Title: String? = nil, SeriesIndex: Int? = nil, AltSeriesIndex: Int? = nil, Versions: [BookVersion] = []) {
        self.Title = Title
        self.SeriesIndex = SeriesIndex
        self.AltSeriesIndex = AltSeriesIndex
        self.Versions = Versions
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        Title = try c.decodeIfPresent(String.self, forKey: .Title)
        SeriesIndex = c.decodeFlexibleInt(forKey: .SeriesIndex)
        AltSeriesIndex = c.decodeFlexibleInt(forKey: .AltSeriesIndex)
        Versions = try c.decodeIfPresent([BookVersion].self, forKey: .Versions) ?? []
    }
}

/// Master booklist with all books available in a collection.
struct BookList: Codable {
    var CollectionKey: String = ""
    var Series: [BookMetadata] = []

    enum CodingKeys: String, CodingKey { case CollectionKey, Series }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        CollectionKey = try c.decodeIfPresent(String.self, forKey: .CollectionKey) ?? ""
        Series = try c.decodeIfPresent([BookMetadata].self, forKey: .Series) ?? []
    }
}

/// Unique attributes for a book (a row in the Books DynamoDB table).
struct Book: Codable, Identifiable, Hashable {
    var id: Int { CopyrightYearPrintYearSeriesNumberCopy ?? 0 }

    // This is the SortKey in DynamoDB
    var CopyrightYearPrintYearSeriesNumberCopy: Int?
    // This is the PartitionKey in DynamoDB
    var Collection: String = ""
    var Isbn: String = ""
    var SeriesNumber: Int?
    var BookCopy: Int?
    var Version: Int?
    var Publisher: String?
    var PrintYear: Int?
    var PrintRun: String?
    var CoverKey: String = ""
    var CoverCondition: String = ""
    var CoverUrl: String = ""
    var HasDustJacket: Bool = false
    var DustJacketArtYear: Int?
    var DustJacketCondition: String = ""
    var Endpaper: String = ""
    var Spine: String = ""
    var FrontispieceType: String = ""
    var ImageCount: Int = 1
    var Notes: String = ""
    var Chapters: Int = 0
    var ListToFlap: Int?
    var ListToInside: Int?
    var ListToBack: Int?
    var ReplaceBook: Bool = false
    var DiscardBook: Bool = false
    var OnOrder: Bool = false
    var FlapPhotoUrl: String = ""
    var InsidePhotoUrl: String = ""
    var BackPhotoUrl: String = ""
    var OverridePrintDate: Bool = false
    var FirstRevisedEdition: Bool = false
    var Authors: [Author] = []
    var Title: String = ""
    var SeriesName: String = ""
    var isHardback: Bool = false
    var isFirstEdition: Bool = false
    var Tags: [Int] = []

    // Transient helpers, not persisted (excluded from CodingKeys)
    var tempTitle: String = ""
    var tempAuthors: String = ""

    enum CodingKeys: String, CodingKey {
        case CopyrightYearPrintYearSeriesNumberCopy, Collection, Isbn, SeriesNumber, BookCopy, Version,
             Publisher, PrintYear, PrintRun, CoverKey, CoverCondition, CoverUrl, HasDustJacket,
             DustJacketArtYear, DustJacketCondition, Endpaper, Spine, FrontispieceType, ImageCount,
             Notes, Chapters, ListToFlap, ListToInside, ListToBack, ReplaceBook, DiscardBook, OnOrder,
             FlapPhotoUrl, InsidePhotoUrl, BackPhotoUrl, OverridePrintDate, FirstRevisedEdition,
             Authors, Title, SeriesName, isHardback, isFirstEdition, Tags
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        CopyrightYearPrintYearSeriesNumberCopy = c.decodeFlexibleInt(forKey: .CopyrightYearPrintYearSeriesNumberCopy)
        Collection = try c.decodeIfPresent(String.self, forKey: .Collection) ?? ""
        Isbn = try c.decodeIfPresent(String.self, forKey: .Isbn) ?? ""
        SeriesNumber = c.decodeFlexibleInt(forKey: .SeriesNumber)
        BookCopy = c.decodeFlexibleInt(forKey: .BookCopy)
        Version = c.decodeFlexibleInt(forKey: .Version)
        Publisher = try c.decodeIfPresent(String.self, forKey: .Publisher)
        PrintYear = c.decodeFlexibleInt(forKey: .PrintYear)
        PrintRun = try c.decodeIfPresent(String.self, forKey: .PrintRun)
        CoverKey = try c.decodeIfPresent(String.self, forKey: .CoverKey) ?? ""
        CoverCondition = try c.decodeIfPresent(String.self, forKey: .CoverCondition) ?? ""
        CoverUrl = try c.decodeIfPresent(String.self, forKey: .CoverUrl) ?? ""
        HasDustJacket = c.decodeFlexibleBool(forKey: .HasDustJacket) ?? false
        DustJacketArtYear = c.decodeFlexibleInt(forKey: .DustJacketArtYear)
        DustJacketCondition = try c.decodeIfPresent(String.self, forKey: .DustJacketCondition) ?? ""
        Endpaper = try c.decodeIfPresent(String.self, forKey: .Endpaper) ?? ""
        Spine = try c.decodeIfPresent(String.self, forKey: .Spine) ?? ""
        FrontispieceType = try c.decodeIfPresent(String.self, forKey: .FrontispieceType) ?? ""
        ImageCount = c.decodeFlexibleInt(forKey: .ImageCount) ?? 1
        Notes = try c.decodeIfPresent(String.self, forKey: .Notes) ?? ""
        Chapters = c.decodeFlexibleInt(forKey: .Chapters) ?? 0
        ListToFlap = c.decodeFlexibleInt(forKey: .ListToFlap)
        ListToInside = c.decodeFlexibleInt(forKey: .ListToInside)
        ListToBack = c.decodeFlexibleInt(forKey: .ListToBack)
        ReplaceBook = c.decodeFlexibleBool(forKey: .ReplaceBook) ?? false
        DiscardBook = c.decodeFlexibleBool(forKey: .DiscardBook) ?? false
        OnOrder = c.decodeFlexibleBool(forKey: .OnOrder) ?? false
        FlapPhotoUrl = try c.decodeIfPresent(String.self, forKey: .FlapPhotoUrl) ?? ""
        InsidePhotoUrl = try c.decodeIfPresent(String.self, forKey: .InsidePhotoUrl) ?? ""
        BackPhotoUrl = try c.decodeIfPresent(String.self, forKey: .BackPhotoUrl) ?? ""
        OverridePrintDate = c.decodeFlexibleBool(forKey: .OverridePrintDate) ?? false
        FirstRevisedEdition = c.decodeFlexibleBool(forKey: .FirstRevisedEdition) ?? false
        Authors = try c.decodeIfPresent([Author].self, forKey: .Authors) ?? []
        Title = try c.decodeIfPresent(String.self, forKey: .Title) ?? ""
        SeriesName = try c.decodeIfPresent(String.self, forKey: .SeriesName) ?? ""
        isHardback = c.decodeFlexibleBool(forKey: .isHardback) ?? false
        isFirstEdition = c.decodeFlexibleBool(forKey: .isFirstEdition) ?? false
        Tags = (try? c.decode([Int].self, forKey: .Tags)) ?? []
    }
}

struct CollectionLink: Codable, Hashable {
    var urlName: String?
    var urlHref: String?
}

/// The book cover type.
struct Cover: Codable, Hashable {
    var Key: String?
    var Cover: String?
}

/// The book endpaper type.
struct Endpaper: Codable, Hashable {
    var Key: String?
    var Endpaper: String?
}

/// Info about the book spine (generally applies to dust jacket spines).
struct Spine: Codable, Hashable {
    var Key: String?
    var Spine: String?
}

struct Language: Codable, Hashable {
    var langId: String?
    var langName: String?
}

/// Metadata for a collection of books - common attributes for all books in a collection.
struct CollectionMetadata: Codable, Hashable, Identifiable {
    var id: String { CollectionKey }
    var CollectionName: String = ""
    var CollectionKey: String = ""
    var StartingYear: Int?
    var EndingYear: Int?
    var StartingRevisionYear: Int?
    var EndingRevisionYear: Int?
    var TitleCount: Int = 0
    var Urls: [CollectionLink] = []
    var Covers: [Cover] = []
    var Endpapers: [Endpaper] = []
    var Author: String = ""
    var Spines: [Spine] = []
    var Note: String = ""

    enum CodingKeys: String, CodingKey {
        case CollectionName, CollectionKey, StartingYear, EndingYear, StartingRevisionYear,
             EndingRevisionYear, TitleCount, Urls, Covers, Endpapers, Author, Spines, Note
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        CollectionName = try c.decodeIfPresent(String.self, forKey: .CollectionName) ?? ""
        CollectionKey = try c.decodeIfPresent(String.self, forKey: .CollectionKey) ?? ""
        StartingYear = c.decodeFlexibleInt(forKey: .StartingYear)
        EndingYear = c.decodeFlexibleInt(forKey: .EndingYear)
        StartingRevisionYear = c.decodeFlexibleInt(forKey: .StartingRevisionYear)
        EndingRevisionYear = c.decodeFlexibleInt(forKey: .EndingRevisionYear)
        TitleCount = c.decodeFlexibleInt(forKey: .TitleCount) ?? 0
        Urls = try c.decodeIfPresent([CollectionLink].self, forKey: .Urls) ?? []
        Covers = try c.decodeIfPresent([Cover].self, forKey: .Covers) ?? []
        Endpapers = try c.decodeIfPresent([Endpaper].self, forKey: .Endpapers) ?? []
        Author = try c.decodeIfPresent(String.self, forKey: .Author) ?? ""
        Spines = try c.decodeIfPresent([Spine].self, forKey: .Spines) ?? []
        Note = try c.decodeIfPresent(String.self, forKey: .Note) ?? ""
    }
}

struct Tag: Codable, Hashable, Identifiable {
    var tId: Int
    var tN: String
    var id: Int { tId }

    enum CodingKeys: String, CodingKey { case tId, tN }

    init(tId: Int = 0, tN: String = "") {
        self.tId = tId
        self.tN = tN
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tId = c.decodeFlexibleInt(forKey: .tId) ?? 0
        tN = try c.decodeIfPresent(String.self, forKey: .tN) ?? ""
    }
}

/// Metadata for the entire library.
struct LibraryMetadata: Codable {
    var collections: [CollectionMetadata] = []
    var conditions: [String] = []
    var frontispiece: [String] = []
    var languages: [Language] = []
    var tags: [Tag] = []
    var tagCount: Int = 0

    enum CodingKeys: String, CodingKey {
        case collections, conditions, frontispiece, languages, tags, tagCount
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        collections = try c.decodeIfPresent([CollectionMetadata].self, forKey: .collections) ?? []
        conditions = try c.decodeIfPresent([String].self, forKey: .conditions) ?? []
        frontispiece = try c.decodeIfPresent([String].self, forKey: .frontispiece) ?? []
        languages = try c.decodeIfPresent([Language].self, forKey: .languages) ?? []
        tags = try c.decodeIfPresent([Tag].self, forKey: .tags) ?? []
        tagCount = c.decodeFlexibleInt(forKey: .tagCount) ?? 0
    }
}

struct MissingBook: Identifiable, Hashable {
    var id: Int { SeriesIndex ?? 0 }
    var Title: String?
    var SeriesIndex: Int?
    var AltSeriesIndex: Int?
    var Published: String?
}

/// Preset filters for the series-collection dashboard (mirrors PresetEnum).
enum PresetFilter: Int, CaseIterable, Identifiable {
    case none = 0, original = 1, firstEdition = 2, replaceBook = 3, discardBook = 4, onOrder = 5
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .none: return "None"
        case .original: return "Original stories"
        case .firstEdition: return "First editions"
        case .replaceBook: return "Books to replace"
        case .discardBook: return "Books to discard"
        case .onOrder: return "Books on order"
        }
    }
}

/// Which list a book references (mirrors ListToEnum).
enum ListTo: Int, CaseIterable {
    case flap = 0, inside = 1, back = 2
}
