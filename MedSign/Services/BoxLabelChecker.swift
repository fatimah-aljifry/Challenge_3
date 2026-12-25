//
//  BoxLabelChecker.swift
//  MedSign
//
//  Service: checks that the photographed medicine box shows the medicine's name.
//
//  1. Read the words on the box photo on-device (Vision).
//  2. Compare them with the main word of the name ("Roaccutane 20 mg" → "roaccutane").
//     Small reading mistakes are allowed (one wrong letter, two for long names).
//

import CoreGraphics
import Foundation
import ImageIO
import Vision

nonisolated enum BoxLabelChecker {
    /// All text lines found on the box photo.
    @concurrent
    static func text(on image: CGImage, orientation: CGImagePropertyOrientation) async throws -> [String] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = [Locale.Language(identifier: "en"), Locale.Language(identifier: "ar")]
        let observations = try await request.perform(on: image, orientation: orientation)
        return observations.compactMap { $0.topCandidates(1).first?.string }
    }

    /// `nil` when the name has no word to look for (empty, or only "20 mg").
    static func boxShows(name: String, in boxText: [String]) -> Bool? {
        guard let keyword = keywords(in: name).first else { return nil }
        let words = boxText.flatMap(words(in:))
        // Also try the box text with spaces removed, for names split over two lines or words.
        let joined = words.joined()
        if joined.contains(keyword) { return true }
        let allowedMistakes = keyword.count >= 8 ? 2 : (keyword.count >= 5 ? 1 : 0)
        return words.contains { distance($0, keyword) <= allowedMistakes }
    }

    // MARK: Helpers

    /// Words worth matching, most important first: no numbers, units or form words.
    static func keywords(in name: String) -> [String] {
        let ignored: Set<String> = ["mg", "mcg", "ml", "iu", "tablet", "tablets", "capsule", "capsules",
                                    "tab", "tabs", "cap", "caps", "syrup", "cream", "drops"]
        return words(in: name).filter { $0.count >= 3 && !ignored.contains($0) && !$0.contains(where: \.isNumber) }
    }

    /// Lowercased words without accents or Arabic diacritics.
    private static func words(in text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }

    /// Number of letters to change, add or remove to turn `a` into `b` (Levenshtein).
    private static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        guard abs(a.count - b.count) <= 2 else { return .max }
        var previous = Array(0...b.count)
        for (i, charA) in a.enumerated() {
            var current = [i + 1]
            for (j, charB) in b.enumerated() {
                current.append(min(previous[j + 1] + 1, current[j] + 1, previous[j] + (charA == charB ? 0 : 1)))
            }
            previous = current
        }
        return previous[b.count]
    }
}
