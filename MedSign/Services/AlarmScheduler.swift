//
//  AlarmScheduler.swift
//  MedSign
//
//  Service: books and cancels the medicine alarms with AlarmKit.
//
//  Logic
//  - One one-time alarm per dose that isn't taken yet, for today and the next few days.
//  - Re-synced whenever the medicines, the taken doses or the day change, so a dose that is
//    checked off early never rings (it could make someone take it twice).
//  - "Taken" on the alarm marks the dose taken (like checking it off on Home).
//  - Stop doesn't mark it taken: the alarm comes back after 10 minutes, at most 3 more times.
//

import ActivityKit
import AlarmKit
import CryptoKit
import SwiftData
import SwiftUI
import UIKit

final class AlarmScheduler {
    static let shared = AlarmScheduler()

    /// How many days ahead alarms are booked (today + 3). Refreshed every time the app opens.
    static let daysAhead = 3
    static let snoozeDuration: TimeInterval = 10 * 60
    /// Extra alarms after Stop, while the dose isn't taken.
    static let maxReminders = 3
    /// Box photo shown in the Lock Screen countdown (kept tiny for the 4 KB Live Activity limit).
    private static let photoMaxPixelSize: CGFloat = 96
    private static let photoMaxBytes = 2_000

    private let manager = AlarmManager.shared
    private let haptics = AlarmHaptics()

    var isAuthorized: Bool { manager.authorizationState == .authorized }

    // MARK: Permission

    /// Shows the system prompt (NSAlarmKitUsageDescription) the first time only.
    @discardableResult
    func requestAuthorizationIfNeeded() async -> Bool {
        switch manager.authorizationState {
        case .authorized: return true
        case .notDetermined: return (try? await manager.requestAuthorization()) == .authorized
        default: return false
        }
    }

    // MARK: Scheduling

    /// Makes the booked alarms match the medicines: books missing ones and cancels ones no longer needed.
    func reschedule(for medications: [Medication], now: Date = .now, calendar: Calendar = .current) async {
        guard isAuthorized else { return }

        // Every dose that still has to be taken, from yesterday (late reminders) to a few days ahead.
        var untaken: [Alarm.ID: (Medication, ScheduledDose)] = [:]
        var reminderIDs = Set<Alarm.ID>()
        let today = calendar.startOfDay(for: now)
        for dayOffset in -1...Self.daysAhead {
            guard let day = calendar.date(byAdding: .day, value: dayOffset, to: today) else { continue }
            for medication in medications {
                for dose in medication.scheduledDoses(on: day, calendar: calendar) where !dose.isTaken {
                    untaken[Self.alarmID(for: dose)] = (medication, dose)
                    reminderIDs.formUnion(Self.reminderIDs(for: dose))
                }
            }
        }

        let existing = (try? manager.alarms) ?? []
        for alarm in existing {
            let keep: Bool
            if reminderIDs.contains(alarm.id) {
                keep = true // A "ring again" alarm for a dose that's still not taken.
            } else if let (_, dose) = untaken[alarm.id] {
                // A ringing alarm stays until it's answered; a booked one only if it's still ahead.
                keep = alarm.state != .scheduled || dose.time > now
            } else {
                keep = false // Taken, or the medicine was deleted.
            }
            if !keep { try? manager.cancel(id: alarm.id) }
        }

        let booked = Set(existing.map(\.id))
        for (id, (medication, dose)) in untaken where dose.time > now && !booked.contains(id) {
            do {
                _ = try await manager.schedule(id: id, configuration: configuration(for: dose, of: medication))
            } catch {
                // e.g. the system's alarm limit; the rest are booked on the next sync.
                break
            }
        }
    }

    // MARK: Alarm buttons

    /// "Taken" on the alarm: logs the dose (once) and turns off its alarm and any reminders.
    func markTaken(_ target: DoseAlarmIntentDose) {
        let context = MedSignStore.container.mainContext
        if let medication = medication(withID: target.medicationID, in: context),
           let dose = medication.scheduledDoses(on: target.day).first(where: { $0.slotIndex == target.slotIndex }) {
            if !dose.isTaken {
                medication.logDose(slotIndex: dose.slotIndex, on: dose.day)
                try? context.save()
            }
            for id in [Self.alarmID(for: dose)] + Self.reminderIDs(for: dose) {
                try? manager.cancel(id: id)
            }
        }
    }

    /// Stop on the alarm: if the dose still isn't taken, ring again in 10 minutes (up to `maxReminders`).
    func remindAgain(_ target: DoseAlarmIntentDose, after reminder: Int) async {
        guard isAuthorized, reminder < Self.maxReminders else { return }
        let context = MedSignStore.container.mainContext
        guard let medication = medication(withID: target.medicationID, in: context),
              let dose = medication.scheduledDoses(on: target.day).first(where: { $0.slotIndex == target.slotIndex }),
              !dose.isTaken else { return }
        let next = reminder + 1
        _ = try? await manager.schedule(
            id: Self.alarmID(for: dose, reminder: next),
            configuration: configuration(for: dose, of: medication, reminder: next,
                                         ringsAt: .now.addingTimeInterval(Self.snoozeDuration))
        )
    }

    // MARK: Ringing (app open)

    /// While MedSign is open and an alarm rings, the phone also taps 3 times, repeatedly,
    /// as a recognisable "time for your medicine" signal.
    func watchRingingAlarms() async {
        var ringing: Task<Void, Never>?
        for await alarms in manager.alarmUpdates {
            let isRinging = alarms.contains { $0.state == .alerting }
            if isRinging, ringing == nil {
                ringing = Task { [haptics] in
                    while !Task.isCancelled {
                        haptics.playThreeTaps()
                        try? await Task.sleep(for: AlarmHaptics.repeatInterval)
                    }
                }
            } else if !isRinging {
                ringing?.cancel()
                ringing = nil
            }
        }
        ringing?.cancel()
    }

    // MARK: Private

    /// - Parameters:
    ///   - reminder: 0 for the dose's own alarm, 1…`maxReminders` for the "ring again" ones.
    ///   - ringsAt: when it rings; the dose time by default.
    private func configuration(for dose: ScheduledDose,
                               of medication: Medication,
                               reminder: Int = 0,
                               ringsAt: Date? = nil) -> AlarmManager.AlarmConfiguration<DoseAlarmMetadata> {
        let title = LocalizedStringResource("Time for your medicine", comment: "Alarm title when a dose is due")
        let taken = AlarmButton(
            text: LocalizedStringResource("Taken", comment: "Alarm button: marks the dose as taken"),
            textColor: .white,
            systemImageName: "checkmark.circle.fill"
        )
        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) {
            // The system adds its own Stop control.
            alert = AlarmPresentation.Alert(title: title, secondaryButton: taken, secondaryButtonBehavior: .custom)
        } else {
            let stop = AlarmButton(
                text: LocalizedStringResource("Stop", comment: "Alarm button that turns the alarm off (doesn't mark the dose taken)"),
                textColor: .white,
                systemImageName: "stop.circle"
            )
            alert = AlarmPresentation.Alert(title: title, stopButton: stop, secondaryButton: taken,
                                            secondaryButtonBehavior: .custom)
        }
        let metadata = DoseAlarmMetadata(
            medicationID: medication.id,
            slotIndex: dose.slotIndex,
            doseTime: dose.time,
            photo: Self.lockScreenPhoto(from: medication.thumbnailData)
        )
        let attributes = AlarmAttributes(
            presentation: AlarmPresentation(alert: alert),
            metadata: metadata,
            tintColor: Color.medSignBrand
        )
        return AlarmManager.AlarmConfiguration(
            schedule: .fixed(ringsAt ?? dose.time),
            attributes: attributes,
            stopIntent: RemindAgainIntent(dose: dose, reminder: reminder),
            secondaryIntent: MarkDoseTakenIntent(dose: dose),
            sound: .default
        )
    }

    /// Same dose → same ID, so re-syncing never books an alarm twice.
    /// Reminders (1…3) get their own IDs; 0 keeps the original ID so already-booked alarms still match.
    static func alarmID(for dose: ScheduledDose, reminder: Int = 0) -> Alarm.ID {
        var key = "\(dose.medicationID.uuidString)|\(Int(dose.day.timeIntervalSince1970))|\(dose.slotIndex)"
        if reminder > 0 { key += "|r\(reminder)" }
        let digest = Insecure.MD5.hash(data: Data(key.utf8))
        return digest.withUnsafeBytes { UUID(uuid: $0.load(as: uuid_t.self)) }
    }

    private static func reminderIDs(for dose: ScheduledDose) -> [Alarm.ID] {
        (1...maxReminders).map { alarmID(for: dose, reminder: $0) }
    }

    private func medication(withID id: UUID, in context: ModelContext) -> Medication? {
        var descriptor = FetchDescriptor<Medication>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// A ~96 px JPEG of the box photo, or `nil` if there's no photo or it can't be made small enough.
    private static func lockScreenPhoto(from thumbnailData: Data) -> Data? {
        guard let image = UIImage(data: thumbnailData) else { return nil }
        let scale = photoMaxPixelSize / max(image.size.width * image.scale, image.size.height * image.scale, 1)
        let size = CGSize(width: image.size.width * image.scale * min(scale, 1),
                          height: image.size.height * image.scale * min(scale, 1))
        let small = image.preparingThumbnail(of: size) ?? image
        for quality in [0.6, 0.4, 0.2] {
            if let data = small.jpegData(compressionQuality: quality), data.count <= photoMaxBytes {
                return data
            }
        }
        return nil
    }
}
