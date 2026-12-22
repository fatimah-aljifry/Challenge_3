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
    case asNeeded

    var id: Self { self }

    /// "As needed" medicines have no dose times: no checkbox and no reminders.
    var isScheduled: Bool { self != .asNeeded }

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
        case .asNeeded:
            LocalizedStringResource("As needed", comment: "How often option: no fixed schedule")
        }
    }
}
