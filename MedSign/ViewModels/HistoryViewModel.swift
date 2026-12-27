//
//  HistoryViewModel.swift
//  MedSign
//
//  ViewModel: History screen (past days, newest first, with every dose taken or missed).
//
//  Rules
//  - A dose comes here once it has left Home: today's doses from tomorrow, and a finished
//    course's last day 24 hours after its last dose (while it's greyed on Home it isn't here).
//  - One section per day, from yesterday back to the first medicine's start.
//  - Every scheduled dose, taken (with the time) or missed.
//  - "As needed" doses are listed when taken, and don't count in "taken / total".
//  - A dose scheduled before the medicine was added isn't counted as missed.
//

import Foundation
import Observation
import SwiftData

@Observable
final class HistoryViewModel {
    struct Entry: Identifiable {
        enum Kind {
            /// A scheduled dose checked off; `scheduledTime` is when it was due.
            case taken(DoseLog, scheduledTime: Date)
            /// A scheduled dose that was never checked off.
            case missed(scheduledTime: Date)
            /// An "as needed" dose.
            case asNeeded(DoseLog)
        }

        let id: String
        let medication: Medication
        let kind: Kind

        /// Used to order the day: due time for scheduled doses, taken time for "as needed".
        var time: Date {
            switch kind {
            case .taken(_, let scheduledTime), .missed(let scheduledTime): scheduledTime
            case .asNeeded(let log): log.takenAt
            }
        }

        var log: DoseLog? {
            switch kind {
            case .taken(let log, _), .asNeeded(let log): log
            case .missed: nil
            }
        }
    }

    struct Day: Identifiable {
        let date: Date
        let entries: [Entry]
        /// Scheduled doses taken / scheduled doses due that day ("as needed" not counted).
        let takenCount: Int
        let totalCount: Int

        var id: Date { date }
    }

    /// Refreshed when the screen appears, so "Today" rolls over after midnight.
    private(set) var today: Date
    var errorMessage: String?

    private let calendar: Calendar

    init(calendar: Calendar = .current, now: Date = .now) {
        self.calendar = calendar
        self.today = now
    }

    // MARK: Derived

    /// Days with at least one entry, newest first.
    func days(for medications: [Medication]) -> [Day] {
        let todayStart = calendar.startOfDay(for: today)
        guard let firstStart = medications.map(\.startDate).min(),
              var day = calendar.date(byAdding: .day, value: -1, to: todayStart) else { return [] }
        var result: [Day] = []
        while day >= calendar.startOfDay(for: firstStart) {
            if let section = makeDay(day, medications: medications) {
                result.append(section)
            }
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return result
    }

    func isToday(_ day: Day) -> Bool {
        calendar.isDate(day.date, inSameDayAs: today)
    }

    func isYesterday(_ day: Day) -> Bool {
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today) else { return false }
        return calendar.isDate(day.date, inSameDayAs: yesterday)
    }

    /// Any taken dose can be corrected to "not taken" (it then shows as missed).
    func canMarkNotTaken(_ entry: Entry) -> Bool {
        entry.log != nil
    }

    // MARK: Intents

    func refreshDate() {
        today = .now
    }

    /// Removes the dose's log; its alarm comes back on the next sync if the time is still ahead.
    func markNotTaken(_ entry: Entry, in context: ModelContext) {
        guard let log = entry.log else { return }
        context.delete(log)
        do {
            try context.save()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Private

    /// A finished course stays greyed on Home for 24 hours after its last dose; until then,
    /// that last day isn't in History yet.
    private func isStillOnHome(_ medication: Medication, on day: Date) -> Bool {
        guard !medication.isActive(on: today, calendar: calendar),
              let lastLog = medication.doseLogs.max(by: { $0.takenAt < $1.takenAt }),
              today.timeIntervalSince(lastLog.takenAt) < HomeViewModel.finishedCourseHold else { return false }
        return day >= calendar.startOfDay(for: lastLog.day)
    }

    private func makeDay(_ day: Date, medications: [Medication]) -> Day? {
        var entries: [Entry] = []
        var takenCount = 0
        var totalCount = 0
        for medication in medications where !isStillOnHome(medication, on: day) {
            // Scheduled doses whose time falls on this day (a 2 AM dose belongs to the night before's schedule).
            // `doses(dueOn:)` already leaves out doses from before the medicine was added, with the same
            // one-hour grace as Home. (Filtering on the exact add time here dropped a first dose "now",
            // which is a few seconds earlier, so it was taken on Home but missing from History.)
            for dose in medication.doses(dueOn: day, calendar: calendar) {
                totalCount += 1
                if dose.isTaken, let log = medication.log(for: dose, calendar: calendar) {
                    takenCount += 1
                    entries.append(Entry(id: dose.id, medication: medication,
                                         kind: .taken(log, scheduledTime: dose.time)))
                } else {
                    entries.append(Entry(id: dose.id, medication: medication,
                                         kind: .missed(scheduledTime: dose.time)))
                }
            }
            // "As needed" doses logged that day.
            for log in medication.doseLogs where log.slotIndex == nil && calendar.isDate(log.day, inSameDayAs: day) {
                entries.append(Entry(id: "\(medication.id.uuidString)-\(log.takenAt.timeIntervalSinceReferenceDate)",
                                     medication: medication, kind: .asNeeded(log)))
            }
        }
        guard !entries.isEmpty else { return nil }
        return Day(date: day, entries: entries.sorted { $0.time < $1.time },
                   takenCount: takenCount, totalCount: totalCount)
    }
}
