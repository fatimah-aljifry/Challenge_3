//
//  StrengthUnit.swift
//  MedSign
//
//  Model: unit of a medicine's strength (mg, mcg, g, IU, unit, mEq, mL).
//

import Foundation

nonisolated enum StrengthUnit: String, Codable, CaseIterable, Identifiable, Sendable {
    case milligram
    case microgram
    case gram
    case internationalUnit
    case unit
    case milliequivalent
    case milliliter

    var id: Self { self }

    /// Name shown in the unit wheel.
    var title: LocalizedStringResource {
        switch self {
        case .milligram: LocalizedStringResource("mg", comment: "Strength unit: milligram")
        case .microgram: LocalizedStringResource("mcg", comment: "Strength unit: microgram")
        case .gram: LocalizedStringResource("g", comment: "Strength unit: gram")
        case .internationalUnit: LocalizedStringResource("international unit", comment: "Strength unit: international unit")
        case .unit: LocalizedStringResource("unit", comment: "Strength unit: unit")
        case .milliequivalent: LocalizedStringResource("mEq", comment: "Strength unit: milliequivalent")
        case .milliliter: LocalizedStringResource("mL", comment: "Strength unit: milliliter")
        }
    }

    /// Short form shown after the number, e.g. "500 mg", "1000 IU".
    var symbol: LocalizedStringResource {
        switch self {
        case .internationalUnit: LocalizedStringResource("IU", comment: "Strength unit symbol: international unit")
        case .unit: LocalizedStringResource("units", comment: "Strength unit symbol: unit")
        default: title
        }
    }
}
