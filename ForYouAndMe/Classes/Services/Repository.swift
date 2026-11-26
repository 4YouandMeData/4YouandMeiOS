//
//  Repository.swift
//  ForYouAndMe
//
//  Created by Leonardo Passeri on 24/04/2020.
//  Copyright © 2020 Balzo srl. All rights reserved.
//

import UIKit
import RxSwift

enum RepositoryError: LocalizedError {
    // Authentication
    case userNotLoggedIn
    
    // Server
    case remoteServerError
    case serverErrorSpecific(error: Any)
    
    // Login
    case missingPhoneNumber
    case wrongPhoneValidationCode
    
    // Onboarding
    case wrongEmailValidationCode
    
    // Shared
    case connectivityError
    case genericError
    
    // Debug Only - To be used only when showing full error details to the
    // user is really necessary (e.g. when Apple reviewers have unreproducable issues)
    case debugError(error: NSError)
}

enum FetchMode {
    case refresh(pageSize: Int?)
    case append(paginationInfo: PaginationInfo)
}

struct PaginationInfo {
    let pageSize: Int
    let pageIndex: Int
}

protocol Repository: AnyObject {
    // Authentication
    var accessToken: String? { get }
    var isLoggedIn: Bool { get }
    var isPinCodeLogin: Bool? { get }
    var currentPhaseIndex: PhaseIndex? { get }
    var currentUserPhase: UserPhase? { get }
    var phaseNames: [String] { get }
    func logOut()
    func submitPhoneNumber(phoneNumber: String) -> Single<()>
    func verifyPhoneNumber(phoneNumber: String, validationCode: String) -> Single<User>
    func emailLogin(email: String) -> Single<User>
#if TERRA
    func getTerraToken() -> Single<TerraTokenResponse>
#endif
    
    // Onboarding Section
    func submitProfilingOption(questionId: String, optionId: Int) -> Single<()>
    // Screening Section
    func getScreeningSection() -> Single<ScreeningSection>
    // Informed Consent Section
    func getInformedConsentSection() -> Single<InformedConsentSection>
    func getOnboardingQuestionsSection() -> Single <OnboardingQuestionsSection>
    // Consent Section
    func getConsentSection() -> Single<ConsentSection>
    // Opt In Section
    func getOptInSection() -> Single<OptInSection>
    func sendOptInPermission(permission: OptInPermission, granted: Bool) -> Single<()>
    // User Consent Section
    func getUserConsentSection() -> Single<ConsentUserDataSection>
    func submitEmail(email: String) -> Single<()>
    func verifyEmail(validationCode: String) -> Single<()>
    func resendConfirmationEmail() -> Single<()>
    func sendUserData(userConsentData: UserConsentData) -> Single<UserConsent>
    func sendUserDataForMinor(consentId: String, userConsentData: UserConsentData) -> Single<()>
    func sendWalkthroughDone() -> Single<()>
    func notifyOnboardingCompleted() -> Single<()>
    // Integration Section
    func getIntegrationSection() -> Single<IntegrationSection>
    
    // Tasks
    func getFeeds(fetchMode: FetchMode) -> Single<[Feed]>
    func getTasks(fetchMode: FetchMode) -> Single<[Feed]>
    // KPI widgets (FUAM-4315): supported types only
    func getKpiWidgets() -> Single<[KpiWidget]>
    func getTask(taskId: String) -> Single<Feed>
    func sendQuickActivityResult(quickActivityTaskId: String, quickActivityOption: QuickActivityOption, optionalFlag: Bool) -> Single<QuickActivityResultResponse>
    func sendSkipTask(taskId: String) -> Single<()>
    func sendTaskResult(taskId: String, taskResult: TaskNetworkResult) -> Single<()>
    func delayTask(taskId: String) -> Single<()>
    func getDiaryNotes(diaryNote: DiaryNoteItem?, fromChart: Bool) -> Single<[DiaryNoteItem]>
    func getDiaryNoteText(noteID: String) -> Single<DiaryNoteItem>
    func getDiaryNoteAudio(noteID: String) -> Single<DiaryNoteItem>
    /// FUAM-2934 — Show a menstrual series anchor: the returned item carries
    /// `seriesMeta` and `seriesEntries` (all members of the period).
    func getMenstrualDiaryNote(noteID: String) -> Single<DiaryNoteItem>
    // FUAM-4255 — An emoji picked before the note exists travels on `diaryNote.feedbackTagToSet`,
    // encoded straight into this CREATE request; there is no separate create-then-attach call.
    func sendDiaryNoteText(diaryNote: DiaryNoteItem, fromChart: Bool) -> Single<DiaryNoteItem>
    func sendDiaryNoteAudio(diaryNoteRef: DiaryNoteItem, file: DiaryNoteFile, fromChart: Bool) -> Single<DiaryNoteItem>
    func sendDiaryNoteVideo(diaryNoteRef: DiaryNoteItem, file: DiaryNoteFile) -> Single<DiaryNoteItem>
    func sendDiaryNoteEaten(data: DiaryNoteEatenData) -> Single<DiaryNoteItem>
    func sendDiaryNoteMenstrual(data: DiaryNoteMenstrualData) -> Single<DiaryNoteItem>
    func sendDiaryNoteDoses(doseType: String,
                            date: Date,
                            amount: Double,
                            fromChart: Bool,
                            diaryNote: DiaryNoteItem?) -> Single<DiaryNoteItem>
    func sendDiaryNoteHotFlash(data: DiaryNoteHotFlashData) -> Single<DiaryNoteItem>
    func sendCombinedDiaryNote(diaryNote: DiaryNoteWeHaveNoticedItem) -> Single<DiaryNoteItem>
    func updateDiaryNoteText(diaryNote: DiaryNoteItem) -> Single<()>
    func deleteDiaryNote(noteID: String) -> Single<()>
    func sendSpyroResults(results: [String: Any]) -> Single<()>
    // User
    var currentUser: User? { get }
    /// FUAM-4568: this device recorded a completed task that has not expired yet (empty Feed state A).
    var hasActiveFeedCompletion: Bool { get }
    /// FUAM-4568: records a completion the backend confirmed outside the task-result sends (Camcog web view).
    func recordFeedTaskCompletion(taskId: String)
    func refreshUser() -> Single<User>
    /// PATCHes the device timezone when it differs from the cached user's; errors are swallowed (FUAM-4535)
    func syncUserTimeZoneIfNeeded() -> Single<Void>
    func sendUserInfoParameters(userParameterRequests: [UserInfoParameterRequest]) -> Single<User>
    // User Data
    func getUserData() -> Single<UserData>
    func getUserSettings() -> Single<UserSettings>
    func sendUserSettings(seconds: Int?, notificationTime: Int?) -> Single<()>
    /// FUAM-2937 / FUAM-2936: PATCH only the menstrual baseline fields.
    func sendMenstrualUserSettings(hadPeriod3Mo: MenstrualHadPeriod3Mo?,
                                   lastPeriodDate: Date?) -> Single<()>

    // Survey
    func getSurvey(surveyId: String) -> Single<SurveyGroup>
    func sendSurveyTaskResult(surveyTaskId: String, results: [SurveyResult]) -> Single<()>
    // StudyInfo
    func getStudyInfoSection() -> Single<StudyInfoSection>
    // Device Data
    func sendDeviceData(deviceData: DeviceData) -> Single<()>
    // Info Messages
    func getInfoMessages() -> Single<[MessageInfo]>
}
