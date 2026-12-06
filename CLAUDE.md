# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

**ForYouAndMe** is an iOS CocoaPods framework (+ Example app) for building research study mobile apps. It handles onboarding, surveys, diary notes, health data collection, wearable integrations, and task management. Deployment target and Swift version: see `s.ios.deployment_target` and `s.swift_version` in `ForYouAndMe.podspec`.

The pod version is defined in `ForYouAndMe.podspec` (`s.version`). Consuming apps (e.g. BetaTrack, CZI) reference it from the public GitHub repo via tag-based version pinning in their Podfiles.

## Commands

```bash
# Run tests (the verify command)
xcodebuild -workspace Example/ForYouAndMe.xcworkspace -scheme ForYouAndMe-Example -sdk iphonesimulator -destination 'id=<simulator id>' test

# Lint the podspec
pod lib lint ForYouAndMe.podspec

# SwiftLint, from the repo root (not Example/), binary not on PATH
./Example/Pods/SwiftLint/swiftlint
```

- **Simulator destination:** pick an installed simulator with `xcrun simctl list devices available` and pass it by `id=`. Several runtimes are installed, so a bare `name=` is often ambiguous. State the destination you used when reporting a run.
- **SwiftLint** runs as a build phase that does `cd ..` first, so running it from `Example/` applies default thresholds and reports false errors. Judge a change by the warning delta, not the absolute count. `.swiftlint.yml` has a custom rule (FUAM-3522) that bans a raw `DateFormatter()` in `Classes/Services/Network`: server-bound datetimes go through `ApiDateFormatter` / `Date.utcDateTimeString()`.
- **`Example/Pods/` is committed**, unusually for a CocoaPods project. `pod install` rewrites `Podfile.lock`, `Manifest.lock` and `Pods.xcodeproj` as tracked changes. Stage paths explicitly, never `git add -A`, and never delete or list that tree as a disposable artefact. `git ls-files --error-unmatch <path>` tells whether a path is tracked; only `Pods.xcodeproj/xcuserdata/` inside it is ignored. If the tree gets deleted, `git restore Example/Pods` recovers it.

## Required Setup Files (not in git)

The Example app needs two gitignored plists:
- `Example/ForYouAndMe/GoogleService-Info.plist`: Firebase config
- `Example/ForYouAndMe/ProjectInfo.plist`: study config (`api_base_url`, `oauth_base_url`, `study_id`, `pin_code_suffix`). A sample exists as `ProjectInfo_sample.plist`.

A fresh worktree has neither. Copy both from the main checkout's `Example/ForYouAndMe/` (they sit directly there, not under `Supporting Files/`), then `cd Example && pod install`. Without them the build fails in ways that look like code problems.

## Working rules

- **Done means proven.** End every task with the verify command's real `TEST SUCCEEDED` line and destination plus proof from use (next rule). There is no CI gate (`azure-pipelines.yml` untouched since 2020, no Bitbucket status checks), so the local run is the only evidence before a merge or release. If you cannot see how to prove a change, ask for a way.
- **Use it like a person.** Build the Example app (the test command with `build` instead of `test`, plus `-derivedDataPath <scratch dir>`), then `xcrun simctl install <id> <dd>/Build/Products/Debug-iphonesimulator/ForYouAndMe_Example.app` and `xcrun simctl launch <id> com.czi.4youandme.staging`, drive the changed flow and keep `xcrun simctl io <id> screenshot` captures. The app talks to the study its `ProjectInfo.plist` points at, so getting past login needs a participant on that study: ask for one. Host `Info.plist` flags, HealthKit, SensorKit, camera and spirometer flows need a host app on a device (`ios-host-validator` agent, hub `/ios-host-qa` skill); report them as unverified until then.
- **Feature map:** `docs/FEATURE_MAP.md` says how to reach each feature and what result proves it. Update it in the same PR as the feature.
- **The builder never grades.** Verification and review come from a fresh agent given only the ticket or spec and the branch, never the building conversation, so it judges the result rather than the builder's reasoning.
- **A second model reviews:** also run `codex review --base origin/develop`.
- **Guard the one-way doors.** Code reverts with a PR; these do not, and need Jules first: any push to `github` and any tag (hosts pin them), `pod trunk push` (a version cannot be republished, only fixed forward), and study-string or ActiveAdmin edits on production (live at once on both platforms). Changes to what data is captured or uploaded (HealthKit, SensorKit, Terra, payload schemas, day boundaries), consent flows and restriction-flag parsing need his explicit review in the PR. Driving the app writes real records (consent, answers, diary notes) to its backend: staging test participants only.
- **Every correction becomes a check.** Turn it into a Quick/Nimble spec in `Example/Tests/` (runs in the verify command) or a `.swiftlint.yml` custom rule (runs in the build phase, like FUAM-3522); a line in this file or an agent is the fallback.

## Architecture

**MVVM-C (MVVM + Coordinators)** with a service locator pattern.

### Service Layer (`Services.swift`)
`Services.shared` is the central singleton that wires everything together:
- `repository: Repository`: data access (wraps `NetworkApiGateway` via Moya)
- `navigator: AppNavigator`: all navigation and coordinator management
- `analytics: AnalyticsService`: Firebase analytics
- `healthService` / `sensorKitService` / `terraService`: health data collection (conditional on the compilation flags below)
- `deeplinkService`, `cacheService`, `deviceService`, `mirSpirometryService` (spirometer, vendored `MirSmartDevice.xcframework`, code in `Classes/Services/MirSpirometry/`)

Entry point: `FYAMManager.startup()` called from the host app's `AppDelegate`.

### Navigation
`AppNavigator` (large file) manages the entire app flow. Section-specific coordinators in `Classes/UI/Navigator/` handle sub-flows (onboarding, surveys, video diary, opt-in, spirometry, etc.). No storyboards: all UI is programmatic using **PureLayout**.

### ViewControllers
All inherit from `BaseViewController` which provides shared access to services (`navigator`, `repository`, `analytics`) and manages the floating action button (FAB) for diary entries.

### Networking
- `DefaultService` enum defines 100+ API endpoints
- `NetworkApiGateway` implements the Moya-based network layer
- `TestNetworkApiGateway` provides stubs when `Constants.Test.NetworkStubsEnabled` is true (DEBUG only)
- Custom JSON mapping via `Japx` + `ModelMapper/` at the repo root (protocol: `Mappable`, `Convertible`)

### Reactive Programming
RxSwift throughout: all async operations return `Single<T>` or `Observable<T>`. `DisposeBag` for memory management.

### Compilation Flags
- `HEALTHKIT` enables HealthKit and `SENSORKIT` enables SensorKit, independently. A host sets them in its Podfile `post_install` via `SWIFT_ACTIVE_COMPILATION_CONDITIONS` (see `Example/Podfile`).
- `TERRA` is not set by hand: the `ForYouAndMe/Terra` subspec defines it through `pod_target_xcconfig`, so a host that wants Terra adds `pod 'ForYouAndMe/Terra'`.

## Gotchas

- **Host-app restriction flags must fail closed.** `HostAppConfig` (`ForYouAndMe/Classes/Entities/ProjectInfo.swift`) reads host flags from the host's `Info.plist`, in two shapes. The **array** keys `FYAMDiaryNoteTypes` and `FYAMReflectionTypes` (read through `noteTypes(...)`) carry the FUAM-4031 trap: `as? [String]` bridges all or nothing, so one stray non-string element nils the cast, the array parses as empty, and an "empty means permissive" fallback re-enables what the key restricts. Parse with `(value as? [Any] ?? []).compactMap { ($0 as? String)?.lowercased() }`. The **Bool** keys `FYAMHealthKitIgnoreOptInConsent` and `FYAMSensorKitIgnoreOptInConsent` (read through `flag(...)`) share the principle but not the fix: the array cast on a `<true/>` entry yields `[]` and silently turns the flag off. These restrictions are usually a study's compliance requirement, so a silent fail-open is a compliance incident. A fifth key, `FYAMDarkModeAllowed` (Bool or YES/NO string, read through `darkModeAllowed(...)`), asserts on an unrecognised value and falls back to light. Absence is valid and deliberately outside `ProjectInfo.validate()`: the Bool consent keys default to `false`, the array keys to every type, `FYAMDarkModeAllowed` to `true`.
- **Many wording tickets are study config, not code.** Study strings are free-form backend JSONB, live immediately, shared byte-for-byte with Android. `TaskSectionCoordinator.customizeTaskTexts()` pushes every study string prefixed `RK_` into the vendored `FYAMResearchKit` fork's `ORKCustomText`, so any ResearchKit task text is overridable per study (locale hardcoded "en"). My Compass Log cell labels (`DIARY_NOTE_*_CELL`, around `StringsProvider.swift:197-202`) are study strings too, used as the fallback when `data.title` is nil. Check for a study string before writing Swift. A new `RK_*` key is appended to the study's existing strings map in ActiveAdmin, never a replacement of it. The reaction-time circle is tinted with the study theme color, so its wording has no correct global default: fix it per study.
- **Collection-plan day boundaries are UTC midnight, by design.** `participantTimeZone` is nil in practice because `@TimeZoneCodable` (`Utility/PropertyWrappers.swift`) decodes but never encodes, so the cached `User` reads back without a zone. Jules accepted UTC after a spike (aggregations already display in the participant's zone): do not file it as a defect, and do not "fix" the cache round-trip in passing, since that moves every participant's day boundaries.

## Git Workflow & Branching

**Git-flow model** with two long-lived branches and two remotes:

| Branch | Purpose |
|--------|---------|
| `develop` | Integration branch: all feature/bugfix PRs merge here |
| `master` | Release branch: receives merges from develop for releases |

**Remotes:**
| Remote | Repo | Purpose |
|--------|-----|---------|
| `origin` | Bitbucket `agileopssrl/4youandmeios` (the SSH host alias is machine-local, check `git remote -v`) | Internal: PRs |
| `github` | `https://github.com/4YouandMeData/4YouandMeiOS.git` | Public: pod source for consuming apps |

**Branch naming:** `feature/FUAM-XXXX-short-description` or `bugfix/FUAM-XXXX-short-description`.

**PR workflow:** Feature/bugfix branches are created from `develop`, PRs are opened on Bitbucket (`origin`), and merged back into `develop`.

**Feature/bugfix PRs carry no version.** They never touch `s.version` in `ForYouAndMe.podspec` and never add a `CHANGELOG.md` entry. Versioning happens only in a separate release PR (below), so several feature PRs can be developed in parallel and shipped together in a periodic release.

**Local dev builds are separate from PR content.** To test unreleased framework changes in a study app (local, staging or production backend, as requested), point the host Podfile at the SDK checkout with `pod 'ForYouAndMe', :path => '<absolute path to the SDK worktree>'` and set `s.version` in that checkout to a dev version distinguishable from every released one, `<next X.Y.Z>-<TICKET>`. Both edits stay uncommitted: the dev `s.version` never enters an SDK PR, and the `:path` line never enters a host-app PR, which pins released versions only.

## Release & Versioning

A release is its own PR that batches every feature/bugfix PR merged into `develop` since the previous release. Sequence:

1. **Release branch:** `release/X.Y.Z` from an up-to-date `develop`.
2. **Run the framework tests:** the verify command above; the release stops if they fail.
3. **Bump version:** update `s.version` in `ForYouAndMe.podspec`, commit (`chore: Bump pod version to X.Y.Z`), including the `Example/Pods/` churn from `pod install`.
4. **Update CHANGELOG.md:** one entry covering every PR merged since the last release.
5. **Release PR:** open it on Bitbucket against `develop`; merge.
6. **Push develop** to both `origin` and `github`.
7. **Merge to master:** `git checkout master && git merge --no-ff develop -m "Merge develop into master for X.Y.Z release"`
8. **Tag from master:** `git tag X.Y.Z`, a lightweight tag on that merge commit
9. **Push master + tag** to both remotes: `git push origin master --tags && git push github master --tags`
10. **Publish to CocoaPods trunk** from the repo root: `pod trunk push ForYouAndMe.podspec --allow-warnings`. Required so the new version is resolvable from cocoapods.org. Runs under the maintainer's personal `pod trunk` session, so Claude must remind rather than run it.

**Important:** Tags MUST be created from `master`, not `develop`. The podspec `s.source` references `github` as the pod source repo, so the tag must exist there for `pod install` to work in consuming apps. Trunk publish (step 10) requires `--allow-warnings` because of legacy dependency deprecation notices.

**Trunk publish hazards (all have bitten):**
- A tag does not prove a trunk release: several tagged versions never reached trunk. Confirm with `pod trunk info ForYouAndMe` before pinning or announcing a version.
- On Xcode 27 the validator needs a deployment floor: prefix `pod lib lint` and `pod trunk push`, run from the repo root, with `XCODE_XCCONFIG_FILE="$PWD/.claude/releases/xcode27-deployment-floor.xcconfig"` (absolute: the validator builds in a temporary directory).
- "GitHub commit API timed out" usually means the version was published and the listing lags (hours, sometimes). Verify with `pod trunk info`; do not retry the same day.
- Never pass `--verbose`: it prints the trunk session token.

**Consuming apps** pin the pushed tag of the public repo per subspec: `pod 'ForYouAndMe/Core', :git => 'https://github.com/4YouandMeData/4YouandMeiOS.git', :tag => '<released X.Y.Z>'`, plus the matching `ForYouAndMe/Terra` line where the host uses Terra (never copy a literal from docs). Only a bare version pin would need the version on trunk. After a release, consuming apps update the tag and run `pod update ForYouAndMe`.
