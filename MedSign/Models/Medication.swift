//
//  Medication.swift
//  MedSign
//
//  Model: a medicine added by the pharmacist (SwiftData @Model).
//

import Foundation
import SwiftData

@Model
final class Medication {
    /// Stable identifier, also used later for reminder IDs.
    var id: UUID
    var name: String
    /// e.g. "500 mg".
    var strength: String
    var mealTiming: MealTiming
    var pillCount: PillCount
    var frequency: Frequency
    /// Minutes after midnight of the first dose each day (480 = 8:00 AM).
    var firstDoseMinute: Int
    var courseDuration: CourseDuration
    var startDate: Date

    /// Photo of the real medicine box — the patient's main way to recognise it.
    @Attribute(.externalStorage) var photoData: Data
    /// Small version of `photoData` for lists and the widget.
    var thumbnailData: Data

    init(
        id: UUID = UUID(),
        name: String,
        strength: String,
        mealTiming: MealTiming,
        pillCount: PillCount,
        frequency: Frequency,
        firstDoseMinute: Int,
        courseDuration: CourseDuration,
        startDate: Date = .now,
        photoData: Data,
        thumbnailData: Data
    ) {
        self.id = id
        self.name = name
        self.strength = strength
        self.mealTiming = mealTiming
        self.pillCount = pillCount
        self.frequency = frequency
        self.firstDoseMinute = firstDoseMinute
        self.courseDuration = courseDuration
        self.startDate = startDate
        self.photoData = photoData
        self.thumbnailData = thumbnailData
    }

    /// First day after the course ends.
    var endDate: Date? {
        courseDuration.endDate(from: startDate)
    }
}
