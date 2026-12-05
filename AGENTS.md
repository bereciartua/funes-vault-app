# Agent instructions: Funes Vault

Funes Vault is a native Mac menu bar app that keeps a personal memory vault on the Mac and serves it to AI agents over a local MCP server, only as the user allows. An iPhone companion is a thin client of the Mac.

## The spec is the source of truth
Everything is defined in [`spec/`](spec/README.md). Read the relevant part before building a feature:
- **What to build next:** the phase plans in `spec/plans/` (tick their checklists as tasks land) and the [roadmap](spec/roadmap/roadmap.md).
- **Requirements:** `spec/product/03-requirements.md` (ids like `FR-D-12`; cite them in commits and tests).
- **The core rules:** `spec/domain/access-policy.md` (with test vectors T1–T46) and `spec/domain/domain-model.md`.
- **Architecture:** `spec/architecture/`; decisions in `spec/architecture/decisions/` (ADRs).

When a design changes, update the spec in the same change and add an ADR for architectural decisions. Record spike results in `spec/plans/spike-results.md`.

## Layout
- `Apps/FunesMac/`: the Mac app target (bundle `com.funesvault.mac`, `LSUIElement`, hardened runtime, not sandboxed, macOS 15+).
- `Apps/FunesiOS/`, `Apps/FunesShareExtension/`, `Apps/FunesIntents/`, `Apps/FunesNotifications/`: the iPhone app (`com.funesvault.ios`, iOS 18+) and its share, App Intents/Control and notification service extensions (`.share`, `.intents`, `.notifications`), all in App Group `group.com.funesvault`; all but the share extension (which never reads the Keychain) are also in Keychain access group `<team>.com.funesvault.shared`. The Intents extension also holds the Home Screen widgets (Pulse, Remember, Rhythm; `OverviewWidgets.swift`, one `OverviewProvider` reading the overview cache). `Apps/FunesShared/` (the App Intents: "Remember in Funes", the Control's and the widgets'; Home's chart views; the widgets' kinds) is compiled into the app and the Intents extension. Their Info.plists and entitlements are `Apps/<target>-Info.plist` and `Apps/<target>.entitlements`. The app also has iCloud (`iCloud.com.funesvault`), Push Notifications and Time Sensitive Notifications, for approvals (task 5.6).
- `Packages/FunesProtocol/`: shared Mac + iOS types and logic. **No dependencies** beyond system frameworks.
- `Packages/FunesCore/`: vault logic, Mac only. Depends on FunesProtocol and GRDB. **No AppKit, SwiftUI, MCP or networking UI** here.
- `Packages/FunesMCP/`: the MCP adapter: tool contract (`Sources/FunesMCP/Resources/mcp-tools.json`), `RequestPipeline`, handlers, key files, and the `funes-mcp-test-server` (FUNES_MCP_TEST) the Python harness drives. Depends on FunesCore and BridgeKit; no AppKit ([ADR-0017](spec/architecture/decisions/0017-funes-mcp-package.md)).
- `Packages/FunesCompanion/`: the Mac's side of the iPhone companion: the listener on 47626, pairing, the device registry and the method handlers, which call FunesCore as the owner. Depends on FunesCore, FunesProtocol and BridgeKitCore (its HTTP parser); no AppKit. Its tests also run the iPhone's `CompanionClient` against the real router.
- `Packages/FunesPhone/`: the iPhone's side: the device keys (Secure Enclave, with a Keychain fallback), the pairing record, `CompanionClient` (pairing, address selection, retries), the capture queue (`CaptureQueue`, SQLite in the App Group, each call under a `SuspensionGuard` background-execution assertion so iOS can't suspend the app holding its lock; `CaptureDelivery` with its backoff; `InFlightWork`, the queue work the background refresh waits for; `AppSignal`, the Darwin notifications between the app and its extensions), and the view models of Search, the memory detail and the Inbox (`SearchModel`, `MemoryDetailModel`, `InboxModel`, which call the Mac through `CompanionCalling`) and of the status bar (`ReachabilityTracker`, `BannerState`, `UnreachableDiagnosis`, `StatusBarTimeline`), the overview (`OverviewCache`, `OverviewModel`, `OverviewDigest`; `WidgetSnapshot`, the widgets' entries), and demo mode (`DemoVault`, from the bundled `Resources/demo-vault.json`, and `PhoneServices`, which gives the app the paired Mac's client or the demo vault). New logic goes here, with tests; the app's `PhoneModel` and `CaptureModel` wire it to the SwiftUI views. The app and all three extensions (Share, Intents, Notifications) link it. iOS 18 and macOS 15, so `swift test` runs it on the Mac. Depends on FunesProtocol only (and the system's `SQLite3`).
- `Packages/BridgeUI/`: UI pieces copied from EK Bridge (tier 2): `Upstream/` as copied, `Sources/BridgeUI/` adapted (approval queue and panels, Activity store, agent and cloud setups, one-click setup, Remote Access page logic), plus the menu bar panel's models written for Funes (`MenuBarPanel.swift`: what waits, the Agents and Remote Access tiles; `PanelField.swift`: the field's keys and draft) and the update coordinator (`UpdateCoordinator.swift`: when a downloaded update relaunches, and what a quit, Restore, Erase or Move asks about unsaved edits; the app wires Sparkle and its alerts to it). See its `PROVENANCE.md`.
- `Apps/FunesMCPLauncher/`: the `funes-mcp` launcher, embedded in `FunesVault.app/Contents/MacOS/`.
- `FunesVault.xcodeproj`: plain Xcode project using folder-synchronized groups, so new source files in `Apps/*` need no project-file edits.
- BridgeKit (`BridgeKitCore` and `BridgeKitRemote`, repo [`bereciartua/bridgekit`](https://github.com/bereciartua/bridgekit)) is an external package, pinned to exactly `0.4.1` in `Packages/FunesMCP/Package.swift`, `Packages/BridgeUI/Package.swift`, `Packages/FunesCompanion/Package.swift` and the Xcode project.

## Commands
```bash
sh scripts/test.sh
```
Runs everything below. Individually:
```bash
swift test --package-path Packages/FunesProtocol
```
```bash
swift test --package-path Packages/FunesCore
```
```bash
swift test --package-path Packages/FunesMCP
```
```bash
swift test --package-path Packages/BridgeUI
```
```bash
swift test --package-path Packages/FunesCompanion
```
```bash
swift test --package-path Packages/FunesPhone
```
```bash
swift build --package-path Packages/FunesMCP --product funes-mcp-test-server
python3 Tests/mcp/mcp_test.py "$(swift build --package-path Packages/FunesMCP --show-bin-path)/funes-mcp-test-server" Tests/mcp/fixtures/tools.json
python3 Tests/mcp/remote_test.py "$(swift build --package-path Packages/FunesMCP --show-bin-path)/funes-mcp-test-server"
```
Debug builds of the app and `funes-mcp` honour `FUNES_DATA_DIR`, so a development vault never touches the real one; `--dev-seed` fills an empty one with sample memories and a Claude Code agent.
```bash
sh scripts/check_log_privacy.sh
```
User-facing text lives in `Apps/FunesMac/Localizable.xcstrings` (the app's and BridgeUI's strings, and FunesCore's `FactsActivityWords`) and, for the iPhone, in each target's `Localizable.xcstrings` under `Apps/FunesiOS`, `Apps/FunesShareExtension`, `Apps/FunesIntents` and `Apps/FunesNotifications` (the app's and the notification extension's also hold FunesPhone's approval words). After changing UI text, build the app (test.sh does) and update the catalog; test.sh fails while it's out of date:
```bash
sh scripts/sync_strings.sh
```
The bundled embedding model isn't in git. Fetch and convert it once (Python 3.11; cached in `~/Library/Caches/com.funesvault.dev/`); without it the model-dependent tests skip:
```bash
sh scripts/fetch_embedding_model.sh
```
```bash
xcodebuild -project FunesVault.xcodeproj -scheme FunesMac -configuration Debug -destination 'generic/platform=macOS' -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO SWIFT_EMIT_LOC_STRINGS=YES build
```
The iPhone app builds for a generic device, with no simulator runtime or signing:
```bash
xcodebuild -project FunesVault.xcodeproj -scheme FunesiOS -configuration Debug -destination 'generic/platform=iOS' -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO SWIFT_EMIT_LOC_STRINGS=YES build
```
The iPhone app's App Store build: `sh scripts/ios_release.sh` archives and checks it; `--export` and `--upload` need the maintainer's go-ahead ([spec/release/app-store](spec/release/app-store/README.md)).

The UI-review build (sample data, never the real vault) also compiles in test.sh; `sh scripts/ui_snapshots.sh` runs it and captures every screen, light and dark.

## Conventions
- **Swift 6 language mode, strict concurrency.** Packages use `swift-tools-version: 6.0`.
- **Never log memory text, task text or keys.** Use `Logger(subsystem: "com.funesvault.mac", category: …)` (`com.funesvault.ios` on the iPhone), and interpolate user content only with `privacy: .private`. No `print(` in app or package sources. `scripts/check_log_privacy.sh` enforces this in CI; a line that genuinely needs `.public` must carry a `// log-safe: <reason>` comment.
- **Fail closed.** Any doubt in an access decision is a refusal ([ADR-0009](spec/architecture/decisions/0009-fail-closed-owner-device.md)). Denials report withheld counts, never ids ([ADR-0012](spec/architecture/decisions/0012-withheld-counts-not-ids.md)).
- **Tests:** Swift Testing (`@Test`, `#expect`) in packages; XCTest only for UI tests; Python for protocol harnesses. Golden files under `Tests/**/fixtures`, regenerated with `UPDATE_GOLDENS=1`.
- **Dependencies:** only BridgeKit, GRDB and Sparkle, each pinned to an **exact** version, plus one bundled model asset: `bge-small-en-v1.5` (BAAI, MIT) as Core ML, fetched at a pinned revision and checksum, never committed ([ADR-0016](spec/architecture/decisions/0016-bundled-bge-small-embeddings.md)). Ask before adding anything else.
- **Errors:** typed enums; user-facing text in String Catalogs; reason codes for agents.
- **Identifiers are final** from the first public release: bundle IDs `com.funesvault.*`, support folder `~/Library/Application Support/FunesVault/`, Keychain service `com.funesvault.provider`. See `spec/plans/project-setup.md`.
- **Git:** `main` is always releasable; feature branches, merged with a merge commit (squash merging is off), so each branch keeps its commits; releases are tags `vX.Y.Z`. Add a `CHANGELOG.md` entry for every user-visible change.
