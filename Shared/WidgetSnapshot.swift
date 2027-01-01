//
//  WidgetSnapshot.swift
//  MedSign (shared by the app and the MedSignAlarm extension)
//
//  Model: the upcoming doses the Home Screen widgets show. The app writes it into the shared
//  App Group folder whenever a medicine or a taken dose changes; the widgets only read it.
//  Plain values only, so the widget doesn't need the app's database.
//

import CryptoKit
import Foundation

/// The AlarmKit ID of a dose's alarm, so the app and the widget cancel exactly the same alarms.
/// Same dose → same ID, so re-syncing never books an alarm twice.
/// Reminders (1…`maxReminders`) get their own IDs; 0 is the dose's own alarm.
nonisolated enum DoseAlarmID {
    /// Extra "ring again" alarms after Stop, while the dose isn't taken.
    static let maxReminders = 3

    static func make(medicationID: UUID, day: Date, slotIndex: Int, reminder: Int = 0) -> UUID {
        var key = "\(medicationID.uuidString)|\(Int(day.timeIntervalSince1970))|\(slotIndex)"
        if reminder > 0 { key += "|r\(reminder)" }
        let digest = Insecure.MD5.hash(data: Data(key.utf8))
        return digest.withUnsafeBytes { UUID(uuid: $0.load(as: uuid_t.self)) }
    }
}

nonisolated struct WidgetSnapshot: Codable, Sendable {
    /// Scheduled doses from today to a few days ahead, in time order.
    var doses: [Dose]

    nonisolated struct Dose: Codable, Hashable, Sendable {
        let medicationID: UUID
        /// The schedule day the dose belongs to (with `slotIndex`, identifies it for "Taken").
        let day: Date
        let slotIndex: Int
        let time: Date
        var isTaken: Bool
        let name: String
        /// `MealTiming` raw value: "beforeMeal", "afterMeal", "beforeSleep" or "emptyStomach".
        let mealTiming: String
        /// Pills per dose in halves (4 = 2 pills, 1 = ½ pill).
        let pillHalves: Int
        /// `TimeOfDay` raw value ("morning", "noon", "evening", "night") — the same sun / moon the
        /// medicine's profile shows for this dose. `nil` in older snapshots (the widget then uses the clock).
        var timeOfDay: String? = nil
        /// When it was taken (`nil` if not taken, or in older snapshots).
        var takenAt: Date? = nil
    }

    static let empty = WidgetSnapshot(doses: [])

    /// How long a dose just ticked stays on the small / medium widget, so its ✓ can be tapped again to undo.
    static let undoWindow: TimeInterval = 5 * 60
}

// MARK: - Shared storage

nonisolated enum WidgetStore {
    static let appGroupID = "group.com.teamnineteen.medicines.medsign"
    /// WidgetKit kind of the "Next dose" widget, used to reload it.
    static let nextDoseKind = "NextDoseWidget"
    /// WidgetKit kind of the one-medicine widget (medium / large).
    static let medicineKind = "MedicineWidget"

    private static var folder: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroupID)?
            .appending(path: "Widget", directoryHint: .isDirectory)
    }

    private static var snapshotURL: URL? {
        folder?.appending(path: "snapshot.json")
    }

    /// Box photo (small version) for a medicine, saved next to the snapshot.
    static func photoURL(for medicationID: UUID) -> URL? {
        folder?.appending(path: "\(medicationID.uuidString).jpg")
    }

    static func read() -> WidgetSnapshot {
        guard let url = snapshotURL,
              let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else {
            return .empty
        }
        return snapshot
    }

    // MARK: Ticks from the widget

    /// A dose ticked on the widget. The widget can't open the app's database, so it saves the tick
    /// here; the app logs it the next time it opens (`HomeViewModel.applyWidgetTicks`).
    nonisolated struct PendingTick: Codable, Hashable, Sendable {
        let medicationID: UUID
        let day: Date
        let slotIndex: Int
        let takenAt: Date
    }

    private static var pendingURL: URL? {
        folder?.appending(path: "pending-ticks.json")
    }

    static func pendingTicks() -> [PendingTick] {
        guard let url = pendingURL, let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([PendingTick].self, from: data)) ?? []
    }

    static func setPendingTicks(_ ticks: [PendingTick]) {
        guard let folder, let url = pendingURL else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if ticks.isEmpty {
            try? FileManager.default.removeItem(at: url)
        } else if let data = try? JSONEncoder().encode(ticks) {
            try? data.write(to: url, options: .atomic)
        }
    }

    /// A ✓ undone on the widget for a dose the app had already logged; the app removes the log when it opens.
    nonisolated struct PendingUntick: Codable, Hashable, Sendable {
        let medicationID: UUID
        let day: Date
        let slotIndex: Int
    }

    private static var pendingUntickURL: URL? {
        folder?.appending(path: "pending-unticks.json")
    }

    static func pendingUnticks() -> [PendingUntick] {
        guard let url = pendingUntickURL, let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([PendingUntick].self, from: data)) ?? []
    }

    static func setPendingUnticks(_ unticks: [PendingUntick]) {
        guard let folder, let url = pendingUntickURL else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if unticks.isEmpty {
            try? FileManager.default.removeItem(at: url)
        } else if let data = try? JSONEncoder().encode(unticks) {
            try? data.write(to: url, options: .atomic)
        }
    }

    /// The widget's ✓: shows the dose as taken straight away and remembers it for the app.
    static func tick(medicationID: UUID, day: Date, slotIndex: Int, at date: Date = .now) {
        guard setTaken(true, at: date, medicationID: medicationID, day: day, slotIndex: slotIndex) else { return }
        // Ticked again after an undo: the undo no longer applies.
        let unticks = pendingUnticks()
        let remaining = unticks.filter { !($0.medicationID == medicationID && $0.day == day && $0.slotIndex == slotIndex) }
        if remaining.count != unticks.count {
            setPendingUnticks(remaining)
            return  // The app still has its own log of this dose.
        }
        var ticks = pendingTicks()
        if !ticks.contains(where: { $0.medicationID == medicationID && $0.day == day && $0.slotIndex == slotIndex }) {
            ticks.append(PendingTick(medicationID: medicationID, day: day, slotIndex: slotIndex, takenAt: date))
            setPendingTicks(ticks)
        }
    }

    /// Undo on the widget (tapping a green ✓ again): the dose shows as not taken straight away.
    /// A tick the app hasn't seen yet is simply dropped; otherwise the app removes its log when it opens.
    static func untick(medicationID: UUID, day: Date, slotIndex: Int) {
        guard setTaken(false, at: nil, medicationID: medicationID, day: day, slotIndex: slotIndex) else { return }
        let ticks = pendingTicks()
        let remaining = ticks.filter { !($0.medicationID == medicationID && $0.day == day && $0.slotIndex == slotIndex) }
        if remaining.count != ticks.count {
            setPendingTicks(remaining)
            return
        }
        var unticks = pendingUnticks()
        let untick = PendingUntick(medicationID: medicationID, day: day, slotIndex: slotIndex)
        if !unticks.contains(untick) {
            unticks.append(untick)
            setPendingUnticks(unticks)
        }
    }

    /// Changes one dose in the saved snapshot. `false` if the dose isn't in it.
    private static func setTaken(_ isTaken: Bool, at date: Date?, medicationID: UUID, day: Date, slotIndex: Int) -> Bool {
        var snapshot = read()
        guard let index = snapshot.doses.firstIndex(where: {
            $0.medicationID == medicationID && $0.day == day && $0.slotIndex == slotIndex
        }) else { return false }
        snapshot.doses[index].isTaken = isTaken
        snapshot.doses[index].takenAt = date
        if let url = snapshotURL, let data = try? JSONEncoder().encode(snapshot) {
            try? data.write(to: url, options: .atomic)
        }
        return true
    }

    /// Saves the snapshot and the photos it needs, and removes photos of deleted medicines.
    static func write(_ snapshot: WidgetSnapshot, photos: [UUID: Data]) {
        guard let folder, let snapshotURL else { return }
        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(snapshot) {
            try? data.write(to: snapshotURL, options: .atomic)
        }
        for (id, data) in photos where !data.isEmpty {
            if let url = photoURL(for: id) { try? data.write(to: url, options: .atomic) }
        }
        let keep = Set(photos.keys.map { "\($0.uuidString).jpg" })
        let files = (try? fileManager.contentsOfDirectory(atPath: folder.path())) ?? []
        for file in files where file.hasSuffix(".jpg") && !keep.contains(file) {
            try? fileManager.removeItem(at: folder.appending(path: file))
        }
    }
}
