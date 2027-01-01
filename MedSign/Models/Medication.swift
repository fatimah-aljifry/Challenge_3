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
    /// `false` when no first dose time was chosen: the doses follow default times and nothing rings.
    /// Medicines saved before this setting existed keep their alarms.
    var hasAlarm: Bool = true
    var courseDuration: CourseDuration
    var startDate: Date

    /// Photo of the real medicine box — the patient's main way to recognise it.
    @Attribute(.externalStorage) var photoData: Data
    /// Small version of `photoData` for lists and the widget.
    var thumbnailData: Data

    /// Every dose the user confirmed; deleted together with the medicine.
    @Relationship(deleteRule: .cascade, inverse: \DoseLog.medication)
    var doseLogs: [DoseLog] = []

    init(
        id: UUID = UUID(),
        name: String,
        strength: String,
        mealTiming: MealTiming,
        pillCount: PillCount,
        frequency: Frequency,
        firstDoseMinute: Int,
        hasAlarm: Bool = true,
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
        self.hasAlarm = hasAlarm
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

// MARK: - Schedule

extension Medication {
    /// How long before the medicine was added a dose can be and still be due (1 hour).
    static let addedLateGrace: TimeInterval = 60 * 60

    /// First dose time for a medicine with no alarm. Every "N times daily" schedule starting at 8 AM
    /// ends by 8 PM, so all of the day's doses fall on the same day. A single daily dose follows its
    /// timing: on waking for an empty stomach, 9 PM before sleep, otherwise lunch time (1 PM).
    static func defaultFirstDoseMinute(frequency: Frequency, mealTiming: MealTiming) -> Int {
        switch frequency {
        case .onceDaily, .onceWeekly:
            switch mealTiming {
            case .emptyStomach: 8 * 60
            case .beforeSleep: 21 * 60
            case .beforeMeal, .afterMeal: 13 * 60
            }
        default:
            8 * 60
        }
    }

    /// How many doses a full day has (4 for "4 times daily"; 0 for "as needed").
    var dosesPerDay: Int {
        frequency.doseOffsetsInMinutes.count
    }

    /// `true` from the start day until (not including) the day the course ends.
    func isActive(on date: Date, calendar: Calendar = .current) -> Bool {
        let day = calendar.startOfDay(for: date)
        guard day >= calendar.startOfDay(for: startDate) else { return false }
        guard let end = courseDuration.endDate(from: startDate, calendar: calendar) else { return true }
        return day < end
    }

    /// The day's dose slots, each marked taken or not from `doseLogs`.
    /// Empty for "as needed" medicines and on days outside the course.
    func scheduledDoses(on date: Date, calendar: Calendar = .current) -> [ScheduledDose] {
        guard isActive(on: date, calendar: calendar), isDoseDay(date, calendar: calendar) else { return [] }
        let day = calendar.startOfDay(for: date)
        let taken = takenSlots(on: day, calendar: calendar)
        // Doses from before the medicine was added aren't owed (added at 3 PM → no 8 AM dose that day).
        // One that was due within the last hour still counts: the patient may take it straight away.
        // With no alarm the times are only defaults, so the whole day counts, as set by "How often".
        let firstOwedTime = hasAlarm ? startDate.addingTimeInterval(-Self.addedLateGrace) : .distantPast
        return frequency.doseOffsetsInMinutes.enumerated().compactMap { index, offset in
            guard let time = calendar.date(byAdding: .minute, value: firstDoseMinute + offset, to: day),
                  time >= firstOwedTime else {
                return nil
            }
            return ScheduledDose(medicationID: id, day: day, slotIndex: index, time: time,
                                 isTaken: taken.contains(index))
        }
    }

    /// Every day for daily schedules; for "once a week", the start day and every 7 days after it.
    func isDoseDay(_ date: Date, calendar: Calendar = .current) -> Bool {
        let step = frequency.daysBetweenDoseDays
        guard step > 1 else { return true }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: startDate),
                                           to: calendar.startOfDay(for: date)).day ?? 0
        return days >= 0 && days % step == 0
    }

    /// The next day with a dose after `date`, within the course (`nil` if none is left).
    func nextDoseDay(after date: Date, calendar: Calendar = .current) -> Date? {
        let start = calendar.startOfDay(for: date)
        for offset in 1...frequency.daysBetweenDoseDays {
            if let day = calendar.date(byAdding: .day, value: offset, to: start),
               !scheduledDoses(on: day, calendar: calendar).isEmpty {
                return day
            }
        }
        return nil
    }

    /// How many "as needed" doses were logged on the day.
    func asNeededDoseCount(on date: Date, calendar: Calendar = .current) -> Int {
        logs(on: date, calendar: calendar).filter { $0.slotIndex == nil }.count
    }

    /// The doses whose time falls on the given calendar date, in time order.
    /// Includes the previous day's doses that run past midnight (e.g. twice daily at 8 PM → 8 AM),
    /// so every dose shows on the day it's actually taken. A new day always starts with a fresh count.
    func doses(dueOn date: Date, calendar: Calendar = .current) -> [ScheduledDose] {
        let start = calendar.startOfDay(for: date)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start),
              let previousDay = calendar.date(byAdding: .day, value: -1, to: start) else { return [] }
        return (scheduledDoses(on: previousDay, calendar: calendar) + scheduledDoses(on: start, calendar: calendar))
            .filter { $0.time >= start && $0.time < end }
            .sorted { $0.time < $1.time }
    }

    /// The earliest dose due on the date that isn't taken yet (`nil` when all are taken or "as needed").
    func nextDueDose(on date: Date, calendar: Calendar = .current) -> ScheduledDose? {
        doses(dueOn: date, calendar: calendar).first { !$0.isTaken }
    }

    /// Records a dose as taken. Pass `slotIndex: nil` for an "as needed" dose.
    /// Called when the user checks a dose off on Home (and later from the widget).
    @discardableResult
    func logDose(slotIndex: Int?, on date: Date, takenAt: Date = .now, calendar: Calendar = .current) -> DoseLog {
        let log = DoseLog(day: calendar.startOfDay(for: date), slotIndex: slotIndex, takenAt: takenAt)
        doseLogs.append(log)
        return log
    }

    /// The log that marked a scheduled dose taken (`nil` if it isn't taken).
    func log(for dose: ScheduledDose, calendar: Calendar = .current) -> DoseLog? {
        doseLogs.first { $0.slotIndex == dose.slotIndex && calendar.isDate($0.day, inSameDayAs: dose.day) }
    }

    private func takenSlots(on day: Date, calendar: Calendar) -> Set<Int> {
        Set(logs(on: day, calendar: calendar).compactMap(\.slotIndex))
    }

    private func logs(on date: Date, calendar: Calendar) -> [DoseLog] {
        doseLogs.filter { calendar.isDate($0.day, inSameDayAs: date) }
    }
}
