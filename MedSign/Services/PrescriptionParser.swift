//
//  PrescriptionParser.swift
//  MedSign
//
//  Service: turns the text of one prescription row into MedSign's form values.
//
//  Input (Wasfaty / Raqeeb drugs table):
//    Medication:   "isotretinoin 20 mg capsule, roaccutane, blister pack"
//    Instructions: "20 mg, daily, Oral for 60 Day as needed"
//  Output: name "Roaccutane 20 mg", once daily (flagged: also says "as needed"), 1 pill, 2 months.
//
//  Rules
//  - How often: "every N hours", "N times", BID/TID/QID, "daily", "as needed"/PRN (+ Arabic).
//    A schedule wins over "as needed" when both appear, but is flagged for review.
//  - How many: prescribed dose ÷ capsule/tablet strength (20 mg ÷ 20 mg = 1), or "2 tablets".
//  - How long: "for 60 Day" → 60 days → 2 months (the form allows 1–30 of a unit).
//  - Anything not found gets the form's default and is flagged.
//

import Foundation

nonisolated enum PrescriptionParser {
    static func item(medication: String, instructions: String) -> PrescriptionItem {
        let medicationText = normalized(medication)
        let instructionText = normalized(instructions)
        var needsReview = Set<PrescriptionItem.Field>()

        let frequency = frequency(in: instructionText) ?? {
            needsReview.insert(.frequency)
            return .onceDaily
        }()
        if frequency.isScheduled, mentionsAsNeeded(instructionText) {
            needsReview.insert(.frequency) // e.g. "daily … as needed"
        }

        // When and How many are required on the form: if the prescription doesn't say, they stay
        // empty ("Choose") so they're picked by hand instead of guessed.
        let pillCount = pillCount(instructions: instructionText, medication: medicationText)

        var duration = CourseDuration.standard
        if let (found, isExact) = courseDuration(in: instructionText) {
            duration = found
            if !isExact { needsReview.insert(.courseDuration) }
        } else if frequency.isScheduled {
            needsReview.insert(.courseDuration)
        }

        return PrescriptionItem(
            name: name(from: medication),
            mealTiming: mealTiming(in: instructionText),
            pillCount: pillCount,
            frequency: frequency,
            courseDuration: duration,
            needsReview: needsReview,
            instructions: instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    // MARK: Name

    /// "isotretinoin 20 mg capsule, roaccutane, blister pack" → "Roaccutane 20 mg" (the name on the box).
    static func name(from medication: String) -> String {
        let parts = medication
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard let first = parts.first else { return "" }
        let strength = firstMatch(of: strengthPattern, in: normalized(first)).map { "\($0[1]) \($0[2])" }
        if parts.count > 1, !parts[1].contains(where: \.isNumber) {
            let brand = parts[1].localizedCapitalized
            return [brand, strength].compactMap { $0 }.joined(separator: " ")
        }
        return first.prefix(1).uppercased() + first.dropFirst()
    }

    // MARK: How often

    static func frequency(in text: String) -> Frequency? {
        if let hours = firstMatch(of: #"(?:every|q|كل)\s*(\d+)\s*(?:hours?|hrs?|h\b|ساعات|ساعة)"#, in: text)
            .flatMap({ Int($0[1]) }) {
            switch hours {
            case 4: return .every4Hours
            case 6: return .every6Hours
            case 8: return .every8Hours
            case 12: return .every12Hours
            case 24: return .onceDaily
            default: break
            }
        }
        if let times = firstMatch(of: #"(\d+)\s*(?:times|x)\b"#, in: text).flatMap({ Int($0[1]) }) {
            switch times {
            case 1: return .onceDaily
            case 2: return .twiceDaily
            case 3: return .threeTimesDaily
            case 4: return .fourTimesDaily
            default: break
            }
        }
        let rules: [(Frequency, [String])] = [
            // Before the daily words, since "once a week" also contains "once".
            (.onceWeekly, ["once a week", "once weekly", "weekly", "every week", "every 7 days", "q week", "qwk",
                           "مرة في الأسبوع", "مرة في الاسبوع", "مرة أسبوعيا", "مرة اسبوعيا", "أسبوعيا", "اسبوعيا",
                           "أسبوعياً", "اسبوعياً", "كل أسبوع", "كل اسبوع"]),
            (.fourTimesDaily, ["four times", "qid", "q.i.d", "أربع مرات", "اربع مرات"]),
            (.threeTimesDaily, ["three times", "tid", "t.i.d", "ثلاث مرات"]),
            (.twiceDaily, ["twice", "two times", "bid", "b.i.d", "مرتين"]),
            (.onceDaily, ["once", "daily", "every day", "a day", "od", "qd", "q.d", "مرة", "يوميا", "يومياً"])
        ]
        for (frequency, keywords) in rules where keywords.contains(where: { contains(text, word: $0) }) {
            return frequency
        }
        return mentionsAsNeeded(text) ? .asNeeded : nil
    }

    static func mentionsAsNeeded(_ text: String) -> Bool {
        ["as needed", "when needed", "if needed", "prn", "p.r.n", "عند الحاجة"]
            .contains { contains(text, word: $0) }
    }

    // MARK: How many

    /// Dose ÷ strength in the same unit (20 mg of a 20 mg capsule = 1), or an explicit "2 tablets".
    static func pillCount(instructions: String, medication: String) -> PillCount? {
        if let dose = firstMatch(of: strengthPattern, in: instructions),
           let strength = firstMatch(of: strengthPattern, in: medication),
           dose[2] == strength[2],
           let doseValue = Double(dose[1]), let strengthValue = Double(strength[1]), strengthValue > 0 {
            let halves = doseValue / strengthValue * 2
            let rounded = halves.rounded()
            if abs(halves - rounded) < 0.01, PillCount.steps.contains(PillCount(halves: Int(rounded))) {
                return PillCount(halves: Int(rounded))
            }
        }
        let units = #"(?:tablets?|tabs?|capsules?|caps?|pills?|حبة|حبات|حبوب|قرص|أقراص|كبسولة|كبسولات)"#
        if let match = firstMatch(of: #"(\d+(?:\.\d+)?|½|half|one|two|three)\s*"# + units, in: instructions) {
            let words = ["½": 0.5, "half": 0.5, "one": 1, "two": 2, "three": 3]
            if let count = Double(match[1]) ?? words[match[1]] {
                let halves = PillCount(halves: Int((count * 2).rounded()))
                if PillCount.steps.contains(halves) { return halves }
            }
        }
        // Arabic puts the number after the word or uses the dual: "حبة واحدة" = 1, "حبتين" = 2, "نصف حبة" = ½.
        if firstMatch(of: #"نصف\s*(?:حبة|قرص|كبسولة)"#, in: instructions) != nil { return PillCount(halves: 1) }
        if firstMatch(of: #"(?:حبتين|حبتان|قرصين|قرصان|كبسولتين|كبسولتان)"#, in: instructions) != nil {
            return PillCount(halves: 4)
        }
        if firstMatch(of: #"(?:حبة|قرص|كبسولة)\s*(?:واحدة|واحد)"#, in: instructions) != nil { return .one }
        return nil
    }

    // MARK: How long

    /// "for 60 Day" → (2 months, exact). `isExact` is false when it had to be rounded to fit the form.
    static func courseDuration(in text: String) -> (CourseDuration, isExact: Bool)? {
        let pattern = #"(\d+)\s*(days?|weeks?|months?|يوم|أيام|ايام|أسبوع|أسابيع|اسبوع|اسابيع|شهر|أشهر|اشهر)"#
        guard let match = firstMatch(of: pattern, in: text), let value = Int(match[1]), value > 0 else {
            return nil
        }
        let unit = match[2]
        let range = CourseDuration.valueRange
        // أسبوع / اسبوع (week) and أسابيع / اسابيع (weeks).
        if unit.hasPrefix("week") || unit.contains("سبوع") || unit.contains("سابيع") {
            return (CourseDuration(value: value, unit: .weeks), range.contains(value))
        }
        if unit.hasPrefix("month") || unit.contains("شهر") {
            return (CourseDuration(value: value, unit: .months), range.contains(value))
        }
        // Days: keep days when they fit, otherwise whole weeks or months.
        if range.contains(value) { return (CourseDuration(value: value, unit: .days), true) }
        if value % 7 == 0, range.contains(value / 7) { return (CourseDuration(value: value / 7, unit: .weeks), true) }
        if value % 30 == 0 { return (CourseDuration(value: value / 30, unit: .months), true) }
        let months = max(1, Int((Double(value) / 30).rounded()))
        return (CourseDuration(value: months, unit: .months), false)
    }

    // MARK: When

    static func mealTiming(in text: String) -> MealTiming? {
        let rules: [(MealTiming, [String])] = [
            (.emptyStomach, ["empty stomach", "على معدة فارغة", "على الريق"]),
            (.beforeSleep, ["bedtime", "at night", "before sleep", "قبل النوم"]),
            (.beforeMeal, ["before meal", "before food", "before eating", "قبل الأكل", "قبل الاكل", "قبل الوجبة"]),
            (.afterMeal, ["after meal", "after food", "after eating", "with food", "with meal",
                          "بعد الأكل", "بعد الاكل", "بعد الوجبة", "مع الأكل"])
        ]
        return rules.first { _, keywords in keywords.contains { contains(text, word: $0) } }?.0
    }

    // MARK: Helpers

    /// "20 mg", "2.5 ml", "500mcg" → [whole, number, unit].
    private static let strengthPattern = #"(\d+(?:\.\d+)?)\s*(mg|mcg|µg|g|ml|iu)\b"#

    /// Lowercased, Arabic-Indic digits → 0-9, so one set of rules works for both languages.
    static func normalized(_ text: String) -> String {
        let digits: [Character: Character] = [
            "٠": "0", "١": "1", "٢": "2", "٣": "3", "٤": "4", "٥": "5", "٦": "6", "٧": "7", "٨": "8", "٩": "9"
        ]
        return String(text.lowercased().map { digits[$0] ?? $0 })
            .replacingOccurrences(of: "\n", with: " ")
    }

    /// Whole-word match, so "od" doesn't match inside "food".
    private static func contains(_ text: String, word: String) -> Bool {
        let escaped = NSRegularExpression.escapedPattern(for: word)
        return firstMatch(of: #"(?<![\p{L}\p{N}])"# + escaped + #"(?![\p{L}\p{N}])"#, in: text) != nil
    }

    /// Capture groups of the first match (index 0 = whole match).
    private static func firstMatch(of pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else {
            return nil
        }
        return (0..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
        }
    }
}
