//
//  FeedEmptyView.swift
//  ForYouAndMe
//
//  Created by Leonardo Passeri on 24/07/2020.
//
//  FUAM-4568 (FUAM-4124): the empty-Feed element, an empty state (not a feed card: no shadow, not
//  selectable) with title, body and an optional pull-to-refresh row, in two states with their own
//  study strings. `FeedEmptyView` centres it as the table background; `FeedEmptyTableViewCell`
//  shows it below the KPI widget.
//

import UIKit
import PureLayout

enum FeedEmptyState: Equatable {
    /// The participant completed a task that has not expired yet.
    case allCaughtUp
    case nothingYet

    init(hasActiveCompletion: Bool) {
        self = hasActiveCompletion ? .allCaughtUp : .nothingYet
    }

    var titleKey: StringKey { self == .allCaughtUp ? .tabFeedCompletedTitle : .tabFeedEmptyTitle }
    var bodyKey: StringKey { self == .allCaughtUp ? .tabFeedCompletedSubtitle : .tabFeedEmptySubtitle }
    var refreshKey: StringKey { self == .allCaughtUp ? .tabFeedCompletedRefresh : .tabFeedEmptyRefresh }

    /// Uppercased by design; a missing or blank string shows the key name (anticipates FUAM-4564).
    var title: String { Self.text(forKey: self.titleKey).localizedUppercase }
    var body: String { Self.text(forKey: self.bodyKey) }
    /// nil when missing or blank: the whole refresh row is hidden.
    var refresh: String? { Self.optionalText(forKey: self.refreshKey) }

    private static func text(forKey key: StringKey) -> String {
        return self.optionalText(forKey: key) ?? key.rawValue
    }

    private static func optionalText(forKey key: StringKey) -> String? {
        let text = StringsProvider.string(forKey: key)
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }
}

final class FeedEmptyStateView: UIView {

    /// Dynamic Type grows the design sizes up to this factor (FUAM-3857 capping).
    static let maximumScale: CGFloat = 1.5

    private let titleLabel = UILabel()
    private let bodyLabel = UILabel()
    private let refreshLabel = UILabel()
    private let refreshRow = UIView()
    private var state: FeedEmptyState = .nothingYet

    init() {
        super.init(frame: .zero)
        self.backgroundColor = ColorPalette.color(withType: .secondary)
        self.layer.cornerRadius = 4.0

        let stackView = UIStackView(arrangedSubviews: [self.titleLabel, self.bodyLabel, self.refreshRow])
        stackView.axis = .vertical
        stackView.spacing = 16.0
        self.addSubview(stackView)
        stackView.autoPinEdgesToSuperviewEdges(with: UIEdgeInsets(top: 16.0, left: 16.0, bottom: 16.0, right: 16.0))

        let iconView = UIImageView(image: ImagePalette.templateImage(withName: .arrowDownCircle))
        iconView.tintColor = ColorPalette.color(withType: .primaryMenu)
        iconView.contentMode = .scaleAspectFit
        iconView.autoSetDimensions(to: CGSize(width: 16.0, height: 16.0))
        let rowStack = UIStackView(arrangedSubviews: [iconView, self.refreshLabel])
        rowStack.axis = .horizontal
        rowStack.alignment = .center
        rowStack.spacing = 8.0
        self.refreshRow.addSubview(rowStack)
        rowStack.autoPinEdge(toSuperviewEdge: .top)
        rowStack.autoPinEdge(toSuperviewEdge: .bottom)
        rowStack.autoAlignAxis(toSuperviewAxis: .vertical)
        rowStack.autoPinEdge(toSuperviewEdge: .leading, withInset: 0.0, relation: .greaterThanOrEqual)
        rowStack.autoPinEdge(toSuperviewEdge: .trailing, withInset: 0.0, relation: .greaterThanOrEqual)

        [self.titleLabel, self.bodyLabel, self.refreshLabel].forEach { $0.numberOfLines = 0 }
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func display(state: FeedEmptyState) {
        self.state = state
        self.titleLabel.attributedText = Self.attributed(state.title, font: Self.font(size: 15.0, bold: true),
                                                         lineHeight: 1.35, color: .gradientPrimaryEnd)
        self.bodyLabel.attributedText = Self.attributed(state.body, font: Self.font(size: 12.0, bold: false),
                                                        lineHeight: 1.3, color: .primaryText)
        if let refresh = state.refresh {
            self.refreshLabel.attributedText = Self.attributed(refresh, font: Self.font(size: 10.0, bold: false),
                                                               lineHeight: 1.8, color: .primaryMenu)
        }
        // A hidden arranged subview also drops the stack spacing above it.
        self.refreshRow.isHidden = state.refresh == nil
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.preferredContentSizeCategory != self.traitCollection.preferredContentSizeCategory {
            self.display(state: self.state)
        }
    }

    /// The study's `.paragraphBold` font at the design size, bold for the title, with capped Dynamic Type.
    /// System font (no study font): explicit weights, bold and semibold as designed, since adding the bold
    /// trait to a semibold system font yields a lighter face. Study font: its family, bold via the trait.
    static func font(size: CGFloat, bold: Bool) -> UIFont {
        var font = FontPalette.baseFont(forStyle: .paragraphBold).withSize(size)
        if font.familyName == UIFont.systemFont(ofSize: size).familyName {
            font = UIFont.systemFont(ofSize: size, weight: bold ? .bold : .semibold)
        } else if bold, let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.traitBold)) {
            font = UIFont(descriptor: descriptor, size: size)
        }
        return UIFontMetrics.default.scaledFont(for: font, maximumPointSize: size * self.maximumScale)
    }

    /// `lineHeight` is the Figma ratio to the point size.
    private static func attributed(_ text: String,
                                   font: UIFont,
                                   lineHeight: CGFloat,
                                   color: ColorType) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let height = (lineHeight * font.pointSize).rounded()
        style.minimumLineHeight = height
        style.maximumLineHeight = height
        // A fixed line height puts the glyphs at the bottom of the line; Figma centres them. This offset
        // re-centres them, so the refresh text lines up with its icon.
        return NSAttributedString(string: text, attributes: [
            .baselineOffset: (height - font.lineHeight) / 4.0,
            .font: font,
            .foregroundColor: ColorPalette.color(withType: color),
            .paragraphStyle: style
        ])
    }
}

/// Table background for an empty Feed: the element vertically centred below the table header.
class FeedEmptyView: UIView {

    private let stateView = FeedEmptyStateView()

    init(withTopOffset topOffset: CGFloat) {
        super.init(frame: .zero)
        // Backdrop unchanged from before FUAM-4568 (secondary_color), by decision; the list-row variant is clear.
        self.backgroundColor = ColorPalette.color(withType: .secondary)

        let availableArea = UIView()
        self.addSubview(availableArea)
        availableArea.autoPinEdgesToSuperviewEdges(with: UIEdgeInsets(top: topOffset, left: 0.0, bottom: 0.0, right: 0.0))

        availableArea.addSubview(self.stateView)
        self.stateView.autoPinEdge(toSuperviewEdge: .leading, withInset: 24.0)
        self.stateView.autoPinEdge(toSuperviewEdge: .trailing, withInset: 24.0)
        // Centred when it fits; a very tall element (long copy, large text) stays 24 below the header instead.
        NSLayoutConstraint.autoSetPriority(.defaultHigh) {
            self.stateView.autoAlignAxis(toSuperviewAxis: .horizontal)
        }
        self.stateView.autoPinEdge(toSuperviewEdge: .top, withInset: 24.0, relation: .greaterThanOrEqual)
        self.display(state: .nothingYet)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func display(state: FeedEmptyState) {
        self.stateView.display(state: state)
    }
}
