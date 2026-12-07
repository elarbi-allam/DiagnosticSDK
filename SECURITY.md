# Security policy

DiagnosticSDK records the network traffic of the apps that embed it. We take its security, and the privacy of that data, seriously.

## Supported versions

Security fixes are released for the latest major version.

| Version | Supported |
|---|---|
| 2.x | ✅ Yes |
| 1.x | ❌ No, please upgrade |

## Reporting a vulnerability

> [!IMPORTANT]
> **Please do not report security problems in a public issue, discussion or pull request.**

Report them privately through GitHub:

1. Open the **[Security](https://github.com/elarbi-allam/DiagnosticSDK/security)** tab of this repository.
2. Click **Report a vulnerability**.
3. Describe the problem with as much detail as you can.

**A good report includes**

- the affected version of DiagnosticSDK and of iOS;
- the steps to reproduce, or a proof of concept;
- what an attacker could do, and under which conditions;
- any idea you have for a fix.

## What happens next

| Step | Target |
|---|---|
| Acknowledgement of your report | within 3 working days |
| First assessment and severity | within 7 working days |
| Fix released, for confirmed issues | as soon as possible, depending on severity |

You will be kept informed along the way. Once the fix is released, the issue is published as a GitHub Security Advisory, and you are credited unless you prefer to stay anonymous.

## Scope

**In scope**

- leaks of captured data outside the device without a user action;
- weaknesses in Safe Export encryption or in token invalidation when sharing;
- ways for a crafted session file to crash the app, run code or read data it should not;
- the SDK being active or visible in a build where it should not be.

**Out of scope**

- the SDK linked into an App Store build against the [installation guidance](https://diagnostic-sdk.allamelarbi.com/docs/installation): it is a debug and QA tool;
- data a user chooses to share, for example a session file sent with real tokens after turning token invalidation off;
- problems in apps that embed the SDK, unless they come from the SDK itself.

## Good practices for integrators

- Start the SDK only in Debug and internal QA builds, inside `#if DEBUG` or your own flag.
- Link the package only to the targets you distribute internally, so App Store builds contain none of its code.
- Keep token invalidation on (the default), and add a filter for opaque tokens or personal data.
- Prefer **Safe Export** when a session leaves your team.

See the [Data & security](https://diagnostic-sdk.allamelarbi.com/security) page for what the SDK records and where it stays.
