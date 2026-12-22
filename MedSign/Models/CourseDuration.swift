//
//  CourseDuration.swift
//  MedSign
//
//  Model: how long a medicine is taken — 1 to 30 days, weeks or months.
//

import Foundation

nonisolated struct CourseDuration: Codable, Hashable, Sendable {
    nonisolated enum Unit: String, Codable, CaseIterable, Identifiable, Sendable {
        case days
        case weeks
        case months

        var id: Self { self }

        var title: LocalizedStringResource {
            switch self {
            case .days: LocalizedStringResource("Days", comment: "How long unit switch")
            case .weeks: LocalizedStringResource("Weeks", comment: "How long unit switch")
            case .months: LocalizedStringResource("Months", comment: "How long unit switch")
            }
        }

        fileprivate var calendarComponent: Calendar.Component {
            switch self {
            case .days: .day
            case .weeks: .weekOfYear
            case .months: .month
            }
        }
    }

    static let valueRange = 1...30
    static let standard = CourseDuration(value: 7, unit: .days)

    private(set) var value: Int
    var unit: Unit

    init(value: Int, unit: Unit) {
        self.value = min(max(value, Self.valueRange.lowerBound), Self.valueRange.upperBound)
        self.unit = unit
    }

    var canIncrease: Bool { value < Self.valueRange.upperBound }
    var canDecrease: Bool { value > Self.valueRange.lowerBound }

    mutating func increase() {
        value = min(value + 1, Self.valueRange.upperBound)
    }

    mutating func decrease() {
        value = max(value - 1, Self.valueRange.lowerBound)
    }

    /// First day after the course ends. Uses the real calendar, so months have their true length.
    func endDate(from startDate: Date, calendar: Calendar = .current) -> Date? {
        calendar.date(byAdding: unit.calendarComponent, value: value, to: calendar.startOfDay(for: startDate))
    }

    /// e.g. "7 days", "2 weeks", "1 month" — Int argument gives String Catalog plural variants.
    var label: LocalizedStringResource {
        switch unit {
        case .days: LocalizedStringResource("\(value) days", comment: "How long: course length in days")
        case .weeks: LocalizedStringResource("\(value) weeks", comment: "How long: course length in weeks")
        case .months: LocalizedStringResource("\(value) months", comment: "How long: course length in months")
        }
    }
}
