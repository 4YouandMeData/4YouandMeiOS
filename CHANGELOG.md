## Release 0.101.24

- **Redesigned empty Feed, in two states** (FUAM-4568, parent FUAM-4124; OurTransitions feedback FUAM-4190). When the Feed has nothing to show, participants see a box with a title, a body and a "pull down to refresh" line with an icon, instead of two plain lines of text. "All caught up" shows when the feed is empty and this device has completed at least one task or alert whose time window is still open; "nothing yet" shows in every other empty case (first launch, everything expired, gaps between tasks). The app tells the two apart on its own, without any extra server call, by remembering the tasks it completed and their expiry, per participant and cleared on logout; after a reinstall or on a new device it shows "nothing yet" until a task is completed. Look: title 17 pt bold, body 14 pt, refresh line 12 pt Helvetica Neue Medium with a 16 pt icon, both in `primary_menu_color`; box in `secondary_color` with 8 pt corners, no shadow, on `secondary_background_color`; centred between the feed header (or the KPI widget) and the tab bar; text follows Dynamic Type with no cap. Covered by `FeedEmptyStateSpec`.
- **Host and study action:** the box reads six study strings: `TAB_FEED_EMPTY_TITLE`, `TAB_FEED_EMPTY_SUBTITLE`, `TAB_FEED_EMPTY_REFRESH` and the new `TAB_FEED_COMPLETED_TITLE`, `TAB_FEED_COMPLETED_SUBTITLE`, `TAB_FEED_COMPLETED_REFRESH`. A missing title or body shows the key name; a missing refresh text hides that line and its icon. Configure the four new keys on a study before its app ships this version (done for OurTransitions, MINDSET and BETA on staging and production). The page behind the box uses the study's `secondary_background_color`.
- Repository instruction files reorganised (PR #89); no SDK change.

## Release 0.101.23

- **The SDK registers for remote notifications on every app launch, so a device with an empty push-token cache gets a token again** (FUAM-4606, parent bug FUAM-4468). Registration used to happen only at the notification permission prompt (since 0.101.8, FUAM-3485), so a device whose Firebase token cache was empty (a new or restored iPhone, a lost cache) never obtained a push token and silently stopped receiving push notifications. It now obtains a token and uploads it on the next launch. **Integrator note:** for a logged-in participant, token uploads (`add_firebase_token`) rise to about 3 per cold launch plus 1 per feed refresh, and each return to the foreground refreshes the feed and so adds one more upload; no host-app change is required.

## Release 0.101.22

- **Survey scale (slider) questions work again on iOS 27, and the numbers under the slider line up with its stops** (FUAM-4488, FUAM-4533). On iOS 27 a scale question did not update the number when the participant moved the slider and saved the minimum (0) as the answer. Dragging, tapping and dragging horizontally on the track now select the value, the thumb snaps to the scale steps, vertical swipes still scroll the survey, and VoiceOver steps by the scale interval. The numbers under the slider are aligned with the slider stops: multi-digit and negative numbers are centred under their stop, the first and last numbers are kept inside the row, and a crowded scale shrinks all its numbers uniformly so they stay readable and keep fitting at larger text sizes.

## Release 0.101.21

- **Dark mode is a per-target host setting** (FUAM-4412). The SDK reads the Info.plist key `FYAMDarkModeAllowed`, normally set from a build setting (`FYAMDarkModeAllowed = $(FYAM_DARK_MODE_ALLOWED)`) so a host can layer it: an app-wide xcconfig base, then a per-target override. Absent, empty or unresolved means dark mode is allowed (the previous behaviour); `NO`/`false`/`0` makes the SDK pin its window to light mode; an unrecognised value fails closed to light. The light lock also reaches the progress HUD colour. **Host action:** a host that pinned `overrideUserInterfaceStyle = .light` in its own code can delete that line and set `FYAMDarkModeAllowed` instead. Covered by `HostAppConfigDarkModeSpec`.

## Release 0.101.20

- **The KPI widget fetch first syncs the device timezone to the user profile** (FUAM-4534). Before every `GET /kpi_widgets` the app compares the device timezone with the stored one and PATCHes it when they differ, so the backend computes "today" for the right zone; a failed PATCH never blocks the fetch.

## Release 0.101.19

- **A new account takes the device's SensorKit data** (FUAM-4516). In 0.101.18, when a different participant logged in on an install, nothing SensorKit had recorded before that login was collected for them. A change of account now resets the app, not the device: the previous account's queued batches are deleted unsent, its cursors and upload ledger are reset, its quarantine is emptied, pending retries are cancelled and failure counters are cleared; collection for the new account then starts from that account's own enrolment and consent bound, as on a fresh install, limited by SensorKit's retention. Records from before the switch are uploaded under the new account. An install that stored a hand-over instant on 0.101.18 recovers once at the first sync: the marker is removed and the cursors are reset, and the current account's queued batches are kept. The same account logging in again resets nothing. **Host note:** a person who logs in on another participant's phone receives that phone's SensorKit data from their own enrolment date onward; logging in on a device means taking ownership of its data. Covered by the extended `SensorQueueFileStorageSpec`.

## Release 0.101.18

- **SensorKit uploads no longer grow memory with the backlog: one file per queued batch** (FUAM-4516). The upload queue used to keep each sensor's pending batches as one JSON value in `UserDefaults`, decoded and re-encoded whole on every add, peek and remove, with up to five uploads per sensor in flight; a week of catch-up drove the app to the per-process memory limit and iOS killed it (reproduced on an iPhone 17 Pro: 3,375 MB, killed at 88 s). Each batch is now its own atomically written file under `<Application Support>/ForYouAndMe/SensorKitQueue/<sensor>/`, read only when it is sent. Batches are at most 1 MiB (was 5 MiB), each sensor has one upload in flight, autorelease pools drain per work item and per SensorKit fetch result, the backfill probe buffer is bounded by 8 MiB of estimated JSON as well as by 10,000 records, and a fetch of the heavy report sensors is skipped while less than 600 MB of memory is available (`sensor_memory_backoff`; the chain ends for this cycle with its cursor untouched and the next sync retries). The 0.101.16/0.101.17 `UserDefaults` queue is migrated once, at the first queue access with a session, idempotently: a `_migrated` marker records what was moved, so a lost `UserDefaults` write can never resurrect a batch (`sensor_queue_migrated`, outcome `ok`, `partial_disk_error` or `unparseable`). Local data is kept until the server confirms it: a missing session pauses the queue and never deletes, a read error is retried at the next sync, and only content that was read and found invalid is set aside in `_quarantine`, never uploaded and deleted after 7 days. A single record that cannot be serialized (NaN or infinity) is set aside alone, as a description in the same quarantine, and the rest of its window is uploaded; this is the only case where a cursor moves past data that was not uploaded. Every batch records the backend user id it was collected for; when another participant takes over the install, that participant's cursors restart, batches stamped with someone else are deleted unsent, and nothing recorded before the hand-over is collected for the new participant. Measured on device with the heaviest real data shape: 305 to 369 MB peak, no kill; 30 forced kills followed by a drain left no gap on the server. Covered by the new `SensorQueueFileStorageSpec` and the extended `EnrollmentBackfillWindowingSpec`.
- **A batch the server accepted is no longer sent again** (FUAM-4517). The batch file is deleted on its own queue as soon as the 200 arrives, instead of waiting behind the rest of the window's SensorKit work, where a kill could leave it to be re-sent on the next launch (one 4 MB batch reached the server 11 times). A storage write failure (for example a full disk) never moves a collection cursor forward, on the forward walk or on the backfill probe; batches already written for that window are rolled back. Measured on device: 188 acknowledgements for 188 distinct batches after 3 relaunches (before: 4 batches acknowledged twice).
- **Crash reports carry the participant id; launch headers and iOS exit reasons for diagnosis** (FUAM-4518). Crashlytics' user id is the numeric backend user id, set on every write of the cached user and at every launch. Every request now carries `X-Client-Launch-Id` (a random UUID per process, never persisted) and `X-Client-Process-Uptime-Ms` (time since SDK start-up), so the server can tell a resumed process from a new one. MetricKit's daily payload is recorded as one Crashlytics non-fatal per payload (domain `fyam.metrickit.app_exit`), with every foreground and background exit count in `userInfo` (`fg_*`, `bg_*`) and custom keys `mx_fg_memory_limit_exits`, `mx_fg_watchdog_exits`, `mx_fg_abnormal_exits`; the error code is 1 only when a non-normal foreground exit count is above zero, 0 otherwise. **Host action:** crash and performance data are now linked to the participant id, so each host's App Store privacy answers must say so at its next release. Covered by `AppExitMetricsReporterSpec` and `ClientMetadataPluginSpec`.
- **`FYAMManager.startup` can be called more than once** (FUAM-4519). Scene-based hosts call it from `scene(_:willConnectTo:)`; when iOS connects a scene again in the same process, the second call used to configure Firebase twice (an uncaught exception) and build a second services graph. The first window is now cached and returned by every later call; the parameters of a later call are ignored. The README documents scene-based start-up and flags the iOS 27 scene-manifest requirement next to the old "delete SceneDelegate" steps. Covered by `FYAMManagerStartupSpec`.
- **Example app adopts the scene lifecycle so the test suite runs on iOS 27** (FUAM-4524). Example app and tests only; no change for hosts.
- **Upgrade and rollback note.** Upgrading from 0.101.16 or 0.101.17 migrates the pending SensorKit queue on first launch without uploading anything twice. Rolling back to 0.101.17 or older leaves batches already moved to files unsent until the next upgrade; nothing is corrupted.

## Release 0.101.17

- **KPI widget at the top of the Feed: Quick Activities adherence as a half-ring gauge** (FUAM-4315). Studies that configure a KPI widget on the backend (`GET /api/v1/kpi_widgets`, FUAM-4314) now show a card above the Quick Activities carousel (below pinned alerts) with the widget's title, its body and a percentage gauge. The backend computes the numbers, the threshold check, the title and the body; the app only draws them. The ring and the number use the new optional palette keys `kpi_widget_threshold_1_color` when the threshold is met (default `#6B9211`) and `kpi_widget_threshold_0_color` otherwise (default `#37424A` light, `#D9D9D9` dark), the track and the "%" use `deactive_color`. The displayed integer is `min(100, floor(percentage))` and a missing percentage renders 0 with an empty ring. When the widget carries a threshold (`kpi_params.threshold`), the track shows it as a 4 px gap between two round-capped segments; the fill stays one continuous arc that ends flush against the gap up to the threshold and covers the gap once the value is above the threshold and the backend reports it met. The body is the backend's HTML rendered by a small built-in tag scanner (bold, italic, line breaks, quotes; other tags dropped); a blank title or an empty body is treated as absent. The title row opens the App Info Message with the new location `KPI_QUICK_ACTIVITIES_ADHERENCE`, and its info icon appears only when such a message exists. The widget loads once per local day independently of the feed: pull-to-refresh forces a reload, a calendar-day change refreshes it, a failed load keeps the previous card (or shows none) and never shows an error, and logout clears it. A backend that does not have the endpoint yet (HTTP 404 while no card is shown) counts as "no widget", and the app stops asking for the rest of the session: it asks again only on the next app launch or on an explicit pull-to-refresh. The gauge animates its fill and counts its number up when the card first appears and whenever the value changes, never on scroll or reuse, and not at all with Reduce Motion. A feed whose only content is the widget shows the widget followed by the usual empty-feed text; studies without a widget, and the Task tab, are unchanged. Only `kpi_type == "quick_activities_adherence"` is rendered; other types are ignored. Covered by the new `KpiWidgetSpec` and the extended `FeedContentPinnedSpec`.

## Release 0.101.16

- **SensorKit now collects from a paired Apple Watch, not just the iPhone** (FUAM-3945). A SensorKit fetch request targets one device and defaulted to the current one, so Watch-recorded data — which lives in the same phone-side store — was never fetched. The pipeline now enumerates the devices holding data for each sensor (`SRSensorReader.fetchDevices()`) and walks them sequentially. Devices are identified by **kind** (`iphone` / `watch`), never by instance, because `SRDevice` has no stable identifier: a Watch upgrade inherits the existing watch cursor, and two paired Watches share one. Upload cursors become per sensor **and** device kind, with the iPhone keeping the existing unsuffixed key — no migration step, and a downgrade to an older build reads exactly the key it always wrote. Non-current devices get a **48h holdback** on their planning upper bound (`max(24h embargo, 48h holdback)`, still snapped to complete UTC days) because Watch→iPhone sync is opportunistic and its cadence is undocumented; without it a day fetched too early comes back empty and the forward-only cursor skips it for good. Nothing changes on the wire beyond three additive per-record fields (`device_kind`, `device_product_type` on iOS 17+, `device_os_version`) — one subsource per sensor as before, and `SRDevice.name` is never sent. Failure counters and give-up decisions are per sensor+device, so a failing Watch chain cannot stall the iPhone chain (losing consent mid-flight still aborts every device, since consent is not per device), and `sensor_data_backfill_reach` gains the device dimension: the iPhone keeps the bare sensor name, other kinds report as `<sensor>.<kind>`. The high-rate `accelerometer` and `rotationRate` sensors are never enumerated. With nothing enumerated yet, or on an enumeration failure, behaviour is identical to before. **Storage protocol change for hosts that implement `SensorSampleUploadManagerStorage`:** `lastCursor(for:deviceKey:)` / `setLastCursor(_:for:deviceKey:)`. No new entitlement and no new `Info.plist` key — SensorKit authorization is per app + sensor and already covers the paired Watch.
- **The backfill boundary follows the server clock, not the device's** (FUAM-3964). Every backend response carries a standard HTTP `Date` header; the SDK now learns `serverTime − deviceTime` from it on each successful response and keeps the offset locally, so the participant's study join day is derived from **server time**. Moving the device clock — in either direction — can no longer move the consent boundary. (The monotonic high-water mark shipped with FUAM-3945 protected only a backward jump, and a forward jump pinned the bound in the future and suspended collection until real time caught up.) Server time additionally **caps the planning upper bound** of both subsystems at `min(deviceNow, serverNow)`, so a device clock in the future can never plan a window — and therefore never persist an upload cursor — past server time; the machinery self-heals: the cap resumes as soon as the clock is sane, and a cursor that an offline excursion burnt into the future is detected at plan time (more than a day above the capped upper bound), reported as `sensor_data_backfill_reach` with `bounded_by = future_cursor` carrying the corrupt cursor, and reset to the consent bound so the skipped range is re-fetched — the only place a cursor is ever rewound, safe because UTC-day windows make the re-walk reproduce the same anchors and union-merge server-side. What is never repaired is the DATA: a measurement timestamp the OS recorded under a wrong clock stays wrong for ever. Fetch requests to the OS still use device wall-clock, because HealthKit and SensorKit index their stores with the same clock that wrote the samples. With no offset ever learnt (first launch, offline) everything falls back to `Date()`, i.e. the previous behaviour. The `sensor_data_clock_ahead` event is kept and repurposed: it now fires once per launch when device and server disagree by more than 24h, with `clock_mark` = server time and `device_now` = device time. The consent filter and the backend's future-anchor plausibility check are the guards for those samples.
- **SensorKit fetch windows are complete participant-timezone calendar days** (FUAM-3945). The two per-sensor window schemes (local calendar days for day-aggregated report sensors, rolling 24h chunks for the rest) are replaced by one grid of whole calendar days in the participant's BACKEND-declared `user.time_zone` (never the handset's `TimeZone.current`), with real calendar arithmetic so DST days of 23 or 25 hours tile without gap or overlap, and a UTC fallback (with `sensor_tz_fallback` telemetry) when the profile carries no zone. This is the same timezone authority the per-participant adherence chart buckets rows with, so a day's data lands on the day the chart displays; and because the value comes from the user profile rather than the device, batch composition is a pure function of absolute time and that zone — a reinstall or travel re-fetch reproduces identical batches and identical server anchors instead of minting shifted near-duplicate rows. Report-sensor fetches additionally look back by the actual length of the participant day plus margin (26h floor, wider only when the calendar says the relevant day exceeds 25h), so a local-day report always fits some window's span whatever the device offset; the cursor grid, batch window starts and the consent vouch all keep the narrow window. A one-time partial migration window bridges the cursor an older build left behind. Cursors only ever advance past windows whose data was durably handled: a fetch error, a mapper parse failure (now surfaced as a failure instead of masquerading as an empty window), an enqueue failure or a locked-device read leaves the cursor in place for retry, and exhausting the attempt budget is reported as `gave_up`, never silent. A rescan tail re-plans the last 3 grid days once per day so late-written OS data (device-usage buckets can be written many hours after the day closes) is picked up, with `sensor_rescan_novel` measuring how late; a persisted per-sensor upload ledger (SHA-256 fingerprints over a canonical serialization keyed on the raw monotonic `SRFetchResult.timestamp`, immune to NTP wall-clock drift, and excluding the mutable `device_os_version` stamp — which still ships in every record — so an OS update cannot make already-uploaded records fingerprint as novel) drops already-uploaded records so the rescan's steady-state upload volume is only genuine novelty; and a backfill probe walks newest-first until two consecutive confirmed-empty windows, recording the deepest productive window per sensor and device (`sensor_deepest_window`) so Apple's real retention is measured, not assumed, and buffering its windows to enqueue oldest-first so upload order is chronological on every path.
- **SensorKit sensor set: pedometer, ambient light and ambient pressure on; accelerometer off** (FUAM-3945). The raw high-rate motion sensors (`accelerometer`, and `rotationRate`, which was already off) are disabled: at archive sample rates a 24h window produces a volume the pipeline cannot carry — the whole window is mapped in memory before batching — which stalls every other sensor behind it. Re-enabling either needs minute-scale windows, a per-window sample cap and a real on-disk queue store. `pedometerData`, `ambientLightSensor` and `ambientPressure` are enabled in their place, in both `Constants.SensorKit.RequestedSensors` and the mapper registry; a sensor the host's provisioning profile is not entitled to simply fails its own authorization request and is skipped (authorization is asked one sensor at a time). All four of those mappers — rotation rate included, so a future enable is a backend-side no-op — now emit `recorded_at` (`SRFetchResult.timestamp`) alongside their measurement fields, which is what the backend's semantic anchor reads; without it the anchor silently falls back to upload time and re-uploads scatter into new rows instead of de-duplicating (FUAM-4013). The client-side consent gate is unaffected: it still reads each sensor's real measurement time (`start_ms` for the pedometer, `t` for the ambients), never the write time.
- **A SensorKit reader that fails to start recording is no longer silent** (FUAM-3945). `ensureRecordingStarted()` called `startRecording()` on readers with no delegate, so the framework's failure callback was never delivered and a sensor that never started looked exactly like a sensor with no data. The manager is now the recording readers' delegate and emits a new `sensor_recording_start_failed` analytics event (`sensor`, `error` = the NSError domain/code) once per sensor per launch. Retry behaviour is unchanged.
- **Health/sensor backfill bounded by the study join day, with a 365-day hard cap** (FUAM-3841, FUAM-3945). HealthKit and SensorKit collection previously started from a fixed 7-day window, so any history between the participant joining the study and installing/authorizing the app was never uploaded. Both subsystems now backfill from the participant's **study join day** — start of day in the participant's own timezone, derived from the backend's `days_in_study` (the same day granularity as the platform's `retrieved_at >= on_boarding_completed_at.beginning_of_day` read filter) — capped at **365 days** in the past. Two invariants are enforced twice, as the window lower bound *and* as a per-record filter on measurement timestamps: nothing older than 365 days, and nothing measured before the participant joined the study in this app (the HealthKit/SensorKit stores are device-wide and survive reinstalls, so the same OS store can hold data from a different participant or an earlier enrolment). When the join day cannot be established (no user record, or `days_in_study <= 0` — the backend's "no usable consent"), collection is **forward-only**: no history at all, no legacy-window fallback, and the upload cursor is left untouched so the real backfill still runs once the join day resolves; the `FYAMHealthKitIgnoreOptInConsent` / `FYAMSensorKitIgnoreOptInConsent` host flags cannot widen the bound. FUAM-3841's assumed 7-day SensorKit `retentionFloor` is **removed**, not re-tuned: it silently clamped every already-enrolled participant's reach to 7 days, and over-requesting is free (`SRSensorReader.fetch` returns nothing for a window the OS has dropped), so Apple's real on-device retention is now measurable from the data that arrives. Supporting robustness from FUAM-3841: per-data-type HealthKit upload cursors (a single shared cursor meant only the first data type ever backfilled), progress persisted after every chunk with coarse 1-day chunks and a plain `HKSampleQuery` during the historical walk (anchored queries only near the head, per Apple's guidance), day-aligned windows for day-aggregated SensorKit report sensors, payload-size-aware batch bisection under the server's 10 MB limit, and poison-window resilience so one failing SensorKit window no longer stalls a sensor's chain forever. A `sensor_data_backfill_reach` analytics event records how far back each subsystem reached and why (`bounded_by`: `join_date`, `hard_cap_365d`, `forward_only`, `empty_plan`, `gave_up`; the plan's `cursor` origin is deliberately never emitted — a routine cursor resume is not a backfill; `drain_filtered` marks records dropped by the drain-time gate). The per-record filter reads each sensor's REAL measurement time where its mapper puts it and never treats `recorded_at` (`SRFetchResult.timestamp`, the write time) as one: `.visits` is gated on its nested `arrival.start`/`departure.start` (SensorKit delivers visits days after they happen, all sharing one write time), the three usage reports derive `recorded_at − duration_s` only when `duration_s` is a plausible report span, and `SRKeyboardMetrics.duration` — cumulative typing time, not a period — is never used as one. Records with no readable measurement time are kept only when their fetch window provably cannot contain pre-consent data. **Storage protocol change for hosts that implement `SensorSampleUploadManagerStorage`:** batches are now enqueued and dequeued together with the fetch window they came from (`enqueueBatch(_:windowStart:for:)`, `dequeueNextBatch` returning `(records:windowStart:)`), which the consent gate re-applies immediately before upload; batches persisted by an older build carry no window and are purged once on upgrade. **Device clock:** see the server-clock entry below — the join day and both planning upper bounds are now derived from server time, which supersedes the monotonic high-water mark this work originally shipped.
- **Rolling back to an older build after this release** (FUAM-3945). Upload cursors are fully compatible in both directions — the iPhone cursor keeps the byte-identical unsuffixed key every previous build wrote, and the per-device-kind keys an older build has never heard of are simply ignored. The persisted upload QUEUE is not: batches are now stored with the fetch window they came from, so an older build's `loadQueue` cast fails on the new element shape and reads an empty queue. The effect is bounded and safe — the un-uploaded batches sitting in the queue at the moment of the downgrade are dropped, nothing crashes, and collection resumes from the cursor on the next cycle; only data already fetched but not yet uploaded is lost, and only once.
- **Source-breaking protocol changes for hosts that implement the health/sensor protocols** (FUAM-3945, FUAM-3964). `SensorSampleMapper.fetchAndMap` gains a `device: SensorDevice` parameter — the fetch now targets one enumerated device (iPhone or paired Watch) instead of defaulting to the current one — so any host-side conformer must update its signature. Together with `SensorSampleUploadManagerClearanceDelegate.enrollmentDate` (the study join day feeding the backfill bound) and the two `SensorSampleUploadManagerStorage` changes described above (`lastCursor(for:deviceKey:)` / `setLastCursor(_:for:deviceKey:)`, and `enqueueBatch(_:windowStart:for:)` / `dequeueNextBatch` returning `(records:windowStart:)`), a host implementing all of these protocols sees **four signature changes** at the next release. Hosts that only consume the SDK (the normal case) are unaffected.
- **Hosts declare their SensorKit entitlements; the permission row and setup flow stop lying** (FUAM-3945). A new host `Info.plist` key `FYAMSensorKitEntitledSensors` (array of the values from the host's `com.apple.developer.sensorkit.reader.allow` entitlement) tells the SDK which sensors this app can actually be granted, and the requested set becomes requested ∩ mapper-backed ∩ entitled. Without it the SDK requested sensors the entitlement did not cover; iOS never prompts for those, their authorization stays `.notDetermined` forever, and that pinned the Permissions row to "Setup" after a full grant and raised a false "Sensor data collection is off" alert (device-confirmed on OurTransitions). An absent key fails open (request everything, as before); an empty array means entitled to nothing; the previous runtime entitlement read via `embedded.mobileprovision` is DEBUG-only cross-check now, because Apple strips that file from App Store builds, which made it inert exactly where it mattered. The row's label now follows "any sensor authorized" while its tap re-prompts whatever is still askable, a sensor the participant genuinely refused is learnt (two fast declines in separate completed rounds) and excluded from re-prompts until the next app version, and a genuine system-wide "Sensor & Usage Data Collection off" is detected from promptless-decline evidence rather than a majority vote, so one slow cold-start can no longer suppress the alert on declared hosts. `displayName(for:)` gained the pedometer/ambient cases so the missing-sensors alert never shows raw `com.apple.SensorKit.*` identifiers, and the permissions row uses the dedicated `sensor_kit_icon` (host-overridable, falls back to the health icon where a host ships no asset).
- **SensorKit payloads carry what the OS actually provides — several fields were silently missing or destroyed** (FUAM-3945). A three-layer audit (OS object → mapper output → stored row) against real production rows found and fixed: per-app screen time was NEVER uploaded — `SRApplicationUsage` exposes `usageTime`, but the mapper probed `totalUsageTime`, a selector that exists only on `SRWebUsage`, so every `applications[]` entry shipped without `usage_s` for the entire life of the feature (fixed; first build-35 day shows 375/375 entries populated); keyboard probability metrics now upload their raw per-metric sample distributions (`samples`, with a `unit` on every metric and a loud `samples_truncated` flag at a generous cap) alongside the untouched 8 summary statistics, which are derivable from the distributions but not the reverse; documented fields the mappers never read are read (`SRDeviceUsageReport.version`, keyboard sentiment word/emoji counts and two correction counters — the keyboard `version` also could never populate because the header declares NSString and the old code accepted only NSNumber — plus ambient chromaticity/placement/temperature, inert until a host is entitled); numeric enum strings gained symbolic companions (`location_category_name`, `event_name`); the five whole-second report mappers gained a fractional `recorded_at_precise` companion (`recorded_at` itself is byte-identical — it is the server's row anchor); and every record now ships `sr_absolute_time`, the raw monotonic SensorKit write timestamp ("ticks across sleeps and reboots"), giving the backend a fetch-stable per-device identity for cross-row dedup (FUAM-4030) that the wall-clock-projected timestamps — which move with NTP between fetches — cannot provide. A permanently rejected upload batch (HTTP 400/413/422) now stops after 3 attempts and reports `upload_stuck` + `sensor_record_dropped` instead of retrying silently forever; network failures never burn that budget.
- **SensorKit records that share one fetch result no longer ship a shared `sr_absolute_time`** (FUAM-3945). Ambient pressure, accelerometer, rotation rate and the list branches of pedometer and media events turn one SensorKit fetch result into several records, and every one of them carried the same `sr_absolute_time`. The backend (FUAM-4074) treats that value as the identity of ONE record, so the siblings would have been collapsed into one on the first re-merge or cross-row subtraction, silently deleting stored measurements. A record that is the only record of its fetch result still ships `sr_absolute_time`; siblings upload without it and the backend falls back to its content digest for them, as before FUAM-4074. The client upload ledger still hashes the raw value for siblings (through a local-only marker stripped before upload), so ledger fingerprints are unchanged across the upgrade and a re-fetch of the same result is still recognised as a duplicate. No sensor production is entitled to today changes on the wire (the pedometer list branch is defensive); ambient pressure would have been hit from its first entitled study.
- **A queued SensorKit batch is no longer lost when the app is killed during its upload** (FUAM-3945). The drain removed a batch from the persisted queue before sending it, while its records were already recorded in the upload ledger and the cursor had already moved past its window; if iOS killed the app mid-request, the batch was on neither side and the daily rescan could not bring it back because the ledger filtered it as already sent. The batch now stays persisted until the server accepts it (or the existing three-rejection budget drops it), so the next drain re-sends it and the server merges the identical re-upload. Every queued batch gets a stable id, and a drain skips batches another drain has in flight, so nothing is uploaded twice concurrently; a failed upload still moves to the back of the queue exactly as before, now in one atomic write. A purge during an in-flight upload is also final now: a failure arriving after the purge no longer re-queues the purged batch. Queues persisted by the previous build are given ids on first load; an older build reading the queue ignores them. **Storage protocol addition for hosts that implement `SensorSampleUploadManagerStorage`:** `peekNextBatch(for:excluding:)` (returning the new `SensorQueuedBatch`), `removeBatch(id:for:)` and `requeueBatch(id:records:for:)`; `dequeueNextBatch(for:)` stays, for dropping only.
- **Logging out no longer forfeits SensorKit days that were still waiting to upload** (FUAM-3945). Logout, or any loss of clearance, drops every queued SensorKit batch and deliberately keeps the upload cursors (FUAM-3844). But the cursor had already moved past each queued window when it was enqueued, so after logging back in the plan resumed from the cursor plus the 3-day rescan and any dropped day older than that was never fetched again (for example a 7-day first-install backfill queued offline and purged the same evening lost days 4 to 7). The purge now rewinds each device kind's cursor (iPhone, Watch, taken from the records' `device_kind` tag) to the earliest window it dropped, so the next sync walks forward over those days again and the server merges anything it already holds. A cursor only ever moves backwards here, never below the consent bound when the join day is still known; on logout the join day is gone and the planner applies the bound when it next plans. A rewind that lands exactly on the bound reopens the plan as a backfill, the same path as purge plus re-consent.
- **The first-install SensorKit backfill no longer stops at a quiet weekend for event-type sensors** (FUAM-3945). The backward probe that discovers how far back the OS still holds data stopped after two consecutive empty days. For sensors whose records exist only when the participant does something (visits, media events, messages and phone usage reports, keyboard metrics), two empty days are ordinary, so a participant who stayed home for a weekend lost every older day the OS still held, for good. These sensors now stop after seven consecutive empty days; continuous streams (ambient light and pressure, accelerometer, rotation rate) and the near-continuous pedometer and device usage keep two. The extra cost is at most five empty fetches per sensor and device, paid once per probe (first install or cursor reset); the daily forward walk never consults the stop. The join-day bound, the 365-day cap and the cursor still bound the walk.
- **Code comment on the `future_cursor` rewind corrected, no behaviour change** (FUAM-3945). It said the local upload ledger deduplicates the re-walk after a deep cursor rewind; the ledger keeps five days, so beyond that the server deduplicates. It also called that rewind the only sanctioned one, which the purge rewind above no longer makes true.
- **Integration section supports success-only onboarding, and a "no integration" backend record no longer breaks decoding** (FUAM-4036). The integration onboarding step previously required a welcome page to be reachable at all, so a study configured with only a success page never started the step. `IntegrationSection` gains a `startingPage` (the welcome page, else the success page) and the section is now empty only when BOTH are missing; `IntegrationSectionCoordinator.getStartingPage()` opens whichever page exists, and page links can now also resolve to the success page id even when it is not listed among the section's loose `pages`. Separately, the backend answers a study with no integration section configured with an empty `Integration` record (HTTP 200, `id: null`), which Japx rejected outright before any decoding happened. `JSONAPIMappable` gains an `allowsNullIdentifier` opt-in, used by `IntegrationSection`, so `NetworkApiGateway.send` normalizes a null primary id to an empty string only after the normal decode fails first, and only for types that opted in, so every other type keeps the strict behaviour. Covered by the expanded `SectionOptionalPagesDecodingSpec`, including a spec that drives the real `NetworkApiGateway.send` chain through a stubbed Moya provider.
- **Feed and quick-activity card backgrounds get a softer contrast in dark mode** (FUAM-3584). Card backgrounds and icons now blend 35 percent of `secondary_color` over their base color in dark mode only, in an integer-arithmetic sRGB blend matched to Android's identical formula (FUAM-3585) so the two platforms render pixel-identical colors. Card titles, body text and buttons are untouched, light mode is unaffected, and a gradient card blends each of its stops individually. Every host app currently forces light mode, so this change has no visible effect in production today; it only takes effect if a host later allows dark mode. Covered by the new `FeedCardBackgroundBlendSpec`.
- **SensorKit pedometer uploads are labelled `pedometer_data`, not the Apple-identifier-derived `data`** (FUAM-4251). `SRSensor.shortSubsource` derived its upload name from the last path component of Apple's raw SensorKit identifier, which only works when that component actually names the sensor. For the pedometer (`com.apple.SensorKit.pedometer.data`), the ambient light sensor (`com.apple.SensorKit.als`) and the gyroscope-backed rotation rate (`com.apple.SensorKit.motion.gyroscope`) it produced `data`, `als` and `gyroscope`, none of which are in the backend's `sensor_kit` subsource allow list. The backend does not enforce that list today, so the uploads were accepted but stored under those wrong names, pedometer data under the meaningless `data`. These three sensors now map to explicit names (`pedometer_data`, `ambient_light_sensor`, `rotation_rate`); every other sensor's derivation, already correct, is unchanged. Covered by the expanded `SensorKitEntitlementSpec`, which pins every mapped sensor's name against the backend allow list.
- **An emoji picked on a new diary note is sent in the create request, never a follow-up PATCH** (FUAM-4255). Saving a brand-new text note used to POST the note, then chain a PATCH to attach whatever emoji had been picked. A note started from a Compass chart tap is a local placeholder carrying a client-side id the backend has never seen, and picking an emoji on it before saving sent a PATCH to that id at once: the backend answered 404 and the participant saw an error alert. The picked emoji now rides inside the create POST itself (`feedback_tags_attributes: [{"tag": ...}]`, matching the backend's `create_diary_note_params`, which permits only `tag` on create, never `id` or `_destroy`), so no request in this flow ever carries a phone-generated id. The emoji picker holds the pick locally (button glyph only, no network call) for exactly the notes Save would still POST, governed by one shared, independently testable rule, and persists immediately via PATCH only for a note that already exists on the server. The old create-then-PATCH chain is removed for new text notes. A chart-started note with an emoji still needs the backend change FUAM-4236, deployed to production as part of this rollout, and the same placeholder-id fix applies equally to reflection-linked notes. Covered by the new `DiaryNoteCreateFeedbackTagTaskSpec`, `DiaryNoteCreateNeverPatchesSpec`, `DiaryNoteEmojiCreateFlowSpec` and `DiaryNoteMustSendInsteadOfUpdateSpec`.

## Release 0.101.15

- **Compass chart Share button works on the portrait Compass tab** (FUAM-3503). Tapping Share on a chart in the portrait Compass tab did nothing: the share sheet only opened when the chart was shown full screen, so the request coming from the embedded tab chart was silently dropped. The share sheet now opens from whichever screen the participant is on, full-screen chart or portrait tab, and on iPad its popover is anchored to that screen. Implemented in `UserDataViewController.handleSharingTap`, which now presents from the full-screen `WebViewViewController` when it is on top and from the Compass screen otherwise.
- **Chart share without a link no longer offers google.com** (FUAM-4221). When the chart asked to share but sent no link, the app substituted `https://www.google.com`, so a participant could send a Google link believing it was their chart. A share request without a valid web link (http or https, with a host) is now ignored and no share sheet appears; a malformed link no longer trips a Debug-only assertion either. Studies whose charts send a proper link see no change.
- **"+ Add Compass Entry" on a Compass chart opens the add-entry flow for that moment** (FUAM-3613). Tapping a point on a Compass chart opens the chart's popup for that moment; tapping its "+ Add Compass Entry" button (English label; other languages show their translation) shows the add-entry menu with the items the study has configured (any of dose, "I have noticed", eaten, hot flash), and the chosen entry is now dated at that moment and linked to the chart and its interval. This works from the portrait Compass tab and from the full-screen chart; the full-screen chart previously opened the plain version of each flow, so the entry was saved at the current time with no chart link. Because the time is already known, the flows started from the chart skip the steps that ask for it: eaten goes straight from the food type to the amount, hot flash opens on its first follow-up question (or saves immediately when the study has none enabled), and doses hide the date section. Eaten screens reached from the chart use the standalone wording. A note started from the chart returns to the Compass tab when closed instead of switching to the Diary tab, and the text editor now opens the same way as audio and video, so it can always be closed. A tap whose data is incomplete or carries an impossible date, or a tap on a study with no add-entry options configured, does nothing rather than saving an entry at the wrong time. Implemented in `UserDataViewController`, which now parses the tap once through the new `DiaryNoteItem.fromChartTap` (POSIX locale, Gregorian calendar, device time zone, numeric ids accepted, rejections logged to Telemetry) and routes both chart surfaces through one `openFlow`; covered by the new `Example/Tests/ChartTapPayloadSpec.swift`, and `HotFlashStepMachineSpec` is now registered in the test target so the FUAM-3511 regression tests run.

## Release 0.101.14

- **Host-app setting for the diary note types offered to participants** (FUAM-4031). Two array keys in the HOST app's `Info.plist` restrict which note types a participant can create: `FYAMDiaryNoteTypes` governs the "I have noticed" chooser and the diary list footer buttons, `FYAMReflectionTypes` governs the reflection task start page. Recognised entries are `text`, `audio` and `video`, matched case-insensitively; unknown strings are ignored. Both are read through the existing `HostAppConfig` in `ProjectInfo.swift` (the same holder as the FUAM-3844 opt-in-consent flags), and parsing is lenient by design: an absent key, a non-array value, an empty array, or an array with no recognised entry all mean all three types, so every host that sets nothing keeps exactly its current behaviour. A mixed-type array is bridged as `[Any]` and `compactMap`ped to strings rather than cast as `[String]`, because the all-or-nothing bridge let a single stray non-string element collapse the array to empty and silently re-enable every capture mode, which is the wrong direction for a restriction to fail in. Disallowed options are removed from the layout rather than disabled: `NoticedViewController` and `ReflectionViewController` build only the rows they are allowed to, and `TripleButtonHorizontalView` gained `setFirstButtonHidden(_:)`, `setSecondButtonHidden(_:)` and `setThirdButtonHidden(_:)`, which hide each button's arranged container so the `fillEqually` stack redistributes the survivors across the full width. When exactly one diary note type is allowed, `AppNavigator.openNoticedViewController` skips the chooser and opens that editor directly (both the new-note and the existing-note overload), since the chooser carries no content of its own; the reflection start page is never auto-skipped, because it carries the task title, body and Learn More text. Only creation entry points are gated, so notes already recorded still open, play and edit whatever their type.
- **Optional welcome and success pages in the opt-in and integration sections, and empty sections skipped** (FUAM-4045). `welcomePage` is now `Page?` on both `OptInSection` and `IntegrationSection` (`successPage` already was), so a study can configure either section without a welcome screen, without a thank-you screen, or without the section at all. Each section model exposes an `isEmpty` predicate and the per-section rule differs on purpose. Opt-in is empty only when it has no welcome page, no success page and no permission renderable on iOS (the `platforms` gate from FUAM-3364); `OptInSectionCoordinator.getStartingPage()` therefore falls through welcome page, then first iOS-visible permission, then success page, with the permission-view construction factored out into `makeOptInPermissionViewController(_:)` so the first step can be built without pushing it. Integration is empty whenever it has no welcome page, whatever `pages` and `successPage` contain, because that section's loose `pages` are reachable only through the page links of the welcome or success page and are never a starting step; an earlier `welcomePage ?? pages.first ?? successPage` fallback dropped field testers straight into a loose content page and has been removed. `OnboardingSection.getAsyncCoordinatorRequest` now returns `Single<Coordinator?>?`, a nil coordinator meaning "skip this section", and a new `skipSectionIfMissing()` operator maps an HTTP 404 from the section endpoint (for example `OptInsController#show_last_version` on a study with no opt-in section) onto the same nil path via a new `ApiError.statusCode` accessor; previously that 404 dead-ended onboarding on the loading screen's generic error view. `UINavigationController.loadViewForRequest` accepts a `viewForData` returning an optional plus an `onNoView` callback: on nil it pops the loading page so the skipped step leaves no trace in the back stack, then hands control to the next section through the section's completion callback. Sections that do link a welcome page behave exactly as before, and every one of these types is framework-internal, so nothing in a host app's source needs to change. Covered by the new `Example/Tests/SectionOptionalPagesDecodingSpec.swift`, which pins the decoding and the `isEmpty` rules for both sections.
- **Per-screen host-injectable logo slots, and an equally inset emoji selection highlight** (FUAM-3740). The framework had a single `main_logo` for every logo position, which MINDSET could not satisfy: it needs its scribble in the feed header and a tinted scribble on the onboarding email screen, whose `.secondary` background renders a white lockup invisible. Two optional asset-catalog slots are added for hosts that need them, `header_logo` (the feed header's top-left profile button, in `FeedHeaderView` including its `syncWithPhase` refresh) and `onboarding_logo` (the `UserEmailViewController` header image). Resolution goes through a new `fallbacks` table in `ImagePalette`, so a missing `header_logo` or `onboarding_logo` resolves to `main_logo` and every host shipping only `main_logo` renders byte-identically; the framework deliberately ships no pod-bundle default for either slot, since a bundled 4YOU+ME default would have replaced the feed logo of every study that brings its own wordmark. Host-bundle-first lookup is unchanged, and `checkImageAvailability()` needs no exemption for the new names because they always resolve through `mainLogo`. The same change reworks the emoji picker's selection highlight, which used to be the whole grid tile, roughly 5pt of slack either side of the 45pt glyph box, none above it and about 19pt below. It is now a dedicated `highlightView` carrying the corner radius, inset equally on all four sides by `EmojiCell.selectionInset(forCellWidth:)`, which is exactly the horizontal slack the tile already left around the glyph box. Row height is derived from the tile width instead of the old fixed 80pt/64pt pair, so a grid where no option carries a caption gets square tiles and one where any option does gets `width + captionSpacing + captionRowHeight`; `EmojiCell.configure(with:selected:reservesCaptionRow:)` takes the caption-row decision from the grid rather than from the item, so an unlabelled emoji sitting next to labelled ones keeps its glyph on the same line as its neighbours. `contentView` no longer clips, since the glyph's line box is marginally wider than the 45pt slot. This matches the Android dialog's tile geometry; grid spacing is untouched.
- **Emoji picker: designed "no emoji" affordance, absence modelled as absence, and no wasted PATCH** (FUAM-3958, FUAM-3857). The first option of every diary-note emoji picker was the raw Unicode glyph U+274C with a hardcoded, unlocalised "none" caption, reported by the customer as out of place next to the designed emoji set (OurTransitions feedback #167). It now renders the designer's grey circle-with-slash icon, shipped as `emoji_none` in the framework's own `ForYouAndMe.xcassets` so no host has to bundle anything, while the usual host-bundle-first lookup still lets a study override it. The caption comes from a new study string `EMOJI_NONE_LABEL` (`StringKey.emojiNoneLabel`) defaulting to the empty string, so studies that set nothing get the icon standing alone; no backend change is required (`StudyConfiguration#strings` is free-form JSONB), and the key is registered in `optionalStringKeys` so the `CheckGlobalStrings` diagnostic does not flag it. Underneath, the synthetic sentinel `EmojiItem` carrying tag U+274C and label "none" is gone: `EmojiPopupViewController` models the grid as `enum Option { case none; case emoji(EmojiItem) }` and the boundary callback `onSelectionConfirmed:` passes `EmojiItem?`, nil meaning no emoji. A study is therefore free to configure U+274C as a real emoji value, or to label a real emoji "None", and have it render and save as itself; previously either was mistaken for the clear affordance and destroyed on save. `DiaryNoteItem` carries explicit `feedbackTagsToDestroy` and `feedbackTagToSet` (neither round-tripped through JSON) and `NetworkApiGateway` builds `feedback_tags_attributes` from them instead of inspecting labels and relying on a last-index heuristic. The wire format is unchanged for set and replace; clearing no longer sends the id-less `{"_destroy": true}` element that ActiveRecord rejected before building a record, and an update touching no tag omits `feedback_tags_attributes` entirely. Behaviourally, every tap now arms Save, including a re-tap of the tile matching the note's current state, so "no emoji" can be confirmed on a note that never had one; a no-op guard was briefly added on both platforms and then deliberately reverted (Android changed to match), so it must not be re-applied. Because Save is armed on the already-selected tile, re-confirming the emoji a note already carries would have sent a destroy and a create for the same tag in one PATCH, which the backend refuses (`validates_uniqueness_of_without_deleted :tag`, scoped on the taggable) and which raised an error alert while writing nothing; all 13 call sites now skip the request when the confirmed selection already equals what is recorded, comparing by tag, and each still runs the continuation it would have run on success. Selecting the no-emoji tile used to make its icon vanish, `ColorPalette` `.inactive` being #DFDFDF against the artwork's flat #D9D9D9, so the icon is tinted white as a template while selected and drawn in the designer's colour otherwise, with the imageset kept out of `Templates/` so it is never blanket-tinted. Smaller fixes folded in: the glyph box and the icon share one 45pt `glyphSlotHeight`, matching the measured Android contract; captions shrink to an 11pt floor before truncating; a restored selection no longer highlights one tile too early; a label-less configured emoji no longer maps to a single space, which used to keep the caption non-empty and leave the compact row height dead; the icon gained its own accessibility label; `FontPalette` caps `UIFontMetrics` scaling, making the framework's partial Dynamic Type support explicit; and `PodUtils` falls back to the main bundle when the framework's nested resource-bundle lookup misses, which is what happens under the double-loaded xctest bundle. Covered by the new `EmojiCellSpec`, `EmojiPopupViewControllerSpec` and `ResourceResolutionSpec`.
- **Feed and quick-activity cards shrink their text to fit instead of clipping or growing** (FUAM-3562, FUAM-3637). Long card copy amplified by large Dynamic Type either clipped inside the quick activity carousel's fixed 120pt header or grew the activity and survey feed cards, whose titles were unbounded. Titles on the quick activity card (`QuickActivityView`) and on the activity and survey variants of `FeedTableViewCell` are now limited to two lines and scaled down to fit. The first attempt used `numberOfLines = 2` plus `adjustsFontSizeToFitWidth`, which is inert on a line-limited attributed label because the two-line layout always fits its own intrinsic height, so UIKit truncated rather than shrank; the shipped mechanism is `NSAttributedString.createFitted`, which binary-searches the font scale over about eight steps down to a 0.6 floor. The fit is measured on a `.byWordWrapping` copy on purpose, since `boundingRect` reports a `.byTruncatingTail` string as a single line and would make every scale "fit", and the string returned for display is a `.byTruncatingTail` copy so anything still too long below the floor truncates rather than clipping. A new `NSAttributedString.applyingLineBreakMode` helper rewrites the paragraph style, because these titles are attributed strings defaulting to `.byWordWrapping`. The same helper is then applied to the two other overflowing quick-activity fields, the card description in `QuickActivityView` and each answer label in `QuickActivityOptionView`, both fitted at layout time behind a (text, width) cache guard so short text stays at full size and layout cannot loop. Card frames and constraints are untouched, and the shrink composes on top of the `UIFontMetrics`-scaled font so it wins over Dynamic Type growth. Educational, alert, reward and pinned-alert cards deliberately keep their flexible multiline titles; the shared `setFeedTitle` resets the label configuration on cell reuse. Covered by the new `Example/Tests/AttributedStringFittedSpec.swift`.
- **Diary note textarea keeps the line being typed visible at large font sizes** (FUAM-3561). The keyboard handler in `DiaryNoteTextViewController` inset the text view by the keyboard's overlap with the whole root view, but the text view's bottom sits roughly 210pt above the screen bottom (spacer plus footer), so the inset overshot by that gap. At large accessibility font sizes the over-inset consumed the visible area and UIKit's caret auto-scroll pushed the line being written above the text view's top border. The inset is now the keyboard's actual overlap with the text view's own frame, clamped so at least one line of text stays visible on small screens at maximum accessibility sizes, and the caret is re-scrolled into view on every keyboard frame change while the text view is first responder. Nothing changes at default text sizes, where the two measurements produced the same visible result.
- **SensorKit permission row shows a SensorKit icon instead of the HealthKit one** (FUAM-3836). The SensorKit row under Settings, then Permissions reused `health_icon`, so it rendered the HealthKit glyph next to the Health row's own. A dedicated `sensor_kit_icon` imageset is added to the framework's `ForYouAndMe.xcassets` and `ImageName.sensorKitIcon` is wired into `PermissionViewController`, so every host resolves the new icon through the pod resource bundle with nothing to configure, while a host shipping an asset of the same name still overrides it (`ImagePalette.image(withName:)` is host-bundle-first).
- **CountryPickerView floor raised to 3.2.0 — restores `pod trunk push` validation on modern Xcode** (FUAM-3565). The podspec pinned `CountryPickerView '~> 3.1.2'`, whose published spec declares an iOS **8.0** deployment target. The CocoaPods trunk validator builds each dependency at its *own* podspec deployment target (the Example Podfile's `post_install` bump to 15.6 does not apply inside the validator sandbox), and clang links `libarclite` for targets below iOS 9.0 — a library Apple removed in Xcode 14.3+. That made `pod trunk push ForYouAndMe.podspec --allow-warnings` fail with `SDK does not contain 'libarclite'`. CountryPickerView was the *only* pod in the resolved graph below 9.0; every other legacy pod sits at 9.0-11.0 and emits a deployment-target warning that `--allow-warnings` already absorbs. The pin is now `'~> 3.2.0'`, the first upstream release to declare iOS 9.0 — its entire podspec delta from 3.1.3 is that one line, and its `resource_bundles` key is unchanged, so nothing about resource loading moves. 3.3.0 was considered and rejected: it clears the floor too, but only by way of an SPM resource restructure that renames the resource bundle to `CountryPickerView_CountryPickerView` and routes lookups through a new `Bundle._module` resolver — risk this ticket has no reason to take. No SDK source change: the upstream 3.1.3 -> 3.2.0 diff leaves `Delegate+DataSource.swift` and `CountryPickerView`'s public API untouched, so every method `PhoneNumberView` implements is unchanged. The only user-visible deltas are cosmetic and inert for this SDK: LTR bidi marks around the phone code inside CountryPickerView's own list rows (fixes `39+` rendering in RTL locales; `PhoneNumberView` renders its own `+<code>` button and never reads that string), the country name `"AmericanSamoa"` -> `"American Samoa"`, and a redrawn Tokelau flag.

## Release 0.101.13

- **Feed — reload when the app returns to foreground** (FUAM-3990). The Feed and Tasks lists only refreshed on tab switch, pull-to-refresh, quick-activity submit and infinite scroll, so resuming the app kept stale content — participants who opened the app before their daily 09:00 task window saw "No tasks are available yet" all day. The list now reloads on `willEnterForeground` (visible screen only; hidden tabs still refresh on their own appearance), and a reload that arrives while a request is in flight is deferred to that request's completion instead of dropped.
- **Default images for optional features in the framework asset catalog** (FUAM-3986). `ImagePalette.checkImageAvailability()` asserts at startup that every catalogued image resolves, but ten imagesets referenced by optional features (wearable integrations, menstrual cycle diary, spirometry) existed only in host-app catalogs — any host that didn't bundle them (e.g. MINDSET) crashed on launch in Debug. The framework's `ForYouAndMe.xcassets` now ships defaults for `fitbit_icon`, `garmin_icon`, `rescue_time_icon`, `menstrual_cycle_icon`, `menstrual_flow_{spotting,light,moderate,heavy,very_heavy}`, and `spiro_intro_image` (copied from BetaTrack's catalog), so the pod-bundle fallback always resolves. Host-bundle images still take precedence, so existing per-study overrides are unaffected. No code changes.
- **Host-app flag to collect HealthKit/SensorKit without an opt-in consent card** (FUAM-3844). Two boolean keys in the HOST app's `Info.plist` — `FYAMHealthKitIgnoreOptInConsent` and `FYAMSensorKitIgnoreOptInConsent` — tell the SDK to ignore the backend opt-in consent requirement per subsystem and collect whenever the participant is logged in and the OS permits. Absent keys default to `false`, preserving existing behaviour for every host. With the HealthKit flag set, the Settings → Permissions Health row is shown without a recorded opt-in agreement so participants can grant HealthKit from there (Settings-only prompt path — no auto-present during onboarding). Hardening from the FUAM-3835 outage: a new `sensor_data_clearance_mismatch` analytics event fires when SensorKit clearance is false while at least one configured sensor is OS-authorized (a combination that is always a bug), and `SensorSampleUploadManager.purgeAllData` no longer fast-forwards the per-sensor cursor — queued batches are still dropped on clearance loss, but the un-uploaded window can be re-fetched once clearance returns.

## Release 0.101.12

- **Consent signature — canvas wins the drag against the enclosing scroll view** (FUAM-3624). The signature canvas now claims the drag gesture ahead of the scroll view it sits in, so strokes register reliably instead of scrolling the consent page out from under the user's finger.
- **About You — residual cell selection cleared on return** (FUAM-3382). Returning to the About You list now clears the selection state of the row that was tapped, so a previously visited entry no longer stays highlighted.

## Release 0.101.11

- **Diary datetimes — locale- and 12-hour-clock-immune serialization** (FUAM-3522). Follow-up to the FUAM-3469 UTC fix. The bare `DateFormatter` behind `Date.string(withFormat:)` inherited the device locale, so when a user forced the 12-hour clock in Settings iOS rewrote the `HH:mm:ss` pattern to `h:mm:ss a` — producing corrupt payloads such as `2026-07-02T4:58:50 pmZ` (diary note stored 12h off). A new `ApiDateFormatter` (backed by `ISO8601DateFormatter` with `.withInternetDateTime`, pinned to UTC) is now the single locale-immune serializer for every server-bound datetime; `Date.utcDateTimeString()` delegates to it, so all 12 diary serialization sites (`datetime_ref` for text / eaten / menstrual / doses / hot-flash / audio / video / we-noticed, the we-noticed `old_`/`current_value_retrieved_at`, and the `in_chart_interval` filter) route through it unchanged. The wire format is byte-identical to before (`yyyy-MM-dd'T'HH:mm:ss'Z'`). `Date.string(withFormat:)` is documented as display-only, and a SwiftLint `custom_rules` tripwire flags raw `DateFormatter()` construction in the networking layer.

## Release 0.101.10

- **Settings — menstrual-cycle panel gated behind a study feature flag** (FUAM-3342). The menstrual-cycle panel in Settings is now shown only when the study feature flag enables it, so studies that don't opt into the flow no longer surface the panel.
- **Hot Flash diary — route steps by identity to stop the Back/Next key bleed** (FUAM-3511). Hot Flash diary steps are now routed by identity rather than by string key, fixing the Back/Next navigation bleeding state between steps.

## Release 0.101.9

_First trunk publish since 0.101.6. The 0.101.5 and 0.101.8 tags were cut but never pushed to the CocoaPods trunk, so their content ships to cocoapods.org for the first time with this release (see the 0.101.5 and 0.101.8 notes below). The 0.101.7 version bump was folded into 0.101.8 and was never tagged._

- **ResearchKit Spatial Span Memory task** (FUAM-3483, FUAM-3484). Integrates the ResearchKit Spatial Span Memory task as a new activity type `spatial_span_memory_task`. FUAM-3483 wires the task into the task/activity flow (task builder, activity-type mapping, and presentation); FUAM-3484 collects the task result and uploads it through the existing task-result path. Backed by the `FYAMResearchKit` dependency already pinned in the podspec.

## Release 0.101.8

_Bundles everything merged since 0.101.6. The 0.101.7 version bump was cut on `develop` but never tagged or published, so its notes are folded in here._

- **Host-injectable partner logo on the welcome screen** (FUAM-3499). The welcome screen now supports a host-supplied partner logo: the main logo is centered, with the optional partner logo placed between it and the CTA. The legacy `czi_logo` asset is deprecated in favour of this host-injectable slot so any study can supply its own partner branding without a hard-coded asset.
- **Diary emoji — pick-before-save and edit-flow fixes** (FUAM-3495). Fixes emoji handling on diary notes: the emoji button stays visible while editing and the keyboard/caret are restored after picking; an emoji can now be picked before saving an "I've noticed" text note; after an emoji save the diary refetches to avoid stale `feedback_tags` errors (with a snappier cancel revert); cancel reverts to the persisted body instead of mutating `diaryNote.body` while typing; and the footer button now toggles between a 3-state save/close by text (with a back-arrow fix, cancel-color fix, and an error popup on empty save). On an existing note, the footer flips to Close after saving a text edit.
- **Client/agent metadata headers on mutating API calls** (FUAM-3467). A new `ClientMetadataPlugin` (Moya `PluginType`) attaches `X-Client-*` headers — `Platform`, `App-Version`, `OS-Version`, `App-Build`, `App-Id`, and `Timestamp` — to every mutating request (POST / PUT / PATCH / DELETE); GET and other non-mutating requests are left untouched. Values are read from the host app's `Bundle.main` plus `UIDevice`, and `X-Client-Timestamp` is ISO 8601 carrying the device's local UTC offset. The plugin is registered in `NetworkApiGateway` and ships ahead of the backend (FUAM-3466), so the headers are inert until captured. Part of epic FUAM-3465.
- **Push notification permission — no more repeated denied alert** (FUAM-3485). The notification permission flow is now gated strictly on `.notDetermined` status: when the OS authorization status is already decided (`.denied` or `.authorized`) the SDK early-returns and marks the check complete, rather than re-running `request()` and re-showing the permission-denied alert on every cold launch. The one-time denied nudge now fires only from a live `.notDetermined` prompt.
- **Quick activities — per-page stable ordering by `metadata.order`** (FUAM-3398). Quick activities are now sorted ascending by the server-driven `metadata.order` field, decoded from a new `TaskMetadata` object on `Feed`. The sort is applied per page (before merge concatenation) so page-scoped order is preserved with no forbidden global cross-page re-sort; the `FeedContent(withFeeds:)` initializer performs the sort while the reconstruction initializer deliberately does not. Items with no order go last, and ties and the null block preserve raw server order via an index-decorated stable comparator.
- **Diary — all datetimes serialized as true UTC** (FUAM-3469, resolves the customer report FUAM-3446). Diary datetimes were formatted in the device-local timezone but stamped with a literal `Z`, so the `v2/diary_notes` API (which trusts the offset) stored them off by the user's UTC offset (e.g. America/Denver entries appeared ~6h out). A new `Date.utcDateTimeString()` helper forces UTC with the existing `dateTimeFormat`, and all 12 diary serialization sites now route through it: `datetime_ref` for hot-flash / eaten / menstrual / doses / text / audio / video, the we-noticed `datetime_ref` plus `old_`/`current_value_retrieved_at`, and the `in_chart_interval` filter. Calendar-day and display-only usages are unchanged. Part of epic FUAM-3465.
- **Info messages — correct button label and a framework-bundle icon fallback** (FUAM-3438). The App Info message buttons on the main tab pages (UserData/Compass, Task, StudyInfo, and the Diary log header) rendered the message *title* instead of the configured *button label* — on COMPASS that surfaced a truncated `About "My Compass"` where `Learn more` was configured. They now use `MessageInfo.buttonText` (backend `button_label`), falling back to the title so studies with an empty button label keep their current text. Separately, `ImagePalette` resolves host-bundle-first then the pod resource bundle, but the framework xcassets shipped no `info_message` imageset, so any study app lacking its own copy rendered a blank info icon; the imageset is now included in the framework catalog so the pod-bundle fallback always resolves.

## Release 0.101.6

- **SensorKit permission row — display, labelling, and disabled-state fixes** (FUAM-3432).
  - The SensorKit permission row now shows whenever the study supports SensorKit and the app has at least one configured sensor — even when the user has no linked identity.
  - Corrected the Setup vs. Manage label so it reflects the actual permission state.
  - The dedicated "SensorKit is disabled system-wide" re-enable popup is now gated on a <800ms auto-decline, so a deliberate user cancel no longer mis-triggers the disabled popup.

## Release 0.101.5

- **Google Health integration** (FUAM-2889, FUAM-3418). Added Google Health to the `Integration` enum for Oura-parity, bundled the Google Health icon in the SDK resource bundle, and used `SFSafariViewController` for the Google Health OAuth flow. `Example/Pods.xcodeproj` regenerated to include `GoogleHealthOAuthCoordinator`.
- **Hot Flash — `not_at_night` sleep onset option** (FUAM-3427). Diary Hot Flash flow now exposes a `not_at_night` option in the sleep onset step.

## Release 0.101.4

### Fixed
- SurveyRangePicker: off-by-one in tick count for inclusive ranges — MENQOL and any other survey configured with min=0/max=N now render N+1 stops as intended. Secondary fix: delegate now reports the user-visible scale value (minimum + index) rather than the raw slider index, eliminating a latent bug for any range question with minimum != 0. (FUAM-3396)

## Release 0.101.3

- **Opt-in — platform gate & info-only permission steps** (FUAM-3364). Opt-in permission cards now support a server-driven platform gate (iOS / Android / both) so steps targeted at the other platform are skipped cleanly, and a new info-only variant (`OptInPermissionInfoViewController`) renders an explanatory card with no system prompt — useful for permissions handled outside the opt-in flow or for purely informational steps. `Example/Pods.xcodeproj` regenerated to include the new view controller.
- **Permissions / SensorKit hardening** (FUAM-3370).
  - **Friendly sensor names** in the SensorKit permission UI: drops the leaked `mediaEvents` identifier and exposes plain-English "Setup" / "Manage" labels plus friendly per-sensor names; `{app_name}` placeholder is substituted into the relevant strings so hosts no longer see hard-coded brand text.
  - **Settings alert on any non-`notDetermined` status**: when SensorKit / About-You permissions are anything other than `notDetermined` (denied, restricted, etc.) the user is taken to a Settings alert instead of silently failing. Also fires when `SRErrorPromptDeclined` leaves sensors in an undetermined state.
  - **Enforced SensorKit prompt order** — messages → device → keyboard → phone → motion → visits — so the system prompts always appear in a predictable sequence regardless of how the host configured the step list.
  - **De-Italianised copy via study strings**: all hard-coded Italian strings in the SensorKit / About flows replaced with study-config keys so each host controls its own copy.
  - **App-Store compliance over UX**: reverted the Settings deep-link to the public `UIApplication.openSettingsURLString` (the private `App-prefs:` URL had been used to land directly inside the app's SensorKit page; the public URL only opens the top-level Settings app but is what App Review accepts).

## Release 0.101.2

- docs: document required `ITSAppUsesNonExemptEncryption` host-app Info.plist key and set it in the Example app to bypass App Store Connect's encryption-documentation modal (FUAM-3115).

## Release 0.101.1

- Maintenance release. No functional changes since 0.101.0; version bump only to re-publish to the CocoaPods trunk.

## Release 0.101.0

- **Menstrual cycle — major end-to-end overhaul** (FUAM-2925, FUAM-2932, FUAM-2933, FUAM-2934, FUAM-2935, FUAM-2936, FUAM-2937, FUAM-2938, FUAM-2939, FUAM-3243). Closes the loop on the menstrual-cycle feature: baseline onboarding, server-driven entry surface, full wizard, Compass Log integration, detail screen, edit form, and feedback-tag persistence.
  - **BE payload schema alignment** (FUAM-2925, FUAM-2934). `diary_type` switched to `menstrual_period`; `flow` decoded as `Int`; `letMeExplain` split out as a dedicated field. Diary-note create/update endpoints moved to v2.
  - **Server-driven pinned alert + wizard entry** (FUAM-2932). New pinned `FeedAlert` with a secondary button and a server-driven primary action that opens the 5-step menstrual wizard; task acknowledgement on completion. `FeedAlertStub` available under DEBUG; covered by `Alert` + `FeedContent` specs.
  - **5-step wizard + coordinator** (FUAM-2935). Diary-note menstrual model + endpoint, wizard data + transport specs, close button instead of back on step 1, Let-me-explain detail step with dismiss-keyboard, icons on the flow step + diary cell, real assets promoted (placeholders dropped), `menstrualPeriod` handled in all existing switches.
  - **Inline onboarding + Settings panel** (FUAM-2936, FUAM-2937). Baseline re-prompt only fires when settings are `nil`; baseline onboarding folded into the diary flow (FUAM-3243).
  - **Compass Log integration** (FUAM-2933). Dedicated menstrual cell with grouping; Compass Log testing stub under DEBUG. From/To rendering was iterated (two explicit lines → reverted to single-line for final design).
  - **Detail screen + entry form** (FUAM-2934). Full-screen detail aligned to Figma, period detail with delete + add, wrapped in a navigation controller; BE-driven series detail fetch + show endpoint wiring. Edit form refetches the series entry before opening; `feedbackTags` initialized before append on the success screen; `feedback_tags` loaded for every series entry in the detail list.
  - **Server-driven emojis on diary entries** (FUAM-2938). Emoji feedback rendered on menstrual entry rows; menstrual emoji catalog injected into `feedbackList` (DEBUG stub) so the FE can be previewed against unfinished BE data.
  - **Feedback-tags persistence** (FUAM-2939). `PATCH feedback_tags_attributes` serializer + entry-cell emoji rendering covered by specs.

- **Hot flash diary — 4 additional FAB steps** (FUAM-3247). Adds severity, duration, symptoms, and sleep_onset steps via `HotFlashOptionsStepViewController`; the diary detail view now renders the four new fields. `DiaryNotePayload.hotFlash` decoding is locked down by tests so future schema drift fails loudly.

- **Reflection — Learn More body wired up** (FUAM-3230). The Learn More sheet on the Reflection task now reads from `REFLECTION_TASK_LEARN_MORE_BODY`. Hosts wishing to populate this surface should add the key to their study config.

- **Survey — no SKIP button on Survey / SurveyBlock pages** (FUAM-3216). The SKIP control is suppressed on Survey and SurveyBlock pages regardless of configuration, matching the intended design.

- **Infra / chore.**
  - Restored Moya `NetworkLoggerPlugin` under DEBUG so request/response headers are visible during development (the Telemetry plugin remains the production path).
  - Telemetry namespaces renamed to PascalCase; `Tests.swift` migrated to the Quick 7 API.
  - Quick 7 / Nimble 13 bump (Pods regenerated).
  - `Example/Pods.xcodeproj` regenerated after the menstrual-cycle and hot-flash source additions.
  - `.claude/worktrees/` added to `.gitignore` for hub-driven parallel work.
  - Test target unblocked on iOS 26 SDK.

## Release 0.100.2

- **Opt-in permission-chain watchdog with on-card processing UX** (FUAM-3021). Adds a defensive watchdog around `OptInSectionCoordinator.onOptInPermissionSet` that catches *any* permission-chain stall (HK→SK race classic, missing entitlement, OS regression, hung permission service). The watchdog is a perpetual silent-retry poller, not a one-shot timeout: the per-branch `Single<()>` is kept alive and the chain advances naturally on grant/deny. Every 3 seconds while waiting, a tick fires; the first 10 ticks per cycle are silent, after which a localized **Retry / Skip** popup is presented — but only if no other modal is on top (covers iOS 17+ in-process HK/SK sheets which don't trigger `willResignActive`) and the app is foreground-active. "Retry" simply restarts the silent window; "Skip" persists a per-section skip and advances. Skip-state is cleared on opt-in section completion. The popup is auto-dismissed if the source emits success (e.g. user finally grants HK with the popup on top of the HK sheet) so no orphaned modals remain. Truly perpetual — no cap on cycles; the user always has Skip as the escape hatch.
- **On-card processing UX for the opt-in flow** (FUAM-3116). Each `OptInPermissionViewController` now owns a dim, blocking processing overlay (centered spinner + localized "Setting up permissions…" label) shown the entire time the chain is running. Submit + radios are disabled at the UI layer while the chain is in flight, blocking accidental double-taps visibly rather than silently. SVProgressHUD is now scoped to the brief backend submit only; on-card feedback is the primary channel because it stays visible across OS-prompt inactive transitions. Replaces the "user has to tap Submit twice and the card looked idle between OS prompts" UX of 0.100.0/0.100.1.
- **Success-page dead-end fix** (FUAM-3116). The previous version of `showSuccess()` set a once-only completion flag *before* pushing the success page; the flag then blocked the success-page primary button from firing the navigation callback. Onboarding got stuck on the last opt-in success screen with a non-functional primary button. The new `fireCompletionOnce()` chokepoint flips the flag only when the callback actually fires.
- **New required study strings.** Five new keys for the watchdog popup + processing overlay: `ONBOARDING_OPT_IN_WATCHDOG_TITLE`, `ONBOARDING_OPT_IN_WATCHDOG_MESSAGE`, `ONBOARDING_OPT_IN_WATCHDOG_RETRY`, `ONBOARDING_OPT_IN_WATCHDOG_SKIP`, `ONBOARDING_OPT_IN_PROCESSING`. Each ships with an English `defaultValue` so the alert renders correctly even on hosts whose study config has not been updated yet.
- **Telemetry surface** for the watchdog flows through the FUAM-3075 Telemetry layer: `error:permission.watchdog.tripped` fires on each popup-show with `attempt = N`; `action:permission.watchdog.{retry,skip}` on user choice. `AnalyticsServiceSink` bridges the high-value `tripped` and `skip` events into Firebase via `AnalyticsEvent.permissionWatchdog{Timeout,Skipped}`. Retry stays diagnostic-only.
- **Cache** gains `var skippedOptInPermissions: Set<String>` + `clearSkippedOptInPermissions()` on `CacheService` / `CacheManager`, used by the watchdog Skip path so re-entering the opt-in flow (e.g. after backgrounding) does not re-prompt skipped branches; cleared automatically on section completion.
- Adds `PermissionWatchdogTickSpec` (4 specs), `WatchdogTelemetrySpec` (4 specs covering builders + AnalyticsServiceSink bridge + Redactor sanity), and `CacheManagerSkippedPermissionsSpec` (3 specs).

## Release 0.100.1

- **P0 onboarding hang fix.** `ExcludeInvalid<Element>` no longer infinite-loops on the first invalid array element (FUAM-3109). Regression introduced in 0.99.0 (FUAM-3037): the refactored loop used `container.decode(Element.self)` directly, but per Apple's `UnkeyedDecodingContainer` contract a throwing `decode(_:)` does **not** advance `currentIndex`. A single invalid entry pinned the main thread in a tight log-and-retry loop. Symptoms in production: opt-in onboarding spinner forever (no iOS prompt, no nav), Xcode console flooded with thousands of identical `[ExcludeInvalid<…>] Item excluded — decode error: …` lines per second. Confirmed broken on OurTransitions and BetaTrack 0.100.0 with backend payloads containing values outside the `SystemPermission` enum (e.g. `"microphone"`). The fix re-introduces a `FailableDecodable<Element>` decode on the catch path to force the parent container forward; the descriptive log message from FUAM-3037 is preserved (now fired exactly once per failing element). Adds `ExcludeInvalidRegressionSpec` (4 specs) running under hard 2s `waitUntil` caps so any future regression of this loop fails the test in 2s instead of hanging CI.
- **Recommended action for all hosts on 0.99.x or 0.100.0:** `pod update ForYouAndMe` to 0.100.1.

## Release 0.100.0

- **Decoupled SensorKit from the `HEALTHKIT` Swift compilation flag** (FUAM-2998). SensorKit setup, permission UI, and call sites now compile under a dedicated `SENSORKIT` condition. Host apps that want SensorKit must add `SENSORKIT` to `SWIFT_ACTIVE_COMPILATION_CONDITIONS` in their Podfile `post_install` (alongside `HEALTHKIT` if they want both); host apps that want HealthKit-only no longer ship SensorKit code paths.
- **Decoupled TerraiOS from the `HEALTHKIT` Swift compilation flag** (FUAM-3008). TerraiOS imports and Terra-only code paths (`TerraManager`, `TerraService`, `Repository.getTerraToken()`, `IntegrationSectionCoordinator`'s Terra branch, `FeedViewController.checkForHealthPermission`) now compile under a dedicated `TERRA` condition. Unlike `HEALTHKIT` and `SENSORKIT`, the `TERRA` flag is **auto-defined** by the `ForYouAndMe/Terra` subspec via `pod_target_xcconfig` — host apps simply add `pod 'ForYouAndMe/Terra'` to enable Terra; do **not** list `TERRA` manually in `post_install`. Host apps that don't pull the Terra subspec no longer hit `No such module 'TerraiOS'` when enabling `HEALTHKIT`.
- **Breaking (host Podfile):** Host apps relying on `HEALTHKIT` to implicitly enable SensorKit must now opt in explicitly via `SENSORKIT`. Host apps that flipped a local `include_terra: true` workaround to make HealthKit builds compile can revert it. README "Compilation flags summary" documents the three flags and the subspec ↔ flag mapping.
- Adds Quick/Nimble specs covering the flag wiring (compile-time symbol assertions for `HealthManager` and `SensorKitManager`, plus an absence sentinel for `TERRA`) and `Integration.terra` logic (locale query item, URL/scheme behaviour).

## Release 0.99.2

- Bumped declared Swift version from 5.2 to 5.9 in the podspec (FUAM-3056). No source changes; aligns the pod with the Swift 5.9 features already in use across the codebase and unblocks dependencies that require 5.9 (notably JamLog).
- Integrated [JamLog](https://github.com/jamdotdev/jam-ios-log) (`JamLog ~> 1.1`) for zero-configuration log capture into Jam recordings (FUAM-3053). Logs are forwarded automatically while a Jam recording is active on the device and dropped silently otherwise — no per-host-app changes required, just `pod update ForYouAndMe`.
- Added a JamLog smoke-test emit-point at `FYAMManager.startup` so any host app can confirm its Jam recording is wired up correctly without writing extra code (FUAM-3074).
- Added a unified Telemetry layer that funnels network, navigation, and error events through structured sinks (FUAM-3075). Highlights: replaces Moya's `NetworkLoggerPlugin` with a `TelemetryPlugin` that captures requests/responses with redaction; navigation hooks in `BaseViewController` emit screen-level events; `AppNavigator.handleError` is now the single chokepoint for error telemetry. Network-payload caps were tuned (FUAM-3081 — higher overall body cap, separate per-method response cap) and bodies are parsed in full before redacted truncation to avoid mid-token cuts. Known limitation documented separately for the iOS marker API gap (FUAM-3082).

## Release 0.99.1

- Fixed missing "Take it now" popup after Quick Activity submit. The decoder now reads the linked-task ids from `data.attributes.triggers_task_ids` (the actual JSON:API envelope shape returned by the backend) instead of the legacy top-level `task_ids` key shipped in 0.99.0 (FUAM-3069). The 0.99.0 wiring otherwise stands: when the array is non-empty, the app shows the linked-task prompt; when empty/absent, the existing `reloadItems()` flow runs unchanged.

## Release 0.99.0

- Added "Hot Flash" diary entry: new FAB action ("hot_flash" in `FAB_ELEMENTS`), 2-step creation flow (Last Hour / Earlier → date picker), success page with optional emoji feedback, diary feed cell rendering, and detail view (FUAM-2752). Requires 17 new study string keys (`FAB_HOT_FLASH`, `DIARY_NOTE_TAG_HOT_FLASH`, `DIARY_NOTE_HOT_FLASH_CELL`, `HOT_FLASH_STEP_ONE_*`, `HOT_FLASH_STEP_TWO_*`, `HOT_FLASH_NEXT_BUTTON`, `HOT_FLASH_CONFIRM_BUTTON`, `DIARY_NOTE_HOT_FLASH_STEP_EMOJI_*`, `DIARY_NOTE_HOT_FLASH_DETAIL_CLOSE_BUTTON`) and a new diary type `hot_flash_diary` accepted by the backend.
- Added "Linked Task Prompt" after Quick Activity submit: when the response of `PATCH /v1/tasks/{taskId}/result` includes a non-empty `task_ids` array, the app shows a prompt offering to start the linked task immediately (typically a follow-up Survey). On confirm, fetches the task via `getTask(taskId:)` and dispatches through the standard feed flow (FUAM-3037). Requires 4 new study string keys (`QUICK_ACTIVITY_LINKED_TASK_PROMPT_TITLE/BODY/CONFIRM_BUTTON/CANCEL_BUTTON`).
- **Breaking (internal-only):** `Repository.sendQuickActivityResult(...)` now returns `Single<QuickActivityResultResponse>` instead of `Single<()>`. The new response struct exposes `taskIds: [String]`. Host apps are not impacted in practice — the only call site is internal to the pod (`FeedListManager`); host apps that did not call `Repository.sendQuickActivityResult` directly require no code changes, only `pod update ForYouAndMe`.

## Release 0.98.20

- Fixed crash when tapping Next on a quick activity card without picking an option. The Next button is now disabled until an option is selected, matching the intended behaviour (FUAM-2990).

## Release 0.98.19

- Replaced the deprecated vendored Validator library with a lightweight native `EmailValidator` built on `NSPredicate`; removed ~708 LOC of unused rule/pattern/UIKit-extension code (FUAM-2604).
- Extended the read-only "I've eaten" diary detail view to render the optional `calories` and `carbs_grams` fields when present in the payload, and reordered the rows to match the input-flow question order (meal type → date/time → quantity → calories → protein/fiber/fat → carbohydrates) (FUAM-2985). Requires two new study string keys: `DIARY_NOTE_EATEN_DETAIL_CALORIES_LABEL`, `DIARY_NOTE_EATEN_DETAIL_CARBOHYDRATES_LABEL`.

## Release 0.98.18

- Added input validation to numeric fields in My Doses (dose amount) and I've Eaten (calories, carbohydrates): max 9999 / 4 digits integer part, 2 decimal places for dose, no leading zeros, numeric only (FUAM-2965).

## Release 0.98.17

- Added Cronometer integration to "Your Apps & Devices" screen with connect/disconnect support (FUAM-2639).

## Release 0.98.16

- Fixed back button non-functional when dose type step is skipped via configuration; now shows close (X) button that dismisses the flow.

## Release 0.98.15

- Added configurable default dose type (`defaultDoseType` on `FYAMManager.startup()`). When set, the dose type selection step is skipped and the configured value is used in the API payload.
- Added Abbott FreeStyle Libre 3 integration support (download-only, no OAuth).
- Fixed crash when tapping download link for integrations not registered in the backend.

## Release 0.98.14

- Fixed inconsistent font in Compass Log diary entry cells.

## Release 0.98.13

- Styled hour picker button as a tappable input field in Preferences.

## Release 0.98.12

- Fixed hour picker overflow in Preferences action sheet.
- Fixed containerView access level for transition animator.

## Release 0.98.11

- Fixed SensorKit weak-linking and runtime guards to prevent iPad crash.
- Fixed per-sensor SensorKit authorization and verifyPlist crash.
- Restored CZI bundle ID for SensorKit entitlement.
- Fixed User.points decoding and SurveyTarget flexible ID parsing.

## Release 0.98.10

- Pod dependency update.

## Release 0.98.9

- Fixed picker text color invisible in dark mode.

## Release 0.98.8

- Added calories and carbohydrates steps to food entry flows.
- Replaced time picker with hour-only picker in Preferences.
- Prevented saving empty text in "I have noticed" entries.
- Fixed picker layout overflow in Preferences.

## Release 0.98.5

- Added calories and carbohydrates steps to food entry flows.
- Replaced time picker with hour-only picker in Preferences.
- Prevented saving empty text in "I have noticed" entries.

## Release 0.98.4

- Fixed validation issue.

## Release 0.98.3

- Removed SensorKit permission requirement.

## Release 0.98.2

- Added SensorKit data collection (accelerometer, phone usage, messages, keyboard, visit mappers).
- Dark mode improvements.

## Release 0.98.1

- Added delete account functionality.

## Release 0.98.0

- Version bump.

## Release 0.97.9

- Version bump.

## Release 0.97.8

- Version bump.

## Release 0.97.7

- Version bump.

## Release 0.97.6

- Added dark mode support.

## Release 0.97.5

- Fixed bugs on survey clickable image.

## Release 0.97.4

- Added footer button for expanding feed.
- Added display button for new activity.
- Diary note improvements.

## Release 0.97.3

- Fixed video crash.

## Release 0.97.2

- Refactored diary note text and audio views.
- Refactored diary note access from charts.
- Various bug fixes.

## Release 0.97.1

- "Other" option and emoji improvements.

## Release 0.97.0

- Added "Other" option in screening questions.
- Fixed preferences null value on switch off.

## Release 0.96.9

- Added default response on surveys.
- Added skip button on survey block welcome page.
- Emoji with feedback list.

## Release 0.96.8

- Emoji handler improvements.
- Handle reflections and "I have noticed" entries.
- Emoji tag on diary note edit.

## Release 0.96.7

- Skip logic improvements for surveys.
- Emoji popup and empty emoji handling.
- Terra locale and handling improvements.
- Share chart feature.
- Dynamic font support.
- Diary note text scrollable textview.
- Fixed survey pick-one-with-image index bug.
- Fixed MyDoses bug.

## Release 0.96.6

- Disabled Terra integration.
- FAB button improvements.

## Release 0.96.5

- Pod subspec restructuring.

## Release 0.96.4

- Removed Terra dependency.

## Release 0.96.3

- Made Terra integration optional.

## Release 0.96.2

- Added Preferences section.
- Fixed onboarding bug.
- Made Terra optional.
- Added Empatica integration.

## Release 0.96.1

- Prevented swipe-back navigation in certain flows.
- Terra token handling.

## Release 0.96.0

- Added Terra icon.

## Release 0.95.9

- Terra integration.
- Diary note strings.

## Release 0.95.8

- Terra SDK integration.
- "We have noticed" form and show first response.

## Release 0.95.7

- "We have noticed" improvements.
- Doses diary note.
- Eaten detail view.
- Diary notes cell improvements.

## Release 0.95.6

- Fixed messages in food entry.

## Release 0.95.5

- Push notification improvements.
- Font adjustments.

## Release 0.95.4

- Added question feature.

## Release 0.95.3

- Added FEV1 spirometry measurement.

## Release 0.95.2

- Added "We have noticed" and "We have eaten" flows.
- Added radio button and clickable image indicators.
- Spirometer table and warning message improvements.
- Skip button added.

## Release 0.95.1

- Added markdown support in opt-in section.

## Release 0.95.0

- Medical alert feature.
- Spirometer table results.
- Dynamic FAB button elements with centralized management.
- Dexcom integration.
- Walkthrough improvements.
- Reflection and MyDoses messaging.
- Reset button.

## Release 0.94.9

- Added "I have eaten" strings.
- MyDoses feature.

## Release 0.94.8

- Added configurable strings from server.
- Info messages improvements.

## Release 0.94.7

- "I have eaten" feature.
- Fixed info messages bug.
- Added max tap limit on survey clickable image.
- Handle missing tasks.
- Reset click function.

## Release 0.94.6

- Fixed empty diary note handling.
- Handle back navigation in video daily reflection.
- Hidden back button in consent flow.

## Release 0.94.5

- Handle diary notes from full-screen chart.
- Fixed visualization on incomplete activity.

## Release 0.94.4

- Landscape chart view.
- Added clickable image survey question type.
- Fixed visualization issues.

## Release 0.94.3

- Made welcome page optional (FUAM-1473).
- Reflection tags.

## Release 0.94.2

- Version bump.

## Release 0.94.1

- Added reflection activity.
- Send diary note ID to reflection task.
- Diary note tag support.

## Release 0.94.0

- Consent flow improvements.
- Progress view on surveys.
- Spirometer disconnect handling.
- User flag setting.

## Release 0.93.91

- Podspec improvements.

## Release 0.93.9

- Version bump.

## Release 0.93.8

- Version bump.

## Release 0.93.7

- Added Mir spirometry framework.

## Release 0.93.6

- Version bump.

## Release 0.93.5

- Added Mir spirometry framework packaging.

## Release 0.93.4

- Added Mir Spirometer device integration (Bluetooth scanning, connection, test execution).
- HealthKit data chunk upload.
- Consent full text background color fix.
- NSObject-to-JSON conversion utilities.

## Release 0.93.3

- Added HealthKit data subsource support.

## Release 0.93.2

- Added study-specific strings.

## Release 0.93.1

- Moved files to Classes directory for pod structure.

## Release 0.93.0

- Privacy fixes.
- Removed unused files.

## Release 0.92.8

- Skip logic improvements (FUAM-1148).
- Updated reachability handling.

## Release 0.92.7

- Version bump.

## Release 0.92.6

- Bold styling on walkthrough titles.

## Release 0.92.5

- Version bump.

## Release 0.92.4

- Skip logic by block.
- Pod update for privacy compliance.

## Release 0.92.3

- Updated camera view library.

## Release 0.92.2

- Walkthrough completion handling.
- Transcribe note view.
- "I have noticed" feature.
- Fixed skip button.

## Release 0.92.1

- Added video diary from chart.

## Release 0.92.0

- Added video diary notes (create, send, edit).
- Walkthrough feature.
- Dynamic info messages.
- FAB button visualization improvements.
- Save button shown only in edit mode.

## Release 0.91.1

- Fixed bug on edit audio note.

## Release 0.91.0

- Added audio note transcription with polling and status handling.
- Edit text on audio notes.
- Transcription loading, error, and pending status views.

## Release 0.90.9

- Audio note transcription features (see 0.91.0).

## Release 0.90.8

- Refactored save audio/text notes from charts.
- Fixed pagination.

## Release 0.90.7

- Diary notes divided in sections.

## Release 0.90.6

- Updated welcome view controller.

## Release 0.90.5

- Added "Coming Soon" button to feed.
- Added CZI logo.
- "I have noticed" messages.
- Fixed pagination and chart point label visibility.
- Diary images updated.
- Removed bounces in webview and handled full screen for page view.

## Release 0.90.4

- Version bump.

## Release 0.90.3

- Version bump.

## Release 0.90.2

- Added slider thumb image.
- Pause button for stop recording.
- Webview reload support.
- Removed Charts pod dependency.
- Hide title on text note.
- Disabled save button during recording.

## Release 0.90.1

- Spec update.

## Release 0.90.0

- Added Diary tab with text, audio, and note management (CRUD).
- Floating action button (FAB) for diary entry creation.
- Audio recording and playback with format handling (10 min max).
- Delete note functionality.
- Full-screen modal presentation for note creation.
- Bottom bar hidden on push navigation.

## Release 0.89.0

- Temporary fix for missing phone country code on iOS 16.4.1.

## Release 0.88.0

- Quick activity label logic changed.

## Release 0.87.0

- Quick activities counter label empty case handled.

## Release 0.86.0

- Simplified expression that was breaking CocoaPods lib lint validation.

## Release 0.85.0

- Re-updated pod dependencies and removed pod folder from gitignore.

## Release 0.84.0

- Added phase-based feed header (title/subtitle based on user phase).
- User info parameter improvements (confirmation popup, description field, irreversible change handling).
- Phase FAQ override support.
- Camera filters (GPUImage integration).
- Fixed permission denied alert regression.

## Release 0.83.0

- Upgraded Charts pod to version 4.1.0.
- Updated source repository in podspec.

## Release 0.82.0

- Sent url_images_encoding flag for feed and task API calls.

## Release 0.81.0

- Replaced UIImage with URL for images in feed/task entities; fetched images asynchronously using AlamofireImage.

## Release 0.80.0

- Version bump.

## Release 0.79.0

- Set feed pagination page size to 10.
- Added ProjectInfo_sample file and documentation updates.

## Release 0.78.0

- Shown consent section group for new notifiable type "consent".
- Updated expected notifiable tile link_url for consent flow.

## Release 0.77.0

- correct message in feed reward

- Updated expected notifiable tile link_url for consent flow.

- shown consent section group for new notifiable type "consent".

## Release 0.76.0

- Your Data: excluded Apple Watch data if HealthKit Opt-in permission has not been granted, otherwise excluded data from study-specific alternative integrations.

## Release 0.75.0

- HealthKit: uploaded data only if health opt-in has been granted.

- Opt-In: fixed health permission always asked, even it has been opt-out.

## Release 0.74.0

- Fixed primary style of UINavigationBar.

## Release 0.73.0

- Fixed UITabBar and UINavigationBar background color on iOS 15.

## Release 0.72.0

- Fixed HealthKit encoding crash. Minor file reorganization.

## Release 0.71.0

- Your Data: fixed wrong order in filter items.

## Release 0.70.0

- Fix timezone

## Release 0.69.0

- Temporary converted Bodyport data from kg to lbs.

- shown permission items in permissions page based on agreed permissions.

## Release 0.68.0

- add minimum to index survey

## Release 0.67.0

- Remove Informed Consent from About You Page

- Modify Range Slider

- Add StepSlider pod

## Release 0.66.0

- allow to optionally exclude location services as project settings.

## Release 0.65.0

- HealthKit - Added flag for debug log.

- fixed global config mock data.

- HealthKit upload data - General refactor. Added expiry date for pending uploads.

- HealthKit data upload - Fixed test purge cache method.

- HealthKit data upload - Handled upload sequence start during an active upload sequence.

- HealthKit data upload - Added clear cache button in About You page. Fixed unit type for flightsClimbed quantity type. Added celluar to available reachability states for upload.

- HealthKit data upload - updated endpoint url and request body structure.

- HealthKit data upload - Sent unit for HKQuantity type data

- fixed issues for HEALTHKIT compilation condition not defined.

- HealthKit data upload - Fixed wrong upload flow reset when connection become active. Fixed wrong caching for first start date. Removed wrong check on permission for data share.

- HealthKit: added workout samples.

- converted HKSample to dictionary.

- Created manager to handle upload of HealthKit samples.

- uploaded health data of characteristics type on entering foreground and after health permissions are decided.

- Added health permission item in Permission page.

- Added support for HealthKit permissions in the opt-in section. Notified possible unhandled errors to Firebase.

- Added HealthKit capability. Restored HealthManager class with conditional implementation. Defined HealthReadType enum.

- fixed overlapping text in Pick many.

- Fixed missing keyboard dismiss when other option is deselected.

- fixed truncated title for long titles in header of About You detail pages.

## Release 0.64.0

- User Data Filters - added filter item views. Added clear and select all buttons.

- Replaced deprecated class keyword with AnyObject keyword.

- User Data filter - added empty by filter view and related show logic. Added filtering logic and persistance.

- User Data page - Added filter button and related visibility logic. Created UserDataFilterViewController (WIP) and related navigation.

## Release 0.63.0

- Shown full error details to the user on verify phone number.

- Server error tracking through Firebase Crashlytics added. Tracked verify phone number errors.

## Release 0.62.0

- App version label added

## Release 0.61.0

- Custom Daily Survey timing page title width fixed

- Margin for Generic Button in Daily Survey Schedule fixed

- Pods for M1 build fixed

- Anchor button Survey schedule fixed

##  Release 0.60.0

-Bugfix: Fixed texts in Permission page.

##  Release 0.59.0

-Bugfix: TimeZone missing on reward tiles

##  Release 0.58.0

-Bugfix: TimeZone missing on reward tiles

##  Release 0.57.0

-Avoid stand-by phone when video diary is recording

##  Release 0.56.0

-Add network logic for daily survey schedule

-Bugfix: missing number of peg step

-Daily Survey Timing function added

-Add creation and result handle for hole peg task

-Hole Peg task added

##  Release 0.55.0

-Deauthorize label color changed

## Release 0.54.0

-Bugfix: skip logic after is_other option issue

## Release 0.53.0

-Pick one and Pick Many Other option add

## Release 0.52.0

-Pin code suffix added on PIN login mode

## Release 0.51.0

-Bugfix:"{{rewarderd_at}}" wrong label parsing

## Release 0.50.0

-Bugfix: "None Option" issue on survey

-Pod updated to current version

-Pin code login added

-None option on survey added

## Release 0.49.0

-Keywords in feed reward title replaced during parsing.

-Pod dependency from Japx/RxCodableMoya with BLZJapx/RxCodableMoya (this fork allow parsing of meta) replaced.

-Pods Replaced.

## Release 0.48.0

-About You section: conditioned visibility of the review consent section based on the existance of the same section in the onboarding.

-Opt-in onboarding section as a standalone section group added.

-User Consent API: encoding logic for optional parameters updated (not sent instead of null if missing).

-Onboarding completed notification sending to server.

## Release 0.47.0

-DeviceManager: added a timer after which phone events are sent anyway the location update.

-File size limit added to Video Diary exported video files.

-AddProgress() logic

-Relative location tracked on phone events.

## Release 0.46.0

-Bugfix: Quick Activities current page number issue.

## Release 0.45.0

-FIxed coding-style issues.

-BatchEventUpload - fixed racing conditions on uploadBuffers calls.

-Updated default walk time and rest time for fitness task.

-Phone Events - Added location permission data. Separated wifi not connected from unknown state. Improved logic on location permissions change.

## Release 0.44.0

-Request for phone events

-Phone events sending.

-Survey Question Pick Many - added support for multi-line text in answer labels.

## Release 0.43.0

-Updated FYAMResearchKit to version 3.0.0. Removed link to HealthKit framework and removed related privacy usage descriptions from info.plist.

-Made welcome page optional for SurveyTask entities (survey block). Fixed code styling issues.

-Fixed progress view show/hide logic for Opt-In permissions choices.

## Release 0.42.0

-Forced dependency from PhoneNumberKit pod version 3.3.1 due to issue in version 3.3.3..

## Release 0.41.0

-HealthKit import removed.

## Release 0.40.0

-HealthKit permission removed.

## Release 0.39.0

-Added push notification permission request on welcome screen too.

## Release 0.38.0

-Deauthorize page added

-Deauthorize Instagram page added

## Release 0.37.0

-Relative Location Permission added

-Bugfix: Max/Min display aren't showing on range question type

-Bugfix: App should always prompt to allow push notifications

-Gender and name from Your Pregnancy Page removed

## Release 0.36.0

-Logic for quickActivity page indicator changed

## Release 0.35.0

-Quick activities - disabled horizontal scroll.

-Changed submit button text for all quick activities except for the last one

## Release 0.34.0

-Handled missing success and failure pages in onboarding sections.

## Release 0.33.0

-Fixed test target build settings

## Release 0.32.0

-Updated pods. Handled custom texts for ResearchKit tasks. Updated Firebase Messaging delegate method.

-Removed unnecessary Firebase Messaging Auto Init delay.

-Push Notifications - added push notifications as SystemPermission, so that the corresponding permission could be asked in the Opt-In section.

-Survey - ignored matching target with question id pointing to a previous question.

-LoadingTableViewCell - Added custom color to activity indicator.

-completed feed and tasks pagination. Added items merging and fixed page index calculation.

-Adding pagination in feeds and tasks (WIP, missing section merge and test).

-Updated query parameters for feeds and tasks API requests.

-Added pagination info in tasks and feeds API requests.

-Fixed Test target compilation error. Enabled testability for ForYouAndMe pod on release builds.

## Release 0.31.0

-Update azure-pipelines.yml for Azure Pipelines

## Release 0.30.0

-User Data Name page - added body.

-Feed cells: fixed background color animation on cell reload. Restored start/end color usage, if provided.

## Release 0.29.0

-Fixed uri schema to garmin app.

-Fixed rotation issues by changing rotation handling architecture.

-Added Analytics debug log.

-Dynamically managed onboarding sections.

-Grouped onboarding sections in section groups. Updated OnboardingSectionProvider accordingly and added tests.

-Parsed list of onboarding sections from GlobalConfig strings. Embedded IntroViewController in dedicated coordinator.

-Survey text input: added keyboard toolbar with done button to dismiss the keyboard.

-Survey questions - removed header image space if image is not provided.

-Removed replaced close button image usages with its tamplate version.

-Your Data - fixed quick activities Y mapping. Changed line draw mode.

## Release 0.28.0

-Fix markdown visualization

## Release 0.27.0

-Integration section - fixed wrong page layout.

-Removed study video label from intro video page

-Your Data - Restored chart line dots appearance.

-Your Data - added mock data. Smoothed lines for monthly and yearly charts. Added dots to line for the weekly chart.

## Release 0.26.0

-Your Data - handled different x label array sizes.

-Sent timezone identifier to server instead of abbreviation timezone

-Fixed wrong ouath base url

-Your Data - removed dots from chart lines

## Release 0.25.0

-Moved secrets to plist file outside version control.

## Release 0.24.0

-Suvery Questions: Handled possible invalid targets structure and possible invalid target items. Also fixed other parsing liabilities

-Improved SVProgressHUD show and dismiss logic.

-Added ActivitySectionViewController class to persist activity coordinators and updated section coordinators life cycle logic. Changed Firebase log level to minimum.

-Survey questions - Applied scrolling on the whole page.

## Release 0.23.0

-Fix rotation bug

-Fix rotation bug

## Release 0.22.0.

-Migration to https://github.com/4youandme/4YouandmeiOS.

-Updated available integrations source.


-Updated Remind Me Later logic.

-Push Token - Update architecture and cache logic according to Firebase doc.

-Removed unused strings and images.

-Added welcome and success pages to SurveyGroupSectionCoordinator.

-Added pages to Activity and SurveyGroup entities. Abstracted paged navigation for activities in PagedActivitySectionCoordinator protocol and used it for VideoDiary, ResearchKit tasks and Camcog. Handled multiple actions in deeplink payload.

-Add Firebase Token to user

-Fix label position in scale range

-Added splash screen in example project.

-Added internal deeplink to study info sections.

-Refactored Rewards class in Reward. Fixed missing parsing of link_url in Alert and Reward entities. Added default button texts for notifiable feeds.

-Allow to open integration apps through deeplinks. Refactored deeplink-related classes. Refactored IntegrationLoginViewController in more generic ReactiveAuthWebViewController.

-Fix missing time zone update after login. Ignored time zone update error to avoid blocking more important operations.

## Release 0.21.0

-Error Handling fix

## Release 0.20.0

-Overlay View Removed

-Internal deeplink - added internal deeplink to main tabs and to about you page.

-Deeplink - fixed and completed deeplink handling.

-Handle Deeplink at launch

-Handle DeepLink from FeedViewController

-Survey - updated validation logic.

-Survey - Updated entity parsing. Updated skip login and entities for pick-one and pick-many question types. Added survey validation. General refactor.

-Survey - updated result sending structure and API call.

-Study Info: handled missing study info pages.

-Added user timezone update on user refresh. Added user refresh on pull to refresh in FeedViewController.

-Added success page to Camcog tasks. Added missing mock data.

-Camcog - Disabled backward navigation in camcog task.

-Deeplink - prepared main deeplink architecture. Moved push notification code inside the framework.

-Added remind me later to survey. Abstracted remind me later behavior for all activities.

-Survey - Updated parsing of the main structure. Updated API call specs.

-Update Repo for Pod

-Update azure-pipelines.yml for Azure Pipelines

## Release 0.19.0

-Added podspec workaround for Xcode build architecture management.


## Release 0.18.0

-Handle Alert, Rewards and Educational logic

-Move logic for Rewards, Alert and Educational Feed in Notifiable property wrapper

-Add Deeplink Service

-Fix item dimension

-Add end color to gradient view

-Add card color to feed tile

-Errors bugfixes

-Handle Info tile interaction

-Fix Rotation on whole application

-Added custom success page to ResearchKit tasts.

-Camcog - Added remind me later.

-Fixed UserInfoParameter date coding strategy.

-Video Diary - Added remind me later.

-Tasks - Added Remind Me Later button and API call

-Tasks - Added welcome page to tasks. Devices - Added UI refresh on viewWillAppear. Fixed layout issue in DeviceItemView.

-Camcog configuration complete

-Study Info images and views

-Add StudyInfo api integration

-Fixed blocking navigation in review consent in case of network error. Applied network first logic in user refresh in Feed.

-Replaced overFullScreen occurrencies with fullScreen (to trigger viewWillAppear correctly). Fixed Feed header time computation. Corrected code style.

-Disabled strings and color checks on Release builds.

-Fixed line spacing in html content.

-Reverted string key for User Info title.

-Integration - Added list of available integrations per study and used to show it in Devices page.

-Integrations: refactored Wearable occurrencies into Integration. Added all available integrations.

-Updated user sending protocol. Updated Feed header with user info.

-Feed: removed notification button

-User Info - added temporary hardcoded user info parameters for bump project. Refactored non-generic code.

-Stubs removed from network

-Video rotation complete

-Handle rotation

-Removed unused DTCoreText pod dependency. Fixed code style warnings.

-Data visualization improved

-Set axis dependencies

-Fix xlabels on axis

-Fix Label on xAxis

-Set axis dependencies

-Removed user location request from currently expected ResearchKit tasks

-Fix xlabels on axis



## Release 0.17.0

-Fix Label on xAxis



## Release 0.17.0

-range of month visualization changed

-Fix Oauth Wearables

-Name of TextView changed

-Html string added

-Html string added

-DTCoreText dependency added

-Your Data - Progress setting charts data.

-Range of month visualization changed

-Name of TextView changed

-Html string added

-Your Data - Progress setting charts data.

-Range of month visualization changed

-Oauth Wearables fixed

-Name of TextView changed

-Html string added

-DTCoreText dependency added

-Your Data - Progress setting charts data.

-Html string added

-Range of month visualization changed

-Day from study Period removed

-Name of TextView changed

-Html label added to other pages

-Html string added

-DTCoreText dependency added

-Your Data - Progress setting charts data.

-Syntax fixed

-Oauth handled


-Icon for wearables added

-Range of month visualization changed

-Name of TextView changed

-Html label to other pages added

-Html string added

-Your Data - Progress setting charts data.

-Name of TextView changed

-Html label added to other pages

-Test stuff removed

-Html string added

-Range of month visualization changed

-Name of TextView changed

-Html label to other pages added

-Html string added

-Your Data - Progress setting charts data.

-Range of month visualization changed

-Day removed from study Period

-Your Data - Progress setting charts data.

-Range of month visualization changed

-Day removed from study Period

-Name of TextView changed

-Html label added to other pages


## Release iOS 0.16.0

-Test stuff removed

-Html string added

-DTCoreText dependency added

-Name of TextView changed

-Html label to other pages added



## Release iOS 0.16.0

-Test stuff removed

-Html string added

-DTCoreText dependency added

-Your Data - Progress setting charts data.

-Handled errors on user data aggration fetch calls.

-Created dedicated GenericErrorView class out of the LoadingViewController error view. Applied GenericErrorView as generic fetch error view of all tabs. Updated UserData fetch logic.

-Your Data: shown UserData in page header. Updated network fetch logic.

-Created UserData and UserDataAggregation entities and Implemented related API calls.

-User Data: updated period segment control layout.

-User status managament - Updated User decoding and get user API.

-Push notification added to the project

-User status management - Implemented get user API call. Handled startup and login flow cases based on the onboarding completion state.

-Survey: updated pick one radio button tint color.

-Pods updated

-Updated existing Firebase pods from 6.25.0 to 6.33.0. Added Firebase Messaging pod.

-Survey - fixed enable state of the confirm buttons.

-ResearchKit tasks: replaced hardcoded step identifiers with newly available public constants from ResearchKit pod.

-ResearchKit customization: updated FYAMResearchKit to version 2.2.0. Customized task colors with ColorPalette values. Rounded next buttons and added shadow.

-Selection of answers in Pick Many questions improved

-Delegate for update answers added

-Scale Slider added

-Range question added

-Temporary Slider added

-Survey - Fixed double push after text-input and date-input question types.

-Survey - Updated value types for scale and range question types

-Survey Question Date picker

-UI Survey Text Input fixed

-Text input with textview instead of textfield

-Survey Question Text Input added

-Survey Question Pick Many layout added

-PickOne question added

-Picker Customization added

-Minimum and maximum display label handled

-Numerical Picker View for Survey added

-Survey - Added skip logic.

-Survey - Added step count in survey navigation bar.

-Survey - Added main navigation architecture.

-Sintax warning fixed

-VideoDiary actions added

-Notification and location changed permission added

-Your Data selection period tracked

-Switch tab tracked

-Connect, Allow and Allowed strings from configurator added

-Warning fixed

-Quick activity tracking added

-Event when user cancel onboarding added

-Analytics event name and parameters added

-CacheService and set Firebase UserID and DeviceID added

-Analytics event name and SetUserID added

-New events tracked

-Feed api added

-Analytics added

-Analytics added

-Survey - Added model and API calls to get a survey and to send answers.

-Updated Consent appearance when viewed in profile (removed title and subtitle; changed navigation bar style).

-Offset on Date Selector fixed

-Star Rating View added

-Period selection added

-Format String and positioning fixed

-Style to graph data added

-About You Item added

-Bug on reload fixed

-Fixed date picker on iOS 14.

-Firebase Analytics architecture setup.



## Release iOS 0.15.0

-Missing Permission added



## Release 0.14.0

-Feed page on open setted

-Location Permission added and Location Service removed

-String with Permission denied text updated

-Refresh status on user permission action added

-Strings for About You and Study Info main pages added

-Permission status for restricted and not determined added, Open Settings when permission is denied

-Permission Class added

-Permissions views added

-Intro video added

-Video Diary: handled recording error.

-Fixed issues in DatePickerHandler. Refactored DataPickerHandler and DatePickerHandler. Prepared API call to update user info parameters.

-User Info: added date picker. Removed cursor from data picker. Improved keyboard dismiss logic. Improved structure.

-User Info: added item picker. Dimissed keyboard when scrolling.

-User Info: added text fields UI and edit logic.

-Added UserInfoViewController. Created header and navigation bar with state handling. Wired navigation with mock data.

-Name of template image changed

-Permission icon crash fixed

-Permission icon changed

-Disabled Image and connect login added to DeviceItem

-Wearable Integration added

-Your Apps and devices Header added

-Review Consent Section added

-About You Page and logic added

-Icon added

-Info Detail View Controller added

-Name refactoring

-Show Info detail page from study info added

-Gesture added on list item view

-Generic Item List added

-Image asset added

-Prepared layout and navigation to show the device integration login page from profile.

-Prepared review consent for presentation from the profile page.

-Fixed not working flash light during video diary recording. Added flags to exclude global config validation.

-Feed: added scrolling header

-Feed: added static header view.

-Page: added new modal link properties. Created InfoDetailViewController and used to show modal link pages.

-Added Fitness Task

-Video Diary: updated and activated actual upload. Added discard button in record state.


## Release 0.13.0

-Your Data: added Charts pod. Added mocked charts.

-Your Data: added base UI structure.

-Attachment upload strategy updated

-Video Diary - Restored demo send result method.

-Video Diary: refactor

-Video Diary: timed pause button appearence during play states.

-Video Diary: added overlay in non-playback state.

-Video Diary: handled foreground - background transitions.

-Video Diary: handled errors and permissions.

-Video Diary: sent video to server

-Video diary: fixed behavior on recording till the time limit.

-Video Diary: increased record time precision. Fixed shown record duration in review state.

-Video diary: player slider thumb is always shown (previous auto-hide feature has been flagged out).

-Video diary: enabled interaction on player view (needed to show slider thumb).

-Video Diary: added confirm popup before dicarding video.

-Video Diary: added player.

-Video Diary: added video recording.

-Video Diary: completed UI.

-Video Diary: creating UI (WIP)

-Video Diary: created navigation architecture. Added intro and success pages.


## Release 0.12.0

-Quick activities: fixed default page number.

-Fixed swiftlint warnings and excluded type_body_length rule.

-Quick activities: sent result to server.

-Quick activities: fixed confirm button enabled state logic and UI. Handled option image of smaller size. Refined cell update upon selection.

-Added quick activity views and logic.

-Parsed survey (cell info only).

-Parsed quick activities

-Completed tasks parsing for activity type.

-Parsing tasks endpoint (WIP).

-Tasks: sent tremor task results

-Tasks: sent gait task results.

-Tasks: added optional form results from Walk test.

-Refactored alert presentation utility methods. Handled errors while sending tasks results.

-Tasks: sent Walk Task results.

-Task: sent Trail Making task results.

-Tasks: created architecture to generate tasks and to encode task results. Implemented API call to send task results. Implemented Reaction Time task results.

-Fixed tableviewheader header resize logic.



## Release 0.11.0

-Integration api refactoring



## Release 0.10.0

-Added missing Privacy items in info.plist file needed by ResearchKit tasks.




## Release 0.9.0

-Removed custom ResearchKit library as framework and added as a pod dependency (FYAMResearchKit).

-Started ResearchKit tasks through mock data in Tasks tab.

-Added ResearchKit fork as Framework. Added test versions of the required tasks.

-Added empty view in feed tab. Added headers and WIP placeholders in Your Data and Study Info sections.

-Created generic FeedListManager to handle both feed and tasks pages. Filled tab page with mock data.

-Created main tab bar and added empty view controllers for each tab.

-Updated phone number validation code status code.



## Release 0.8.0

-Wearables: fixed section url. Fixed page parsing key for specialLinkValue. Fixed parsing key for special_link_type "app" case. Updated mock data.

-Opt-in: updated parsing keys.

-Tracked informed consent answers.

-Added RxSwiftExt pod. Refactored Analytics architecture. Added retry login to InternalAnalyticsPlatform tracking attempts.

-Added analytics architecture. Added contextual api request architecture. Tracked screening answers. Fixed opt in send permission request.

-Fixed opt in permission send request

-Wearables login: fixed cookie expiration. Fixed callback handling.

-Added minimum required correct answers for screening and informed consent questions.

-Wearables: added login flow.

-Wearable pages: added default button texts.

-Completed Wearables section.

-Renamed InfoPage entity in Page entity. Handled missing key error when decoding using property wrappers. Added Wearables section (WIP).

-Refactored images: removed monochromatic duplicate images with different colors and colored template images programmatically.

-Opt-in: added section mock data. Fixed layout issues. Added property wrapper to exclude invalid items in array when decoding.

-Opt-In: handled system permissions.

-Opt-in: handled mandatory permissions.

-Opt-In: implemented API call to send user permission.

-Opt-in: added navigation through permissions and to success page.

-Created GenericTextCheckboxView for views with checkbox and text. Added grant and deny permission checkboxes in OptInPermissionViewController.

-Created OptInSection and releated entities. Implemented API call to get opt in section. Created opt in permission UI.

-Moved global config cache flag context from Debug build to any build.

-Disabled global config caching.



## Release 0.7.0

-Added mime type to signature base string in user consent update API request.

-Fixed wrong agree assignment in user content create/update API call.



## Release 0.6.0

-Review consent page subtitle attribute name added

-Removed unwanted option in base64 encoding for signature upload.

-Consent User Data: fixed backward navigation in signature page.

-Consent User Data: added back button in email page.

-Fixed wrong email verification token error code. Removed wrong assert.

-Consent User Data: refactored network layer.

-Applyed StyleCategory pattern to NavigationBarStyles. Adapted status bar based on different navigation bar styles.

-Removed unused Validator extensions.

-Consent User Data: updated network layer.

-Added UberSignature pod. Added user signature page to Consent User Data section. Fixed code styling warnings.

-Consent User Data: created email verification page.

-Created UserEmailViewController. Added style category to GenericTextFieldView. Implemented user consent related API calls. Added user content static strings.

-Added RxCocoa pod. Replaced occurrencies of BehaviorSubject with BehaviorRelay. Created coordinator architecture for Consent User Data section. Created page to add user first name and last name.

-Refactored GenericButton styles.

-Consent review: made subtitle optional (waiting for API update).

-Added disagree confermation popup in consent review. Fixed shadows.

-Consent Review: added page content.

-Refactored ButtonStyles in ButtonTextStyleCategory enum. Created DoubleButtonHorizontalView and added in AcceptanceViewController. Updated mock data.

-Consent Review: implement consent section API call. Added basic coordinator structure and empty AcceptanceViewController.

-Fixed wrong log out flow on status code 401 for responses that do not expect auth token.



## Release 0.5.0

-Increased abstraction in section navigation architercure.

-Updated nextButtonSecondary images.

-Informed consent quiz: Added quiz pages (QuestionViewController).

-Informed consent quiz: added custom bottom view to failure page.

-Handled no questions cases for both Screening questions and Informed Consent.

-Added page navigation through links. Increased code abstraction in coordinator architecture.

-Added Learn More button to InforPageViewController.

-Updated Firebase SDK to 6.25.0.

-Added basic structure for informed consent.

-Update azure-pipelines.yml for Azure Pipelines

-Update azure-pipelines.yml for Azure Pipelines

-Replaced hardcorded text in bottom button of the failure page of the screening questions with the one provided by the InfoPage entity.

-Handled user not logged in error on LoadingViewController.

-Revert signing settings to Automatic.

-temporary app icons added in order to upload app on TestFlight

-Screening questions: prevented backward navigation on success and failure pages.

-Retreived country codes from global config.

-Screening questions: hardcoded body text alignment in info pages. Updated mock data.

-Refactored some entities' name.

-Improved coordinator achitecture.

-Screening questions: handled error cases. Generalized SetupViewController in LoadingViewController to manage section loading.

-Screening questions: added custom layout for retry button in failure page.

-Created ScreeningCoordinator to manager screening navigation (to be improved). Added InfoPageViewController to show Page entities.

-Screening questions: displayed screening section questions.

-Added Japx pod. Created screening-related entities. Adapted network layer to parse responses in jsonapi standard. Implemented screening section endpoint call.

-Screening questions: completed screening questions list with hardcoded data. Added test app entry point enum.

-Fixed onboarding abort button font style

- Added abort button and logic for onboarding sections.

-Generalized Utility classes.

-Refactored style naming. Improved GenericButtonView styling. Added empty ScreeningQuestionsViewController (just confirm button and backward navigation)

-Created font style set and applied to existing views.

-Fixed NetworkApiGateway contruction in Release. Improved error handling in AppNavigator.

-Persisted bearer jwt.

-Phone Validation: retrived country codes from global config (currently hardcoded during parsing stage).

-Phone Validation: improved phone number formatting.

-Phone Validation: updated API requirements. Created architecture for endpoint-specific error handling.

-WebView: handled connectivity and generic errors.

-Phone Validation: added CountryPickerView pod. Added country picker.

-Phone Validation: added resend code button. Updated bottom items layout

-Phone Validation: added text field maximum character logic and set max number of digits and keyboard type for validation code.

-Phone Validation: added PhoneNumberKit pod. Added phone format in phone number textfield.

-Phone Validation: added abstraction to textfields.

-Phone Validation: separated phone text view in dedicated class. Added code validation page.

-Phone Validation: shown links in webview.

-Phone Validation: improved scrolling inset (still need work). Completed next button availability.

-Phone Validation: added legal note with checkbox and label interactions.

-Phone Validation: handled keyboard-related issues.

-Phone Validation: synced right icon appearance.

-Phone Validation: added phone number textfield.

-Phone verification: added top static elements and confirm button.

-Sign Up: added temporary API calls for phone number submit and verification.

-Updated initial loading screen graphic.

-IntroViewController: extended tappable area on bottom buttons.

-Added shadow to wide buttons in WelcomeViewController and SetupLaterViewController.

-Matched bottom views height in IntroViewController and SetupLaterViewController.

-Used primary color for progress hud.

-Resolved warnings. Reinstalled pods.

-Welcome page: added fade easeInOut animation to the Get Started button when page appears.

-Setup later page: fixed bottom background.

-Added setup later page.

-Removed failing tests.

-CI with Azure Pipelines setup

-Signing and certificates for AppStore added

-Second welcome page added.

-Created welcome page. Added GenericButtonView for future use and added style pattern for UIButton, GenericButtonView and UINavigationBar classes.

-Updated network layer settings

-Added gradient background to loading page. Fixed copyright in file comments. Added utility files.

-Added error view to initial loading screen.

-Added initial loading screen

-Added persistence to GlobalConfig

-Created GlobalConfig entity. Requested and parsed on startup. Initialized ColorPalette and StringsProvider.

-Added StringsProvider

-Added ColorPalette.

-Added ImagePalette and FontPalette.

-Added main archieture and utility classes. Implemented initial async setup logic.



## Release 0.4.0.

-Configured swiftlint. Updated podspec homepage to a reachable one. Cleared warnings. Updated PodFile to show only dev pod warnings.

-Moved pod to repo root. Updated tag.

-Cleanup podspecs. Updated tag.

-Created Pod. Added Third party libraries. Integrated Firebase on Example project. Setup pod to show image from xcassets. Shown test view controller.
