//
//  FeedEmptyStateSpec.swift
//  ForYouAndMe_Tests
//
//  FUAM-4568 (FUAM-4124): the empty-Feed element. Covers the local completion store (spec L8-L11,
//  user scoping, logout), the repository choke points that feed it (only successful completions
//  count, skips never do) and the optional-string handling (blank title/body show the key name,
//  blank refresh hides the row).
//

import Quick
import Nimble
import RxSwift
import Moya
@testable import ForYouAndMe

class FeedEmptyStateSpec: QuickSpec {
    override class func spec() {

        var defaults: UserDefaults!
        var suiteName: String!
        var now: Date!
        var userId: String?

        func makeStore() -> FeedCompletionStore {
            return FeedCompletionStore(defaults: defaults, userId: { userId }, now: { now })
        }

        beforeEach {
            suiteName = "FeedEmptyStateSpec.\(UUID().uuidString)"
            defaults = UserDefaults(suiteName: suiteName)
            now = Date(timeIntervalSince1970: 1_800_000_000)
            userId = "user-1"
        }

        afterEach {
            defaults.removePersistentDomain(forName: suiteName)
        }

        describe("FeedCompletionStore") {

            it("L8: a completion whose expiry is in the future gives state A") {
                let store = makeStore()
                store.record(taskId: "t1", expiresAt: now.addingTimeInterval(60))
                expect(store.hasActiveCompletion).to(beTrue())
                expect(FeedEmptyState(hasActiveCompletion: store.hasActiveCompletion)).to(equal(.allCaughtUp))
            }

            it("L9: only expired completions give state B and are pruned") {
                let store = makeStore()
                store.record(taskId: "t1", expiresAt: now.addingTimeInterval(60))
                store.record(taskId: "t2", expiresAt: now.addingTimeInterval(120))
                now = now.addingTimeInterval(120)
                expect(store.hasActiveCompletion).to(beFalse())
                expect(store.storedEntries).to(beEmpty())
            }

            it("prunes only the expired entries on read") {
                let store = makeStore()
                store.record(taskId: "t1", expiresAt: now.addingTimeInterval(60))
                store.record(taskId: "t2", expiresAt: now.addingTimeInterval(600))
                now = now.addingTimeInterval(60)
                expect(store.hasActiveCompletion).to(beTrue())
                expect(store.storedEntries.map { $0.taskId }).to(equal(["t2"]))
            }

            it("L10: an empty store (first launch) gives state B") {
                expect(makeStore().hasActiveCompletion).to(beFalse())
                expect(FeedEmptyState(hasActiveCompletion: false)).to(equal(.nothingYet))
            }

            it("persists across instances (app restart)") {
                makeStore().record(taskId: "t1", expiresAt: now.addingTimeInterval(60))
                expect(makeStore().hasActiveCompletion).to(beTrue())
            }

            it("ignores entries of another user, and a new user's record replaces them") {
                let store = makeStore()
                store.record(taskId: "t1", expiresAt: now.addingTimeInterval(60))
                userId = "user-2"
                expect(store.hasActiveCompletion).to(beFalse())
                store.record(taskId: "t9", expiresAt: now.addingTimeInterval(60))
                userId = "user-1"
                expect(store.hasActiveCompletion).to(beFalse())
            }

            it("reads false without a user, keeping the stored entries") {
                let store = makeStore()
                store.record(taskId: "t1", expiresAt: now.addingTimeInterval(60))
                userId = nil
                expect(store.hasActiveCompletion).to(beFalse())
                store.record(taskId: "t2", expiresAt: now.addingTimeInterval(60))
                userId = "user-1"
                expect(store.hasActiveCompletion).to(beTrue())
                expect(store.storedEntries.map { $0.taskId }).to(equal(["t1"]))
            }

            it("clear() forgets everything") {
                let store = makeStore()
                store.record(taskId: "t1", expiresAt: now.addingTimeInterval(60))
                store.clear()
                expect(store.hasActiveCompletion).to(beFalse())
            }

            it("records a completion only for a task whose expiry was seen in a fetch") {
                guard let feed = makeTaskFeed(id: "t1", to: now.addingTimeInterval(60)) else {
                    fail("Stub feed failed to decode")
                    return
                }
                let store = makeStore()
                store.recordCompletion(taskId: "foodEntry")
                expect(store.storedEntries).to(beEmpty())
                store.remember(feeds: [feed])
                store.recordCompletion(taskId: "t1")
                expect(store.storedEntries).to(equal([FeedCompletionStore.Entry(taskId: "t1", expiresAt: feed.toDate)]))
            }
        }

        describe("RepositoryImpl completion choke points") {
            var api: FakeApiGateway!
            var repository: RepositoryImpl!
            var store: FeedCompletionStore!
            let disposeBag = DisposeBag()

            beforeEach {
                api = FakeApiGateway()
                repository = RepositoryImpl(api: api, storage: CompletionFakeStorage(), notificationService: CompletionFakeNotifications(),
                                            analyticsService: CompletionFakeAnalytics(), showDefaultUserInfo: false,
                                            appleWatchAlternativeIntegrations: [])
                // Real clock: the fixtures' `to` is relative to now.
                store = FeedCompletionStore(defaults: defaults, userId: { userId })
                repository.feedCompletionStore = store
                guard let task = makeTaskFeed(id: "t1", to: Date().addingTimeInterval(3600)) else {
                    fail("Stub feed failed to decode")
                    return
                }
                store.remember(feeds: [task])
            }

            it("records a successful task result") {
                var done = false
                repository.sendTaskResult(taskId: "t1", taskResult: TaskNetworkResult(data: [:], attachedFile: nil))
                    .subscribe(onSuccess: { done = true }).disposed(by: disposeBag)
                expect(done).toEventually(beTrue())
                expect(repository.hasActiveFeedCompletion).to(beTrue())
            }

            it("records a successful survey result") {
                var done = false
                repository.sendSurveyTaskResult(surveyTaskId: "t1", results: [])
                    .subscribe(onSuccess: { done = true }).disposed(by: disposeBag)
                expect(done).toEventually(beTrue())
                expect(repository.hasActiveFeedCompletion).to(beTrue())
            }

            it("records a successful quick activity result") {
                var done = false
                let option = QuickActivityOption(id: "o1", type: "quick_activity_option", label: "x", image: nil, selectedImage: nil)
                repository.sendQuickActivityResult(quickActivityTaskId: "t1", quickActivityOption: option, optionalFlag: false)
                    .subscribe(onSuccess: { _ in done = true }).disposed(by: disposeBag)
                expect(done).toEventually(beTrue())
                expect(repository.hasActiveFeedCompletion).to(beTrue())
            }

            it("L11: a skipped task does not count") {
                var done = false
                repository.sendSkipTask(taskId: "t1")
                    .subscribe(onSuccess: { done = true }).disposed(by: disposeBag)
                expect(done).toEventually(beTrue())
                expect(api.requestLog).to(equal(["sendSkipTask"]))
                expect(repository.hasActiveFeedCompletion).to(beFalse())
            }

            it("does not record when the backend rejects the result") {
                api.taskSendError = FakeApiError.scriptedFailure
                var failed = false
                repository.sendTaskResult(taskId: "t1", taskResult: TaskNetworkResult(data: [:], attachedFile: nil))
                    .subscribe(onSuccess: {}, onFailure: { _ in failed = true }).disposed(by: disposeBag)
                expect(failed).toEventually(beTrue())
                expect(repository.hasActiveFeedCompletion).to(beFalse())
            }

            it("records a completion confirmed outside the sends (Camcog)") {
                repository.recordFeedTaskCompletion(taskId: "t1")
                expect(repository.hasActiveFeedCompletion).to(beTrue())
            }

            it("forgets completions on logout") {
                store.record(taskId: "t1", expiresAt: Date().addingTimeInterval(3600))
                repository.kpiWidgetStore = { nil }
                repository.logOut()
                expect(repository.hasActiveFeedCompletion).to(beFalse())
            }
        }

        describe("default store wiring (F5)") {
            it("getTask fills the expiry, the stored user scopes it, sendTaskResult records it: state A") {
                let api = FakeApiGateway()
                let storage = CompletionFakeStorage()
                let repository = RepositoryImpl(api: api, storage: storage, notificationService: CompletionFakeNotifications(),
                                                analyticsService: CompletionFakeAnalytics(), showDefaultUserInfo: false,
                                                appleWatchAlternativeIntegrations: [])
                repository.feedCompletionStore.clear()
                defer { repository.feedCompletionStore.clear() }
                let userFixture = Single.just(Response(statusCode: 200, data: FakeApiGateway.userJSON(timeZone: "Europe/Rome")))
                    .mapCodableJSONAPI(includeList: User.includeList, keyPath: User.keyPath) as Single<User>
                _ = userFixture.subscribe(onSuccess: { storage.user = $0 })
                expect(storage.user).toEventuallyNot(beNil())
                api.taskDocument = taskDocument(id: "6030", to: Date().addingTimeInterval(3600))
                expect(repository.hasActiveFeedCompletion).to(beFalse())

                var fetched: Feed?
                _ = repository.getTask(taskId: "6030").subscribe(onSuccess: { fetched = $0 })
                expect(fetched?.id).toEventually(equal("6030"))
                var sent = false
                _ = repository.sendTaskResult(taskId: "6030", taskResult: TaskNetworkResult(data: [:], attachedFile: nil))
                    .subscribe(onSuccess: { sent = true })
                expect(sent).toEventually(beTrue())
                expect(repository.hasActiveFeedCompletion).to(beTrue())
                expect(FeedEmptyState(hasActiveCompletion: repository.hasActiveFeedCompletion)).to(equal(.allCaughtUp))
            }
        }

        describe("alert acknowledgements count (round 2)") {
            var api: FakeApiGateway!
            var repository: RepositoryImpl!
            var navigator: AppNavigator!
            let alertTaskId = "alert-1"

            beforeEach {
                api = FakeApiGateway()
                api.taskDocument = alertTaskDocument(id: alertTaskId, to: Date().addingTimeInterval(3600))
                api.postDiaryNoteResult = DiaryNoteItem(id: "dn1", type: "diary_note", diaryNoteId: Date(), diaryNoteType: .text,
                                                        title: nil, body: nil, interval: nil)
                repository = RepositoryImpl(api: api, storage: CompletionFakeStorage(), notificationService: CompletionFakeNotifications(),
                                            analyticsService: CompletionFakeAnalytics(), showDefaultUserInfo: false,
                                            appleWatchAlternativeIntegrations: [])
                repository.feedCompletionStore = FeedCompletionStore(defaults: defaults, userId: { userId })
                navigator = AppNavigator(withRepository: repository, analytics: CompletionFakeAnalytics(),
                                         deeplinkService: DeeplinkManager(), window: UIWindow())
                // The notifiable-only pinned alert arrives through a real fetch, which learns its expiry.
                var fetched: Feed?
                _ = repository.getTask(taskId: alertTaskId).subscribe(onSuccess: { fetched = $0 })
                expect(fetched?.id).toEventually(equal(alertTaskId))
                guard case .alert(let alert)? = fetched?.notifiable else {
                    fail("Fixture is not a notifiable alert")
                    return
                }
                expect(alert.isPinned).to(beTrue())
                expect(fetched?.schedulable).to(beNil())
            }

            it("the pinned menstrual card's \"No\" acknowledgement records a completion: state A") {
                var completed = false
                navigator.recordMenstrualBleedingNo(presenter: UIViewController(), feedTaskId: alertTaskId) { completed = true }
                expect(completed).toEventually(beTrue())
                expect(api.requestLog).to(equal(["sendDiaryNoteMenstrual", "sendTaskResultData"]))
                expect(repository.hasActiveFeedCompletion).to(beTrue())
                expect(FeedEmptyState(hasActiveCompletion: repository.hasActiveFeedCompletion)).to(equal(.allCaughtUp))
            }

            it("a rejected acknowledgement (swallowed by the flow) does not record") {
                api.taskSendError = FakeApiError.scriptedFailure
                var completed = false
                navigator.recordMenstrualBleedingNo(presenter: UIViewController(), feedTaskId: alertTaskId) { completed = true }
                expect(completed).toEventually(beTrue())
                expect(api.requestLog).to(equal(["sendDiaryNoteMenstrual", "sendTaskResultData"]))
                expect(repository.hasActiveFeedCompletion).to(beFalse())
            }
        }

        describe("Camcog completion (F1)") {
            it("records the task on the web view's success, then completes") {
                guard let task = makeTaskFeed(id: "cc1", to: Date().addingTimeInterval(3600)),
                      let activity = makeCamcogActivity() else {
                    fail("Stub task or activity failed to decode")
                    return
                }
                let repository = MockRepository()
                let navigator = AppNavigator(withRepository: repository, analytics: CompletionFakeAnalytics(),
                                             deeplinkService: DeeplinkManager(), window: UIWindow())
                var completed = false
                let coordinator = CamcogSectionCoordinator(withTask: task, activity: activity,
                                                           completionCallback: { completed = true },
                                                           navigator: navigator, repository: repository)
                coordinator.handleTaskCompleted()
                expect(repository.recordedFeedTaskCompletions).to(equal(["cc1"]))
                expect(completed).to(beTrue()) // no success page in the stub: straight to completion
            }
        }

        describe("Camcog success with the real store (round 3, R2)") {
            // The web view's success closure itself is not reachable here: ReactiveAuthWebViewController's init
            // force-unwraps Services.shared, which the test host never wires (fatal error when tried, round 3).
            it("the coordinator's success records the task fetched through getTask in the real store: state A") {
                let api = FakeApiGateway()
                let repository = RepositoryImpl(api: api, storage: CompletionFakeStorage(),
                                                notificationService: CompletionFakeNotifications(),
                                                analyticsService: CompletionFakeAnalytics(), showDefaultUserInfo: false,
                                                appleWatchAlternativeIntegrations: [])
                repository.feedCompletionStore = FeedCompletionStore(defaults: defaults, userId: { userId })
                api.taskDocument = taskDocument(id: "cc1", to: Date().addingTimeInterval(3600))
                var fetched: Feed?
                _ = repository.getTask(taskId: "cc1").subscribe(onSuccess: { fetched = $0 })
                expect(fetched?.id).toEventually(equal("cc1"))
                guard let task = fetched, let activity = makeCamcogActivity() else {
                    fail("Fetched task or stub activity missing")
                    return
                }
                let navigator = AppNavigator(withRepository: repository, analytics: CompletionFakeAnalytics(),
                                             deeplinkService: DeeplinkManager(), window: UIWindow())
                var completed = false
                let coordinator = CamcogSectionCoordinator(withTask: task, activity: activity,
                                                           completionCallback: { completed = true },
                                                           navigator: navigator, repository: repository)
                expect(repository.hasActiveFeedCompletion).to(beFalse())
                coordinator.handleTaskCompleted()
                expect(repository.hasActiveFeedCompletion).to(beTrue())
                expect(FeedEmptyState(hasActiveCompletion: repository.hasActiveFeedCompletion)).to(equal(.allCaughtUp))
                expect(completed).to(beTrue()) // no success page in the stub: straight to completion
            }
        }

        describe("empty Feed as a row (F3)") {
            // The table is in a window, as the selected Feed tab is (round 7, M3: nothing is measured off-window).
            func makeManager(showsEmptyStateRow: Bool, tableHeight: CGFloat = 600, inWindow: Bool = true) -> ListHarness {
                let host = LayoutForwardingHost()
                // Attached to the app's scene, so a setNeedsLayout is flushed by the run loop as on device.
                let window = (UIApplication.shared.connectedScenes.first as? UIWindowScene).map { UIWindow(windowScene: $0) }
                    ?? UIWindow()
                window.frame = CGRect(x: 0, y: 0, width: 375, height: tableHeight)
                if inWindow {
                    window.rootViewController = host
                    window.isHidden = false
                }
                host.view.frame = window.bounds
                let tableView = UITableView(frame: CGRect(x: 0, y: 0, width: 375, height: tableHeight), style: .grouped)
                host.view.addSubview(tableView)
                tableView.autoPinEdgesToSuperviewEdges() // as FeedViewController pins its table
                host.view.layoutIfNeeded()
                let header = UIView(frame: CGRect(x: 0, y: 0, width: 375, height: 110))
                header.autoSetDimension(.height, toSize: 110) // survives sizeHeaderToFit, as FeedTableViewHeader does
                tableView.tableHeaderView = header
                let delegate = EmptyDelegate(presenter: host)
                let navigator = AppNavigator(withRepository: MockRepository(), analytics: CompletionFakeAnalytics(),
                                             deeplinkService: DeeplinkManager(), window: UIWindow())
                let manager = FeedListManager(repository: MockRepository(), navigator: navigator, tableView: tableView,
                                              delegate: delegate, pageSize: 20, analytics: CompletionFakeAnalytics(),
                                              showsEmptyStateRow: showsEmptyStateRow)
                return ListHarness(manager: manager, tableView: tableView, delegateSpy: delegate, window: window, host: host)
            }

            it("Feed: one row filling the visible area below the header, no background empty view") {
                let harness = makeManager(showsEmptyStateRow: true)
                let (tableView, delegate) = (harness.tableView, harness.delegateSpy)
                harness.manager.refreshItems()
                expect(tableView.numberOfSections).toEventually(equal(1))
                expect(delegate.emptyListCalls.last).to(equal(false))
                tableView.reloadData() // FeedViewController.viewDidLayoutSubviews reloads after the header is sized
                tableView.layoutIfNeeded()
                // The visible area below the 110 pt header of a 600 pt table.
                expect(tableView.rectForRow(at: IndexPath(row: 0, section: 0)).height).to(beCloseTo(490, within: 0.5))
                // 24 pt side margins hold (a detached content view once let the element grow past the screen).
                let cell = tableView.cellForRow(at: IndexPath(row: 0, section: 0))
                expect(cell?.contentView.subviews.first?.frame.width).to(beCloseTo(375 - 48, within: 0.5))
            }

            it("round 3 (R4): copy several times the design length in a short table makes the row taller, so it scrolls") {
                let savedMap = StringsProvider.fullStringMap
                defer { StringsProvider.initialize(withFullStringMap: savedMap, requiredStringMap: requiredMap(from: savedMap)) }
                StringsProvider.initialize(withFullStringMap: [:], requiredStringMap: [
                    .tabFeedEmptyTitle: String(repeating: "Nothing to do yet ", count: 5),
                    .tabFeedEmptySubtitle: String(repeating: "New activities will appear here as soon as they are scheduled. ", count: 5),
                    .tabFeedEmptyRefresh: String(repeating: "Pull down to refresh ", count: 5)
                ])
                let harness = makeManager(showsEmptyStateRow: true, tableHeight: 280)
                let tableView = harness.tableView
                harness.manager.refreshItems()
                expect(tableView.numberOfSections).toEventually(equal(1))
                tableView.reloadData()
                tableView.layoutIfNeeded()
                let rowHeight = tableView.rectForRow(at: IndexPath(row: 0, section: 0)).height
                expect(rowHeight).to(beGreaterThan(tableView.bounds.height))
                expect(tableView.contentSize.height).to(beGreaterThan(tableView.bounds.height + 110))
                guard let cell = tableView.cellForRow(at: IndexPath(row: 0, section: 0)),
                      let element = cell.contentView.subviews.first else {
                    fail("Empty-state row not rendered")
                    return
                }
                // The whole element is laid out inside the row with its 24 pt margins: nothing clipped.
                let fitting = element.systemLayoutSizeFitting(CGSize(width: element.bounds.width, height: 0),
                                                              withHorizontalFittingPriority: .required,
                                                              verticalFittingPriority: .fittingSizeLevel)
                expect(element.frame.height).to(beCloseTo(fitting.height, within: 0.5))
                expect(element.frame.minY).to(beGreaterThanOrEqualTo(23.5))
                expect(cell.contentView.bounds.height - element.frame.maxY).to(beGreaterThanOrEqualTo(23.5))
            }

            func kpiWidget(id: String = "1") -> KpiWidget {
                return KpiWidget(id: id, type: "kpi_widget", kpiType: KpiWidget.supportedKpiType, displayMode: "gauge",
                                 position: nil, featured: false, completed: 0, total: 0, percentage: 50,
                                 meetsThreshold: false, title: nil, body: nil)
            }

            it("round 5: under the KPI widget the element centres between the widget and the bottom of the visible area") {
                let harness = makeManager(showsEmptyStateRow: true, tableHeight: 800)
                let tableView = harness.tableView
                harness.manager.refreshItems()
                expect(tableView.numberOfSections).toEventually(equal(1))
                harness.manager.updateKpiState(.loaded([kpiWidget()]))
                expect(tableView.numberOfSections).to(equal(2)) // KPI + EmptyFeedSection
                tableView.layoutIfNeeded()
                let kpiRow = tableView.rectForRow(at: IndexPath(row: 0, section: 0))
                let emptyRow = tableView.rectForRow(at: IndexPath(row: 0, section: 1))
                expect(kpiRow.height).to(beGreaterThan(0))
                expect(emptyRow.minY).to(beCloseTo(kpiRow.maxY, within: 0.5)) // no gap between widget and row
                // The row reaches the bottom of the visible area (800 pt table, no insets in the harness).
                expect(emptyRow.maxY).to(beCloseTo(800, within: 0.5))
                guard let cell = tableView.cellForRow(at: IndexPath(row: 0, section: 1)),
                      let element = cell.contentView.subviews.first else {
                    fail("Empty-state row not rendered")
                    return
                }
                // Centred in the row, so well below the old 24 pt top alignment.
                expect(element.frame.midY).to(beCloseTo(cell.contentView.bounds.midY, within: 0.5))
                expect(element.frame.minY).to(beGreaterThan(48))
            }

            it("round 6 (L2): with two KPI widgets the row starts below the second and reaches the visible bottom") {
                let harness = makeManager(showsEmptyStateRow: true, tableHeight: 800)
                let tableView = harness.tableView
                harness.manager.refreshItems()
                expect(tableView.numberOfSections).toEventually(equal(1))
                harness.manager.updateKpiState(.loaded([kpiWidget(id: "1"), kpiWidget(id: "2")]))
                expect(tableView.numberOfRows(inSection: 0)).to(equal(2))
                tableView.layoutIfNeeded()
                let secondKpi = tableView.rectForRow(at: IndexPath(row: 1, section: 0))
                let emptyRow = tableView.rectForRow(at: IndexPath(row: 0, section: 1))
                expect(emptyRow.minY).to(beCloseTo(secondKpi.maxY, within: 0.5))
                expect(emptyRow.maxY).to(beCloseTo(800, within: 0.5))
                let cell = tableView.cellForRow(at: IndexPath(row: 0, section: 1))
                expect(cell?.contentView.subviews.first?.frame.midY).to(beCloseTo(emptyRow.height / 2, within: 0.5))
            }

            it("round 6 (L7): a reload while the refresh spinner is showing does not shorten the row") {
                let harness = makeManager(showsEmptyStateRow: true, tableHeight: 800)
                let tableView = harness.tableView
                harness.manager.refreshItems()
                expect(tableView.numberOfSections).toEventually(equal(1))
                tableView.refreshControl?.beginRefreshing()
                tableView.layoutIfNeeded()
                // Precondition: the spinner inset is applied (UIRefreshControl writes it into contentInset.top too).
                expect(tableView.adjustedContentInset.top).to(beGreaterThan(0))
                harness.manager.updateKpiState(.loaded([kpiWidget()])) // e.g. the forced KPI reload of the pull
                let emptyRow = tableView.rectForRow(at: IndexPath(row: 0, section: 1))
                expect(emptyRow.maxY).to(beCloseTo(800, within: 0.5))
                tableView.refreshControl?.endRefreshing()
            }

            it("round 7 (M4): a text-size change resizes the row through the screen's layout pass") {
                let harness = makeManager(showsEmptyStateRow: true)
                let tableView = harness.tableView
                // A header sized by its constraints, as FeedTableViewHeader is via sizeHeaderToFit.
                let header = UIView(frame: CGRect(x: 0, y: 0, width: 375, height: 110))
                let headerHeight = header.heightAnchor.constraint(equalToConstant: 110)
                headerHeight.isActive = true
                tableView.tableHeaderView = header
                harness.host.onLayout = { harness.manager.viewDidLayoutSubviews() }
                harness.manager.refreshItems()
                expect(tableView.numberOfSections).toEventually(equal(1))
                harness.host.view.layoutIfNeeded()
                expect(tableView.rectForRow(at: IndexPath(row: 0, section: 0)).height).to(beCloseTo(490, within: 0.5))
                // Larger text grows the header's content; the system then posts the content-size notification.
                headerHeight.constant = 150
                NotificationCenter.default.post(name: NSNotification.Name.UIContentSizeCategoryDidChange, object: nil)
                // The layout pass it schedules resizes the header and re-measures the row.
                expect(tableView.rectForRow(at: IndexPath(row: 0, section: 0)).height).toEventually(beCloseTo(450, within: 0.5))
                expect(tableView.tableHeaderView?.frame.height).to(beCloseTo(150, within: 0.5))
            }

            it("round 7 (M3): off-window nothing is laid out or measured; the layout pass on return measures") {
                let harness = makeManager(showsEmptyStateRow: true, inWindow: false)
                let tableView = harness.tableView
                harness.manager.refreshItems()
                expect(tableView.numberOfSections).toEventually(equal(1))
                harness.manager.updateKpiState(.loaded([kpiWidget()])) // e.g. the KPI answer lands on another tab
                expect(tableView.numberOfSections).to(equal(2))
                // No KPI cell built (subviews, not visibleCells, which would itself lay the table out).
                expect(tableView.subviews.contains { $0 is KpiWidgetTableViewCell }).to(beFalse())
                harness.window.rootViewController = harness.host
                harness.window.isHidden = false
                harness.manager.viewDidLayoutSubviews() // FeedViewController's layout pass when the tab returns
                expect(tableView.rectForRow(at: IndexPath(row: 0, section: 1)).maxY).to(beCloseTo(600, within: 0.5))
            }

            it("round 7: the floating action button is ignored, the row still ends at the visible bottom") {
                let harness = makeManager(showsEmptyStateRow: true)
                let tableView = harness.tableView
                // As BaseViewController: a 56 pt button 16 pt above the bottom.
                harness.host.view.addSubview(UIView(frame: CGRect(x: 375 - 16 - 56, y: 600 - 16 - 56, width: 56, height: 56)))
                harness.manager.refreshItems()
                expect(tableView.numberOfSections).toEventually(equal(1))
                expect(tableView.rectForRow(at: IndexPath(row: 0, section: 0)).maxY).to(beCloseTo(600, within: 0.5))
                harness.manager.updateKpiState(.loaded([kpiWidget()]))
                expect(tableView.rectForRow(at: IndexPath(row: 0, section: 1)).maxY).to(beCloseTo(600, within: 0.5))
            }

            it("round 5: under the KPI widget, content taller than the space keeps 24 pt margins and scrolls") {
                let savedMap = StringsProvider.fullStringMap
                defer { StringsProvider.initialize(withFullStringMap: savedMap, requiredStringMap: requiredMap(from: savedMap)) }
                StringsProvider.initialize(withFullStringMap: [:], requiredStringMap: [
                    .tabFeedEmptyTitle: String(repeating: "Nothing to do yet ", count: 5),
                    .tabFeedEmptySubtitle: String(repeating: "New activities will appear here as soon as they are scheduled. ", count: 5),
                    .tabFeedEmptyRefresh: String(repeating: "Pull down to refresh ", count: 5)
                ])
                let harness = makeManager(showsEmptyStateRow: true, tableHeight: 400)
                let tableView = harness.tableView
                harness.manager.refreshItems()
                expect(tableView.numberOfSections).toEventually(equal(1))
                harness.manager.updateKpiState(.loaded([kpiWidget()]))
                tableView.layoutIfNeeded()
                let emptyRow = tableView.rectForRow(at: IndexPath(row: 0, section: 1))
                expect(emptyRow.maxY).to(beGreaterThan(tableView.bounds.height))
                expect(tableView.contentSize.height).to(beGreaterThan(tableView.bounds.height))
                guard let cell = tableView.cellForRow(at: IndexPath(row: 0, section: 1)),
                      let element = cell.contentView.subviews.first else {
                    fail("Empty-state row not rendered")
                    return
                }
                let fitting = element.systemLayoutSizeFitting(CGSize(width: element.bounds.width, height: 0),
                                                              withHorizontalFittingPriority: .required,
                                                              verticalFittingPriority: .fittingSizeLevel)
                expect(element.frame.height).to(beCloseTo(fitting.height, within: 0.5))
                expect(element.frame.minY).to(beCloseTo(24, within: 0.5))
                expect(cell.contentView.bounds.height - element.frame.maxY).to(beCloseTo(24, within: 0.5))
            }

            // Round 4 (P4): only FeedListManager's side is checked here. The page colour itself (FeedViewController's
            // clear table over BaseViewController's secondary_background_color) is unreachable from the test host:
            // BaseViewController.init reads Services.shared, whose navigator/repository are private(set) and nil here.
            it("round 4: FeedListManager sets no backdrop view and keeps the row clear, alone or under the KPI widget") {
                let harness = makeManager(showsEmptyStateRow: true)
                let tableView = harness.tableView
                harness.manager.refreshItems()
                expect(tableView.numberOfSections).toEventually(equal(1))
                tableView.layoutIfNeeded()
                expect(tableView.backgroundView).to(beNil())
                let cell = tableView.cellForRow(at: IndexPath(row: 0, section: 0))
                expect(cell?.backgroundColor).to(equal(UIColor.clear))
                expect(cell?.contentView.backgroundColor).to(equal(UIColor.clear))
                let widget = KpiWidget(id: "1", type: "kpi_widget", kpiType: KpiWidget.supportedKpiType, displayMode: "gauge",
                                       position: nil, featured: false, completed: 0, total: 0, percentage: 50,
                                       meetsThreshold: false, title: nil, body: nil)
                harness.manager.updateKpiState(.loaded([widget]))
                expect(tableView.numberOfSections).to(equal(2)) // KPI + EmptyFeedSection
                expect(tableView.backgroundView).to(beNil())
                harness.manager.updateKpiState(.loaded([]))
                expect(tableView.numberOfSections).to(equal(1))
                expect(tableView.backgroundView).to(beNil())
            }

            it("Task tab (no flag): unchanged, no sections and the delegate's empty view") {
                let harness = makeManager(showsEmptyStateRow: false)
                let (tableView, delegate) = (harness.tableView, harness.delegateSpy)
                harness.manager.refreshItems()
                expect(delegate.emptyListCalls.last).toEventually(equal(true))
                expect(tableView.numberOfSections).to(equal(0))
                expect(tableView.backgroundView).to(beNil()) // the Task tab's own empty view is untouched
            }
        }

        describe("FeedEmptyState strings") {
            var savedMap: FullStringMap!

            beforeEach { savedMap = StringsProvider.fullStringMap }
            afterEach { StringsProvider.initialize(withFullStringMap: savedMap, requiredStringMap: requiredMap(from: savedMap)) }

            func setStrings(_ strings: [StringKey: String]) {
                StringsProvider.initialize(withFullStringMap: [:], requiredStringMap: strings)
            }

            it("uses the state's keys, title uppercased") {
                setStrings([.tabFeedCompletedTitle: "All caught up", .tabFeedCompletedSubtitle: "Body A",
                            .tabFeedCompletedRefresh: "Pull A", .tabFeedEmptyTitle: "Nothing yet",
                            .tabFeedEmptySubtitle: "Body B", .tabFeedEmptyRefresh: "Pull B"])
                expect(FeedEmptyState.allCaughtUp.title).to(equal("ALL CAUGHT UP"))
                expect(FeedEmptyState.allCaughtUp.body).to(equal("Body A"))
                expect(FeedEmptyState.allCaughtUp.refresh).to(equal("Pull A"))
                expect(FeedEmptyState.nothingYet.title).to(equal("NOTHING YET"))
                expect(FeedEmptyState.nothingYet.body).to(equal("Body B"))
                expect(FeedEmptyState.nothingYet.refresh).to(equal("Pull B"))
            }

            it("L5: missing title and body render the key names; missing refresh hides the row (L3)") {
                setStrings([:])
                expect(FeedEmptyState.nothingYet.title).to(equal("TAB_FEED_EMPTY_TITLE"))
                expect(FeedEmptyState.nothingYet.body).to(equal("TAB_FEED_EMPTY_SUBTITLE"))
                expect(FeedEmptyState.nothingYet.refresh).to(beNil())
                expect(FeedEmptyState.allCaughtUp.title).to(equal("TAB_FEED_COMPLETED_TITLE"))
                expect(FeedEmptyState.allCaughtUp.body).to(equal("TAB_FEED_COMPLETED_SUBTITLE"))
                expect(FeedEmptyState.allCaughtUp.refresh).to(beNil())
            }

            it("keeps the six keys out of the CheckGlobalStrings diagnostic") {
                let keys: Set<StringKey> = [.tabFeedEmptyTitle, .tabFeedEmptySubtitle, .tabFeedEmptyRefresh,
                                            .tabFeedCompletedTitle, .tabFeedCompletedSubtitle, .tabFeedCompletedRefresh]
                expect(keys.isSubset(of: Mapper.optionalStringKeys)).to(beTrue())
            }

            it("round 9: design sizes 17 / 14 / 12, refresh line in Helvetica Neue Medium, 16 pt icon, 8 pt radius") {
                setStrings([.tabFeedEmptyTitle: "T", .tabFeedEmptySubtitle: "B", .tabFeedEmptyRefresh: "R"])
                let view = FeedEmptyStateView()
                view.display(state: .nothingYet)
                view.frame = CGRect(x: 0, y: 0, width: 327, height: 400)
                view.layoutIfNeeded()
                func descendants(_ root: UIView) -> [UIView] { root.subviews + root.subviews.flatMap(descendants) }
                let sizes = descendants(view).compactMap { $0 as? UILabel }
                    .compactMap { ($0.attributedText?.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)?.pointSize }
                expect(sizes).to(equal([17, 14, 12].map { UIFontMetrics.default.scaledValue(for: $0) }))
                let icon = descendants(view).compactMap { $0 as? UIImageView }.first
                let refreshFont = descendants(view).compactMap { $0 as? UILabel }.last?
                    .attributedText?.attribute(.font, at: 0, effectiveRange: nil) as? UIFont
                expect(refreshFont?.fontName).to(equal("HelveticaNeue-Medium"))
                let iconSize = UIFontMetrics.default.scaledValue(for: 16) // 16 pt at the default text size
                expect(icon?.frame.size).to(equal(CGSize(width: iconSize, height: iconSize)))
                expect(view.layer.cornerRadius).to(equal(8))
                expect(view.layer.shadowOpacity).to(equal(0))
            }

            it("uses the study's font family, bold for the title") {
                let family = FontPalette.baseFont(forStyle: .paragraphBold).familyName
                let title = FeedEmptyStateView.font(size: 17, bold: true)
                let body = FeedEmptyStateView.font(size: 14, bold: false)
                expect(title.familyName).to(equal(family))
                expect(body.familyName).to(equal(family))
                expect(title.fontDescriptor.symbolicTraits.contains(.traitBold)).to(beTrue())
                expect(weight(of: title)).to(beGreaterThan(weight(of: body)))
            }

            it("F6: with a Helvetica study font the text is lighter than the bold title") {
                guard let bold = UIFont(name: "Helvetica-Bold", size: 16) else {
                    fail("Helvetica-Bold missing")
                    return
                }
                FontPalette.initialize(withFontStyleMap: [.paragraphBold: FontStyleData(font: bold, lineSpacing: 5, uppercase: false)])
                // The test host runs with no study font map (system-font path elsewhere in this spec).
                defer { FontPalette.initialize(withFontStyleMap: [:]) }
                let title = FeedEmptyStateView.font(size: 17, bold: true)
                let body = FeedEmptyStateView.font(size: 14, bold: false)
                expect(title.fontName).to(equal("Helvetica-Bold"))
                expect(body.fontName).to(equal("Helvetica"))
                expect(FeedEmptyStateView.weight(of: title)).to(beGreaterThan(FeedEmptyStateView.weight(of: body)))
            }

            it("L4: blank or whitespace strings count as missing") {
                setStrings([.tabFeedEmptyTitle: " ", .tabFeedEmptySubtitle: "\n", .tabFeedEmptyRefresh: "  \t "])
                expect(FeedEmptyState.nothingYet.title).to(equal("TAB_FEED_EMPTY_TITLE"))
                expect(FeedEmptyState.nothingYet.body).to(equal("TAB_FEED_EMPTY_SUBTITLE"))
                expect(FeedEmptyState.nothingYet.refresh).to(beNil())
            }
        }
    }
}

/// `StringsProvider` keeps its required map private; rebuild it from the full map on restore.
private func requiredMap(from fullMap: FullStringMap) -> RequiredStringMap {
    var result: RequiredStringMap = [:]
    for (key, value) in fullMap {
        if let stringKey = StringKey(rawValue: key) { result[stringKey] = value }
    }
    return result
}

private func weight(of font: UIFont) -> CGFloat {
    return FeedEmptyStateView.weight(of: font)
}

/// A one-task JSON:API document (the bundled TestGetTaskVideoDiary shape) with the given `to`.
private func taskDocument(id: String, to: Date) -> Data {
    let isoFormatter = ISO8601DateFormatter()
    isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return Data("""
    {"data": {"id": "\(id)", "type": "task",
              "attributes": {"from": "\(isoFormatter.string(from: to.addingTimeInterval(-7200)))",
                             "to": "\(isoFormatter.string(from: to))"},
              "relationships": {"schedulable": {"data": {"id": "qa9", "type": "quick_activity"}},
                                "notifiable": {"data": null}}},
     "included": [{"id": "qa9", "type": "quick_activity", "attributes": {},
                   "relationships": {"quick_activity_options": {"data": []}}}]}
    """.utf8)
}

/// A notifiable-only task document: a pinned FeedAlert (the menstrual card), no schedulable.
private func alertTaskDocument(id: String, to: Date) -> Data {
    let isoFormatter = ISO8601DateFormatter()
    isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return Data("""
    {"data": {"id": "\(id)", "type": "task",
              "attributes": {"from": "\(isoFormatter.string(from: to.addingTimeInterval(-7200)))",
                             "to": "\(isoFormatter.string(from: to))"},
              "relationships": {"schedulable": {"data": null},
                                "notifiable": {"data": {"id": "fa1", "type": "feed_alert"}}}},
     "included": [{"id": "fa1", "type": "feed_alert",
                   "attributes": {"title": "Period today?", "description": "Tell us", "pinned": true,
                                  "task_action_button_label": "Yes", "secondary_button_label": "No"}}]}
    """.utf8)
}

private struct ListHarness {
    let manager: FeedListManager
    let tableView: UITableView
    let delegateSpy: EmptyDelegate
    let window: UIWindow
    let host: LayoutForwardingHost
}

/// Forwards its layout pass, as FeedViewController.viewDidLayoutSubviews forwards to the list manager.
private final class LayoutForwardingHost: UIViewController {
    var onLayout: (() -> Void)?
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        self.onLayout?()
    }
}

private final class EmptyDelegate: FeedListManagerDelegate {
    let presenter: UIViewController
    private(set) var emptyListCalls: [Bool] = []
    init(presenter: UIViewController) { self.presenter = presenter }
    func handleEmptyList(show: Bool) { self.emptyListCalls.append(show) }
    func getDataProviderSingle(repository: Repository, fetchMode: FetchMode) -> Single<FeedContent> {
        return .just(FeedContent(withFeeds: [], kpiState: .idle))
    }
    func showError(error: Error) {}
}

private func makeCamcogActivity() -> Activity? {
    return try? JSONDecoder().decode(Activity.self, from: Data("""
    {"id": "a1", "type": "activity", "pages": [],
     "welcome_page": {"id": "p1", "type": "page", "title": "T", "body": "B"}}
    """.utf8))
}

private func makeTaskFeed(id: String, to: Date) -> Feed? {
    let isoFormatter = ISO8601DateFormatter()
    isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let json = """
    {
        "id": "\(id)",
        "type": "feed",
        "from": "\(isoFormatter.string(from: to.addingTimeInterval(-3600)))",
        "to": "\(isoFormatter.string(from: to))",
        "schedulable": { "id": "qa_\(id)", "type": "quick_activity", "quick_activity_options": [] }
    }
    """
    return try? JSONDecoder().decode(Feed.self, from: Data(json.utf8))
}

private final class CompletionFakeStorage: RepositoryStorage {
    var globalConfig: GlobalConfig?
    var user: User?
    var infoMessages: [MessageInfo]?
    var feedbackList: [String: [EmojiItem]] = [:]
}

private final class CompletionFakeNotifications: NotificationService {
    func getRegistrationToken() -> Single<String?> { .just(nil) }
}

private final class CompletionFakeAnalytics: AnalyticsService {
    func track(event: AnalyticsEvent) {}
}
