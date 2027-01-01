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
    static let maxReminders = DoseAlarmID.maxReminders
    /// The language the booked alarms were written in.
    private static let alarmLanguageKey = "alarmLanguage"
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
        var existing = ((try? manager.alarms) ?? []).map { (id: $0.id, isScheduled: $0.state == .scheduled) }

        // The language was switched: booked alarms still have the old language's text, so book them again.
        let language = AppLanguage.current
        if UserDefaults.standard.string(forKey: Self.alarmLanguageKey) != language.rawValue {
            for alarm in existing where alarm.isScheduled {
                try? manager.cancel(id: alarm.id)
            }
            existing.removeAll { $0.isScheduled }
            UserDefaults.standard.set(language.rawValue, forKey: Self.alarmLanguageKey)
        }

        let plan = Self.plan(for: medications, existing: existing, now: now, calendar: calendar)
        for id in plan.cancel {
            try? manager.cancel(id: id)
        }
        for (id, medication, dose) in plan.book {
            do {
                _ = try await manager.schedule(id: id, configuration: configuration(for: dose, of: medication))
            } catch {
                // e.g. the system's alarm limit; the rest are booked on the next sync.
                break
            }
        }
    }

    struct Plan {
        var cancel: [Alarm.ID] = []
        var book: [(id: Alarm.ID, medication: Medication, dose: ScheduledDose)] = []
    }

    /// Which alarms to cancel and which to book — kept separate from AlarmKit so it can be checked.
    /// - A dose that's taken never keeps an alarm (its own or a "ring again" one).
    /// - Every day of the course gets its own alarms; each day's doses are tracked separately.
    static func plan(for medications: [Medication],
                     existing: [(id: Alarm.ID, isScheduled: Bool)],
                     now: Date,
                     calendar: Calendar) -> Plan {
        // Every dose that still has to be taken, from yesterday (late reminders) to a few days ahead.
        var untaken: [Alarm.ID: (Medication, ScheduledDose)] = [:]
        var stillNeededReminders = Set<Alarm.ID>()
        let today = calendar.startOfDay(for: now)
        // Medicines with no first dose time chosen never ring (their old alarms are cancelled below).
        for medication in medications where medication.hasAlarm {
            // At least a week ahead for "once a week", so its next dose always has an alarm.
            let lastDay = max(daysAhead, medication.frequency.daysBetweenDoseDays)
            for dayOffset in -1...lastDay {
                guard let day = calendar.date(byAdding: .day, value: dayOffset, to: today) else { continue }
                for dose in medication.scheduledDoses(on: day, calendar: calendar) where !dose.isTaken {
                    untaken[alarmID(for: dose)] = (medication, dose)
                    stillNeededReminders.formUnion(Self.reminderIDs(for: dose))
                }
            }
        }

        var plan = Plan()
        for alarm in existing {
            let keep: Bool
            if stillNeededReminders.contains(alarm.id) {
                keep = true // A "ring again" alarm for a dose that's still not taken.
            } else if let (_, dose) = untaken[alarm.id] {
                // A ringing alarm stays until it's answered; a booked one only if it's still ahead.
                keep = !alarm.isScheduled || dose.time > now
            } else {
                keep = false // Taken, or the medicine was deleted.
            }
            if !keep { plan.cancel.append(alarm.id) }
        }

        let booked = Set(existing.map(\.id))
        plan.book = untaken
            .filter { id, entry in entry.1.time > now && !booked.contains(id) }
            .map { (id: $0.key, medication: $0.value.0, dose: $0.value.1) }
            .sorted { $0.dose.time < $1.dose.time } // Soonest first, in case the system limit is hit.
        return plan
    }

    // MARK: Alarm buttons

    /// "Taken" on the alarm or the widget: logs the dose (once) and turns off its alarm and any reminders.
    func markTaken(_ target: DoseAlarmIntentDose) {
        let context = MedSignStore.container.mainContext
        if let medication = medication(withID: target.medicationID, in: context),
           let dose = medication.scheduledDoses(on: target.day).first(where: { $0.slotIndex == target.slotIndex }),
           !dose.isTaken {
            medication.logDose(slotIndex: dose.slotIndex, on: dose.day)
            try? context.save()
        }
        // The widgets show the next dose straight away (also when this came from the widget's ✓).
        WidgetSnapshotWriter.update(in: context)
        // Always silence this dose's alarm and its reminders, even if saving failed.
        for reminder in 0...Self.maxReminders {
            try? manager.cancel(id: Self.alarmID(medicationID: target.medicationID, day: target.day,
                                                 slotIndex: target.slotIndex, reminder: reminder))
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
        // Written in the language chosen in the app (not the one it started in).
        let language = AppLanguage.current
        let title = language.resource(LocalizedStringResource("Time for your medicine", comment: "Alarm title when a dose is due"))
        let taken = AlarmButton(
            text: language.resource(LocalizedStringResource("Taken", comment: "Alarm button: marks the dose as taken")),
            textColor: .white,
            systemImageName: "checkmark.circle.fill"
        )
        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) {
            // The system adds its own Stop control.
            alert = AlarmPresentation.Alert(title: title, secondaryButton: taken, secondaryButtonBehavior: .custom)
        } else {
            let stop = AlarmButton(
                text: language.resource(LocalizedStringResource("Stop", comment: "Alarm button that turns the alarm off (doesn't mark the dose taken)")),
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
        alarmID(medicationID: dose.medicationID, day: dose.day, slotIndex: dose.slotIndex, reminder: reminder)
    }

    static func alarmID(medicationID: UUID, day: Date, slotIndex: Int, reminder: Int = 0) -> Alarm.ID {
        // Shared with the widget, which cancels the same alarms when its ✓ is tapped.
        DoseAlarmID.make(medicationID: medicationID, day: day, slotIndex: slotIndex, reminder: reminder)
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
