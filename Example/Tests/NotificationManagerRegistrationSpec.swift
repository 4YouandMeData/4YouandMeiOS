//
//  NotificationManagerRegistrationSpec.swift
//  ForYouAndMe_Tests
//
//  FUAM-4468: the SDK registers for remote notifications on every launch, so Firebase gets an APNs token and can
//  mint an FCM token even when its cache is empty. Only the first example guards the fix itself; the others pin
//  down behaviour that predates it and that the fix relies on: the Messaging delegate wiring and the token upload,
//  which happens only when a participant is logged in.
//

import Quick
import Nimble
import RxSwift
import FirebaseMessaging
import UserNotifications
@testable import ForYouAndMe

class NotificationManagerRegistrationSpec: QuickSpec {
    override class func spec() {
        describe("NotificationManager init (FUAM-4468 fix)") {
            var registrar: SpyRemoteNotificationRegistrar!
            var tokenDelegate: SpyNotificationTokenDelegate!
            var manager: NotificationManager!
            // The init replaces the host's weak delegates: put them back so later specs see the real wiring.
            var previousCenterDelegate: UNUserNotificationCenterDelegate?
            var previousMessagingDelegate: MessagingDelegate?

            beforeEach {
                previousCenterDelegate = UNUserNotificationCenter.current().delegate
                previousMessagingDelegate = Messaging.messaging().delegate
                registrar = SpyRemoteNotificationRegistrar()
                tokenDelegate = SpyNotificationTokenDelegate()
                manager = NotificationManager(withNotificationDeeplinkHandler: StubDeeplinkHandler(),
                                              remoteNotificationRegistrar: registrar)
                manager.notificationTokenDelegate = tokenDelegate
            }
            afterEach {
                UNUserNotificationCenter.current().delegate = previousCenterDelegate
                Messaging.messaging().delegate = previousMessagingDelegate
                manager = nil
            }

            it("registers_for_remote_notifications_exactly_once") {
                expect(registrar.callCount).to(equal(1))
            }

            // Existing behaviour the fix relies on: the APNs-triggered FCM token comes back through these delegates.
            it("still_installs_itself_as_notification_center_and_messaging_delegate") {
                expect(UNUserNotificationCenter.current().delegate === manager).to(beTrue())
                expect(Messaging.messaging().delegate === manager).to(beTrue())
            }

            // Existing behaviour the fix relies on.
            it("forwards_a_refreshed_firebase_token_to_the_token_delegate") {
                manager.messaging(Messaging.messaging(), didReceiveRegistrationToken: "fcm-token")
                expect(tokenDelegate.tokens).to(equal(["fcm-token"]))
            }
        }

        // Existing behaviour, regression cover for the second half of the FUAM-4468 path: the token minted after the
        // APNs registration is uploaded only for a logged-in participant.
        describe("RepositoryImpl as the notification token delegate (pre-existing upload path)") {
            var api: FakeApiGateway!
            var repository: RepositoryImpl!

            beforeEach {
                api = FakeApiGateway()
                repository = RepositoryImpl(api: api, storage: StubRepositoryStorage(),
                                            notificationService: StubNotificationService(),
                                            analyticsService: StubAnalytics(), showDefaultUserInfo: false,
                                            appleWatchAlternativeIntegrations: [])
            }

            it("uploads_the_token_when_logged_in") {
                api.loggedIn = true
                repository.registerNotificationToken(token: "fcm-token")
                expect(api.requestLog).toEventually(equal(["send_push_token:fcm-token"]))
            }

            it("sends_nothing_when_logged_out") {
                repository.registerNotificationToken(token: "fcm-token")
                expect(api.requestLog).toAlways(beEmpty(), until: .milliseconds(200))
            }
        }
    }
}

private final class SpyRemoteNotificationRegistrar: RemoteNotificationRegistering {
    private(set) var callCount = 0
    func registerForRemoteNotifications() { callCount += 1 }
}

private final class SpyNotificationTokenDelegate: NotificationTokenDelegate {
    private(set) var tokens: [String] = []
    func registerNotificationToken(token: String) { tokens.append(token) }
}

private final class StubDeeplinkHandler: NotificationDeeplinkHandler {
    func receivedNotificationDeeplinkedOpenTaskId(forTaskId taskId: String) {}
    func receivedNotificationDeeplinkedOpenURL(forUrl url: URL) {}
    func receivedNotificationDeeplinkedOpenIntegrationApp(forIntegrationName integrationName: String) {}
}

private final class StubRepositoryStorage: RepositoryStorage {
    var globalConfig: GlobalConfig?
    var user: User?
    var infoMessages: [MessageInfo]?
    var feedbackList: [String: [EmojiItem]] = [:]
}

private final class StubNotificationService: NotificationService {
    func getRegistrationToken() -> Single<String?> { .just(nil) }
}

private final class StubAnalytics: AnalyticsService {
    func track(event: AnalyticsEvent) {}
}
