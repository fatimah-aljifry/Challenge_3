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

    /// Where the add flow goes after the "Add – Choose" sheet.
    enum AddSource {
        case pharmacist
        case prescription
    }

    /// The last dose checked off, offered for "Undo" for a few seconds.
    struct PendingUndo: Identifiable {
        let id = UUID()
        let log: DoseLog
    }

    /// How long "Undo" stays on screen.
    static let undoDuration: Duration = .seconds(4)

    /// The day Home shows. Refreshed when the app becomes active, so it rolls over after midnight.
    private(set) var today: Date = .now

    private(set) var pendingUndo: PendingUndo?
    var errorMessage: String?

    // MARK: Navigation (Home → Add – Choose sheet → New medicine form)

    var isAddSheetPresented = false
    var isMedicineFormPresented = false
    /// The option picked in the sheet; opened once the sheet has finished closing.
    private var pendingSource: AddSource?

    private let calendar: Calendar
    private let alarms: AlarmScheduler

    init(calendar: Calendar = .current, alarms: AlarmScheduler = .shared) {
        self.calendar = calendar
        self.alarms = alarms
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

    /// Keeps the alarms in step with the medicines and taken doses.
    /// Asks for alarm permission the first time there is a medicine (the system shows its prompt once).
    func updateAlarms(for medications: [Medication]) async {
        if !medications.isEmpty {
            await alarms.requestAuthorizationIfNeeded()
        }
        await alarms.reschedule(for: medications, now: .now, calendar: calendar)
    }

    /// Changes whenever something that affects the alarms changes: a medicine, a taken dose, or the day.
    func alarmSyncKey(for medications: [Medication]) -> String {
        let day = Int(calendar.startOfDay(for: today).timeIntervalSince1970)
        let medicines = medications.map { "\($0.id.uuidString):\($0.doseLogs.count)" }.joined(separator: ",")
        return "\(day)|\(medicines)"
    }

    /// Tapping a row's circle / pie: the next due dose today is marked taken.
    func statusTapped(_ row: Row, in context: ModelContext) {
        guard let dose = row.medication.nextDueDose(on: today, calendar: calendar) else { return }
        let log = row.medication.logDose(slotIndex: dose.slotIndex, on: today, calendar: calendar)
        guard save(context) else {
            context.delete(log)
            return
        }
        pendingUndo = PendingUndo(log: log)
    }

    /// Removes the dose that was just checked off.
    func undoTapped(in context: ModelContext) {
        guard let pendingUndo else { return }
        self.pendingUndo = nil
        context.delete(pendingUndo.log)
        save(context)
    }

    /// Hides "Undo" once its time is up (unless a newer check-off replaced it).
    func undoExpired(_ id: PendingUndo.ID) {
        if pendingUndo?.id == id { pendingUndo = nil }
    }

    /// "+" or the empty-state illustration: show the Pharmacist / Prescription sheet.
    func addMedicineTapped() {
        isAddSheetPresented = true
    }

    /// Called by the sheet; the next screen opens in `addSheetDismissed()`,
    /// because SwiftUI can't present a new screen while the sheet is still closing.
    func sourceChosen(_ source: AddSource) {
        pendingSource = source
        isAddSheetPresented = false
    }

    func addSheetDismissed() {
        defer { pendingSource = nil }
        switch pendingSource {
        case .pharmacist: isMedicineFormPresented = true
        case .prescription, nil: break // Prescription scan isn't built yet.
        }
    }

    // MARK: Private

    @discardableResult
    private func save(_ context: ModelContext) -> Bool {
        do {
            try context.save()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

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
