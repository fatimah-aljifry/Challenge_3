//
//  AppLanguage.swift
//  MedSign
//
//  Model: the app's language — follows the phone's language setting (English or Arabic).
//

import Foundation

nonisolated enum AppLanguage: String, CaseIterable {
    case english = "en"
    case arabic = "ar"

    /// Keys the old EN | ع switch saved. Cleared so the app follows the phone again.
    private static let oldSwitchKeys = ["appLanguage", "AppleLanguages"]

    /// The language iOS runs the app in: the phone's language, or the one picked for MedSign
    /// in Settings › Apps › MedSign › Language.
    static var current: AppLanguage {
        Bundle.main.preferredLocalizations.first?.hasPrefix("ar") == true ? .arabic : .english
    }

    var locale: Locale { Locale(identifier: rawValue) }

    /// Text made outside the screens (alarms) in this language.
    func resource(_ resource: LocalizedStringResource) -> LocalizedStringResource {
        var resource = resource
        resource.locale = locale
        return resource
    }

    /// A message made in code (errors) in this language.
    func string(_ resource: LocalizedStringResource) -> String {
        String(localized: self.resource(resource))
    }

    /// Removes the language the old in-app switch forced, so the next launch follows the phone.
    static func clearOldSwitchChoice() {
        for key in oldSwitchKeys {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}
