//
//  FeedEmptyTableViewCell.swift
//  ForYouAndMe
//
//  FUAM-4315 (D16): the empty-feed element as a list row, shown below the KPI widget when the feed
//  has no items. FUAM-4568: hosts the same `FeedEmptyStateView` as the background `FeedEmptyView`,
//  top-aligned with 24 margins.
//

import UIKit
import PureLayout

final class FeedEmptyTableViewCell: UITableViewCell {

    private let stateView = FeedEmptyStateView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        self.selectionStyle = .none
        self.backgroundColor = .clear
        self.contentView.backgroundColor = .clear

        self.contentView.addSubview(self.stateView)
        self.stateView.autoPinEdgesToSuperviewEdges(with: UIEdgeInsets(top: 24.0, left: 24.0, bottom: 24.0, right: 24.0))
        self.stateView.display(state: .nothingYet)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func display(state: FeedEmptyState) {
        self.stateView.display(state: state)
    }
}
