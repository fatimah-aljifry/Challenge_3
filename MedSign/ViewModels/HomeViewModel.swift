//
//  HomeViewModel.swift
//  MedSign
//
//  ViewModel: Home screen (today's doses, row states, progress).
//

import Foundation
import Observation
import SwiftData

@Observable
final class HomeViewModel {
    /// What the trailing indicator of a row shows.
    enum DoseStatus: Hashable {
        /// Scheduled, nothing taken yet today.
        case pending(total: Int)
        /// Several doses a day, some taken (drawn as a pie).
        case partial(taken: Int, total: Int)
        /// Every dose taken today — the row turns grey and moves to the bottom.
        case complete
        /// No schedule; shows how many times it was taken today.
        case asNeeded(takenToday: Int)
    }

    struct Row: Identifiable {
        let medication: Medication
        let status: DoseStatus
        /// Today's dose slots, in time order (empty for "as needed").
        let doses: [ScheduledDose]

        var id: PersistentIdentifier { medication.persistentModelID }
    }

    /// The "Today x / y" card: every scheduled dose today — taken ones first, then by time.
    struct Progress {
        let doses: [ScheduledDose]

        var takenCount: Int { doses.filter(\.isTaken).count }
        var totalCount: Int { doses.count }
    }

    /// The day Home shows. Refreshed when the app becomes active, so it rolls over after midnight.
    private(set) var today: Date = .now

    private let calendar: Calendar

    init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    // MARK: Derived

    /// Today's medicines in time order (by the time they're taken); "as needed" and then finished ones last.
    func rows(for medications: [Medication]) -> [Row] {
        medications
            .filter { $0.isActive(on: today, calendar: calendar) }
            .map(makeRow)
            .sorted(by: Self.isOrderedBefore)
    }

    func progress(for medications: [Medication]) -> Progress {
        let doses = medications
            .flatMap { $0.scheduledDoses(on: today, calendar: calendar) }
            .sorted { lhs, rhs in
                if lhs.isTaken != rhs.isTaken { return lhs.isTaken }
                return lhs.time < rhs.time
            }
        return Progress(doses: doses)
    }

    // MARK: Intents

    func refreshDate() {
        today = .now
    }

    /// Placeholder until the add flow is connected.
    func addMedicineTapped() {}

    // MARK: Private

    private func makeRow(for medication: Medication) -> Row {
        guard medication.frequency.isScheduled else {
            let count = medication.asNeededDoseCount(on: today, calendar: calendar)
            return Row(medication: medication, status: .asNeeded(takenToday: count), doses: [])
        }
        let doses = medication.scheduledDoses(on: today, calendar: calendar)
        let taken = doses.filter(\.isTaken).count
        let status: DoseStatus = switch taken {
        case doses.count: .complete
        case 0: .pending(total: doses.count)
        default: .partial(taken: taken, total: doses.count)
        }
        return Row(medication: medication, status: status, doses: doses)
    }

    /// Still-due medicines by their time of day (first dose), then "as needed",
    /// then finished ones (greyed) at the bottom, also by time.
    private static func isOrderedBefore(_ lhs: Row, _ rhs: Row) -> Bool {
        let lhsRank = rank(of: lhs.status)
        let rhsRank = rank(of: rhs.status)
        if lhsRank != rhsRank { return lhsRank < rhsRank }
        let lhsMinute = lhs.medication.firstDoseMinute
        let rhsMinute = rhs.medication.firstDoseMinute
        if lhsMinute != rhsMinute { return lhsMinute < rhsMinute }
        return lhs.medication.startDate < rhs.medication.startDate
    }

    private static func rank(of status: DoseStatus) -> Int {
        switch status {
        case .pending, .partial: 0
        case .asNeeded: 1
        case .complete: 2
        }
    }
}
