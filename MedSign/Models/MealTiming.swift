//
//  MealTiming.swift
//  MedSign
//
//  Model: when a dose is taken relative to meals or sleep.
//

import Foundation

nonisolated enum MealTiming: String, Codable, CaseIterable, Identifiable, Sendable {
    case beforeMeal
    case afterMeal
    case beforeSleep
    case emptyStomach

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .beforeMeal:
            LocalizedStringResource("Before meal", comment: "When option: take the medicine before eating")
        case .afterMeal:
            LocalizedStringResource("After meal", comment: "When option: take the medicine after eating")
        case .beforeSleep:
            LocalizedStringResource("Before sleep", comment: "When option: take the medicine before going to sleep")
        case .emptyStomach:
            LocalizedStringResource("Empty stomach", comment: "When option: take the medicine on an empty stomach")
        }
    }
}
