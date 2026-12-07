# Contributing to DiagnosticSDK

Thank you for helping make DiagnosticSDK better. This guide explains how to report a problem, propose a change and get a pull request merged quickly.

> [!TIP]
> New here? Start with the [documentation](https://diagnostic-sdk.allamelarbi.com/docs) and the [Playground](https://diagnostic-sdk.allamelarbi.com/playground). They show what the SDK does and how it is configured.

## Table of contents

- [Ways to contribute](#ways-to-contribute)
- [Before you start](#before-you-start)
- [Set up the project](#set-up-the-project)
- [Make your change](#make-your-change)
- [Open a pull request](#open-a-pull-request)
- [Review and release](#review-and-release)

## Ways to contribute

| You want to… | Do this |
|---|---|
| Report a bug | Open a [bug report](https://github.com/elarbi-allam/DiagnosticSDK/issues/new?template=bug_report.md) with the steps to reproduce it. |
| Suggest an idea | Open a [feature request](https://github.com/elarbi-allam/DiagnosticSDK/issues/new?template=feature_request.md) and describe the problem it solves. |
| Fix or improve something | Comment on the issue first, then open a pull request. |
| Report a security problem | **Do not open a public issue.** Follow the [security policy](SECURITY.md). |

## Before you start

- **Search first.** Your bug or idea may already be tracked in the [issues](https://github.com/elarbi-allam/DiagnosticSDK/issues).
- **Discuss larger changes.** For a new feature, a public API change or a change to the session file format, open an issue before writing code. It avoids work that cannot be merged.
- **Keep it focused.** One pull request should solve one problem.

## Set up the project

**Requirements**

- Xcode 16 or later
- iOS 15 or later as the deployment target (the SDK supports iOS 15+)
- An iOS simulator

**Clone and open**

```bash
git clone https://github.com/elarbi-allam/DiagnosticSDK.git
cd DiagnosticSDK
open DiagnosticSDK.xcodeproj
```

**Run the tests**

In Xcode, select the `DiagnosticSDK` scheme and press **⌘U**. From the terminal:

```bash
xcodebuild test -scheme DiagnosticSDK -destination 'platform=iOS Simulator,name=iPhone 16'
```

Every pull request must keep the whole test suite green.

**Try it in an app**

Add the package to a test app through **File → Add Package Dependencies… → Add Local…**, then call `NetworkInterceptor().start()` at launch. See the [Quickstart](https://diagnostic-sdk.allamelarbi.com/docs/quickstart).

## Make your change

**Branches**

Create a branch from `main` with a short, descriptive name:

```text
feat/replay-network-errors
fix/history-import-large-file
docs/configuration-examples
```

**Code style**

- Follow the conventions already used in the project: Swift API Design Guidelines, MVVM for the UI, small focused types.
- Use explicit English names. A good name is better than a comment.
- Keep business logic out of SwiftUI views and UIKit view controllers.
- Do not add third-party dependencies. The SDK has none, on purpose.
- Main-thread UI code is `@MainActor`. Do not block the main thread with file or network work.

**Tests**

- Add or update tests for every behaviour you change.
- Name tests after the behaviour they check, for example `testHeaderlessResponseIsServedWithItsBodyAndInferredHeaders`.

**Public API and file format**

- A change to a `public` symbol, a default value or the session file format must be called out in the pull request, with its migration path.
- Older session files must keep opening.

**Documentation**

- Update `README.md` when you add or change an option.
- Mention user-visible changes in the pull request so they can go into the changelog.

**Privacy**

DiagnosticSDK records network traffic. Never log, print or send captured data anywhere. Nothing leaves the device unless the user shares it.

## Open a pull request

1. Rebase on the latest `main`.
2. Run the full test suite.
3. Push your branch and open a pull request against `main`.
4. Fill in the pull request template: what changed, why, how you tested it, and any breaking change.

**Commit messages** are one line, in English, starting with a verb in the imperative mood, at most 72 characters:

```text
Serve recorded responses that have no headers
Fix the import of traces above 200 MB
```

## Review and release

- A maintainer reviews every pull request. Expect questions: they are part of the process, not a rejection.
- Changes are squashed or merged into `main` once approved and green.
- Releases follow [Semantic Versioning](https://semver.org): a breaking change means a new major version.

Thank you for contributing! 🙌
