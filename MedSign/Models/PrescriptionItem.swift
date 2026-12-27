//
//  PrescriptionItem.swift
//  MedSign
//
//  Model: one medicine read from a prescription, ready to pre-fill the New medicine form.
//

import Foundation

nonisolated struct PrescriptionItem: Identifiable, Hashable, Sendable {
    /// Form fields the reader wasn't sure about; shown in yellow until the user checks them.
    enum Field: Hashable, Sendable {
        case frequency
        case pillCount
        case courseDuration
    }

    let id = UUID()
    var name: String
    /// `nil` when the prescription doesn't say; the form then asks for it.
    var mealTiming: MealTiming?
    /// `nil` when the prescription doesn't say; the form then asks for it.
    var pillCount: PillCount?
    var frequency: Frequency
    var courseDuration: CourseDuration
    var needsReview: Set<Field>

    /// The prescription's own words, kept so the user can compare (e.g. "20 mg, daily, Oral for 60 Day").
    var instructions: String
}
