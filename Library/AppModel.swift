import Foundation
import Observation

/// A route in the app (mirrors the Angular routes).
enum AppRoute: Hashable {
    case dashboard(collection: String)
    case book(collection: String, sortKey: Int)
    case otherBook(collection: String, sortKey: Int)
    case newBook(collection: String)
    case newOtherBook(collection: String)
    case editBook(collection: String, sortKey: Int)
    case editOtherBook(collection: String, sortKey: Int)

    var collection: String {
        switch self {
        case .dashboard(let c), .book(let c, _), .otherBook(let c, _),
             .newBook(let c), .newOtherBook(let c),
             .editBook(let c, _), .editOtherBook(let c, _):
            return c
        }
    }
}

/// Navigation stack path (replaces the Angular router).
@Observable
@MainActor
final class AppRouter {
    var path: [AppRoute] = [.dashboard(collection: "")]

    var rootCollection: String {
        if case .dashboard(let c) = path.first { return c }
        return ""
    }

    func showDashboard(_ collection: String) {
        path = [.dashboard(collection: collection)]
    }

    func openBook(_ book: Book) {
        path.append(.book(collection: book.Collection, sortKey: book.id))
    }

    func openOtherBook(_ book: Book) {
        path.append(.otherBook(collection: book.Collection, sortKey: book.id))
    }

    func editBook(_ book: Book) {
        path.append(.editBook(collection: book.Collection, sortKey: book.id))
    }

    func editOtherBook(_ book: Book) {
        path.append(.editOtherBook(collection: book.Collection, sortKey: book.id))
    }

    func addBook(collection: String) {
        if collection == "O" {
            path.append(.newOtherBook(collection: collection))
        } else {
            path.append(.newBook(collection: collection))
        }
    }

    func openBook(collection: String, sortKey: Int, other: Bool) {
        path.append(other ? .otherBook(collection: collection, sortKey: sortKey)
                          : .book(collection: collection, sortKey: sortKey))
    }
}

/// Shared app state, injected into the view hierarchy.
@Observable
@MainActor
final class AppModel {
    let auth = AuthService()
    let store: LibraryStore
    let router = AppRouter()
    /// Note text for the native macOS note window (WindowGroup id "note").
    var noteText: String?

    init() {
        store = LibraryStore(auth: auth)
    }

    /// Runs the Cognito login flow, then loads library metadata on success.
    func signIn() async {
        await auth.login()
        if auth.isAuthenticated {
            try? await store.fetchLibraryMetadata()
        }
    }

    /// Ends the session and clears cached library data.
    func signOut() async {
        await auth.logout()
        store.clear()
    }
}
