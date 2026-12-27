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
        /// Every dose taken today — the row is greyed out at the bottom of the list.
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

    /// Opens the prescription flow for a picked or shared PDF.
    struct PrescriptionRequest: Identifiable {
        let id = UUID()
        let fileURL: URL
    }

    var isAddSheetPresented = false
    var isMedicineFormPresented = false
    /// Prescription goes straight to the Files picker.
    var isPrescriptionPickerPresented = false
    var prescriptionRequest: PrescriptionRequest?
    /// The option picked in the sheet; opened once the sheet has finished closing.
    private var pendingSource: AddSource?

    private let calendar: Calendar
    private let alarms: AlarmScheduler

    /// `now` sets the day shown, for previews and checks; the app uses the real time.
    init(calendar: Calendar = .current, alarms: AlarmScheduler = .shared, now: Date = .now) {
        self.calendar = calendar
        self.alarms = alarms
        self.today = now
    }

    // MARK: Derived

    /// Today's medicines: still-due ones in time order, then "as needed", then finished ones greyed out.
    /// - The count starts again every day, so a medicine finished today is due again tomorrow.
    /// - When the course ends, the medicine stays (greyed) for 24 hours after its last dose, then disappears.
    /// With nothing left, Home shows the "no medicines" page.
    func rows(for medications: [Medication]) -> [Row] {
        medications
            .compactMap { medication in
                // In its course today, or a late-night dose from its last day is due today.
                if medication.isActive(on: today, calendar: calendar)
                    || !medication.doses(dueOn: today, calendar: calendar).isEmpty {
                    return makeRow(for: medication)
                }
                return finishedRow(for: medication)
            }
            .sorted { Self.isOrderedBefore($0, $1) }
    }

    /// How long a medicine whose course has ended stays on Home after its last dose.
    static let finishedRowDuration: TimeInterval = 24 * 60 * 60

    /// When the next finished medicine should disappear, so Home can refresh right then.
    func nextRowRemoval(for medications: [Medication]) -> Date? {
        medications
            .filter { !$0.isActive(on: today, calendar: calendar) && $0.doses(dueOn: today, calendar: calendar).isEmpty }
            .compactMap { $0.lastTakenAt?.addingTimeInterval(Self.finishedRowDuration) }
            .filter { $0 > today }
            .min()
    }

    func progress(for medications: [Medication]) -> Progress {
        let doses = medications
            .flatMap { $0.doses(dueOn: today, calendar: calendar) }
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
        // Logged against the dose's own schedule day (an 8 AM dose can belong to yesterday's schedule).
        let log = row.medication.logDose(slotIndex: dose.slotIndex, on: dose.day, calendar: calendar)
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

    // MARK: Mark as not taken (tap the grey ✓)

    /// The row whose ✓ was tapped, waiting for "Mark as not taken" to be confirmed.
    var rowToUntake: Row?

    func checkTapped(_ row: Row) {
        rowToUntake = row
    }

    /// Removes the last dose taken for the row; its alarm comes back if the time is still ahead.
    func untakeConfirmed(in context: ModelContext) {
        guard let row = rowToUntake else { return }
        rowToUntake = nil
        guard let log = row.medication.latestLog(among: row.doses, calendar: calendar) else { return }
        if pendingUndo?.log === log { pendingUndo = nil }
        context.delete(log)
        save(context)
    }

    // MARK: Delete (swipe)

    /// The medicine swiped for delete, waiting for confirmation.
    var medicationToDelete: Medication?

    func deleteSwiped(_ row: Row) {
        medicationToDelete = row.medication
    }

    /// Deletes the medicine and its taken doses; its alarms are cancelled on the next alarm sync.
    func deleteConfirmed(in context: ModelContext) {
        guard let medication = medicationToDelete else { return }
        medicationToDelete = nil
        if pendingUndo?.log.medication === medication { pendingUndo = nil }
        context.delete(medication)
        save(context)
    }

    // MARK: Photo

    /// The medicine whose box photo is open full screen.
    var zoomedPhoto: Medication?

    func photoTapped(_ row: Row) {
        guard !row.medication.photoData.isEmpty else { return }
        zoomedPhoto = row.medication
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
        case .prescription: isPrescriptionPickerPresented = true
        case nil: break
        }
    }

    /// A PDF was picked in Files (cancelling the picker does nothing).
    func prescriptionPicked(_ result: Result<URL, any Error>) {
        switch result {
        case .success(let url): prescriptionRequest = PrescriptionRequest(fileURL: url)
        case .failure(let error): errorMessage = error.localizedDescription
        }
    }

    /// A PDF was shared to MedSign ("Open in MedSign" from Files, WhatsApp, Mail…).
    func fileOpened(_ url: URL) {
        guard url.pathExtension.lowercased() == "pdf" else { return }
        isAddSheetPresented = false
        prescriptionRequest = PrescriptionRequest(fileURL: url)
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
        let doses = medication.doses(dueOn: today, calendar: calendar)
        let taken = doses.filter(\.isTaken).count
        let status: DoseStatus = switch taken {
        case doses.count: .complete
        case 0: .pending(total: doses.count)
        default: .partial(taken: taken, total: doses.count)
        }
        return Row(medication: medication, status: status, doses: doses)
    }

    /// A medicine whose course has ended, shown as done for 24 hours after its last dose.
    private func finishedRow(for medication: Medication) -> Row? {
        guard let lastTakenAt = medication.lastTakenAt,
              today.timeIntervalSince(lastTakenAt) < Self.finishedRowDuration,
              let lastDay = medication.doseLogs.map(\.day).max() else { return nil }
        return Row(medication: medication, status: .complete,
                   doses: medication.scheduledDoses(on: lastDay, calendar: calendar))
    }

    /// Still-due medicines by their time of day (first dose), then "as needed", also by time.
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
