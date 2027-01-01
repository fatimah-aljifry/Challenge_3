//
//  MedicineProfileViewModel.swift
//  MedSign
//
//  ViewModel: Medicine profile (doses, course progress).
//  Display only — the patient reads the instructions here; doses are confirmed elsewhere.
//

import Foundation
import Observation

@Observable
final class MedicineProfileViewModel {
    /// One dose of the day, shown as a row.
    struct DoseRow: Identifiable, Hashable {
        let id: Int
        /// `nil` for "as needed" (no fixed time).
        let timeOfDay: TimeOfDay?
        /// The exact clock time — only for "every N hours", where the time is strict.
        let time: Date?
    }

    /// The two pictures of the meal card, in order.
    enum MealStep: Hashable {
        case pills
        case meal
        case emptyStomach
        case sleep
    }

    /// One circle of the course row.
    enum DayState: Hashable {
        case done
        case today
        /// Today, with all of today's doses taken: the ✓ shows inside the "today" ring.
        case todayTaken
        case upcoming
    }

    /// Up to 14 days: one circle per day. Longer courses: a line with a circle where the patient is.
    enum Course: Hashable {
        case days([DayState])
        case progress(done: Int, total: Int, isTodayTaken: Bool)
    }

    static let maxDayCircles = 14

    let medication: Medication

    /// Refreshed when the app becomes active, so the course row moves on after midnight.
    private(set) var today: Date = .now

    private let calendar: Calendar

    init(medication: Medication, calendar: Calendar = .current) {
        self.medication = medication
        self.calendar = calendar
    }

    // MARK: Sign-language videos

    /// The video shown in a sheet (`nil` when none is open).
    var presentedVideo: SignVideo?

    /// The video for the meal card: this medicine's "When" option.
    var mealVideo: SignVideo { SignVideo(timing: medication.mealTiming) }

    func signVideoTapped(_ video: SignVideo) {
        presentedVideo = video
    }

    // MARK: Doses

    var doseRows: [DoseRow] {
        let frequency = medication.frequency
        guard frequency.isScheduled else {
            return [DoseRow(id: 0, timeOfDay: nil, time: nil)]
        }
        let defaults = TimeOfDay.defaultSlots(for: frequency, timing: medication.mealTiming)
        if !defaults.isEmpty {
            // "N times daily": the patient decides the clock time, so no hours are shown.
            return defaults.enumerated().map { index, slot in
                DoseRow(id: index, timeOfDay: slot, time: nil)
            }
        }
        // "Every N hours": real times counted from the first dose the pharmacist entered.
        let day = calendar.startOfDay(for: today)
        return frequency.doseOffsetsInMinutes.enumerated().compactMap { index, offset in
            guard let time = calendar.date(byAdding: .minute, value: medication.firstDoseMinute + offset, to: day) else {
                return nil
            }
            return DoseRow(id: index, timeOfDay: TimeOfDay(date: time, calendar: calendar), time: time)
        }
    }

    /// The thin line joining the rows only makes sense with two or more doses.
    var showsTimeline: Bool { doseRows.count > 1 }

    var pillCount: PillCount { medication.pillCount }

    // MARK: Meal card

    /// e.g. after a meal: meal → pills. The pills match `pillCount`, so the count never disagrees with the rows.
    var mealSteps: (first: MealStep, second: MealStep) {
        switch medication.mealTiming {
        case .beforeMeal: (.pills, .meal)
        case .afterMeal: (.meal, .pills)
        case .emptyStomach: (.emptyStomach, .pills)
        case .beforeSleep: (.pills, .sleep)
        }
    }

    // MARK: Course

    /// Number of days in the course (at least 1).
    var courseTotalDays: Int {
        let start = calendar.startOfDay(for: medication.startDate)
        guard let end = medication.endDate else { return 1 }
        return max(calendar.dateComponents([.day], from: start, to: end).day ?? 1, 1)
    }

    /// Which day of the course today is, starting at 1 (0 before it starts, total + 1 once it's over).
    var courseCurrentDay: Int {
        let start = calendar.startOfDay(for: medication.startDate)
        let elapsed = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: today)).day ?? 0
        return min(max(elapsed + 1, 0), courseTotalDays + 1)
    }

    /// Days that have passed always show ✓: this row is about how long the course is,
    /// not whether each pill was taken (Home shows that). Today gets its ✓ as soon as
    /// today's doses are taken, and loses it again if one is marked not taken.
    var course: Course {
        let total = courseTotalDays
        let todayIndex = courseCurrentDay - 1
        let isTodayTaken = isTodayTaken
        guard total <= Self.maxDayCircles else {
            return .progress(done: min(max(todayIndex, 0), total), total: total, isTodayTaken: isTodayTaken)
        }
        return .days((0..<total).map { index in
            if index < todayIndex { return .done }
            if index == todayIndex { return isTodayTaken ? .todayTaken : .today }
            return .upcoming
        })
    }

    /// Every dose due today is taken ("as needed": at least one taken today).
    /// Reads the medicine's taken doses, so the profile updates as soon as one is logged.
    var isTodayTaken: Bool {
        guard medication.frequency.isScheduled else {
            return medication.asNeededDoseCount(on: today, calendar: calendar) > 0
        }
        let doses = medication.doses(dueOn: today, calendar: calendar)
        return !doses.isEmpty && doses.allSatisfy(\.isTaken)
    }

    // MARK: Photo

    /// The box photo is open full screen (pinch to zoom).
    var isPhotoPresented = false

    var hasPhoto: Bool { !medication.photoData.isEmpty }

    // MARK: Intents

    /// The edit form is open (same form as adding, filled in with this medicine).
    var isEditPresented = false

    func editTapped() {
        isEditPresented = true
    }

    func photoTapped() {
        guard hasPhoto else { return }
        isPhotoPresented = true
    }

    func refreshDate() {
        today = .now
    }
}
