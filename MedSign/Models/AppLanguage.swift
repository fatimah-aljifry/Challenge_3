//
//  AppLanguage.swift
//  MedSign
//
//  Model: the language chosen with the EN | ع switch on Home.
//

import Foundation
import SwiftUI

enum AppLanguage: String, CaseIterable {
    case english = "en"
    case arabic = "ar"

    /// Saved in UserDefaults under this key (via @AppStorage).
    static let storageKey = "appLanguage"

    /// The phone's language when nothing was chosen yet.
    static var system: AppLanguage {
        Locale.preferredLanguages.first?.hasPrefix("ar") == true ? .arabic : .english
    }

    /// The language chosen with the switch (or the phone's language if never switched).
    static var current: AppLanguage {
        UserDefaults.standard.string(forKey: storageKey).flatMap(AppLanguage.init(rawValue:)) ?? system
    }

    var locale: Locale { Locale(identifier: rawValue) }

    /// Text made outside the screens (alarms) in this language, even before the app restarts.
    func resource(_ resource: LocalizedStringResource) -> LocalizedStringResource {
        var resource = resource
        resource.locale = locale
        return resource
    }

    var layoutDirection: LayoutDirection { self == .arabic ? .rightToLeft : .leftToRight }

    var toggled: AppLanguage { self == .arabic ? .english : .arabic }

    /// Short label in its own language, as shown on the switch.
    var label: String { self == .arabic ? "ع" : "EN" }

    /// Screens switch straight away through the environment. This also tells iOS the app's
    /// language, so text made outside the screens (alarms, error messages) follows from the next launch.
    func applyToSystem() {
        UserDefaults.standard.set([rawValue], forKey: "AppleLanguages")
    }
}
