//
//  HistoryViewModel.swift
//  MedSign
//
//  ViewModel: History screen (past days, newest first, with every dose taken or missed).
//
//  Rules
//  - One section per day, from today back to the first medicine's start.
//  - Past days: every scheduled dose, taken (with the time) or missed.
//  - Today: only the doses already taken; the rest are still on Home.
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
        guard let firstStart = medications.map(\.startDate).min() else { return [] }
        var day = todayStart
        var result: [Day] = []
        while day >= calendar.startOfDay(for: firstStart) {
            if let section = makeDay(day, isToday: day == todayStart, medications: medications) {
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

    /// Only today's taken doses can be marked not taken (the dose then goes back on Home).
    func canMarkNotTaken(_ entry: Entry) -> Bool {
        guard let log = entry.log else { return false }
        return calendar.isDate(entry.time, inSameDayAs: today) || calendar.isDate(log.takenAt, inSameDayAs: today)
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

    private func makeDay(_ day: Date, isToday: Bool, medications: [Medication]) -> Day? {
        var entries: [Entry] = []
        var takenCount = 0
        var totalCount = 0
        for medication in medications {
            // Scheduled doses whose time falls on this day (a 2 AM dose belongs to the night before's schedule).
            for dose in medication.doses(dueOn: day, calendar: calendar) where dose.time >= medication.startDate {
                totalCount += 1
                if dose.isTaken, let log = medication.log(for: dose, calendar: calendar) {
                    takenCount += 1
                    entries.append(Entry(id: dose.id, medication: medication,
                                         kind: .taken(log, scheduledTime: dose.time)))
                } else if !isToday {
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
