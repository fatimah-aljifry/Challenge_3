//
//  ScheduledDose.swift
//  MedSign
//
//  Model: one dose slot for a given day (computed, not saved).
//

import Foundation

nonisolated struct ScheduledDose: Identifiable, Hashable, Sendable {
    let medicationID: UUID
    /// Start of the day this dose belongs to.
    let day: Date
    /// Position in the day's schedule (0 = first dose).
    let slotIndex: Int
    /// When the dose is due. May fall after midnight for "every N hours" schedules.
    let time: Date
    let isTaken: Bool

    var id: String { "\(medicationID.uuidString)-\(day.timeIntervalSinceReferenceDate)-\(slotIndex)" }
}
