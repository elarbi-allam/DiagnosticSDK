# DiagnosticSDK
Network inspection and local replay for iOS apps.

**iOS 15+**

---

## Install

- Add the `DiagnosticSDK` package (SPM) or embed the framework in your app target.

---

## Integrate

Import the SDK, create a `NetworkInterceptor`, and call `start()` at app launch. **That is the full integration.**

### UIKit (`AppDelegate`)

```swift
import UIKit
import DiagnosticSDK

class AppDelegate: UIResponder, UIApplicationDelegate {

    private lazy var networkInterceptor = NetworkInterceptor()

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        // Your existing startup code…

        networkInterceptor.start()
        return true
    }
}
```

After `start()`, the SDK captures traffic automatically. No other setup is required in the host app.

### Keep it out of App Store builds

The SDK does nothing until `start()` is called, so guard the import and the call with a compilation condition. Use `DEBUG`, or add your own flag (for example `DIAGNOSTICS`) to **Active Compilation Conditions** of the Debug and QA configurations only:

```swift
#if DEBUG || DIAGNOSTICS
import DiagnosticSDK
#endif

class AppDelegate: UIResponder, UIApplicationDelegate {

    #if DEBUG || DIAGNOSTICS
    private lazy var networkInterceptor = NetworkInterceptor()
    #endif

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        #if DEBUG || DIAGNOSTICS
        networkInterceptor.start()
        #endif
        return true
    }
}
```

This removes every runtime effect from production. It does not remove the SDK from the binary: Xcode links a package product in every configuration of a target. To ship zero bytes of the SDK to the App Store, add the `DiagnosticSDK` product only to the targets you distribute internally (a QA or staging target), never to the App Store target.

---

## Open the dashboard

- **Shake** the device or simulator (default), or
- Tap the **floating button**, if you enabled it (see below), or
- Call `DiagnosticUIManager.shared.presentDashboard()` from your app.

---

## Choose the trigger (optional)

`start()` alone enables **both** the shake gesture and the floating button.
To change that, pass a `DiagnosticConfiguration`:

```swift
// Default: shake + floating button
networkInterceptor.start()

// Floating button only
networkInterceptor.start(configuration: DiagnosticConfiguration(triggers: .floatingButton))

// Shake only
networkInterceptor.start(configuration: DiagnosticConfiguration(triggers: .shake))

// Neither: your app opens the dashboard itself, from a debug menu for instance
networkInterceptor.start(configuration: DiagnosticConfiguration(triggers: .manualOnly))
DiagnosticUIManager.shared.presentDashboard()   // ← always available, with any trigger

// Custom look
networkInterceptor.start(configuration: DiagnosticConfiguration(
    floatingButtonColor: UIColor(red: 0.2, green: 0.5, blue: 1, alpha: 1),
    floatingButtonOpacity: 0.7,
    floatingButtonSystemImageName: "ant.circle.fill",
    floatingButtonSize: 60
))
```

| Option | Type | Default | Purpose |
|---|---|---|---|
| `triggers` | `DiagnosticTrigger` | `.all` | `.shake`, `.floatingButton`, `.all`, `.manualOnly` |
| `floatingButtonColor` | `UIColor` | `#FFDE90` | Background of the button |
| `floatingButtonTintColor` | `UIColor` | dark grey | Icon colour |
| `floatingButtonOpacity` | `CGFloat` | `0.95` | Clamped to `0…1` |
| `floatingButtonSystemImageName` | `String` | `"ladybug.fill"` | SF Symbol; unknown name falls back silently |
| `floatingButtonSize` | `CGFloat` | `52` | Diameter in points, minimum `32` |
| `floatingButtonInitialPosition` | `CGPoint?` | `nil` | `nil` = last position used, else bottom-trailing |
| `floatingButtonPersistsPosition` | `Bool` | `true` | Remember where the user dragged it |
| `allowsFloatingButtonInReleaseBuilds` | `Bool` | `false` | Kept for source compatibility; the button now honours `triggers` in every configuration |
| `exportRedaction` | `DiagnosticExportRedaction` | `.disabled` | Opt-in filter that masks values in everything you share: `.standard` or your own lists |
| `invalidatesTokensWhenSharing` | `Bool` | `true` | Replace the signature of every JWT in shared files and reports, so it stays readable but the server refuses it |
| `captureLimits` | `DiagnosticCaptureLimits` | `.standard` | 2 MiB per stored body, 48 MiB of bodies per session, 5,000 requests in Live |
| `logsRequestsToConsole` | `Bool` | `false` | One line per request in the Xcode console |
| `logsRequestPathsPublicly` | `Bool` | `false` | Show request paths in the Mac Console app instead of `<private>` |

**About capture limits**

- The defaults are plenty for normal API traffic. Raise them only for very large payloads or very long sessions:

```swift
networkInterceptor.start(configuration: DiagnosticConfiguration(
    captureLimits: DiagnosticCaptureLimits(maximumStoredBodyByteCount: 8 * 1024 * 1024)
))
```

- A body larger than `maximumStoredBodyByteCount` is not stored at all: the response says so, with its size and the limit, and it cannot be replayed.
- Beyond `sessionBodyByteBudget`, Live drops the oldest bodies first and shows how many were dropped.

**About the floating button**

- It lives in its own overlay `UIWindow`; your view hierarchy is never modified.
- Only the button itself captures touches — everything around it passes through to your app.
- The dashboard is always presented in your application window, never in the overlay.
- It is draggable, and hides itself while the dashboard is open.
- Drag it onto **Hide** at the bottom of the screen to hide it. Outside a replay this needs the shake trigger, and a shake brings it back. During a replay any button can be hidden, including the replay button shown without a floating button; it comes back after 10 seconds to remind you that replay is on.
- It is installed whenever `.floatingButton` is in `triggers`. In a non-DEBUG build it still
  appears, but the SDK logs a loud warning — never ship such a build to end users.
- Its accessibility identifier is `diagnostic.floatingButton` (useful to exclude it from UI tests).
- The SDK's own screens are excluded from screen tracking, so they never pollute a trace.

**About shared files**

- By default nothing is masked. Every share (session file, Safe export, readable report, single request) replaces the signature of each signed token (JWT) with `InvalidatedByDiagnosticSDK`: its header and claims stay readable, and the server that issued it refuses it.
- Tokens without a signature (opaque tokens, session cookies, API keys) are shared as they are; add them to a filter to mask them.
- Keep tokens valid in shares with `invalidatesTokensWhenSharing: false`.
- The filter is opt-in. `exportRedaction: .standard` masks tokens, cookies and passwords with `***`: `Authorization`, `Cookie`, `Set-Cookie`, API key headers, and query or JSON/form fields such as `access_token`, `refresh_token`, `password` or `client_secret`. Names match whatever their case, with or without `_` and `-`.
- `DiagnosticExportRedaction(headerNames:queryParameterNames:bodyFieldNames:)` masks only your own lists; the standard list is then ignored. A token that is not in your lists is still invalidated.
- Live and History keep the real values on the phone, so inspection and replay work as before.
- Safe export encrypts with AES-256-GCM and a PBKDF2-SHA256 key (600,000 iterations). Any non-empty password works, and files from earlier versions still open.

---

## Dashboard

| Tab | Purpose |
|-----|---------|
| **Live** | Current session traffic |
| **History** | Saved sessions — import, export, start replay |
| **Replay** | Enable/disable replayed requests while testing |

- **Request detail → Timing** shows the network time measured by iOS, split into DNS, connection, TLS, request, server wait and download, next to the time felt by your app. It says what dominates for that request; **?** explains every value.
- **Session details** list the app version, build, bundle identifier, iOS version and device. A value the app does not provide is shown as `-`, never guessed.

**Replay:** pick a session in History → Replay → use your app. Matching calls are served from the saved session.

- In the Replay tab, swipe a recording and tap **Edit** to change its status, headers or JSON, form or XML body, or to simulate a network error (timeout, offline, lost connection, unknown host, TLS failure). Edits apply to the current replay only and are never written to the session file.
- When the app relaunches with replay on, its first requests wait while you choose **Start with replay** or **Start without replay**. Replay stays on for 24 hours after its last use.

---

## Tips

- If a request is not replayed, open it in Live: **Match check** shows which field differs, and you can ignore that field for one endpoint or everywhere.

---

## Contributing

Bug reports, ideas and pull requests are welcome. Read the [contributing guide](CONTRIBUTING.md) to get started, and please follow the [code of conduct](CODE_OF_CONDUCT.md).

Found a security problem? Report it privately as described in the [security policy](SECURITY.md), never in a public issue.

---

## License

DiagnosticSDK is available under the MIT license. See [LICENSE](LICENSE).
