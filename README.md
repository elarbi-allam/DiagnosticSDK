<div align="center">

# DiagnosticSDK

**Record it once. Replay it forever.**

The in-app network interceptor for iOS with session replay.<br>
Capture every `URLSession` request by screen, share encrypted sessions, and replay a tester's bug on your own device.<br>
No proxy, no certificate.

[![iOS 15+](https://img.shields.io/badge/iOS-15%2B-000000?logo=apple&logoColor=white)](https://diagnostic-sdk.allamelarbi.com/docs/installation)
[![Swift Package Manager](https://img.shields.io/badge/SPM-compatible-F05138?logo=swift&logoColor=white)](https://diagnostic-sdk.allamelarbi.com/docs/installation)
[![Dependencies](https://img.shields.io/badge/dependencies-none-2ea44f)](Package.swift)
[![Version](https://img.shields.io/github/v/tag/elarbi-allam/DiagnosticSDK?label=version&color=5856D6)](https://github.com/elarbi-allam/DiagnosticSDK/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-0A84FF)](LICENSE)

### [🌐 Website](https://diagnostic-sdk.allamelarbi.com) · [📖 Docs](https://diagnostic-sdk.allamelarbi.com/docs) · [🎛️ Playground](https://diagnostic-sdk.allamelarbi.com/playground) · [🧪 Session Studio](https://diagnostic-sdk.allamelarbi.com/studio)

</div>

---

## ✨ What it does

| | Feature | What you get |
|:-:|---|---|
| 📡 | **Live** | Every request in real time: headers, readable bodies, decoded JWTs, status and timing. |
| 🗺️ | **Screen Map** | Requests filed under the screen that started them, in navigation order. |
| 🗂️ | **Session History** | Save, import, share and delete sessions on the phone. Every share also keeps a copy here. |
| ▶️ | **Replay** | Matching requests get the recorded response. Edit a response or simulate a network error. |
| 📸 | **Captures** | Take screenshots of your app, add notes, and share them with the session in one ZIP. |
| 🔐 | **Safe Export** | Share a session encrypted with a password (AES-256-GCM). |
| ⏱️ | **Timing** | DNS, connection, TLS, server wait and download, explained for each request. |

> [!TIP]
> See it in action without installing anything: open the **[Playground](https://diagnostic-sdk.allamelarbi.com/playground)**, set the options on a virtual iPhone, and copy the Swift code.

---

## 🚀 Install

In Xcode, choose **File → Add Package Dependencies…**, paste the URL below, and add the `DiagnosticSDK` library to your app target.

```text
https://github.com/elarbi-allam/DiagnosticSDK.git
```

<details>
<summary><b>Using a <code>Package.swift</code>?</b></summary>

```swift
dependencies: [
    .package(url: "https://github.com/elarbi-allam/DiagnosticSDK.git", from: "2.2.0")
]
```

</details>

---

## ⚡ Quick start

Create a `NetworkInterceptor` and call `start()` at launch. **That is the whole integration.**

<table>
<tr><th>UIKit</th><th>SwiftUI</th></tr>
<tr>
<td>

```swift
import UIKit
#if DEBUG
import DiagnosticSDK
#endif

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    #if DEBUG
    private lazy var networkInterceptor = NetworkInterceptor()
    #endif

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        #if DEBUG
        networkInterceptor.start()
        #endif
        return true
    }
}
```

</td>
<td>

```swift
import SwiftUI
#if DEBUG
import DiagnosticSDK
#endif

@main
struct MyApp: App {
    #if DEBUG
    private let networkInterceptor = NetworkInterceptor()
    #endif

    init() {
        #if DEBUG
        networkInterceptor.start()
        #endif
    }

    var body: some Scene {
        WindowGroup { ContentView() }
    }
}
```

</td>
</tr>
</table>

> [!IMPORTANT]
> `#if DEBUG` keeps the SDK inactive in production. To ship **zero bytes** of it to the App Store, add the package product only to the targets you distribute internally (Debug, QA, staging). [Installation guide →](https://diagnostic-sdk.allamelarbi.com/docs/installation)

---

## 📱 Open the dashboard

| Trigger | How |
|---|---|
| 📳 **Shake** | Shake the device or the simulator (on by default). |
| 🐞 **Floating button** | Tap the button floating over your app (on by default). |
| 🧑‍💻 **From your code** | `DiagnosticUIManager.shared.presentDashboard()`, from a debug menu for instance. |

Drag the floating button onto **Hide** at the bottom of the screen to put it away. A shake brings it back.

---

## ⚙️ Configuration

Everything is optional. Pass only what you want to change:

```swift
networkInterceptor.start(configuration: DiagnosticConfiguration(
    triggers: .shake,
    exportRedaction: .standard,
    captureLimits: DiagnosticCaptureLimits(maximumStoredBodyByteCount: 8 * 1024 * 1024)
))
```

| Area | Options | Default |
|---|---|---|
| 🎯 **Triggers** | `triggers`: `.all`, `.shake`, `.floatingButton`, `.manualOnly` | `.all` |
| 🎨 **Floating button** | `floatingButtonColor`, `…TintColor`, `…Opacity`, `…SystemImageName`, `…Size`, `…InitialPosition`, `…PersistsPosition` | yellow ladybug, 52 pt |
| 🔑 **Sharing** | `invalidatesTokensWhenSharing`, `exportRedaction` | tokens invalidated, nothing masked |
| 📦 **Capture limits** | `captureLimits` | 2 MiB per body, 48 MiB per session, 5,000 requests |
| 📸 **Screenshots** | `isScreenshotCaptureEnabled` | available, off at each launch |
| 🏷️ **Environment** | `environmentName` | none |
| 🖥️ **Xcode console** | `logsRequestsToConsole`, `logsRequestPathsPublicly` | off |

**[Every option, explained →](https://diagnostic-sdk.allamelarbi.com/docs/configuration)**

---

## 🔒 Private by default

- **Nothing leaves the phone** unless someone shares a session. No server, no account, no telemetry.
- **Shared tokens stop working.** Every share and every copy (cURL, URL, body, value) replaces the signature of signed tokens (JWT): they stay readable, but the server refuses them.
- **Masking is one line away.** `exportRedaction: .standard` hides `Authorization`, cookies, API keys, tokens and passwords with `***`.
- **Safe Export** encrypts the whole session with a password (AES-256-GCM, PBKDF2-SHA256, 600,000 iterations).

[Data & security →](https://diagnostic-sdk.allamelarbi.com/security)

---

## 🔁 Replay a bug in 3 steps

1. **Record.** The tester reproduces the bug, then shares the session from the dashboard.
2. **Import.** You open the file in **History** on your device and tap **Replay**.
3. **Reproduce.** Use the app: matching requests get the recorded responses. Edit one, or simulate a timeout, to test the edge cases.

[Replay a session, step by step →](https://diagnostic-sdk.allamelarbi.com/docs/guides/replay-a-session)

<details>
<summary><b>More details</b></summary>

<br>

**Floating button**

- Lives in its own overlay window: your view hierarchy is never touched, and only the button catches touches.
- Outside a replay it can be hidden only when shake is on, so a shake can bring it back.
- During a replay any button can be hidden, including the replay button shown when there is no floating button. It comes back after 10 seconds to remind you that replay is on.
- Accessibility identifier: `diagnostic.floatingButton`, handy to exclude it from UI tests.

**Screenshots**

- Screenshots are off each time the app starts. Turn them on with the switch at the top of **Captures** to show the camera button.
- The camera button has its own place on screen, separate from the floating button. It stays visible over your app and inside the dashboard as long as screenshots are on. Drag it anywhere: it moves to the nearest side, and its place is remembered when `floatingButtonPersistsPosition` is on.
- Touch and hold the camera button, or right-click it on iPad, to open **Captures** or turn screenshots off. The switch at the top of **Captures** turns them off too. Turning them off deletes the screenshots, after a confirmation.
- Set `isScreenshotCaptureEnabled` to `false` to remove the camera button and the **Captures** tab.
- In **Captures**, choose **By Screen** for one card per screen, or **By Time** for every image from newest to oldest. The choice is remembered. The menu of a card selects, shares or deletes all the images of that screen.
- **Share as ZIP**, in **Captures** or in the Live export menu, puts the current session and the screenshots you pick in one file. Choose the session formats: session file, HTML report, text report, encrypted session. Your choice of formats is remembered. The password protects the encrypted session only, not the rest of the ZIP. A large export shows its progress and can be cancelled.
- Screenshots show your app without the SDK controls. Share or delete one, several or all of them: tap **Select**, then slide across the images to pick several at once.
- A flash and the number on the camera button confirm each capture. Nothing else covers your app. Open, note, annotate, share or delete the images in **Captures**.
- Notes are added to the ZIP in `Screenshots/Notes.txt`. They are not sent with **Images Only**.
- A green mark shows the screenshots you already shared. It goes away when you annotate the image or change its note.
- They belong to the current session: they are kept while the app runs, never backed up, and deleted the next time the app starts. Share the ones you need before closing the app. **Clear** in Live keeps them.
- Use **Annotate** to draw on a screenshot. Token invalidation and masking don't apply to images: cover sensitive data before sharing.
- The system keyboard and protected content may be missing from the image.
- To take a screenshot from your own code, call `DiagnosticUIManager.shared.captureScreenshot()`. It does nothing while screenshots are off.
- Accessibility identifier of the camera button: `diagnostic.screenshotButton`.

**Replay**

- Edit a recorded response for the current replay only: status, headers, JSON / form / XML body, or a network error (timeout, offline, lost connection, unknown host, TLS failure). Edits are never written to the file.
- When the app relaunches with replay on, its first requests wait while you choose **Start with replay** or **Start without replay**.
- Matching compares the query, headers and body. Headers that change on every launch (`Authorization`, `Cookie`, `User-Agent`, `Date`, `X-Request-ID`…) are ignored; ignore more fields, or turn a part off, in Replay settings.
- A request not replayed? Open it in Live: **Match check** shows which field differs.

**Session details**

- Tap the session at the top of **Live** or of a recorded session to see its details by role, in three tabs: **Session**, **App** and **Device**. Swipe to change tab, or copy everything in one tap.
- Set `environmentName` (for example `"Staging"`) to show which environment the session comes from. Without it, the line is not displayed. The Debug or Release configuration is recorded automatically.
- Session files, encrypted files, HTML reports and text reports carry the DiagnosticSDK version that recorded them. Both reports show the same details, grouped by role. In an encrypted file, this version is readable without the password.
- Any other value that is not available, for example in an older file, is shown as `-`, never guessed.

**About**

- Tap ⓘ in **Live** to see the installed version, open the changelog, see what the website offers (guided tour, Session Studio, Playground, documentation) and to report a bug. Open the website on a computer: it is made for a large screen.
- The bug report opens GitHub in the browser with the SDK version, iOS version and device filled in. It never includes your app's name or data, and the SDK itself sends nothing.

</details>

---

## 📋 Requirements

| iOS | Xcode | Dependencies | Frameworks |
|:-:|:-:|:-:|:-:|
| 15.0+ | 16+ | None | UIKit & SwiftUI |

---

## 🤝 Contributing & support

| | |
|---|---|
| 🐞 **Found a bug?** | [Open a bug report](https://github.com/elarbi-allam/DiagnosticSDK/issues/new?template=bug_report.md) |
| 💡 **Have an idea?** | [Suggest a feature](https://github.com/elarbi-allam/DiagnosticSDK/issues/new?template=feature_request.md) |
| 🛠️ **Want to help?** | Read the [contributing guide](CONTRIBUTING.md) |
| 🔒 **Security issue?** | Report it privately, see the [security policy](SECURITY.md) |
| 🤗 **Community** | Please follow the [code of conduct](CODE_OF_CONDUCT.md) |

---

<div align="center">

**MIT licensed** · Made for iOS developers and QA teams · [diagnostic-sdk.allamelarbi.com](https://diagnostic-sdk.allamelarbi.com)

</div>
