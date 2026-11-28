# Library (SwiftUI port)

Native macOS + iOS port of the Angular app in `/Users/brian/Projects/Library`.
Same backend: AWS API Gateway (`qfq9hzbll5.execute-api.eusc-de-east-1.amazonaws.eu/prod/`)
+ Lambda + DynamoDB, unchanged. Same Cloudinary images.

## Structure

- `Library/Models.swift` — Codable models mirroring `src/app/model/*`
- `Library/LibraryStore.swift` — API client + shared state (mirrors `LibraryService`)
- `Library/AuthService.swift` — Cognito OIDC login, code flow + PKCE via `ASWebAuthenticationSession`
- `Library/AppModel.swift` — `AppModel` (auth/store/router) + `AppRoute` (mirrors the Angular routes)
- `Library/RootView.swift` — toolbar + `NavigationStack` (mirrors `AppComponent`)
- `Library/DashboardView.swift` — collection list, filter/presets/tag filters (mirrors `DashboardComponent`)
- `Library/ViewBookView.swift` / `ViewOtherBookView.swift` — book detail pages
- `Library/EditBookView.swift` / `EditOtherBookView.swift` — add/edit forms
- `Library/Dialogs.swift` — note sheet + titles/missing-volumes sheet
- `Library/ImageService.swift` — Cloudinary URL builder (mirrors `ImageService`)
- `Library/UIHelpers.swift` — badges, backdrop, flow layout, form fields

The Xcode project uses a folder reference for `Library/`, so new files in that
folder are compiled automatically — no project-file bookkeeping needed.

## One manual step: Cognito callback URL

The app signs in through the Cognito hosted UI and expects the redirect
`library://auth/callback` (registered as a URL scheme in `Info.plist`).

In the AWS Cognito console, on user pool `eusc-de-east-1_XK6lqqW9C`, app client
`hth0eint9eg1h7b01jqp4ng55`, add to **Allowed callback URLs** and
**Allowed sign-out URLs**:

```
library://auth/callback
```

Tokens are stored in `UserDefaults` (single-user personal app). The API
requests send the Cognito **ID token** as the bearer, because the API Gateway
authorizer validates the `aud` claim (see the Angular repo's readme).

### Troubleshooting: VPN web protection

If the login screen shows a minified JS stack / "Something went wrong" right
after submitting credentials, a VPN's real-time web protection (e.g. NordVPN
Threat Protection) is likely blocking the Cognito hosted-UI asset host
(`aws-cognito-hui-fe-assets*.s3.*.amazonaws.eu`). Pausing protection makes
login work; to make it permanent, allowlist the Cognito domains above in the
VPN settings.

## Build

Open `Library.xcodeproj` in Xcode and run for macOS or iOS — the target is
universal (`SDKROOT = auto`, device families 1,2,7), deployment target 27.2,
Swift 6 language mode (full concurrency checking; builds clean on both SDKs).
Verified with:

```
xcodebuild -project Library.xcodeproj -scheme Library -destination 'platform=macOS' build
xcodebuild -project Library.xcodeproj -scheme Library -sdk iphonesimulator build
```

## iOS 27 / modern SwiftUI notes

- Dashboard uses the native `.searchable` filter and pull-to-refresh
  (`.refreshable`); book rows have swipe actions (View / Edit).
- Cards use Liquid Glass (`.glassEffect`); sheets use detents + drag indicator.
- Notes are selectable (`.textSelection(.enabled)`).
- `Info.plist` registers the `library://` URL scheme; `Library.entitlements`
  grants `network.client` (required under the app sandbox on macOS).
