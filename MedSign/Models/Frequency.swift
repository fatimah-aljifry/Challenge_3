//
//  Frequency.swift
//  MedSign
//
//  Model: how often a medicine is taken (once daily, every 8 hours, as needed...).
//

import Foundation

nonisolated enum Frequency: String, Codable, CaseIterable, Identifiable, Sendable {
    case onceDaily
    case twiceDaily
    case threeTimesDaily
    case fourTimesDaily
    case every4Hours
    case every6Hours
    case every8Hours
    case every12Hours
    case onceWeekly
    case asNeeded

    var id: Self { self }

    /// "As needed" medicines have no dose times: no checkbox and no reminders.
    var isScheduled: Bool { self != .asNeeded }

    /// Days from one dose day to the next: 7 for once a week (same weekday as the start), else every day.
    var daysBetweenDoseDays: Int { self == .onceWeekly ? 7 : 1 }

    /// Minutes after the first dose for each of the day's doses; empty for "as needed".
    /// "N times daily" spreads doses over a 12-hour waking window (e.g. 8 AM, 2 PM, 8 PM);
    /// "every N hours" keeps a strict interval around the clock.
    var doseOffsetsInMinutes: [Int] {
        switch self {
        case .onceDaily, .onceWeekly: [0]
        case .twiceDaily: Self.offsets(count: 2, everyHours: 12)
        case .threeTimesDaily: Self.offsets(count: 3, everyHours: 6)
        case .fourTimesDaily: Self.offsets(count: 4, everyHours: 4)
        case .every4Hours: Self.offsets(count: 6, everyHours: 4)
        case .every6Hours: Self.offsets(count: 4, everyHours: 6)
        case .every8Hours: Self.offsets(count: 3, everyHours: 8)
        case .every12Hours: Self.offsets(count: 2, everyHours: 12)
        case .asNeeded: []
        }
    }

    private static func offsets(count: Int, everyHours hours: Int) -> [Int] {
        (0..<count).map { $0 * hours * 60 }
    }

    var title: LocalizedStringResource {
        switch self {
        case .onceDaily:
            LocalizedStringResource("Once daily", comment: "How often option")
        case .twiceDaily:
            LocalizedStringResource("Twice daily", comment: "How often option")
        case .threeTimesDaily:
            LocalizedStringResource("Three times daily", comment: "How often option")
        case .fourTimesDaily:
            LocalizedStringResource("Four times daily", comment: "How often option")
        case .every4Hours:
            LocalizedStringResource("Every 4 hours", comment: "How often option")
        case .every6Hours:
            LocalizedStringResource("Every 6 hours", comment: "How often option")
        case .every8Hours:
            LocalizedStringResource("Every 8 hours", comment: "How often option")
        case .every12Hours:
            LocalizedStringResource("Every 12 hours", comment: "How often option")
        case .onceWeekly:
            LocalizedStringResource("Once a week", comment: "How often option: one dose every 7 days")
        case .asNeeded:
            LocalizedStringResource("As needed", comment: "How often option: no fixed schedule")
        }
    }
}

