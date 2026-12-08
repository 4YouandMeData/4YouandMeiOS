//
//  FeedEmptyView.swift
//  ForYouAndMe
//
//  Created by Leonardo Passeri on 24/07/2020.
//
//  FUAM-4568 (FUAM-4124): the empty-Feed element, an empty state (not a feed card: no shadow, not
//  selectable) with title, body and an optional pull-to-refresh row, in two states with their own
//  study strings. `FeedEmptyTableViewCell` shows it as a Feed row, alone or below the KPI widget.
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

    private let titleLabel = UILabel()
    private let bodyLabel = UILabel()
    private let refreshLabel = UILabel()
    private let refreshRow = UIView()
    private var iconConstraints: [NSLayoutConstraint] = []
    private var state: FeedEmptyState = .nothingYet

    init() {
        super.init(frame: .zero)
        self.backgroundColor = ColorPalette.color(withType: .secondary)
        self.layer.cornerRadius = 8.0 // as the feed cards

        let stackView = UIStackView(arrangedSubviews: [self.titleLabel, self.bodyLabel, self.refreshRow])
        stackView.axis = .vertical
        stackView.spacing = 16.0
        self.addSubview(stackView)
        stackView.autoPinEdgesToSuperviewEdges(with: UIEdgeInsets(top: 16.0, left: 16.0, bottom: 16.0, right: 16.0))

        let iconView = UIImageView(image: ImagePalette.templateImage(withName: .arrowDownCircle))
        iconView.tintColor = ColorPalette.color(withType: .primaryMenu)
        iconView.contentMode = .scaleAspectFit
        self.iconConstraints = iconView.autoSetDimensions(to: CGSize(width: 18.0, height: 18.0))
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
        self.titleLabel.attributedText = Self.attributed(state.title, font: Self.font(size: 16.0, bold: true),
                                                         lineHeight: 1.35, color: .gradientPrimaryEnd)
        self.bodyLabel.attributedText = Self.attributed(state.body, font: Self.font(size: 13.0, bold: false),
                                                        lineHeight: 1.3, color: .primaryText)
        if let refresh = state.refresh {
            self.refreshLabel.attributedText = Self.attributed(refresh, font: Self.font(size: 11.0, bold: false),
                                                               lineHeight: 1.8, color: .primaryMenu)
        }
        // 18 pt at the default size, scaled like the refresh text (no cap).
        self.iconConstraints.forEach { $0.constant = UIFontMetrics.default.scaledValue(for: 18.0) }
        // A hidden arranged subview also drops the stack spacing above it.
        self.refreshRow.isHidden = state.refresh == nil
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.preferredContentSizeCategory != self.traitCollection.preferredContentSizeCategory {
            self.display(state: self.state)
        }
    }

    /// The design's bold title / semibold text at the design size, in the study's `.paragraphBold` family,
    /// scaled by Dynamic Type with no cap (Jules 2026-11-27). System font (no study font): explicit weights.
    /// Study font: the family face nearest bold for the title, and for the text the face nearest semibold
    /// among the lighter ones, so the title stays heavier (Helvetica, which has no semibold: Helvetica-Bold
    /// title, Helvetica text).
    static func font(size: CGFloat, bold: Bool) -> UIFont {
        let base = FontPalette.baseFont(forStyle: .paragraphBold).withSize(size)
        let font: UIFont
        if base.familyName == UIFont.systemFont(ofSize: size).familyName {
            font = UIFont.systemFont(ofSize: size, weight: bold ? .bold : .semibold)
        } else {
            font = self.studyFace(family: base.familyName, size: size, bold: bold) ?? base
        }
        return UIFontMetrics.default.scaledFont(for: font)
    }

    private static func studyFace(family: String, size: CGFloat, bold: Bool) -> UIFont? {
        let faces = UIFont.fontNames(forFamilyName: family)
            .compactMap { UIFont(name: $0, size: size) }
            .filter { !$0.fontDescriptor.symbolicTraits.contains(.traitItalic) }
        func nearest(_ target: UIFont.Weight, in candidates: [UIFont]) -> UIFont? {
            return candidates.min { abs(self.weight(of: $0) - target.rawValue) < abs(self.weight(of: $1) - target.rawValue) }
        }
        guard let title = nearest(.bold, in: faces) else { return nil }
        guard !bold else { return title }
        return nearest(.semibold, in: faces.filter { self.weight(of: $0) < self.weight(of: title) }) ?? title
    }

    static func weight(of font: UIFont) -> CGFloat {
        let traits = font.fontDescriptor.object(forKey: .traits) as? [UIFontDescriptor.TraitKey: Any]
        if let weight = traits?[.weight] as? CGFloat { return weight }
        return font.fontDescriptor.symbolicTraits.contains(.traitBold) ? UIFont.Weight.bold.rawValue : UIFont.Weight.regular.rawValue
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
