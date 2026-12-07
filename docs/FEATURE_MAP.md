# Feature map: ForYouAndMe iOS SDK

Update this file in the same PR as any change that adds, removes or changes a feature.

What each feature does, how a participant reaches it, where the code lives, and what observable result proves it works. Paths are relative to `ForYouAndMe/Classes/` unless they start with `Example/` or `ForYouAndMe/`; specs are in `Example/Tests/`.

How to reach a feature: run the Example app on a simulator (see "Working rules" in `CLAUDE.md`) against the study its `ProjectInfo.plist` points at, or a host app from `study-apps` for host-specific configuration. Most features are switched on per study by the backend, so an absent feature is often configuration, not a defect. The gates that recur below:

- **Study strings:** `TAB_BAR_LIST` (tabs) and `FAB_ELEMENTS` (diary + button entries), in `UI/Style/StringsProvider.swift`.
- **Feature flags:** `features_configuration` in the study configuration (`Entities/FeaturesConfiguration.swift`, read through `UtilityInternal/FeatureFlagProvider.swift`).
- **Onboarding sections:** the study's onboarding section groups (`UtilityInternal/OnboardingSectionProvider.swift`).
- **Task type:** an activity's `task_type` (`Services/Task/TaskType.swift`).
- **Host flags:** `HostAppConfig` keys in the host `Info.plist` (`Entities/ProjectInfo.swift`).
- **Compile flags:** `HEALTHKIT`, `SENSORKIT`, `TERRA`.

**Device only** marks a feature the simulator cannot prove: it needs a host app build on a real iPhone. Entries were traced to their call sites in code; **Unverified** marks a statement that was not. Only startup and the Welcome screen have been exercised in the running Example app so far; replace that sentence as features get driven.

## Index

| # | Feature | Gate | Proof needs |
|---|---|---|---|
| 1 | [Startup and study configuration](#1-startup-and-study-configuration) | always | simulator |
| 2 | [Welcome and intro](#2-welcome-and-intro) | always | simulator |
| 3 | [Login](#3-login) | always | simulator + participant credentials |
| 4 | [Onboarding sections](#4-onboarding-sections) | onboarding sections | simulator |
| 5 | [Consent and participant data](#5-consent-and-participant-data) | onboarding sections | simulator |
| 6 | [Opt-in permissions](#6-opt-in-permissions) | onboarding sections | simulator |
| 7 | [Integrations (apps and wearables)](#7-integrations-apps-and-wearables) | onboarding sections, study integrations | simulator; data sync needs a real account |
| 8 | [Main tabs](#8-main-tabs) | `TAB_BAR_LIST` | simulator |
| 9 | [Feed cards](#9-feed-cards) | backend feed | simulator |
| 10 | [Quick activities and linked task](#10-quick-activities-and-linked-task) | backend feed | simulator |
| 11 | [KPI widgets](#11-kpi-widgets) | backend KPI endpoint | simulator |
| 12 | [Tasks tab](#12-tasks-tab) | `TAB_BAR_LIST` | simulator |
| 13 | [Surveys](#13-surveys) | backend schedule | simulator |
| 14 | [Active tasks (ResearchKit)](#14-active-tasks-researchkit) | task type | simulator for most; motion tasks device only |
| 15 | [Video diary task](#15-video-diary-task) | task type | device only (camera) |
| 16 | [Reflection activity](#16-reflection-activity) | task type, host flag | simulator (text); device for audio and video |
| 17 | [Camcog cognitive tasks](#17-camcog-cognitive-tasks) | task type | simulator |
| 18 | [Spirometry (MIR Smart One)](#18-spirometry-mir-smart-one) | task type | device only + MIR device |
| 19 | [Diary notes (text, audio, video)](#19-diary-notes-text-audio-video) | `TAB_BAR_LIST`, host flag | simulator (text); device for audio and video |
| 20 | [Diary + button entries](#20-diary--button-entries) | `FAB_ELEMENTS` | simulator |
| 21 | [We have noticed](#21-we-have-noticed) | backend alert | simulator |
| 22 | [Menstrual tracking](#22-menstrual-tracking) | feature flag `menstrual_period` | simulator |
| 23 | [Your Data (charts)](#23-your-data-charts) | `TAB_BAR_LIST` | simulator |
| 24 | [Study Info](#24-study-info) | `TAB_BAR_LIST` | simulator |
| 25 | [About You](#25-about-you) | always (items gated) | simulator |
| 26 | [App info messages](#26-app-info-messages) | backend messages | simulator |
| 27 | [Push notifications and deeplinks](#27-push-notifications-and-deeplinks) | always | device only for real pushes |
| 28 | [HealthKit collection](#28-healthkit-collection) | `HEALTHKIT` | device only |
| 29 | [SensorKit collection](#29-sensorkit-collection) | `SENSORKIT` | device only + SensorKit entitlement |
| 30 | [Terra](#30-terra) | `TERRA` subspec | device only |
| 31 | [Host-app configuration flags](#31-host-app-configuration-flags) | host flags | simulator, host app |
| 32 | [Telemetry and diagnostics](#32-telemetry-and-diagnostics) | always | simulator (logs) |

## 1. Startup and study configuration
- **What:** loads the study configuration (strings, colors, images, feature flags, onboarding sections) behind a loading screen, then routes to Welcome or Home.
- **Reach:** launch the app. A logged-in participant who finished onboarding lands on Home; one who did not is logged out and restarts at Welcome.
- **Code:** `FYAMManager.swift`, `Services/Services.swift`, `UI/Navigator/AppNavigator.swift` (`onStartup`), `UI/ViewControllers/LoadingViewController.swift`, `Services/RepositoryImpl.swift`, `Services/Network/ClientMetadataPlugin.swift`.
- **Proof:** cold launch shows the loading screen, then the study-themed Welcome screen with study strings (no raw keys, no DEBUG asserts for missing images). Specs: `FYAMManagerStartupSpec`, `FeaturesConfigurationDecodingSpec`, `ClientMetadataPluginSpec`, `ResourceResolutionSpec`.

## 2. Welcome and intro
- **What:** welcome screen with study logo (plus an optional host-injected partner logo), intro pages, and a "set up later" exit.
- **Reach:** first launch, or after logout.
- **Code:** `UI/ViewControllers/Onboarding/Welcome/` (`WelcomeViewController`, `IntroViewController`, `SetupLaterViewController`).
- **Proof:** Welcome shows the main logo, and the partner logo only when the host ships `partner_logo` or `czi_logo`; the start button reaches Intro, then Login.

## 3. Login
- **What:** phone number plus SMS code, or a PIN code (sent as an email login with the study's PIN suffix) when the study uses PIN login.
- **Reach:** Welcome > start > Intro > login.
- **Code:** `UI/ViewControllers/Onboarding/PhoneVerification/` (`PhoneVerificationViewController`, `CodeValidationViewController`), `Services/Repository.swift` (`submitPhoneNumber`, `verifyPhoneNumber`, `emailLogin`).
- **Proof:** a valid participant of the configured study passes to the first onboarding section, or to Home when onboarding is complete; an invalid code shows the inline error. Needs a participant on that study: ask for one, do not create one.

## 4. Onboarding sections
- **What:** the study's onboarding sequence: intro video, screening questions, informed consent, consent, opt-in, participant data, integrations, onboarding questions. Sections the study leaves empty or lacks are skipped.
- **Reach:** right after the first login; the abort button returns to Welcome.
- **Code:** `Entities/Sections/`, `UtilityInternal/OnboardingSectionProvider.swift`, `UI/Navigator/` (`IntroVideoSectionCoordinator`, `ScreeningSectionCoordinator`, `InformedConsentSectionCoordinator`, `ConsentSectionCoordinator`, `OptInSectionCoordinator`, `ConsentUserDataSectionCoordinator`, `IntegrationSectionCoordinator`, `OnboardingQuestionsCoordinator`), `UI/ViewControllers/Onboarding/IntroVideoViewController.swift`, `UI/ViewControllers/ProfilingQuestionViewController.swift`.
- **Proof:** each configured section appears in order, an unconfigured one is skipped without a blank screen, and finishing the last one lands on Home (the backend marks onboarding complete). **Unverified:** a failed screening answer shows a failure page. Spec: `SectionOptionalPagesDecodingSpec` covers section decoding only. No automated test covers section order or skipping (`OnboardingSectionProviderTests` is compiled out with `#if false`), so prove those manually: log in a fresh participant and walk the sequence above.
- **Shortcut:** `Constants.Test.StartingOnboardingSection` (DEBUG, an uncommitted local edit) opens one section directly without logging in.

## 5. Consent and participant data
- **What:** consent document review and acceptance, then name, email (with verification code) and handwritten signature; a minor's consent variant exists.
- **Reach:** onboarding consent group.
- **Code:** `UI/Navigator/ConsentSectionCoordinator.swift`, `UI/Navigator/ConsentUserDataSectionCoordinator.swift`, `UI/ViewControllers/Onboarding/UserConsentData/` (`UserNameViewController`, `UserEmailViewController`, `UserEmailVerificationViewController`, `UserSignatureViewController`).
- **Proof:** the signed consent is accepted and onboarding moves on. **Unverified:** where the signed consent shows in ActiveAdmin. **One-way door:** this writes a real consent record on the backend; use a test participant on staging only.

## 6. Opt-in permissions
- **What:** per-study opt-in pages (for example data sharing, location, health) whose answers are sent to the backend and drive system permission prompts.
- **Reach:** onboarding opt-in section.
- **Code:** `UI/Navigator/OptInSectionCoordinator.swift`, `UI/ViewControllers/Onboarding/OptInPermissionViewController.swift`, `UI/ViewControllers/Onboarding/OptInPermissionInfoViewController.swift`, `Services/Permission/`.
- **Proof:** accepting an opt-in triggers its system prompt and the answer is stored on the backend. **Unverified:** declining a mandatory opt-in blocks progress. Spec: `OptInPermissionDecodingSpec`.

## 7. Integrations (apps and wearables)
- **What:** connect Oura, Fitbit, Garmin, Dexcom, Abbott FreeStyle Libre 3, Google Health, Cronometer, Empatica and others through an OAuth web login; Terra has its own flow (see 30).
- **Reach:** onboarding integration section, or About You > Apps and devices.
- **Code:** `Entities/Integration.swift`, `UI/Navigator/IntegrationSectionCoordinator.swift`, `UI/Navigator/GoogleHealthOAuthCoordinator.swift`, `UI/ViewControllers/Onboarding/IntegrationPageViewController.swift`, `UI/ViewControllers/Onboarding/ReactiveAuthWebViewController.swift`, `UI/ViewControllers/DevicesIntegrationViewController.swift`.
- **Proof:** tapping an integration opens its login page in the in-app web view and returns to the app on success. **Unverified:** how a connected integration is shown. Data arriving afterwards is a backend concern; the hub `raw-data` and `db-replica` skills read production only, not the staging backend the Example app uses.

## 8. Main tabs
- **What:** tab bar with Feed, Tasks, Diary, Your Data, Study Info, in the order `TAB_BAR_LIST` gives; Feed is always present (prepended when the list omits it) and selected at launch.
- **Reach:** Home after onboarding.
- **Code:** `UI/Navigator/AppNavigator.swift` (`goHome`, `MainTab`), `UI/Style/StringsProvider.swift` (`configuredMainTabs`).
- **Proof:** the tab bar shows exactly the configured tabs in order, with Feed selected; each tab opens its screen.

## 9. Feed cards
- **What:** the Feed lists due activities, surveys and notifiable cards (educational, alert, reward); pinned alerts stay on top; pull to refresh, infinite scroll, and a reload on returning to the foreground. Until the participant finishes it, the Feed opens the study walkthrough.
- **Reach:** Feed tab; tap a card.
- **Code:** `UI/ViewControllers/Main/FeedViewController.swift`, `UI/ViewControllers/WalkthroughViewController.swift`, `UI/Helpers/FeedListManager.swift`, `Entities/Feed.swift`, `Entities/Alert.swift`, `Entities/Educational.swift`, `Entities/Reward.swift`, `UI/Views/FeedTableViewCell.swift`.
- **Proof:** a due survey or activity card opens it; an educational, alert or reward card with a URL opens the URL, an internal deeplink (feed, diary, your_data, study_info, about_you, faq, rewards, contacts) or an integration app; pinned alerts sit above the list. Specs: `AlertDecodingSpec`, `FeedContentPinnedSpec`, `FeedCardBackgroundBlendSpec`.

## 10. Quick activities and linked task
- **What:** one-tap answer cards on the Feed, sorted by their metadata order; an answer can launch a linked task through a prompt.
- **Reach:** Feed tab, quick activity card.
- **Code:** `UI/Views/QuickActivityView.swift`, `UI/Views/QuickActivityListTableViewCell.swift`, `Entities/QuickActivity.swift`, `Entities/QuickActivityResultResponse.swift`, `UI/ViewControllers/LinkedTaskPromptViewController.swift`, `UI/Helpers/FeedListManager.swift`.
- **Proof:** picking an option and confirming removes the card and records the answer; an option with a linked task shows the prompt, and accepting it opens that task. Specs: `FeedContentQuickActivityOrderSpec`, `QuickActivityResultResponseSpec`, `LinkedTaskPromptViewControllerSpec`.

## 11. KPI widgets
- **What:** gauge cards on the Feed, below pinned alerts and above quick activities (for example quick-activity adherence), snapshot at the participant's last local midnight, loaded once per local day.
- **Reach:** Feed tab; the info icon opens the matching app info message.
- **Code:** `Services/KpiWidgetStore.swift`, `Entities/KpiWidget.swift`, `UI/Views/KpiWidgetTableViewCell.swift`, `UI/Views/KpiGaugeView.swift`.
- **Proof:** the gauge shows the backend value; pull to refresh reloads it; scrolling or a foreground return on the same day does not. Spec: `KpiWidgetSpec`.

## 12. Tasks tab
- **What:** the list of the participant's open activities and surveys, independent of the Feed's notifiable cards.
- **Reach:** Tasks tab.
- **Code:** `UI/ViewControllers/Main/TaskViewController.swift`, `UI/Helpers/FeedListManager.swift`, `UI/Views/TaskEmptyView.swift`.
- **Proof:** open tasks are listed and each starts its flow; with none, the empty view shows. **Unverified:** that it shows exactly the backend task list with no client-side filtering.

## 13. Surveys
- **What:** survey groups with pick one, pick many, pick one with image, numerical, text, date, scale, range and clickable-image questions, with skip logic targets.
- **Reach:** a survey card on the Feed or Tasks tab.
- **Code:** `Entities/Survey/`, `UI/Navigator/SurveyGroupSectionCoordinator.swift`, `UI/Navigator/SurveySectionCoordinator.swift`, `UI/ViewControllers/SurveyQuestionViewController.swift`, `UI/Views/Survey/`.
- **Proof:** every question type renders and validates, skip targets jump correctly, and submitting removes the card (the result is stored on the backend). Specs: `SurveyQuestionScaleSpec`, `SurveyRangePickerSpec`.

## 14. Active tasks (ResearchKit)
- **What:** reaction time, trail making, timed walk, gait, tremor, fitness walk, nine-hole peg and spatial span memory tasks, run on the vendored `FYAMResearchKit` fork. Task texts are overridable per study with `RK_` study strings.
- **Reach:** an activity card whose task type is one of these.
- **Code:** `Services/Task/` (`TaskType.swift` and one file per task), `UI/Navigator/TaskSectionCoordinator.swift`.
- **Proof:** the task runs to completion and its result upload succeeds (the card disappears); a discarded task leaves the card in place. Motion tasks (walk, gait, tremor, fitness) need a real device for meaningful sensor data. Spec: `SpatialSpanMemoryTaskSpec`.

## 15. Video diary task
- **What:** records a short video diary entry and uploads it.
- **Reach:** an activity card with task type `video_diary`.
- **Code:** `UI/Navigator/VideoDiarySectionCoordinator.swift`, `UI/ViewControllers/VideoDiary/VideoDiaryRecorderViewController.swift`, `UI/Views/VideoDiary/`.
- **Proof:** recording and submitting completes the upload and the card disappears. **Unverified:** the exact record and review steps. Device only: the simulator has no camera.

## 16. Reflection activity
- **What:** a reflection answered as text, audio or video, limited to the types the host's `FYAMReflectionTypes` allows.
- **Reach:** an activity card with task type `reflection_activity`.
- **Code:** `UI/Navigator/ReflectionSectionCoordinator.swift`, `UI/ViewControllers/ReflectionViewController.swift`.
- **Proof:** only the allowed reflection types are offered; saving one completes the task.

## 17. Camcog cognitive tasks
- **What:** Camcog PVT, NBX and EBT cognitive tests served as web pages from the backend.
- **Reach:** an activity card with task type `camcog_pvt`, `camcog_nbx` or `camcog_ebt`.
- **Code:** `UI/Navigator/CamcogSectionCoordinator.swift`, `UI/ViewControllers/WebViewViewController.swift`.
- **Proof:** the Camcog page loads in the in-app web view and finishing it closes the task. **Unverified:** how completion is signalled back to the app.

## 18. Spirometry (MIR Smart One)
- **What:** pairs a MIR Smart One spirometer over Bluetooth, guides the blowing maneuver and uploads the results.
- **Reach:** an activity card with task type `mir_spirometer_activity`.
- **Code:** `Services/MirSpirometry/`, `UI/Navigator/SpyrometerSectionCoordinator.swift`, `UI/ViewControllers/Spyrometer/`, `ForYouAndMe/Frameworks/MirSmartDevice.xcframework`.
- **Proof:** scan finds the device, the test produces results that upload. Device only: needs a real iPhone and the physical MIR device; a simulator build proves only that it compiles.

## 19. Diary notes (text, audio, video)
- **What:** the Diary tab lists the participant's notes by day; a new note is text, audio (with transcription) or video, limited to the host's `FYAMDiaryNoteTypes`; notes take an emoji feedback tag; notes can be attached to a chart point or task.
- **Reach:** Diary tab > add; tap a note to edit; swipe to delete.
- **Code:** `UI/ViewControllers/DiaryNotesViewController.swift`, `UI/ViewControllers/DiaryNoteTextViewController.swift`, `UI/ViewControllers/DiaryNoteAudioViewController.swift`, `UI/ViewControllers/DiaryNoteVideoViewController.swift`, `UI/ViewControllers/EmojiPopUpViewController.swift`, `Entities/DiaryNoteItem.swift`.
- **Proof:** a saved note appears in the list under today; editing persists after a pull to refresh; changing the emoji twice in a row succeeds (no server error). Specs: the `DiaryNote*Spec` files, `EmojiCellSpec`, `EmojiPopupViewControllerSpec`, `UpdateDiaryNoteFeedbackTagsTaskSpec`.

## 20. Diary + button entries
- **What:** the floating + button opens My doses (insulin), I have eaten (food, with carbohydrates and calories), Hot flash, and I have noticed (a chooser for a text, audio or video note, which opens the editor directly when the host allows a single type). Only the entries listed in `FAB_ELEMENTS` appear.
- **Reach:** + button on screens that inherit `BaseViewController` (for example the Diary tab); also from a chart point on Your Data.
- **Code:** `UI/ViewControllers/BaseViewController.swift` (FAB), `UI/Navigator/InsulinEntryCoordinator.swift`, `UI/Navigator/FoodEntryCoordinator.swift`, `UI/Navigator/HotFlashCoordinator.swift`, `UI/ViewControllers/NoticedViewController.swift`, `Entities/Page+Doses.swift`, `Entities/Page+Eaten.swift`.
- **Proof:** completing My doses, I have eaten or Hot flash shows its success page and adds a typed row to the Diary list; I have noticed adds a regular note (see 19). Specs: `HotFlashFlowSpec`, `HotFlashStepMachineSpec`, `HotFlashPayloadDecodingSpec`, `HotFlashAdditionalStepsTaskSpec`, `DiaryNoteItemHotFlashSpec`, `DiaryNoteItemHotFlashCellSpec`.

## 21. We have noticed
- **What:** an alert from the study ("we have noticed...") that walks the participant through a combined entry (stress, physical activity, food, doses, notes).
- **Reach:** an alert card on the Feed that carries no URL.
- **Code:** `UI/Navigator/WeHaveNoticedCoordinator.swift`, `UI/ViewControllers/NoticedIntroViewController.swift`, `UI/ViewControllers/WeHaveNoticedEntryFormViewController.swift`, `UI/ViewControllers/WeNoticedSuccessViewController.swift`.
- **Proof:** the flow ends on its success page and a "we have noticed" row appears in the Diary list.

## 22. Menstrual tracking
- **What:** menstrual onboarding (last period, period in the last 3 months), a pinned Feed alert asking about bleeding, the entry wizard (flow, related symptoms, note), aggregated period rows with a detail page, and a settings panel.
- **Reach:** the pinned menstrual alert on the Feed (Yes opens the wizard, No records "no bleeding"); a menstrual row on the Diary tab; About You > menstrual cycle information (shown only when the `menstrual_period` feature flag is on).
- **Code:** `UI/Navigator/MenstrualEntryCoordinator.swift`, `UI/Navigator/MenstrualOnboardingCoordinator.swift`, `UI/ViewControllers/Menstrual*ViewController.swift`, `Entities/MenstrualSequence.swift`, `Entities/Page+Menstrual.swift`, `Entities/UserSettings.swift`.
- **Proof:** answering the pinned alert clears it and adds or updates the period row; the detail page lists the period's entries; the settings panel saves. Specs: `MenstrualNetworkTaskSpec`, `MenstrualOnboardingFlowSpec`, `MenstrualPayloadDecodingSpec`, `MenstrualPeriodEntryCellSpec`, `MenstrualPeriodRelatedSpec`, `MenstrualSequenceGroupingSpec`, `MenstrualUserSettingsTaskSpec`, `DiaryNoteMenstrualDataSpec`, `UserSettingsDecodingSpec`.

## 23. Your Data (charts)
- **What:** the study's charts page rendered in a web view with the participant's session token; tapping a chart point opens the diary for that point or a + entry.
- **Reach:** Your Data tab.
- **Code:** `UI/ViewControllers/Main/UserDataViewController.swift`, `UI/ViewControllers/Main/UserDataFilterViewController.swift`, `Entities/ChartData.swift`.
- **Proof:** charts load signed in (no login page inside the web view) and follow dark mode; tapping a point opens the matching diary view. Spec: `ChartTapPayloadSpec`.

## 24. Study Info
- **What:** study pages: FAQ, rewards, contacts, and the entry to About You.
- **Reach:** Study Info tab; also internal deeplinks `faq`, `rewards`, `contacts`.
- **Code:** `UI/ViewControllers/Main/StudyInfoViewController.swift`, `UI/ViewControllers/InfoDetailViewController.swift` (through `showInfoDetailPage`), `Entities/Sections/StudyInfoSection.swift`.
- **Proof:** each configured page opens with the study's content.

## 25. About You
- **What:** participant hub: user info parameters, apps and devices, the daily notification hour, permissions, menstrual cycle information (flagged), daily survey timing, and a DEBUG HealthKit cache purge.
- **Reach:** Feed header profile button, or Study Info > About You.
- **Code:** `UI/ViewControllers/Main/AboutYouViewController.swift`, `UI/ViewControllers/Main/UserInfoViewController.swift`, `UI/ViewControllers/PreferencesViewController.swift`, `UI/ViewControllers/PermissionViewController.swift`, `UI/ViewControllers/SurveyScheduleViewController.swift`, `Entities/UserInfoParameter.swift`, `Entities/Phase.swift`.
- **Proof:** each item opens and saves; user info parameters of the current phase are read-only; changing the notification hour or survey timing persists after reopening. **One-way door:** saving user info parameters can move the participant into a new study phase on the backend, after which an alert offers the FAQ.

## 26. App info messages
- **What:** an info icon on tabs and entry pages that opens a study-authored message for that location (tab feed, diary, chart diary, I have eaten, my doses, hot flash, KPI adherence, and so on).
- **Reach:** the info icon in a screen's navigation bar, shown only when the study defines a message for that location.
- **Code:** `Entities/MessageInfo.swift`, `UI/Navigator/AppNavigator.swift` (`openMessagePage`), `UI/Views/MessagePageViewController.swift`.
- **Proof:** the icon appears only where a message exists, and opens it with its button label.

## 27. Push notifications and deeplinks
- **What:** registers for remote notifications; a notification or link can open a task, a URL, an integration app, or a tab or page (including a new consent version).
- **Reach:** tap a notification; open a deeplink.
- **Code:** `Services/NotificationManager.swift`, `Services/NotificationService.swift`, `Services/DeeplinkManager.swift`, `Services/DeeplinkService.swift`, `UI/Navigator/AppNavigator.swift` (`handleDeeplink`, `InternalDeeplinkKey`).
- **Proof:** a notification carrying a task id opens that task after launch; one carrying an internal key switches to that tab. Simulator pushes work with `xcrun simctl push`; real delivery needs a device. Spec: `NotificationManagerRegistrationSpec`. **Unverified:** the exact payload keys a simulated push needs.

## 28. HealthKit collection
- **What:** reads the study's HealthKit types, backfills from enrolment, and uploads in size-bounded chunks on a schedule; honours the host flag that can bypass the opt-in consent.
- **Reach:** granted in onboarding opt-in or About You > Permissions; uploads run in the background.
- **Code:** `Services/Permission/HealthKit/`, `Services/Permission/BackfillLowerBound.swift`, `Constants.swift` (upload intervals and payload limits).
- **Proof:** after granting, samples reach the backend the build points at (the hub `db-replica` skill reads production only). Device only. Spec: `EnrollmentBackfillWindowingSpec`.

## 29. SensorKit collection
- **What:** reads SensorKit sensors (accelerometer and others), queues samples on disk and uploads when reachable; honours the host consent-bypass flag.
- **Reach:** granted in onboarding opt-in or About You > Permissions.
- **Code:** `Services/Permission/SensorKit/`.
- **Proof:** samples reach the backend after the SensorKit holding period. Device only, and the host needs Apple's SensorKit entitlement. Specs: `SensorKitEntitlementSpec`, `SensorQueueFileStorageSpec`.

## 30. Terra
- **What:** connects wearables through the Terra SDK, with per-study developer and reference ids.
- **Reach:** About You > Apps and devices > Terra (host includes `pod 'ForYouAndMe/Terra'`).
- **Code:** `Services/TerraManager.swift`, `Services/TerraService.swift`, `UI/ViewControllers/DevicesIntegrationViewController.swift`.
- **Proof:** the Terra connection completes and the device shows as connected. Device only. **Unverified:** no spec covers it.

## 31. Host-app configuration flags
- **What:** host `Info.plist` keys that restrict diary note and reflection types, let HealthKit or SensorKit ignore the opt-in consent, and allow or block dark mode.
- **Reach:** set in a host app's `Info.plist` (the Example app sets none, so it shows the defaults).
- **Code:** `Entities/ProjectInfo.swift` (`HostAppConfig`), consumers in `UI/ViewControllers/DiaryNotesViewController.swift`, `UI/ViewControllers/ReflectionViewController.swift`, `UI/ViewControllers/PermissionViewController.swift`, `UI/Style/ColorPalette.swift`.
- **Proof:** with a restriction set, only the allowed types appear; a malformed value restricts rather than opens (fails closed, see Gotchas in `CLAUDE.md`); with dark mode blocked, SDK screens stay light under system dark mode. Spec: `HostAppConfigDarkModeSpec`.

## 32. Telemetry and diagnostics
- **What:** one telemetry API that fans out to JamLog, Firebase Analytics and Crashlytics with payload redaction, plus MetricKit app-exit reporting. Not user-facing; QA sees it in logs and dashboards.
- **Reach:** automatic.
- **Code:** `Services/Telemetry/`, `Services/Analytics/`, design in `docs/jam-telemetry.md`.
- **Proof:** emitted events appear in the Xcode console and in Firebase; nothing sensitive survives redaction. Spec: `AppExitMetricsReporterSpec`.
