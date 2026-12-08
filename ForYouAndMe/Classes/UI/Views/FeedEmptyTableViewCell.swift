//
//  FeedEmptyTableViewCell.swift
//  ForYouAndMe
//
//  FUAM-4315 (D16): the empty-feed element as a list row, shown below the KPI widget when the feed
//  has no items. FUAM-4568: hosts `FeedEmptyStateView` with 24 margins; also the whole empty Feed,
//  where `minimumHeight` makes the row fill the visible area with the element centred.
//

import UIKit
import PureLayout

final class FeedEmptyTableViewCell: UITableViewCell {

    private let stateView = FeedEmptyStateView()
    private var minimumHeightConstraint: NSLayoutConstraint?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        self.selectionStyle = .none
        self.backgroundColor = .clear
        self.contentView.backgroundColor = .clear

        self.contentView.addSubview(self.stateView)
        self.stateView.autoPinEdge(toSuperviewEdge: .leading, withInset: 24.0)
        self.stateView.autoPinEdge(toSuperviewEdge: .trailing, withInset: 24.0)
        self.stateView.autoPinEdge(toSuperviewEdge: .top, withInset: 24.0, relation: .greaterThanOrEqual)
        self.stateView.autoPinEdge(toSuperviewEdge: .bottom, withInset: 24.0, relation: .greaterThanOrEqual)
        self.stateView.autoAlignAxis(toSuperviewAxis: .horizontal)
        // Plain anchor, not PureLayout: `autoSetDimension` would turn off the content view's autoresizing
        // mask and detach it from the cell width. Below required so it never fights UIKit's row height.
        let minimumHeight = self.contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: 0.0)
        minimumHeight.priority = UILayoutPriority(999)
        minimumHeight.isActive = true
        self.minimumHeightConstraint = minimumHeight
        self.stateView.display(state: .nothingYet)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func display(state: FeedEmptyState, minimumHeight: CGFloat = 0.0) {
        self.stateView.display(state: state)
        self.update(minimumHeight: minimumHeight)
    }
    
    func update(minimumHeight: CGFloat) {
        self.minimumHeightConstraint?.constant = minimumHeight
    }
}
