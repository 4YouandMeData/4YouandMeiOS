//
//  GlobalConfig+Mappable.swift
//  ForYouAndMe
//
//  Created by Leonardo Passeri on 29/04/2020.
//  Copyright © 2020 Balzo srl. All rights reserved.
//

import Foundation

extension GlobalConfig: Mappable {
    init(map: Mapper) throws {
        try self.colorMap = map.from("color_palette")
        self.darkColorMap = try? map.from("dark_mode_color_palette")
        try self.requiredStringMap = map.from("strings")
        try self.fullStringMap = map.from("strings")
        try self.countryCodes = map.from("country_codes", transformation: Mapper.errorIfEmpty)
        try self.integrationDatas = map.from("supported_integrations", transformation: Mapper.extractIntegrationData)
        try self.onboardingSectionGroups = self.requiredStringMap.extractOnboardingSectionGroups()
        try self.pinCodeLogin = map.from("pincode_login")
        self.phaseNames = self.requiredStringMap.extractPhaseNames()
        self.feedbackList = try? map.decodeEmojiItemDictionary("feedback_tagging_lists")
        // FUAM-3342 — tolerant: missing key -> nil, unknown feature keys ignored, missing order allowed.
        self.featuresConfiguration = try? map.from("features_configuration", transformation: Mapper.extractFeaturesConfiguration)
    }
}

extension Mapper {
    // FUAM-3857: keys that are optional by design and are absent from most study configs, so
    // they must not trip the CheckGlobalStrings diagnostic below. Mirrors the
    // ImagePalette.checkImageAvailability() optionalImages set.
    // .emojiNoneLabel — opt-in caption for the emoji picker's "no emoji" option; when unset
    // the option shows the icon alone, which is the intended default.
    // FUAM-4568: the six empty-Feed keys; a blank title/body shows the key name, a blank refresh hides its row.
    static let optionalStringKeys: Set<StringKey> = [.emojiNoneLabel,
                                                     .tabFeedEmptyTitle, .tabFeedEmptySubtitle, .tabFeedEmptyRefresh,
                                                     .tabFeedCompletedTitle, .tabFeedCompletedSubtitle, .tabFeedCompletedRefresh]

    func from(_ field: String) throws -> ColorMap {
        let dict: [String: String] = try self.from(field)
        
        let colorMap: ColorMap = try dict.reduce([:]) { (result, pair) in
            guard let color = UIColor(hexString: pair.value) else {
                throw MapperError.customError(field: field, message: "Color Value '\(pair.value)' is not convertible to HEX color")
            }
            var result = result
            if let stringKey = ColorType(rawValue: pair.key) {
                result[stringKey] = color
            }
            return result
        }
        
        var check = false
        #if DEBUG
        check = Constants.Test.CheckGlobalColors
        #endif
        if check {
            let keys = colorMap.keys
            try ColorType.allCases.forEach { colorType in
                if false == keys.contains(colorType) {
                    throw MapperError.customError(field: field, message: "Color '\(colorType)' is missing in global config")
                }
            }
        }
        
        return colorMap
    }
    
    func from(_ field: String) throws -> RequiredStringMap {
        let dict: [String: String] = try self.from(field)
        
        let stringMap: RequiredStringMap = dict.reduce([:]) { (result, pair) in
            var result = result
            if let stringKey = StringKey(rawValue: pair.key) {
                result[stringKey] = pair.value
            }
            return result
        }
        
        var check = false
        #if DEBUG
        check = Constants.Test.CheckGlobalStrings
        #endif
        if check {
            let keys = stringMap.keys
            try StringKey.allCases
                .filter { false == Mapper.optionalStringKeys.contains($0) }
                .forEach { stringKey in
                    if false == keys.contains(stringKey) {
                        throw MapperError.customError(field: field, message: "String '\(stringKey)' is missing in global config")
                    }
                }
        }
        
        return stringMap
    }
    
    static func extractIntegrationData(object: Any?) throws -> [IntegrationData] {
        guard let integrationDatasOuterDict = object as? [String: Any] else {
            throw MapperError.convertibleError(value: object, type: [IntegrationData].self)
        }
        
        return integrationDatasOuterDict.compactMap { integrationDataOuterDictPair in
            let name = integrationDataOuterDictPair.key
            guard let integrationDataInnerDict = integrationDataOuterDictPair.value as? [String: Any] else {
                print("GlobalConfig - Missing integration inner data for integration '\(name)'")
                return nil
            }
            // Non-OAuth integrations (e.g. "sensor_kit") legitimately omit the "oauth" flag.
            // Default to false rather than dropping the entry, so the study's full set of
            // supported integrations survives parsing (FUAM-3432).
            let oAuthAvailable = integrationDataInnerDict["oauth"] as? Bool ?? false
            return IntegrationData(name: name, oAuthAvailable: oAuthAvailable)
        }
    }
    
    /// Parses the `features_configuration` object into a `FeaturesConfiguration`.
    /// Tolerant by design (FUAM-3342): entries whose value is not a well-formed
    /// `{ enabled: Bool, order: Int? }` object are skipped rather than aborting
    /// the whole parse, `order` is optional, and unknown feature keys are kept
    /// verbatim in the raw map.
    static func extractFeaturesConfiguration(object: Any?) throws -> FeaturesConfiguration {
        guard let featuresOuterDict = object as? [String: Any] else {
            throw MapperError.convertibleError(value: object, type: FeaturesConfiguration.self)
        }

        var flags: [String: FeatureFlag] = [:]
        for (key, value) in featuresOuterDict {
            guard let innerDict = value as? [String: Any],
                  let enabled = innerDict["enabled"] as? Bool else {
                print("GlobalConfig - Skipping malformed feature entry for key '\(key)'")
                continue
            }
            let order = innerDict["order"] as? Int
            flags[key] = FeatureFlag(enabled: enabled, order: order)
        }

        return FeaturesConfiguration(flags: flags)
    }

    func decodeEmojiItemDictionary(_ field: String) throws -> [String: [EmojiItem]] {
        return try self.from(field) { object in
            guard let rawDict = object as? [String: [[String: Any]]] else {
                throw MapperError.typeMismatchError(field: field, value: object, type: [String: [[String: Any]]].self)
            }

            var result: [String: [EmojiItem]] = [:]

            for (key, array) in rawDict {
                let emojiItems: [EmojiItem] = try array.map { item in
                    guard let emoji = item["tag"] as? String else {
                        throw MapperError.customError(field: field, message: "Missing 'tag' in item for key '\(key)'")
                    }
                    // FUAM-3857: honest mapping — nil when the study didn't configure a
                    // label, never a placeholder space. `EmojiCell.displayedCaption(for:)`
                    // is where blank/whitespace-only captions are treated as "no caption".
                    let label = item["label"] as? String
                    return EmojiItem(id: "", type: "", tag: emoji, label: label)
                }

                result[key] = emojiItems
            }

            return result
        }
    }
}

fileprivate extension RequiredStringMap {
    func extractOnboardingSectionGroups() throws -> [OnboardingSectionGroup] {
        guard let onboardingSectionGroupListString = self[.onboardingSectionGroupList] else {
            let errorMessage = "Missing list of onboarding section group (key '\(StringKey.onboardingSectionGroupList.rawValue)')"
            throw MapperError.customError(field: "strings", message: errorMessage)
        }
        let onboardingSectionGroupStrings = onboardingSectionGroupListString.split(separator: ";")
        return onboardingSectionGroupStrings.compactMap { OnboardingSectionGroup(rawValue: String($0)) }
    }
    
    func extractPhaseNames() -> [String] {
        guard let phasesListString = self[.phaseNames] else {
            return []
        }
        let phaseStrings = phasesListString.split(separator: ";")
        return phaseStrings.compactMap { String($0) }
    }
    
    func extractMainTabs() throws -> [MainTab] {
            guard let raw = self[.tabBarList] else {
                throw MapperError.customError(
                    field: "strings",
                    message: "Missing TAB_BAR_LIST in strings"
                )
            }
            // Suddividi, mappa e rimuovi eventuali voci non riconosciute
            var tabs = raw
                .split(separator: ";")
                .compactMap { MainTab(configKey: String($0)) }

            // Assicuriamoci che 'feed' sia sempre presente e in testa
            if !tabs.contains(.feed) {
                tabs.insert(.feed, at: 0)
            }
            return tabs
        }
}
