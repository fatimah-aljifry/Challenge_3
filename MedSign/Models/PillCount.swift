//
//  PillCount.swift
//  MedSign
//
//  Model: pills per dose — ½, then whole pills from 1 to 10.
//

import Foundation

/// Stored as half-pill units (1 = ½ pill, 2 = 1 pill, 20 = 10 pills) so values stay exact.
nonisolated struct PillCount: Codable, Hashable, Sendable {
    let halves: Int

    /// The steps the −/+ buttons move through: ½, 1, 2, 3 … 10.
    static let steps: [PillCount] = [PillCount(halves: 1)] + (1...10).map { PillCount(halves: $0 * 2) }

    static let one = PillCount(halves: 2)

    var isHalf: Bool { halves == 1 }
    var wholePills: Int { halves / 2 }

    /// The next larger step, or `nil` at the maximum.
    var increased: PillCount? { step(by: 1) }
    /// The next smaller step, or `nil` at the minimum.
    var decreased: PillCount? { step(by: -1) }

    var label: LocalizedStringResource {
        if isHalf {
            return LocalizedStringResource("Half a pill", comment: "How many: a dose of ½ pill")
        }
        // Int argument → String Catalog plural variants (English one/other, Arabic zero/one/two/few/many/other).
        return LocalizedStringResource("\(wholePills) pills", comment: "How many: number of pills per dose")
    }

    private func step(by offset: Int) -> PillCount? {
        guard let index = Self.steps.firstIndex(of: self) else { return nil }
        let newIndex = index + offset
        guard Self.steps.indices.contains(newIndex) else { return nil }
        return Self.steps[newIndex]
    }
}
