# Fork patch ledger

This fork tracks upstream [`tinode/ios`](https://github.com/tinode/ios). Every deviation from
the upstream tree is listed here so it can be re-evaluated on each upstream sync and dropped
once merged upstream.

Only generic, upstream-contributable changes belong in this repository: build/packaging
compatibility, protocol/concurrency/error/logging fixes and tests. Application-specific
business rules, private endpoints, credentials and product models must never be added here.

| Upstream baseline | `a4db1251549c40b7aa4f269cd79234eb4c07baff` (`master`, 2025-09-04) |
|---|---|

---

## P001 — Add SwiftPM manifest

| Field | Value |
|---|---|
| Files | `Package.swift` (new) |
| Type | Packaging (additive; no upstream file modified) |
| Upstream baseline | `a4db1251549c40b7aa4f269cd79234eb4c07baff` |

**Reason.** The repository ships only Xcode projects, so the SDK cannot be consumed through
Swift Package Manager. The manifest exposes the existing `TinodeSDK/` sources as a library
product without moving or rewriting any source file.

Notes:

- `TinodeSDK/Info.plist` and `TinodeSDK/TinodeSDK.h` are excluded — they belong to the Xcode
  framework target. Leaving them in place makes SwiftPM fail with "found unhandled resource".
- Platform is declared as iOS only. This is a source-level constraint, not a packaging
  preference: `TinodeSDK/model/TheCard.swift` uses `UIImage`, which is unavailable on macOS.
  `swift build` / `swift test` on a macOS host therefore fail by design.
- `TinodiosDB/` is intentionally **not** exposed as a product. It depends on SQLite.swift and
  SwiftKeychainWrapper (see `Podfile`) and needs its own dependency and licence review first.

**Verification.** `swift package describe` succeeds; iOS Simulator `xcodebuild build` and
`xcodebuild test` succeed (see P002 for the fix that was required to reach a green build).

**API surface.** The SwiftPM product exposes the same API as the existing Xcode framework
target. Compared with `swift-api-digester -dump-sdk` (iOS Simulator, arm64, iOS 17):

| Build | Public declarations |
|---|---|
| `TinodeSDK.xcodeproj` framework | 1132 |
| SwiftPM `TinodeSDK` product | 1104 |

Every SwiftPM declaration is present in the framework build (SwiftPM-only: 0). The 28
framework-only entries are not SDK API: 26 are compiler built-in SIMD/C typealiases
(`__Float16x4_t`, `__NSConstantString`, …) pulled in through the umbrella header, and 2 are
the framework version symbols `TinodeSDKVersionNumber` / `TinodeSDKVersionString` generated
from `TinodeSDK.h`. Packaging as a SwiftPM library therefore neither adds nor removes any
Tinode API; it only drops the Objective-C framework wrapper symbols.

**Upstream status.** Not yet submitted. Candidate for upstream contribution.

**Removable after upstream merge.** Yes, if upstream adds an equivalent manifest.

---

## P002 — Add missing `import UIKit` to `TheCard.swift`

| Field | Value |
|---|---|
| Files | `TinodeSDK/model/TheCard.swift` |
| Type | Build correctness (generic) |
| Upstream baseline | `a4db1251549c40b7aa4f269cd79234eb4c07baff` |

**Reason.** `Photo` and `TheCard` reference `UIImage` directly (`cachedImage`,
`init(image:)`, `var image`, `init(fn:avatar:note:)`) but the file does not import UIKit.
The module only compiles because another file in the same module (`TinodeSDK/model/Drafty.swift`)
imports UIKit, and that import is visible to sibling files **only under whole-module
compilation**. As soon as the module is compiled incrementally — which is what SwiftPM does —
type resolution fails:

```text
TinodeSDK/model/TheCard.swift:22:30: error: cannot find type 'UIImage' in scope
TinodeSDK/model/TheCard.swift:53:36: error: cannot find type 'UIImage' in scope
TinodeSDK/model/TheCard.swift:58:23: error: cannot find type 'UIImage' in scope
TinodeSDK/model/TheCard.swift:164:38: error: cannot find type 'UIImage' in scope
```

This reproduces on an **iOS Simulator** build, so it is not a macOS-only or SwiftPM-only
artefact — it is a latent defect in the source that the existing Xcode target configuration
happens to mask.

**Change.** One added `import UIKit`, plus a comment explaining why the import must be
file-local. No behaviour change: the same type is already used at these call sites.
The file header additionally carries the Apache-2.0 §4(b) modification notice.

**Licence.** `LICENSE` is byte-identical to upstream and is left untouched. Upstream ships
no `NOTICE` file at the pinned commit, so none is fabricated here. This is the only modified
upstream file; `Package.swift`, `PATCHES.md` and the CI workflow are additions.

**Verification.**

| Command | Result |
|---|---|
| `xcodebuild build -scheme TinodeSDK -destination 'platform=iOS Simulator,…'` | exit 0, 0 errors |
| `xcodebuild test -scheme TinodeSDK -destination 'platform=iOS Simulator,…'` | exit 0, 9 tests, 0 failures |

Before the change the same iOS Simulator build failed with the four errors quoted above.

**Upstream status.** Not yet submitted. Strong upstream candidate — it fixes a real defect
in the upstream tree and is independent of any packaging decision.

**Removable after upstream merge.** Yes.

---

## Known platform limitation (not a patch)

`swift build` and `swift test` executed on a macOS host fail with `no such module 'UIKit'`
at `TinodeSDK/model/Drafty.swift:8`. This is expected: the SDK genuinely depends on UIKit
(see P002). The supported verification path is an iOS or iOS Simulator build. This entry is
recorded so the failure is not mistaken for a regression.

**Opening the package in Xcode.** `platforms:` only declares a minimum version; it does not
stop Xcode from offering a macOS destination. A package opened with `xed Package.swift`
defaults its run destination to *My Mac*, so pressing Build/Test straight away reproduces the
failure above. Switch the destination to any iOS Simulator first.

---

## Upstream sync procedure

1. `git fetch upstream` and pick an explicit tag/commit.
2. Rebase or merge the fork branch against that commit, consulting this ledger.
3. Re-confirm every patch above is still necessary; drop the ones merged upstream.
4. Re-run: `swift package describe`, iOS Simulator `xcodebuild build` and `xcodebuild test`.
5. Update this ledger (baseline commit, verification results, upstream status).
6. Only then update the consuming project's lock file to the new 40-character SHA.
