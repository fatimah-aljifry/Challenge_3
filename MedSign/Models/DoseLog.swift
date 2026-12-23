//
//  DoseLog.swift
//  MedSign
//
//  Model: record that a scheduled dose was taken (SwiftData @Model).
//

import Foundation
import SwiftData

@Model
final class DoseLog {
    /// Start of the day the dose belongs to.
    var day: Date
    /// Which of that day's doses was taken (0 = first). `nil` for an "as needed" dose.
    var slotIndex: Int?
    /// When the user confirmed taking it.
    var takenAt: Date
    var medication: Medication?

    init(day: Date, slotIndex: Int?, takenAt: Date = .now, medication: Medication? = nil) {
        self.day = day
        self.slotIndex = slotIndex
        self.takenAt = takenAt
        self.medication = medication
    }
}
