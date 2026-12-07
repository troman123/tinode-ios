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
- The original manifest was iOS-only. P003 removes the image-type blocker and now declares
  both iOS 17 and macOS 14 without changing the SwiftPM product shape.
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

**Change.** This patch originally added one file-local `import UIKit`. P003 supersedes that
specific implementation with a UIKit/AppKit image adapter while preserving the same public
avatar convenience semantics. The file header continues to carry the Apache-2.0 §4(b)
modification notice.

**Licence.** `LICENSE` is byte-identical to upstream and is left untouched. Upstream ships
no `NOTICE` file at the pinned commit, so none is fabricated here. Modified upstream files
are disclosed by P002/P003; `Package.swift`, `PATCHES.md` and the CI workflow are additions.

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

The core SDK now builds on iOS and macOS after P003. `TinodiosDB/` remains outside the
SwiftPM product and has not been audited or adapted for macOS.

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

---

## P003 — Share the core SDK between iOS and macOS

| Field | Value |
|---|---|
| Files | `Package.swift`, `TinodeSDK/model/Drafty.swift`, `TinodeSDK/model/TheCard.swift` |
| Type | Platform compatibility (generic) |
| Upstream baseline | `a4db1251549c40b7aa4f269cd79234eb4c07baff` |

**Reason.** The networking, Topic, message and protocol implementation is platform-neutral.
The only source-level blocker was avatar convenience API use of `UIImage`, plus an unused
UIKit import in `Drafty.swift`. Maintaining a second macOS IM implementation would fork the
protocol and state semantics for an image-type difference.

**Change.** `TheCard.swift` exposes one `TinodeNativeImage` alias backed by `UIImage` on
UIKit and `NSImage` on AppKit. PNG encode/decode is a file-local platform adapter. Drafty
removes its unused UIKit import, and the SwiftPM manifest declares iOS 17 and macOS 14.
No wire model, Topic state, authentication or message behaviour changes.

**Verification.** `swift build` on macOS completes successfully. The consuming app must
still run both iOS Simulator/device and macOS target builds before this patch is locked.

**Upstream status.** Not yet submitted. Generic upstream candidate.

---

## P004 — Expose an automatic reconnect opt-out

| Field | Value |
|---|---|
| Files | `TinodeSDK/Tinode.swift` |
| Type | Connection policy API (additive; generic) |
| Upstream baseline | `a4db1251549c40b7aa4f269cd79234eb4c07baff` |

**Reason.** Applications which own a process-wide reconnect policy need to disable the
SDK's private exponential reconnect loop. Without a public opt-out, an application retry
loop and the SDK loop can race, amplify reconnect storms, and apply different backoff
curves.

**Change.** `Tinode.connect` accepts `reconnectAutomatically`, defaulting to `true` so all
existing callers retain upstream behavior. The value is forwarded to the existing internal
`Connection.connect(reconnectAutomatically:withParam:)` API and retained for explicit
`reconnectNow` calls, so a manual attempt cannot silently re-enable the SDK scheduler.
No application endpoint, credential, token lifecycle, or product-specific retry rule is
added to the fork.

**Verification.** The consuming FriendshipIM app builds both iOS and macOS against the
opt-out, and its deterministic reconnect tests verify that only the application scheduler
owns the `1/2/4/8/16/30` second retry curve.

**Upstream status.** Not yet submitted. Generic upstream candidate.

**Removable after upstream merge.** Yes.

---

## P005 — Raise WebSocket `maximumMessageSize` to 2 MiB and bound outbound debug logging

| Field | Value |
|---|---|
| Files | `TinodeSDK/WebSocket.swift`, `TinodeSDK/Tinode.swift` |
| Type | Transport reliability & logging hygiene (generic) |
| Upstream baseline | `a4db1251549c40b7aa4f269cd79234eb4c07baff` |

**Reason.** `URLSessionWebSocketTask` defaults `maximumMessageSize` to 1 MiB (1,048,576 bytes). Servers configured with a 512 KiB `max_message_size` plus JSON framing or batched `{meta}` envelopes can approach or exceed 1 MiB and trigger `EMSGSIZE` disconnects. In addition, `Tinode.send(payload:)` logged the entire serialized JSON frame verbatim at debug level, causing large message bodies to flood unified logs.

**Change.** `WebSocket.connect(req:)` sets `socket.maximumMessageSize = WebSocket.defaultMaximumMessageSize` (`2 * 1024 * 1024` bytes). `Tinode.send(payload:)` logs only the byte count when an outbound frame exceeds 2,048 bytes.

**Verification.** `swift test` in `TinodeSDKTests` verifies `WebSocket.defaultMaximumMessageSize == 2 * 1024 * 1024`.

**Upstream status.** Not yet submitted. Generic upstream candidate.

**Removable after upstream merge.** Yes.

---

## P006 — Authoritative hard-delete wire parsing, contiguous `maxDel`, and no blind hard-delete replay

| Field | Value |
|---|---|
| Files | `TinodeSDK/model/JSONValue.swift`, `TinodeSDK/model/ServerMessages.swift`, `TinodeSDK/Storage.swift`, `TinodeSDK/Topic.swift`, `TinodeSDK/Tinode.swift`, `TinodeSDKTests/TinodeSDKTests.swift` |
| Type | Protocol & storage reliability (generic) |
| Upstream baseline | `a4db1251549c40b7aa4f269cd79234eb4c07baff` |

**Reason.** Upstream `Topic.delMessages(..., hard: true)` queued hard deletes in storage before server confirmation, allowing `syncAll()` to blindly replay rejected or disconnected hard deletes on reconnect, and unconditionally deleted local cache on any `200`/`304` `{ctrl}` response even if `delseq` was absent. Upstream `Topic.routePres(.kDel)` also blindly jumped `maxDel` over un-synced gaps, and `DelValues`/`MsgServerPres`/`MsgServerCtrl` did not surface structured delete log fields (`entries`, `has_more`, `server_del`, `hard`, `root_seq`, `actor`, `delseq`) or float `msgDelAge` server parameters.

**Change.**
- `JSONValue.swift` & `Tinode.swift`: accept JSON floats in `asInt64()`/`asDouble()` and expose `getServerDoubleLimit(for:withDefault:)` for parameters such as `msgDelAge`.
- `ServerMessages.swift`: add `DelEntry`, extend `DelValues` (`entries`, `hasMore`, `serverDel`), extend `MsgServerPres` (`hard`, `rootSeq`), add `MsgServerCtrl` range/delete accessors (`delIdParam`, `delSeqParam`, `rootSeqParam`, `actorParam`) and HTTP status constants (`204`, `304`, `403`, `404`, `409`, `422`).
- `Storage.swift`: add default-implemented `msgDelete(topic:del:)`, `msgDelete(topic:pres:)`, and `msgDeleteConfirmed(topic:ctrl:requestedRanges:hard:)` hooks preserving full compatibility for existing conformers.
- `Topic.swift`: stop calling `msgMarkToDelete` for `hard: true`, stop replaying hard deletes in `syncAll()`, fail-closed when `200`/`304` lacks `delseq`, advance `clear`/`maxDel` only after `Storage` delete persistence returns `true`, and advance `maxDel` strictly contiguously on `{pres del}` / `{ctrl}` while honoring `has_more` / `server_del` on `{meta del}`.

**Verification.** `swift test` in `TinodeSDKTests` passes all P005/P006 unit tests.

**Upstream status.** Not yet submitted. Generic upstream candidate.

**Removable after upstream merge.** Yes.
