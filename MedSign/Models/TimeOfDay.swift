//
//  TimeOfDay.swift
//  MedSign
//
//  Model: morning / noon / evening / night — the part of the day a dose belongs to.
//  Shown as a symbol (sunrise, sun, sunset, moon) so patients who can't read know when to take it.
//

import Foundation

nonisolated enum TimeOfDay: String, Codable, CaseIterable, Identifiable, Sendable {
    case morning
    case noon
    case evening
    case night

    var id: Self { self }

    /// Clock hour → part of the day: 5–10 morning, 11–15 noon, 16–19 evening, 20–4 night.
    init(hour: Int) {
        switch hour {
        case 5..<11: self = .morning
        case 11..<16: self = .noon
        case 16..<20: self = .evening
        default: self = .night
        }
    }

    init(date: Date, calendar: Calendar = .current) {
        self.init(hour: calendar.component(.hour, from: date))
    }

    var title: LocalizedStringResource {
        switch self {
        case .morning: LocalizedStringResource("Morning", comment: "Part of the day for a dose")
        case .noon: LocalizedStringResource("Noon", comment: "Part of the day for a dose")
        case .evening: LocalizedStringResource("Evening", comment: "Part of the day for a dose")
        case .night: LocalizedStringResource("Night", comment: "Part of the day for a dose")
        }
    }

    /// Default rows for "N times daily", where the patient chooses the exact clock time.
    /// Once and twice daily follow lunch and dinner (the patient may sleep late),
    /// except "empty stomach" (on waking) and "before sleep" (at night).
    /// Empty for "every N hours" and "as needed", which don't use default rows.
    static func defaultSlots(for frequency: Frequency, timing: MealTiming) -> [TimeOfDay] {
        switch frequency {
        // "Once a week" is one dose on its day, like once daily.
        case .onceDaily, .onceWeekly:
            switch timing {
            case .emptyStomach: [.morning]
            case .beforeSleep: [.night]
            case .beforeMeal, .afterMeal: [.noon]
            }
        case .twiceDaily:
            timing == .emptyStomach ? [.morning, .night] : [.noon, .night]
        case .threeTimesDaily:
            [.morning, .noon, .night]
        case .fourTimesDaily:
            [.morning, .noon, .evening, .night]
        case .every4Hours, .every6Hours, .every8Hours, .every12Hours, .asNeeded:
            []
        }
    }
}
