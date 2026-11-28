import SwiftUI

/// App shell: toolbar (title, collection picker, edit toggle, logout) plus
/// the navigation stack. Mirrors AppComponent.
struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if !model.auth.authChecked {
                ProgressView()
            } else if !model.auth.isAuthenticated {
                loginPrompt
            } else {
                mainContent
            }
        }
        .task {
            // Auth guard: API calls must wait for a completed login.
            if await model.auth.ensureFreshUser() {
                try? await model.store.fetchLibraryMetadata()
            } else {
                await model.auth.login()
                if model.auth.isAuthenticated {
                    try? await model.store.fetchLibraryMetadata()
                }
            }
            model.auth.authChecked = true
        }
        .alert("Authentication", isPresented: Binding(
            get: { model.auth.lastError != nil },
            set: { if !$0 { model.auth.lastError = nil } }
        )) {
            Button("OK") { model.auth.lastError = nil }
        } message: {
            Text(model.auth.lastError ?? "")
        }
    }

    /// Shown when logged out: a Log In button that re-runs the Cognito flow.
    private var loginPrompt: some View {
        VStack(spacing: 16) {
            Image(systemName: "book.closed")
                .font(.system(size: 48))
            Text("Brian's Library")
                .font(.title)
            Button("Log In") {
                Task { await model.signIn() }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            if let error = model.auth.lastError {
                Text(error)
                    .foregroundStyle(.red)
                    .font(.caption)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var mainContent: some View {
        NavigationStack(path: Binding(
            get: { model.router.path },
            set: { model.router.path = $0 }
        )) {
            DashboardView(collectionKey: model.router.rootCollection)
                .navigationDestination(for: AppRoute.self) { route in
                    switch route {
                    case .dashboard(let c):
                        DashboardView(collectionKey: c)
                    case .book(let c, let key):
                        ViewBookView(collection: c, sortKey: key)
                    case .otherBook(let c, let key):
                        ViewOtherBookView(collection: c, sortKey: key)
                    case .newBook(let c):
                        EditBookView(collection: c, sortKey: nil)
                    case .newOtherBook(let c):
                        EditOtherBookView(collection: c, sortKey: nil)
                    case .editBook(let c, let key):
                        EditBookView(collection: c, sortKey: key)
                    case .editOtherBook(let c, let key):
                        EditOtherBookView(collection: c, sortKey: key)
                    }
                }
        }
        // Toolbar is applied at the stack/window-content level so the items
        // render in the macOS window toolbar (top-right), not just iOS nav bar.
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    model.store.selectedCollection = model.router.rootCollection
                    model.router.showDashboard(model.router.rootCollection)
                } label: {
                    Image(systemName: "book")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)
                .frame(width: 34, height: 34)
                .background(
                    Circle()
                        .fill(Color.secondary.opacity(0.12))
                        .overlay(Circle().stroke(Color.secondary.opacity(0.45), lineWidth: 1))
                )
                .clipShape(Circle())
                .help("Brian's Library")
            }
            // Each control gets its own ToolbarItem so macOS renders them as
            // separate buttons instead of one merged segmented control.
            if let collections = model.store.libraryMetadata?.collections, !collections.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Picker("Collection", selection: Binding(
                        get: { model.store.selectedCollection },
                        set: { newValue in
                            model.store.selectedCollection = newValue
                            model.router.showDashboard(newValue)
                        }
                    )) {
                        // Placeholder tag so the initial "" selection is valid
                        // (otherwise SwiftUI logs "selection is invalid" warnings).
                        if model.store.selectedCollection.isEmpty {
                            Text("Select a collection").tag("")
                        }
                        ForEach(collections, id: \.CollectionKey) { coll in
                            Text(coll.CollectionName).tag(coll.CollectionKey)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: 220)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    model.auth.toggleEditing()
                } label: {
                    Image(systemName: model.auth.editMode ? "pencil" : "pencil.slash")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)
                .frame(width: 34, height: 34)
                .background(
                    Circle().fill(model.auth.editMode ? Color.green : Color.red)
                )
                .clipShape(Circle())
                .help(model.auth.editMode ? "Editing On" : "Editing Off")
            }
            ToolbarSpacer(.fixed, placement: .primaryAction)
            ToolbarItem(placement: .primaryAction) {
                if model.auth.isAuthenticated {
                    Button {
                        Task { await model.signOut() }
                    } label: {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                    .frame(width: 34, height: 34)
                    .background(
                        Circle().fill(Color.green)
                    )
                    .clipShape(Circle())
                    .help("Log Out")
                } else {
                    Button {
                        Task { await model.signIn() }
                    } label: {
                        Image(systemName: "rectangle.portrait.and.arrow.left")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                    .frame(width: 34, height: 34)
                    .background(
                        Circle().fill(Color.red)
                    )
                    .clipShape(Circle())
                    .help("Log In")
                }
            }
        }
    }
}
