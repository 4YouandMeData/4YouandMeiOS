//
//  CamcogSectionCoordinator.swift
//  ForYouAndMe
//
//  Created by Giuseppe Lapenta on 09/10/2020.
//

import Foundation
import RxSwift

class CamcogSectionCoordinator: NSObject, PagedActivitySectionCoordinator {
    
    // MARK: - Coordinator
    var hidesBottomBarWhenPushed: Bool = false
    
    // MARK: - PagedSectionCoordinator
    var addAbortOnboardingButton: Bool = false
    
    // MARK: - ActivitySectionCoordinator
    let completionCallback: NotificationCallback
    let taskIdentifier: String
    let navigator: AppNavigator
    let repository: Repository
    let disposeBag = DisposeBag()
    
    // MARK: - PagedActivitySectionCoordinator
    weak var activitySectionViewController: ActivitySectionViewController?
    let pagedSectionData: PagedSectionData
    var currentlyRescheduledTimes: Int
    var maxRescheduleTimes: Int
    var coreViewController: UIViewController? { self.getCamCogViewController() }
    
    init(withTask task: Feed,
         activity: Activity,
         completionCallback: @escaping NotificationCallback,
         navigator: AppNavigator = Services.shared.navigator,
         repository: Repository = Services.shared.repository) {
        self.taskIdentifier = task.id
        self.pagedSectionData = activity.pagedSectionData
        self.currentlyRescheduledTimes = task.rescheduledTimes ?? 0
        self.maxRescheduleTimes = activity.rescheduleTimes ?? 0
        self.completionCallback = completionCallback
        self.navigator = navigator
        self.repository = repository
        super.init()
    }
    
    deinit {
        print("CamcogSectionCoordinator - deinit")
    }
    
    // MARK: - Public Methods
    
    /// The backend completed the task inside the web view; no task-result send runs for Camcog, so the
    /// empty-Feed completion record (FUAM-4568) is written here.
    func handleTaskCompleted() {
        self.repository.recordFeedTaskCompletion(taskId: self.taskIdentifier)
        self.showSuccessPage()
    }
    
    private func getCamCogViewController() -> UIViewController {
        
        let url = URL(string: "\(Constants.Network.BaseUrl)/camcog/tasks/\(self.taskIdentifier)")!
        return ReactiveAuthWebViewController(withTitle: "",
                                             url: url,
                                             allowBackwardNavigation: false,
                                             onSuccessCallback: { [weak self] _ in
                                                self?.handleTaskCompleted()
                                             }, onFailureCallback: { [weak self] _ in
                                                self?.completionCallback()
                                             })
    }
}
