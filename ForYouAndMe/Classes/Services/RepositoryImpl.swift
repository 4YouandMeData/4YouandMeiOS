//
//  RepositoryImpl.swift
//  ForYouAndMe
//
//  Created by Leonardo Passeri on 24/04/2020.
//  Copyright © 2020 Balzo srl. All rights reserved.
//

import UIKit
import RxSwift

protocol RepositoryStorage {
    var globalConfig: GlobalConfig? { get set }
    var user: User? { get set }
    var infoMessages: [MessageInfo]? { get set }
    var feedbackList: [String: [EmojiItem]] {get set}
}

class RepositoryImpl {
    
    // InitializableService
    var isInitialized: Bool = false
    
    var study: Study?
    
    private let api: ApiGateway
    private var storage: RepositoryStorage
    private let notificationService: NotificationService
    private let analyticsService: AnalyticsService
    private let showDefaultUserInfo: Bool
    private let appleWatchAlternativeIntegrations: [Integration]
    /// FUAM-4315: the KPI store reset on logout; injectable so a spec can observe it.
    var kpiWidgetStore: () -> KpiWidgetStore? = { Services.shared.kpiWidgetStore }
    /// FUAM-4568: local record of completed tasks behind the empty-Feed state; settable for specs.
    lazy var feedCompletionStore = FeedCompletionStore(userId: { [weak self] in self?.storage.user?.id })
    
    private let disposeBag = DisposeBag()
    
    init(api: ApiGateway,
         storage: RepositoryStorage,
         notificationService: NotificationService,
         analyticsService: AnalyticsService,
         showDefaultUserInfo: Bool,
         appleWatchAlternativeIntegrations: [Integration]) {
        self.api = api
        self.storage = storage
        self.notificationService = notificationService
        self.analyticsService = analyticsService
        self.showDefaultUserInfo = showDefaultUserInfo
        self.appleWatchAlternativeIntegrations = appleWatchAlternativeIntegrations
        // FUAM-4568: create the store now; completions are recorded on the network thread, and a lazy
        // var's first access is not thread-safe.
        _ = self.feedCompletionStore
    }
    
    // MARK: - Private Methods
    
    private func fetchGlobalConfig() -> Single<()> {
        let request: Single<GlobalConfig> = {
            if let storedItem = self.storage.globalConfig, Constants.Misc.EnableGlobalConfigCache {
                return Single.just(storedItem)
            } else {
                return self.api.send(request: ApiRequest(serviceRequest: .getGlobalConfig))
                    .do(onSuccess: { self.storage.globalConfig = $0 })
                    .handleError()
            }
        }()
        return request
            .do(onSuccess: { (globalConfig: GlobalConfig) in
                ColorPalette.initialize(light: globalConfig.colorMap, dark: globalConfig.darkColorMap)
                globalConfig.logColorMapDiff(light: globalConfig.colorMap, dark: globalConfig.darkColorMap)
                StringsProvider.initialize(withFullStringMap: globalConfig.fullStringMap, requiredStringMap: globalConfig.requiredStringMap)
                CountryCodeProvider.initialize(withcountryCodes: globalConfig.countryCodes)
                IntegrationProvider.initialize(withIntegrationDatas: globalConfig.integrationDatas)
                OnboardingSectionProvider.initialize(withOnboardingSectionGroups: globalConfig.onboardingSectionGroups)
                FeatureFlagProvider.initialize(withFeaturesConfiguration: globalConfig.featuresConfiguration)
                self.storage.feedbackList = globalConfig.feedbackList ?? [:]
            })
            .toVoid()
    }
    
    private func fetchStudy() -> Single<()> {
        return self.api.send(request: ApiRequest(serviceRequest: .getStudy))
            .do(onSuccess: { self.study = $0 })
            .handleError()
            .toVoid()
    }
}

// MARK: - Repository

extension RepositoryImpl: Repository {
    
    // MARK: - Authentication
    
    var accessToken: String? {
        self.api.accessToken
    }
    
    var isLoggedIn: Bool {
        return self.api.isLoggedIn()
    }
    
    var isPinCodeLogin: Bool? {
        return self.storage.globalConfig?.pinCodeLogin
    }
    
    var currentUserPhase: UserPhase? {
        guard let userPhases = self.currentUser?.userPhases else {
            return nil
        }
        let sortedUserPhases = userPhases.sort(byNames: self.phaseNames)
        return sortedUserPhases.first(where: { $0.endAt == nil }) ?? sortedUserPhases.last
    }
    
    var currentPhaseIndex: PhaseIndex? {
        guard let currentUserPhase = self.currentUserPhase else {
            return nil
        }
        return self.phaseNames.firstIndex(of: currentUserPhase.phase.name)
    }
    
    var phaseNames: [String] {
        return self.storage.globalConfig?.phaseNames ?? []
    }
    
    func logOut() {
        self.storage.user = nil
        self.api.logOut()
        // FUAM-4315: the KPI card is in-memory only; drop it so the next participant never sees it.
        self.kpiWidgetStore()?.reset()
        // FUAM-4568: the next participant must not inherit "all caught up".
        self.feedCompletionStore.clear()
        #if SENSORKIT
        (Services.shared.sensorKitService as? SensorKitManager)?.refreshRecordingBasedOnClearance()
        #endif
    }
    
    var infoMessages: [MessageInfo]? {
        return self.storage.infoMessages
    }
    
    func sendFirebaseToken(token: String) -> Single<User> {
        return self.api.send(request: ApiRequest(serviceRequest: .sendPushToken(token: token)))
            .handleError()
            .do(onError: { error in print("Repository - error updateFirebaseToken: \(error.localizedDescription)") })
    }
#if TERRA
    func getTerraToken() -> Single<TerraTokenResponse> {
        self.api.send(request: ApiRequest(serviceRequest: .getTerraToken))
            .handleError()
    }
#endif
    
    enum SubmitPhoneNumberErrorCode: Int, CaseIterable { case missingPhoneNumber = 404 }
    
    func submitPhoneNumber(phoneNumber: String) -> Single<()> {
        return self.api.send(request: ApiRequest(serviceRequest: .submitPhoneNumber(phoneNumber: phoneNumber)))
            .handleError()
            .catch({ error -> Single<()> in
                
                if let errorCodeNumber = error
                    .getFirstServerError(forExpectedStatusCodes: SubmitPhoneNumberErrorCode.allCases.map { $0.rawValue }),
                    let errorCode = SubmitPhoneNumberErrorCode(rawValue: errorCodeNumber) {
                    switch errorCode {
                    case .missingPhoneNumber: return Single.error(RepositoryError.missingPhoneNumber)
                    }
                } else {
                    return Single.error(error)
                }
            })
    }
    
    enum VerifyPhoneNumberExpectedErrorCode: Int, CaseIterable { case wrongValidationCode = 401 }
    
    func verifyPhoneNumber(phoneNumber: String, validationCode: String) -> Single<User> {
        
        return self.api.send(request: ApiRequest(serviceRequest: .verifyPhoneNumber(phoneNumber: phoneNumber,
                                                                                    validationCode: validationCode)))
            .logServerError(excludingExpectedErrorCodes: VerifyPhoneNumberExpectedErrorCode.allCases.map { $0.rawValue },
                            analyticsService: self.analyticsService)
            .handleError(debugMode: true)
            .catch({ error -> Single<(User)> in
                if let errorCodeNumber = error
                    .getFirstServerError(forExpectedStatusCodes: VerifyPhoneNumberExpectedErrorCode.allCases.map { $0.rawValue }),
                    let errorCode = VerifyPhoneNumberExpectedErrorCode(rawValue: errorCodeNumber) {
                    switch errorCode {
                    case .wrongValidationCode: return Single.error(RepositoryError.wrongPhoneValidationCode)
                    }
                } else {
                    return Single.error(error)
                }
            })
            .flatMap { user in self.updateUserTimeZoneIfNeeded(user: user) }
            .flatMap { user in self.updateNotificationRegistrationToken(user: user) }
            .map { self.handleUserInfo($0) }
            .do(onSuccess: { self.saveUser($0) })
    }
    
    enum EmailLoginErrorCode: Int, CaseIterable { case wrongValidationCode = 401 }
    
    func emailLogin(email: String) -> Single<User> {
        return self.api.send(request: ApiRequest(serviceRequest: .emailLogin(email: email)))
            .handleError()
            .catch({ (error)-> Single<(User)> in
                if let errorCodeNumber = error
                    .getFirstServerError(forExpectedStatusCodes: EmailLoginErrorCode.allCases.map { $0.rawValue }),
                    let errorCode = EmailLoginErrorCode(rawValue: errorCodeNumber) {
                    switch errorCode {
                    case .wrongValidationCode: return Single.error(RepositoryError.wrongPhoneValidationCode)
                    }
                } else {
                    return Single.error(error)
                }
            })
            .flatMap { user in self.updateUserTimeZoneIfNeeded(user: user) }
            .flatMap { user in self.updateNotificationRegistrationToken(user: user) }
            .map { self.handleUserInfo($0) }
            .do(onSuccess: { self.saveUser($0) })
    }
    
    // MARK: - Onboarding Section
    
    func submitProfilingOption(questionId: String, optionId: Int) -> Single<()> {
        return self.api.send(request:
                                ApiRequest(serviceRequest: .submitProfilingOption(questionId: questionId,
                                                                                  optionId: optionId)))
    }
    
    // MARK: - Screening
    
    func getScreeningSection() -> Single<ScreeningSection> {
        return self.api.send(request: ApiRequest(serviceRequest: .getScreeningSection))
            .handleError()
    }
    
    // MARK: - Informed Consent
    
    func getOnboardingQuestionsSection() -> Single<OnboardingQuestionsSection> {
        return self.api.send(request: ApiRequest(serviceRequest: .getOnboardingQuestionsSection))
    }
    
    func getInformedConsentSection() -> Single<InformedConsentSection> {
        return self.api.send(request: ApiRequest(serviceRequest: .getInformedConsentSection))
            .handleError()
    }
    
    // MARK: - Consent
    
    func getConsentSection() -> Single<ConsentSection> {
        return self.api.send(request: ApiRequest(serviceRequest: .getConsentSection))
            .handleError()
    }
    
    // MARK: - Opt In
    
    func getOptInSection() -> Single<OptInSection> {
        return self.api.send(request: ApiRequest(serviceRequest: .getOptInSection))
            .handleError()
    }
    
    func sendOptInPermission(permission: OptInPermission, granted: Bool) -> Single<()> {
        return self.api.send(request: ApiRequest(serviceRequest: .sendOptInPermission(permissionId: permission.id,
                                                                                      granted: granted,
                                                                                      context: nil)))
            .handleError()
    }
    
    // MARK: - User Consent
    
    func getUserConsentSection() -> Single<ConsentUserDataSection> {
        return self.refreshUser()
            .flatMap { _ -> Single<ConsentUserDataSection> in
                return self.api.send(request: ApiRequest(serviceRequest: .getUserConsentSection))
                    .handleError()
            }
    }
    
    func submitEmail(email: String) -> Single<()> {
        let data = UserConsentData(
            email: email,
            firstName: nil,
            lastName: nil,
            guardianFirstName: nil,
            guardianLastName: nil,
            relation: nil,
            signatureImage: nil,
            additionalImage: nil,
            isCreate: false)
        return self.api.send(request: ApiRequest(serviceRequest:
                .createUserConsent(userConsentData: data)))
            .handleError()
    }
    
    // MARK: - Study Info Section
    
    func getStudyInfoSection() -> Single<StudyInfoSection> {
        return self.api.send(request: ApiRequest(serviceRequest: .getStudyInfoSection))
            .map { (studyInfoSection: StudyInfoSection) in
                var studyInfoSection = studyInfoSection
                if let phaseIndex = self.currentPhaseIndex, let phaseFaqPage = self.getPhase(forPhaseIndex: phaseIndex)?.faqPage {
                    studyInfoSection.faqPage = phaseFaqPage
                }
                return studyInfoSection
            }
            .handleError()
    }
    
    enum VerifyEmailErrorCode: Int, CaseIterable { case wrongValidationCode = 422 }
    
    func verifyEmail(validationCode: String) -> Single<()> {
        return self.api.send(request: ApiRequest(serviceRequest: .verifyEmail(validationCode: validationCode)))
            .handleError()
            .catch({ error -> Single<()> in
                if let errorCodeNumber = error
                    .getFirstServerError(forExpectedStatusCodes: VerifyEmailErrorCode.allCases.map { $0.rawValue }),
                    let errorCode = VerifyEmailErrorCode(rawValue: errorCodeNumber) {
                    switch errorCode {
                    case .wrongValidationCode: return Single.error(RepositoryError.wrongEmailValidationCode)
                    }
                } else {
                    return Single.error(error)
                }
            })
    }
    
    func resendConfirmationEmail() -> Single<()> {
        return self.api.send(request: ApiRequest(serviceRequest: .resendConfirmationEmail))
            .handleError()
    }
    
    func sendUserData(userConsentData consentData: UserConsentData) -> Single<UserConsent> {
        return self.api.send(request: ApiRequest(serviceRequest:
                .createUserConsent(userConsentData: consentData)))
            .handleError()
    }
    
    func sendUserDataForMinor(consentId: String, userConsentData: UserConsentData) -> Single<()> {
        return self.api.send(request: ApiRequest(serviceRequest:
                .createOtherUserConsent(consentId: consentId, userConsentData: userConsentData)))
            .handleError()
    }
    
    func sendWalkthroughDone() -> Single<()> {
        return self.api.send(request: ApiRequest(serviceRequest: .sendWalthroughDone))
            .handleError()
    }
    
    func notifyOnboardingCompleted() -> Single<()> {
        return self.api.send(request: ApiRequest(serviceRequest: .notifyOnboardingCompleted))
            .handleError()
    }
    
    // MARK: - Integration
    
    func getIntegrationSection() -> Single<IntegrationSection> {
        return self.api.send(request: ApiRequest(serviceRequest: .getIntegrationSection))
            .handleError()
    }
    
    // MARK: - Tasks
    
    func getFeeds(fetchMode: FetchMode) -> Single<[Feed]> {
        return self.api.send(request: ApiRequest(serviceRequest: .getFeeds(paginationInfo: fetchMode.paginationInfo)))
            .map { (items: ExcludeInvalid<Feed>) in items.wrappedValue }
            .do(onSuccess: { feeds in
                // FUAM-3037 DEBUG: track what comes back from /v1/feeds
                var qa = 0, activities = 0, surveys = 0, notifiables = 0, other = 0
                for feed in feeds {
                    switch feed.schedulable {
                    case .quickActivity: qa += 1
                    case .activity: activities += 1
                    case .survey: surveys += 1
                    case .none: notifiables += feed.notifiable != nil ? 1 : 0
                    }
                    if feed.schedulable == nil && feed.notifiable == nil { other += 1 }
                }
                print("[getFeeds] total=\(feeds.count) quickActivities=\(qa) activities=\(activities) surveys=\(surveys) notifiables=\(notifiables) other=\(other)")
            })
            .do(onSuccess: { [weak self] feeds in self?.feedCompletionStore.remember(feeds: feeds) })
            .handleError()
    }
    
    func getKpiWidgets() -> Single<[KpiWidget]> {
        return self.api.send(request: ApiRequest(serviceRequest: .getKpiWidgets))
            .map { (items: ExcludeInvalid<KpiWidget>) in items.wrappedValue.filter(\.isSupported) }
            // Surface a 404 distinctly (handleError would fold it into a generic repository error):
            // KpiWidgetStore treats it as "no widget for the day" on a cold start.
            .catch { error in
                if (error as? ApiError)?.statusCode == 404 { return .error(KpiWidgetError.endpointNotFound) }
                return .error(error)
            }
            .handleError()
    }
    
    func getTasks(fetchMode: FetchMode) -> Single<[Feed]> {
        return self.api.send(request: ApiRequest(serviceRequest: .getTasks(paginationInfo: fetchMode.paginationInfo)))
            .map { (items: ExcludeInvalid<Feed>) in items.wrappedValue }
            .do(onSuccess: { [weak self] feeds in self?.feedCompletionStore.remember(feeds: feeds) })
            .handleError()
    }
    
    func getTask(taskId: String) -> Single<Feed> {
        return self.api.send(request: ApiRequest(serviceRequest: .getTask(taskId: taskId)))
            .do(onSuccess: { [weak self] feed in self?.feedCompletionStore.remember(feeds: [feed]) })
            .handleError()
    }
    
    func sendQuickActivityResult(quickActivityTaskId: String, quickActivityOption: QuickActivityOption, optionalFlag: Bool) -> Single<QuickActivityResultResponse> {
        let resultData = quickActivityOption.networkResultData.data
        let request = ApiRequest(serviceRequest: .sendTaskResultData(taskId: quickActivityTaskId,
                                                                     resultData: resultData,
                                                                     optionalFlag: optionalFlag))
        let typedRequest: Single<QuickActivityResultResponse> = self.api.send(request: request)
        return typedRequest
            .catch { error in
                // Tolerate empty / non-JSON success bodies (legacy backend behavior pre-FUAM-3037).
                // Only swallow decoding failures; surface real network/server errors.
                if case ApiError.cannotParseData = error {
                    return .just(QuickActivityResultResponse(taskId: nil))
                }
                return .error(error)
            }
            .handleError()
            .do(onSuccess: { [weak self] _ in self?.feedCompletionStore.recordCompletion(taskId: quickActivityTaskId) })
    }

    func sendTaskResult(taskId: String, taskResult: TaskNetworkResult) -> Single<()> {
        var sendRequest = self.api.send(request: ApiRequest(serviceRequest: .sendTaskResultData(taskId: taskId,
                                                                                                resultData: taskResult.data)))
            .handleError()
        if let taskResultFile = taskResult.attachedFile {
            sendRequest = sendRequest.flatMap {
                self.api.send(request: ApiRequest(serviceRequest: .sendTaskResultFile(taskId: taskId, resultFile: taskResultFile)))
                .handleError()
            }
        }
        // FUAM-4568: one of the three task-completion choke points; recorded only once the backend accepted it.
        return sendRequest
            .do(onSuccess: { [weak self] in self?.feedCompletionStore.recordCompletion(taskId: taskId) })
    }
    
    func sendSkipTask(taskId: String) -> Single<()> {
        self.api.send(request: ApiRequest(serviceRequest: .sendSkipTask(taskId: taskId))).handleError()
    }
    
    func delayTask(taskId: String) -> Single<()> {
        return self.api.send(request: ApiRequest(serviceRequest: .delayTask(taskId: taskId)))
            .handleError()
    }
    
    func getDiaryNotes(diaryNote: DiaryNoteItem?, fromChart: Bool) -> Single<[DiaryNoteItem]> {
        return self.api.send(request: ApiRequest(serviceRequest: .getDiaryNotes(diaryNote: diaryNote, fromChart: fromChart)))
            .handleError()
    }
    
    func getDiaryNoteText(noteID: String) -> Single<DiaryNoteItem> {
        return self.api.send(request: ApiRequest(serviceRequest: .getDiaryNoteText(noteId: noteID)))
            .handleError()
    }
    
    func getDiaryNoteAudio(noteID: String) -> Single<DiaryNoteItem> {
        return self.api.send(request: ApiRequest(serviceRequest: .getDiaryNoteAudio(noteId: noteID)))
            .handleError()
    }

    func getMenstrualDiaryNote(noteID: String) -> Single<DiaryNoteItem> {
        return self.api.send(request: ApiRequest(serviceRequest: .getMenstrualDiaryNote(noteId: noteID)))
            .handleError()
    }
    
    func sendDiaryNoteText(diaryNote: DiaryNoteItem, fromChart: Bool) -> Single<DiaryNoteItem> {
        return self.api.send(request: ApiRequest(serviceRequest: .sendDiaryNoteText(diaryItem: diaryNote, fromChart: fromChart)))
            .handleError()
    }

    func sendDiaryNoteAudio(diaryNoteRef: DiaryNoteItem, file: DiaryNoteFile, fromChart: Bool) -> Single<DiaryNoteItem> {
        return self.api.send(request: ApiRequest(serviceRequest:
                .sendDiaryNoteAudio(noteId: diaryNoteRef,
                                    attachment: file,
                                    fromChart: fromChart)))
            .handleError()
    }
    
    func sendDiaryNoteVideo(diaryNoteRef: DiaryNoteItem, file: DiaryNoteFile) -> Single<DiaryNoteItem> {
        return self.api.send(request: ApiRequest(serviceRequest:
                .sendDiaryNoteVideo(noteId: diaryNoteRef,
                                    attachment: file)))
            .handleError()
    }
    
    func sendDiaryNoteEaten(data: DiaryNoteEatenData) -> Single<DiaryNoteItem> {
        return self.api.send(request: ApiRequest(serviceRequest:
                .sendDiaryNoteEaten(data: data)))
            .handleError()
    }

    func sendDiaryNoteMenstrual(data: DiaryNoteMenstrualData) -> Single<DiaryNoteItem> {
        return self.api.send(request: ApiRequest(serviceRequest:
                .sendDiaryNoteMenstrual(data: data)))
            .handleError()
    }
    
    func sendDiaryNoteDoses(doseType: String,
                            date: Date,
                            amount: Double,
                            fromChart: Bool,
                            diaryNote: DiaryNoteItem?) -> Single<DiaryNoteItem> {
        return self.api.send(request: ApiRequest(serviceRequest:
                .sendDiaryNoteDoses(
                    doseType: doseType,
                    date: date,
                    amount: amount,
                    fromChart: fromChart,
                    diaryNote: diaryNote)))
        .handleError()
    }
    
    func sendCombinedDiaryNote(diaryNote: DiaryNoteWeHaveNoticedItem) -> Single<DiaryNoteItem> {
        return self.api.send(request: ApiRequest(serviceRequest:
                .sendCombinedDiaryNote(diaryNote: diaryNote)))
        .handleError()
    }

    func sendDiaryNoteHotFlash(data: DiaryNoteHotFlashData) -> Single<DiaryNoteItem> {
        return self.api.send(request: ApiRequest(serviceRequest:
                .sendDiaryNoteHotFlash(data: data)))
            .handleError()
    }

    func updateDiaryNoteText(diaryNote: DiaryNoteItem) -> Single<()> {
        return self.api.send(request: ApiRequest(serviceRequest: .updateDiaryNoteText(diaryItem: diaryNote)))
            .handleError()
    }
    
    func deleteDiaryNote(noteID: String) -> Single<()> {
        return self.api.send(request: ApiRequest(serviceRequest: .deleteDiaryNote(noteId: noteID)))
            .handleError()
    }
    
    func sendSpyroResults(results: [String: Any]) -> Single<()> {
        return self.api.send(request: ApiRequest(serviceRequest: .sendSpyroResults(results: results)))
            .handleError()
    }
    
    // MARK: - User
    
    var currentUser: User? {
        self.storage.user
    }
    
    var hasActiveFeedCompletion: Bool {
        self.feedCompletionStore.hasActiveCompletion
    }
    
    func recordFeedTaskCompletion(taskId: String) {
        self.feedCompletionStore.recordCompletion(taskId: taskId)
    }
    
    func refreshUser() -> Single<User> {
        return self.api.send(request: ApiRequest(serviceRequest: .getUser))
            .handleError()
            .flatMap { user in self.updateUserTimeZoneIfNeeded(user: user) }
            .flatMap { user in self.updateNotificationRegistrationToken(user: user) }
            .map { self.handleUserInfo($0) }
            .do(onSuccess: { self.saveUser($0) })
            .flatMap { user in self.sanitizePhase().map { user } }
    }
    
    func sendUserInfoParameters(userParameterRequests: [UserInfoParameterRequest]) -> Single<User> {
        let oldUserInfoParameters = self.currentUser?.customData ?? []
        return self.sharedSendUserInfoParameters(userParameterRequests: userParameterRequests)
            .flatMap { user in
                let newUserInfoParameters = user.customData ?? []
                let changedUserInfoParameters = Self.getChangedUserInfoParameters(oldUserInfoParameters: oldUserInfoParameters,
                                                                                  newUserInfoParameters: newUserInfoParameters)
                // The absense of phase could be due to the absense of phases in the study
                // or because of an incoherence. In the former case, we skip the phase logic,
                // while in the latter we rely on the subsequent sanitizePhase method to try
                // to resolve the incoherence
                if let currentUserPhase = self.currentUserPhase, changedUserInfoParameters.count > 0 {
                    var request = Single.just(())
                    for userParameterRequest in changedUserInfoParameters {
                        // Change phase only if the current parameter has a phase index and a not nil and not empty value is set
                        if let phaseIndex = userParameterRequest.phaseIndex, userParameterRequest.value.nilIfEmpty != nil {
                            // Throw an error if phase index cannot be converted to a phase to a phase name
                            if let phase = self.getPhase(forPhaseIndex: phaseIndex) {
                                request = request.flatMap { () in
                                    return self
                                        .updateUserPhase(userPhaseId: currentUserPhase.id)
                                        .flatMap { self.createUserPhase(phaseId: phase.id) }
                                }
                            } else {
                                return Single.error(RepositoryError.remoteServerError)
                            }
                        }
                    }
                    return request
                        .catch { error in self.sanitizePhase().flatMap { Single.error(error) } }
                        .flatMap { self.refreshUser() }
                } else {
                    return Single.just(user)
                }
            }
    }
    
    // MARK: - User Data
    
    func getUserData() -> Single<UserData> {
        return self.api.send(request: ApiRequest(serviceRequest: .getUserData))
            .handleError()
    }
    
    func getUserSettings() -> Single<(UserSettings)> {
        return self.api.send(request: ApiRequest(serviceRequest: .getUserSettings))
            .handleError()
    }
    
    func sendUserSettings(seconds: Int?, notificationTime: Int?) -> Single<()> {
        return self.api.send(request: ApiRequest(serviceRequest: .sendUserSettings(settings: seconds,
                                                                                   notificationTime: notificationTime)))
            .handleError()
    }

    func sendMenstrualUserSettings(hadPeriod3Mo: MenstrualHadPeriod3Mo?,
                                   lastPeriodDate: Date?) -> Single<()> {
        return self.api.send(request: ApiRequest(serviceRequest:
            .sendMenstrualUserSettings(hadPeriod3Mo: hadPeriod3Mo, lastPeriodDate: lastPeriodDate)))
            .handleError()
    }

    // MARK: - Survey
    
    func getSurvey(surveyId: String) -> Single<SurveyGroup> {
        return self.api.send(request: ApiRequest(serviceRequest: .getSurvey(surveyId: surveyId)))
            .handleError()
    }
    
    func sendSurveyTaskResult(surveyTaskId: String, results: [SurveyResult]) -> Single<()> {
        return self.api.send(request: ApiRequest(serviceRequest: .sendSurveyTaskResultData(surveyTaskId: surveyTaskId, results: results)))
            .handleError()
            .do(onSuccess: { [weak self] in self?.feedCompletionStore.recordCompletion(taskId: surveyTaskId) })
    }
    
    // MARK: - Device Data
    
    func sendDeviceData(deviceData: DeviceData) -> Single<()> {
        return self.api.send(request: ApiRequest(serviceRequest: .sendDeviceData(deviceData: deviceData)))
            .handleError()
    }
    
    func getInfoMessages() -> Single<[MessageInfo]> {
        return self.api.send(request: ApiRequest(serviceRequest: .getInfoMessages)).handleError()
    }
    
    // MARK: - Private Methods
    
    private func updateUserTimeZoneIfNeeded(user: User) -> Single<User> {
        let userTimeZoneIdentifier = user.timeZone?.identifier
        let currentTimeZoneIdentifier = TimeZone.current.identifier
        if currentTimeZoneIdentifier != userTimeZoneIdentifier {
            print("Repository - need to update TimeZone. Previous: '\(userTimeZoneIdentifier ?? "")', new: '\(currentTimeZoneIdentifier)'")
            return self.api.send(request: ApiRequest(serviceRequest: .sendUserTimeZone(timeZoneIdentifier: currentTimeZoneIdentifier)))
                .handleError()
                // Update Time zone is ignored, not blocking operation
                .do(onError: { error in print("Repository - error updateUserTimeZoneIfNeeded: \(error.localizedDescription)") })
                .catchAndReturn(user)
        } else {
            return Single.just(user)
        }
    }
    
    func syncUserTimeZoneIfNeeded() -> Single<Void> {
        guard let user = self.storage.user else { return .just(()) }
        return self.updateUserTimeZoneIfNeeded(user: user)
            .do(onSuccess: { updatedUser in
                // Failure falls back to the same cached user: nothing to store
                if updatedUser.timeZone != user.timeZone { self.saveUser(self.handleUserInfo(updatedUser)) }
            })
            .map { _ in () }
    }
    
    private func handleUserInfo(_ user: User) -> User {
        var user = user
        if self.showDefaultUserInfo {
            var customData = user.customData ?? []
            let defaultData = Constants.UserInfo.DefaultUserInfoParameters
            let missingCustomData = defaultData.filter { !customData.contains($0) }
            customData.append(contentsOf: missingCustomData)
            customData.sort { userDataParameter1, userDataParameter2 in
                defaultData.firstIndex(of: userDataParameter1) ?? 0 < defaultData.firstIndex(of: userDataParameter2) ?? 0
            }
            user.customData = customData
        }
        return user
    }
    
    private func updateNotificationRegistrationToken(user: User) -> Single<User> {
        return self.notificationService
            .getRegistrationToken()
            .flatMap { token in
                if let token = token {
                    return self.sendFirebaseToken(token: token)
                } else {
                    return Single.just(user)
                }
            }
            .handleError()
            .do(onError: { error in print("RepositoryImpl - Error while updating notification registration token. Error: \(error)") })
            .catchAndReturn(user)
    }
    
    private func saveUser(_ user: User) {
        self.storage.user = user
    }
    
    private static func getChangedUserInfoParameters(
        oldUserInfoParameters: [UserInfoParameter],
        newUserInfoParameters: [UserInfoParameter]
    ) -> [UserInfoParameter] {
        return newUserInfoParameters.reduce([]) { changedUserInfoParameters, newUserInfoParameter in
            var changedUserInfoParameters = changedUserInfoParameters
            if let oldUserInfoParameter = oldUserInfoParameters
                .first(where: { newUserInfoParameter.identifier == $0.identifier }) {
                if oldUserInfoParameter.value != newUserInfoParameter.value {
                    changedUserInfoParameters.append(newUserInfoParameter)
                }
            } else {
                changedUserInfoParameters.append(newUserInfoParameter)
            }
            return changedUserInfoParameters
        }
    }
    
    private func getPhase(forPhaseIndex phaseIndex: PhaseIndex) -> Phase? {
        guard phaseIndex >= 0, phaseIndex < self.phaseNames.count else {
            return nil
        }
        return self.study?.phases?.getPhase(withName: self.phaseNames[phaseIndex])
    }
    
    private func sharedSendUserInfoParameters(userParameterRequests: [UserInfoParameterRequest]) -> Single<User> {
        return self.api.send(request: ApiRequest(serviceRequest: .sendUserInfoParameters(paramenters: userParameterRequests)))
            .handleError()
            .map { self.handleUserInfo($0) }
            .do(onSuccess: { self.saveUser($0) })
    }
    
    private func createUserPhase(phaseId: String) -> Single<()> {
        return self.api.send(request: ApiRequest(serviceRequest: .createUserPhase(phaseId: phaseId)))
            .handleError()
    }
    
    private func updateUserPhase(userPhaseId: String) -> Single<()> {
        return self.api.send(request: ApiRequest(serviceRequest: .updateUserPhase(userPhaseId: userPhaseId)))
            .handleError()
    }
    
    private func sanitizePhase() -> Single<()> {
        // This is currently super-specific for the Bump study.
        // TODO: Generalize!!!!
        // If the delivery date is set, but we are in 'Pre-delivery' phase,
        // remove the post-delivery entry from custom data.
        let deliveryDateUserInfoParameter = self.currentUser?.customData?
            .first(where: { $0.identifier == Constants.UserInfo.PostDeliveryParameterIdentifier })
        if self.currentPhaseIndex == Constants.UserInfo.PreDeliveryPhaseIndex,
           deliveryDateUserInfoParameter?.value.nilIfEmpty != nil {
            let userParameterRequests: [UserInfoParameterRequest] = (self.currentUser?.customData ?? [])
                .reduce([]) { userParameterRequests, userInfoParameter in
                    var userParameterRequests = userParameterRequests
                    if userInfoParameter.identifier != Constants.UserInfo.PostDeliveryParameterIdentifier {
                        userParameterRequests.append(UserInfoParameterRequest(parameter: userInfoParameter,
                                                                              value: userInfoParameter.value))
                    }
                return userParameterRequests
            }
            return self.sharedSendUserInfoParameters(userParameterRequests: userParameterRequests)
                .toVoid()
                .do(onSuccess: { debugPrint("Repository - Phase Sanitization Successful") })
                .do(onError: { error in debugPrint("Repository - Phase Sanitization Failed. Error: \(error.localizedDescription)") })
                .catchAndReturn(())
        } else {
            return Single.just(())
                .do(onSuccess: { debugPrint("Repository - Phase Sanitization Not Needed") })
        }
    }
}

extension RepositoryImpl: NotificationTokenDelegate {
    func registerNotificationToken(token: String) {
        if self.isLoggedIn {
            self.sendFirebaseToken(token: token)
                .subscribe { _ in
                    print("RepositoryImpl - Sent Registration Token to server due to token update")
                } onFailure: { error in
                    print("RepositoryImpl - Error while sending Registration Token to server due to token update. Error: \(error)")
                }.disposed(by: self.disposeBag)
        }
    }
}

// MARK: - HealthManagerNetworkDelegate

extension RepositoryImpl: HealthManagerNetworkDelegate {
    func uploadHealthNetworkData(_ healthNetworkData: HealthNetworkData, source: String) -> Single<()> {
        return self.api.send(request: ApiRequest(serviceRequest: .sendHealthData(healthData: healthNetworkData, source: source)))
            .catch { error in
                // FUAM-3945: recognise the server's payload cap HERE, while the status code still
                // exists — `handleError` collapses `ApiError` into `RepositoryError`, which has
                // none, and the chunk walk would then see a generic server error and retry the
                // identical oversize chunk on every sequence for ever. As an oversize signal it
                // bisects the chunk's time window instead.
                if let apiError = error as? ApiError, apiError.httpStatusCode == 413 {
                    return Single.error(HealthSampleUploaderError.uploadPayloadTooLarge)
                }
                return Single.error(error)
            }
            .handleError()
            .catch { error in
                if let uploaderError = error as? HealthSampleUploaderError {
                    return Single.error(uploaderError)
                }
                guard let repositoryError = error as? RepositoryError else {
                    assertionFailure("Unexpected error type")
                    return Single.error(error)
                }
                switch repositoryError {
                case .connectivityError: return Single.error(HealthSampleUploaderError.uploadConnectivityError)
                default: return Single.error(HealthSampleUploaderError.uploadServerError(underlyingError: error))
                }
            }
    }
}

// MARK: - HealthManagerClearanceDelegate

extension RepositoryImpl: HealthManagerClearanceDelegate {
    var healthManagerCanRun: Bool {
        // FUAM-3844: hosts may declare (via Info.plist) that the study does not gate
        // HealthKit collection on an opt-in consent card. Collection still requires a session.
        if HostAppConfig.healthKitIgnoresOptInConsent { return self.isLoggedIn }
        return self.currentUser?.getHasAgreedTo(systemPermission: .health) ?? false
    }

    /// The participant's **study join day**: start of day in the participant's timezone,
    /// derived per the backend's `days_in_study`. Feeds `BackfillLowerBound`, the single lower
    /// bound for HealthKit/SensorKit backfill and hard consent gate for record timestamps.
    /// Satisfies both `HealthSampleUploadManagerClearanceDelegate` and
    /// `SensorSampleUploadManagerClearanceDelegate` (the member name is kept for API stability).
    ///
    /// `days_in_study` is the only source (FUAM-3945): it mirrors the backend's own arithmetic
    /// at the same day granularity as its `retrieved_at >= on_boarding_completed_at.beginning_of_day`
    /// read filter. `user_study_phases.start_at` was the primary source in FUAM-3841 and is
    /// deliberately no longer consulted — a phase can start before the consent moment, which
    /// would move the bound earlier and leak pre-consent data.
    ///
    /// Staleness fail-safe: a cached `days_in_study` going stale while the calendar advances
    /// (or a past `end_of_study_at`, which freezes it) makes the derived join day drift *later*,
    /// so the failure mode is under-fetching, never a pre-consent leak.
    /// Device-clock fail-safe (FUAM-3964): the join day is derived from `ServerClock.now()` — the
    /// device clock corrected by the offset learnt from the backend's `Date` response header — not
    /// from a raw `Date()`. Moving the device clock therefore cannot move the participant's join
    /// day in either direction. This replaces `BackfillClock`'s monotonic high-water mark, which
    /// only protected the backward direction and pinned the bound in the future after a forward
    /// jump. With no offset ever stored (first launch, offline) it degrades to `Date()`.
    var enrollmentDate: Date? {
        guard let user = self.currentUser else { return nil }
        return Self.enrollmentDate(fromDaysInStudy: user.daysInStudy,
                                   now: ServerClock.now(analytics: self.analyticsService),
                                   calendar: Self.enrollmentCalendar(userTimeZone: user.timeZone))
    }

    /// The BACKEND-authoritative `user.time_zone` (FUAM-3945 AC2 revised): the calendar every
    /// SensorKit window and HealthKit historical chunk boundary is computed in — the same
    /// authority the adherence chart buckets rows with, and one that does not move when the
    /// participant travels. Satisfies both clearance-delegate protocols.
    var participantTimeZone: TimeZone? {
        return self.currentUser?.timeZone
    }

    /// FUAM-3841 (final review): the backend computes `days_in_study` in the USER's timezone,
    /// so the derived day boundary must use it too — `Calendar.current` (device tz) can shift
    /// the enrollment day by one when they differ.
    ///
    /// FUAM-3945 round 2 (review F2): a missing `user.time_zone` falls back to UTC — the SAME
    /// fallback the window partition uses — never to the device timezone. The consent bound and
    /// the grid must share one day-boundary authority (AC2): a device-tz bound made the join
    /// sliver window, hence its batch anchor, a function of the handset, and east of UTC it sat
    /// up to ~14h below the UTC join-day floor. The tz-less condition is already reported once
    /// per launch by the planner's `sensor_tz_fallback` (same trigger, same launch).
    static func enrollmentCalendar(userTimeZone: TimeZone?) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = userTimeZone ?? TimeZone(identifier: "UTC")!
        return calendar
    }

    /// Backend semantics: `days_in_study` is 1 ON the join day
    /// (`(end_date - onboarding_date).to_i + 1`), so the join day = startOfDay(today)
    /// minus (daysInStudy - 1) days. `daysInStudy <= 0` is not a valid enrolled state (the
    /// backend returns 0 when there is no usable consent): return `nil`, which makes every
    /// caller forward-only — never a legacy history window (FUAM-3945).
    static func enrollmentDate(fromDaysInStudy daysInStudy: Int,
                               now: Date = Date(),
                               calendar: Calendar = .current) -> Date? {
        guard daysInStudy > 0 else { return nil }
        return calendar.date(byAdding: .day, value: -(daysInStudy - 1), to: calendar.startOfDay(for: now))
    }
}

// MARK: - Extension(PrimitiveSequence)

fileprivate extension PrimitiveSequence where Trait == SingleTrait {
    func handleError(debugMode: Bool = false) -> Single<Element> {
        return self.handleServerError(debugMode: debugMode)
    }
    
    func handleServerError(debugMode: Bool = false) -> Single<Element> {
        return self.catch({ (error) -> Single<Element> in
            if let error = error as? ApiError {
                if debugMode {
                    return Single.error(error.repositoryErrorDebugMode)
                } else {
                    return Single.error(error.repositoryError)
                }
            }
            return Single.error(error)
        })
    }
    
    func logServerError(excludingExpectedErrorCodes expectedErrorCodes: [Int] = [],
                        analyticsService: AnalyticsService) -> Single<Element> {
        return self.do(onError: { error in
            if let error = error as? ApiError,
               nil == error.repositoryError.getFirstServerError(forExpectedStatusCodes: expectedErrorCodes) {
                analyticsService.track(event: .serverError(apiError: error))
            }
        })
    }
}

// MARK: - InitializableService

extension RepositoryImpl: InitializableService {
    func initialize() -> Single<()> {
        
        var requests = Single<()>.zip([self.fetchGlobalConfig(), self.fetchStudy()]).toVoid()
        
        if self.isLoggedIn {
            requests = requests.flatMap {
                self.refreshUser()
                    .toVoid()
                    .catchAndReturn(())
            }
        }
        
        return requests
            .do(onSuccess: { self.isInitialized = true })
    }
}

// MARK: - Extension (Error)

fileprivate extension Error {
    
    // Assumes RepositoryError
    func getFirstServerError(forExpectedStatusCodes statusCodes: [Int]) -> Int? {
        if let repositoryError = self as? RepositoryError {
            switch repositoryError {
            case let .serverErrorSpecific(error):
                if let error = error as? ResponseError {
                    return error.getFirstErrorMatching(errorCodes: statusCodes)
                }
            default: return nil
            }
        }
        return nil
    }
}

/// Internal rather than fileprivate purely so a spec can execute it: it is the discriminator the
/// 413 -> `uploadPayloadTooLarge` mapping above branches on, and that mapping is what stops the
/// chunk walk retrying an oversize chunk for ever.
extension ApiError {
    /// The HTTP status, where the case carries one. `RepositoryError` drops it, so anything that
    /// has to branch on a status code (FUAM-3945: 413, the health payload cap) must read it here.
    var httpStatusCode: Int? {
        switch self {
        case .connectivity, .network: return nil
        case let .cannotParseData(_, _, statusCode, _),
             let .unexpectedError(_, _, statusCode, _),
             let .expectedError(_, _, statusCode, _, _),
             let .userUnauthorized(_, _, statusCode, _): return statusCode
        }
    }
}

fileprivate extension ApiError {

    var repositoryError: RepositoryError {
        switch self {
        case .cannotParseData: return RepositoryError.remoteServerError
        case .network: return RepositoryError.remoteServerError
        case .connectivity: return RepositoryError.connectivityError
        case .unexpectedError: return RepositoryError.remoteServerError
        case let .expectedError(_, _, _, _, parsedError): return RepositoryError.serverErrorSpecific(error: parsedError)
        case .userUnauthorized: return RepositoryError.userNotLoggedIn
        }
    }
    var repositoryErrorDebugMode: RepositoryError {
        guard let nsError = self.nsError else {
            return self.repositoryError
        }
        switch self {
        case .cannotParseData: return RepositoryError.debugError(error: nsError)
        case .network: return RepositoryError.debugError(error: nsError)
        case .connectivity: return RepositoryError.debugError(error: nsError)
        case .unexpectedError: return RepositoryError.debugError(error: nsError)
        case let .expectedError(_, _, _, _, parsedError): return RepositoryError.serverErrorSpecific(error: parsedError)
        case .userUnauthorized: return RepositoryError.debugError(error: nsError)
        }
    }
}

// MARK: - Extension (FetchMode)

fileprivate extension FetchMode {
    var paginationInfo: PaginationInfo? {
        switch self {
        case .refresh(let pageSize):
            if let pageSize = pageSize {
                return PaginationInfo(pageSize: pageSize, pageIndex: 0)
            } else {
                return nil
            }
        case .append(let paginationInfo): return paginationInfo
        }
    }
}

/// Use the dedicated API case .sendSensorKitData to upload SensorKit batches.
/// The payload shape is provided by SensorNetworkBridge:
///   ["sensor": "<sensor_name>", "records": [[...], ...]]
extension RepositoryImpl: SensorKitManagerNetworkDelegate {
    func uploadSensorNetworkData(_ data: [String: Any], source: String) -> Single<()> {
        // NOTE: `source` is ignored here because DefaultService.sendSensorKitData
        // enforces "sensor_kit" as the source.
        return self.api
            .send(request: ApiRequest(serviceRequest: .sendSensorKitData(sensorData: data)))
            .catch { error in
                // FUAM-3945 round 5 (AC6): recognise a PERMANENT server rejection here, while
                // the status code still exists — same rationale as the 413 mapping in
                // `uploadHealthNetworkData` above. Without the marker the drain path cannot
                // tell a validation rejection from a network outage and retries the identical
                // payload for the life of the install.
                if let apiError = error as? ApiError,
                   let statusCode = apiError.httpStatusCode,
                   SensorUploadError.permanentRejectionStatusCodes.contains(statusCode) {
                    return Single.error(SensorUploadError.permanentlyRejected(statusCode: statusCode))
                }
                return Single.error(error)
            }
            .handleError() // visible if this extension stays in RepositoryImpl.swift
    }
}

// MARK: - SensorKitManagerClearanceDelegate

/// Gate SensorKit uploads based on user consent for SensorKit permission.
extension RepositoryImpl: SensorKitManagerClearanceDelegate {

    /// FUAM-4516: the backend user id the SensorKit queue stamps its batches with.
    var participantId: String? {
        return self.currentUser?.id
    }

    var sensorManagerCanRun: Bool {
        // Must be logged in AND have SensorKit consent
        guard self.isLoggedIn else { return false }

        // FUAM-3844: hosts may declare (via Info.plist) that the study does not gate
        // SensorKit collection on an opt-in consent card. Per-sensor OS authorization is
        // still checked downstream (SensorSampleUploadManager skips non-authorized sensors).
        if HostAppConfig.sensorKitIgnoresOptInConsent { return true }

        // Reuse the same consent mechanism, but check `.sensorKit`
        return self.currentUser?.getHasAgreedTo(systemPermission: .sensorKit) ?? false
    }
}
