import SwiftUI

@main
struct MyApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup("Brian's Library") {
            RootView()
                .environment(model)
                // Cognito redirects back to library://auth/callback after login.
                .onOpenURL { url in
                    Task {
                        await model.auth.handleCallbackURL(url)
                        if model.auth.isAuthenticated {
                            try? await model.store.fetchLibraryMetadata()
                        }
                    }
                }
        }
        // macOS menu-bar fallback so Log In / Log Out is always reachable.
        .commands {
            CommandMenu("Account") {
                if model.auth.isAuthenticated {
                    Button("Log Out") {
                        Task { await model.signOut() }
                    }
                } else {
                    Button("Log In") {
                        Task { await model.signIn() }
                    }
                }
            }
        }
        #if os(macOS)
        .defaultSize(width: 1100, height: 750)
        #endif
        // Native dialog-style window for notes (gets the traffic-light buttons).
        // restorationBehavior(.disabled): never reopen the note dialog at launch.
        #if os(macOS)
        WindowGroup("Note", id: "note") {
            NoteWindow()
                .environment(model)
        }
        .restorationBehavior(.disabled)
        #endif
    }
}
