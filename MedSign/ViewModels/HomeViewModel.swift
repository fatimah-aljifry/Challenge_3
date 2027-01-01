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
        /// No schedule; shows how many times it was taken today.
        case asNeeded(takenToday: Int)
        /// No dose today ("once a week"); shows the day of the next dose.
        case upcoming(Date)
        /// Every dose of the day taken: greyed at the bottom until the next day's doses start.
        /// After a course's final dose it stays 24 hours, then the medicine is only in History.
        case complete
    }

    /// How long a finished course stays on Home (greyed) after its last dose.
    static let finishedCourseHold: TimeInterval = 24 * 60 * 60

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

    /// The last change to a dose, offered for "Undo" for a few seconds.
    struct PendingUndo: Identifiable {
        enum Change {
            /// A dose was checked off; Undo removes it again.
            case taken(DoseLog)
            /// A dose was marked not taken; Undo puts it back as it was.
            case notTaken(Medication, slotIndex: Int?, day: Date, takenAt: Date)
        }

        let id = UUID()
        let change: Change

        /// The log Undo would remove (only for a dose just checked off).
        var log: DoseLog? {
            if case .taken(let log) = change { log } else { nil }
        }

        var medication: Medication? {
            switch change {
            case .taken(let log): log.medication
            case .notTaken(let medication, _, _, _): medication
            }
        }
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

    // MARK: Navigation (Home → Medicine profile sheet)

    /// The medicine whose profile sheet is open; `nil` when it's closed.
    var selectedMedication: Medication?

    private let calendar: Calendar
    private let alarms: AlarmScheduler

    /// `now` sets the day shown, for previews and checks; the app uses the real time.
    init(calendar: Calendar = .current, alarms: AlarmScheduler = .shared, now: Date = .now) {
        self.calendar = calendar
        self.alarms = alarms
        self.today = now
    }

    // MARK: Derived

    /// Today's medicines: due ones in time order, then "as needed", then "once a week" ones
    /// waiting for their day, then the ones already done today (greyed).
    /// - Once every dose of the day is taken, the row greys out and moves to the bottom.
    ///   The count starts again every day, so it's due again tomorrow.
    /// - After a course's final dose, the greyed row stays 24 hours, then it's only in History.
    /// With nothing left, Home shows the empty page (the medicine jar).
    func rows(for medications: [Medication]) -> [Row] {
        medications
            .compactMap { medication in
                // In its course today, or a late-night dose from its last day is due today.
                if medication.isActive(on: today, calendar: calendar)
                    || !medication.doses(dueOn: today, calendar: calendar).isEmpty {
                    return makeRow(for: medication)
                }
                return finishedCourseRow(for: medication)
            }
            .sorted { Self.isOrderedBefore($0, $1) }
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

    /// Logs the doses ticked on the Home Screen widget since the app was last open, and removes
    /// the logs of doses whose ✓ was undone there (the widget saves both in the shared folder;
    /// it can't write to the app's database).
    /// Changing logs changes the alarm sync key, so the alarms and widget are re-synced right after
    /// (an undone dose gets its alarm back).
    func applyWidgetTicks(in context: ModelContext) {
        let ticks = WidgetStore.pendingTicks()
        let unticks = WidgetStore.pendingUnticks()
        guard !ticks.isEmpty || !unticks.isEmpty else { return }
        let medications = (try? context.fetch(FetchDescriptor<Medication>())) ?? []
        for untick in unticks {
            guard let medication = medications.first(where: { $0.id == untick.medicationID }),
                  let dose = medication.scheduledDoses(on: untick.day, calendar: calendar)
                      .first(where: { $0.slotIndex == untick.slotIndex }),
                  let log = medication.log(for: dose, calendar: calendar) else { continue }
            context.delete(log)
        }
        for tick in ticks {
            guard let medication = medications.first(where: { $0.id == tick.medicationID }),
                  let dose = medication.scheduledDoses(on: tick.day, calendar: calendar)
                      .first(where: { $0.slotIndex == tick.slotIndex }),
                  !dose.isTaken else { continue }
            medication.logDose(slotIndex: dose.slotIndex, on: dose.day, takenAt: tick.takenAt, calendar: calendar)
        }
        try? context.save()
        WidgetStore.setPendingTicks([])
        WidgetStore.setPendingUnticks([])
    }

    /// Keeps the alarms and the Home Screen widgets in step with the medicines and taken doses.
    /// Asks for alarm permission the first time there is a medicine (the system shows its prompt once).
    func updateAlarms(for medications: [Medication]) async {
        WidgetSnapshotWriter.update(with: medications, now: .now, calendar: calendar)
        // Only ask to allow alarms once a medicine actually has one.
        if medications.contains(where: \.hasAlarm) {
            await alarms.requestAuthorizationIfNeeded()
        }
        await alarms.reschedule(for: medications, now: .now, calendar: calendar)
    }

    /// Changes whenever something that affects the alarms changes: a medicine, a taken dose, or the day.
    func alarmSyncKey(for medications: [Medication]) -> String {
        let day = Int(calendar.startOfDay(for: today).timeIntervalSince1970)
        // Includes what an edit can change (times, how often, how long, what the alarm shows).
        let medicines = medications.map { medication in
            // Which doses are taken, not just how many: a widget undo of one dose plus a tick of
            // another leaves the count the same but still needs a re-sync.
            let logs = medication.doseLogs.map(\.takenAt.timeIntervalSince1970).reduce(0, +)
            return "\(medication.id.uuidString):\(medication.doseLogs.count):\(logs):\(medication.firstDoseMinute):\(medication.hasAlarm):"
                + "\(medication.frequency.rawValue):\(medication.courseDuration):"
                + "\(medication.mealTiming.rawValue):\(medication.pillCount):\(medication.name)"
        }
        .joined(separator: ",")
        return "\(day)|\(medicines)"
    }

    /// Tapping a row's circle / pie: the next due dose today is marked taken.
    /// Tapping the grey ✓ of a row that's done: its last dose is marked not taken.
    func statusTapped(_ row: Row, in context: ModelContext) {
        if row.status == .complete {
            markNotTaken(row, in: context)
            return
        }
        guard let dose = row.medication.nextDueDose(on: today, calendar: calendar) else { return }
        // Logged against the dose's own schedule day (an 8 AM dose can belong to yesterday's schedule).
        let log = row.medication.logDose(slotIndex: dose.slotIndex, on: dose.day, calendar: calendar)
        guard save(context) else {
            context.delete(log)
            return
        }
        pendingUndo = PendingUndo(change: .taken(log))
    }

    /// Reverses the last change: removes a dose just checked off, or puts back one just marked not taken.
    func undoTapped(in context: ModelContext) {
        guard let pendingUndo else { return }
        self.pendingUndo = nil
        switch pendingUndo.change {
        case .taken(let log):
            context.delete(log)
        case .notTaken(let medication, let slotIndex, let day, let takenAt):
            medication.logDose(slotIndex: slotIndex, on: day, takenAt: takenAt, calendar: calendar)
        }
        save(context)
    }

    // MARK: Not taken (swipe)

    /// A row can be swiped to "Not taken" once a dose was taken today.
    func canMarkNotTaken(_ row: Row) -> Bool {
        lastLog(for: row) != nil
    }

    func markNotTakenSwiped(_ row: Row, in context: ModelContext) {
        markNotTaken(row, in: context)
    }

    /// Removes the most recent dose taken today: the row goes back to due (and un-greys),
    /// and its alarm comes back on the next sync if the time is still ahead.
    /// "Marked not taken · Undo" then shows for a few seconds.
    private func markNotTaken(_ row: Row, in context: ModelContext) {
        guard let log = lastLog(for: row) else { return }
        let change = PendingUndo.Change.notTaken(row.medication, slotIndex: log.slotIndex,
                                                 day: log.day, takenAt: log.takenAt)
        context.delete(log)
        guard save(context) else { return }
        pendingUndo = PendingUndo(change: change)
    }

    /// The dose a "Not taken" swipe removes: the latest one counted on Home today, or for a
    /// finished course's greyed row, its final dose (which may have been taken yesterday).
    private func lastLog(for row: Row) -> DoseLog? {
        let medication = row.medication
        if row.status == .complete && row.doses.isEmpty {
            return medication.doseLogs.max { $0.takenAt < $1.takenAt }
        }

        let scheduled = medication.doses(dueOn: today, calendar: calendar)
            .filter(\.isTaken)
            .compactMap { medication.log(for: $0, calendar: calendar) }
        let asNeeded = medication.doseLogs.filter {
            $0.slotIndex == nil && calendar.isDate($0.day, inSameDayAs: today)
        }
        return (scheduled + asNeeded).max { $0.takenAt < $1.takenAt }
    }

    // MARK: Intro video

    /// Saved once the intro has been watched or skipped, so it plays by itself only on the first launch.
    static let introSeenKey = "hasSeenIntroVideo"

    /// Opens straight away on the very first launch (not in Xcode previews, so Home can be previewed).
    var isIntroPresented = !UserDefaults.standard.bool(forKey: HomeViewModel.introSeenKey)
        && ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1"

    /// The ▶ on Home: watch the intro again.
    func introTapped() {
        isIntroPresented = true
    }

    /// Skip or Start.
    func introFinished() {
        UserDefaults.standard.set(true, forKey: Self.introSeenKey)
        isIntroPresented = false
    }

    // MARK: History

    var isHistoryPresented = false

    func historyTapped() {
        isHistoryPresented = true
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
        if pendingUndo?.medication === medication { pendingUndo = nil }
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

    /// A medicine row: show its profile (photo, dose times, meal, course).
    func medicineTapped(_ medication: Medication) {
        selectedMedication = medication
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

    private func makeRow(for medication: Medication) -> Row? {
        guard medication.frequency.isScheduled else {
            let count = medication.asNeededDoseCount(on: today, calendar: calendar)
            return Row(medication: medication, status: .asNeeded(takenToday: count), doses: [])
        }
        let doses = medication.doses(dueOn: today, calendar: calendar)
        // No dose today ("once a week"): show the next dose day; nothing if the course has none left.
        guard !doses.isEmpty else {
            return medication.nextDoseDay(after: today, calendar: calendar)
                .map { Row(medication: medication, status: .upcoming($0), doses: []) }
        }
        let taken = doses.filter(\.isTaken).count
        // Every dose taken today: greyed at the bottom until tomorrow's doses start.
        guard taken < doses.count else {
            return Row(medication: medication, status: .complete, doses: doses)
        }
        let status: DoseStatus = taken == 0
            ? .pending(total: doses.count)
            : .partial(taken: taken, total: doses.count)
        return Row(medication: medication, status: status, doses: doses)
    }

    /// A course that has ended: still shown greyed for 24 hours after its last taken dose.
    private func finishedCourseRow(for medication: Medication) -> Row? {
        guard medication.frequency.isScheduled,
              let lastTaken = medication.doseLogs.map(\.takenAt).max(),
              today.timeIntervalSince(lastTaken) < Self.finishedCourseHold else { return nil }
        return Row(medication: medication, status: .complete, doses: [])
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
        case .upcoming: 2
        case .complete: 3
        }
    }
}
