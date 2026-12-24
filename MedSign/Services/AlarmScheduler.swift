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
//  - The alarm only reminds. Stop doesn't mark the dose taken; that happens in the app.
//  - "Remind me later" brings the alarm back after 10 minutes (AlarmKit countdown).
//

import ActivityKit
import AlarmKit
import CryptoKit
import SwiftUI
import UIKit

final class AlarmScheduler {
    static let shared = AlarmScheduler()

    /// How many days ahead alarms are booked (today + 3). Refreshed every time the app opens.
    static let daysAhead = 3
    static let snoozeDuration: TimeInterval = 10 * 60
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

        // Every dose in the window that still has to be taken (past ones too, for snoozed alarms).
        var untaken: [Alarm.ID: (Medication, ScheduledDose)] = [:]
        let today = calendar.startOfDay(for: now)
        for dayOffset in 0...Self.daysAhead {
            guard let day = calendar.date(byAdding: .day, value: dayOffset, to: today) else { continue }
            for medication in medications {
                for dose in medication.scheduledDoses(on: day, calendar: calendar) where !dose.isTaken {
                    untaken[Self.alarmID(for: dose)] = (medication, dose)
                }
            }
        }

        let existing = (try? manager.alarms) ?? []
        for alarm in existing {
            let isUpcoming = untaken[alarm.id].map { $0.1.time > now } ?? false
            // A ringing or snoozed alarm stays until its dose is taken (or its medicine deleted).
            let keep = alarm.state == .scheduled ? isUpcoming : untaken[alarm.id] != nil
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

    private func configuration(for dose: ScheduledDose,
                               of medication: Medication) -> AlarmManager.AlarmConfiguration<DoseAlarmMetadata> {
        let title = LocalizedStringResource("Time for your medicine", comment: "Alarm title when a dose is due")
        let remindLater = AlarmButton(
            text: LocalizedStringResource("Remind me later", comment: "Alarm button: ring again in 10 minutes"),
            textColor: .white,
            systemImageName: "clock.arrow.circlepath"
        )
        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) {
            // The system adds its own Stop button.
            alert = AlarmPresentation.Alert(title: title, secondaryButton: remindLater,
                                            secondaryButtonBehavior: .countdown)
        } else {
            let stop = AlarmButton(
                text: LocalizedStringResource("Stop", comment: "Alarm button that turns the alarm off (doesn't mark the dose taken)"),
                textColor: .white,
                systemImageName: "stop.circle"
            )
            alert = AlarmPresentation.Alert(title: title, stopButton: stop, secondaryButton: remindLater,
                                            secondaryButtonBehavior: .countdown)
        }
        let countdown = AlarmPresentation.Countdown(
            title: LocalizedStringResource("Medicine reminder", comment: "Lock Screen title while a reminder is snoozed"),
            pauseButton: nil
        )
        let metadata = DoseAlarmMetadata(
            medicationID: medication.id,
            slotIndex: dose.slotIndex,
            doseTime: dose.time,
            photo: Self.lockScreenPhoto(from: medication.thumbnailData)
        )
        let attributes = AlarmAttributes(
            presentation: AlarmPresentation(alert: alert, countdown: countdown),
            metadata: metadata,
            tintColor: Color.medSignBrand
        )
        return AlarmManager.AlarmConfiguration(
            countdownDuration: Alarm.CountdownDuration(preAlert: nil, postAlert: Self.snoozeDuration),
            schedule: .fixed(dose.time),
            attributes: attributes,
            sound: .default
        )
    }

    /// Same dose → same ID, so re-syncing never books an alarm twice.
    static func alarmID(for dose: ScheduledDose) -> Alarm.ID {
        let key = "\(dose.medicationID.uuidString)|\(Int(dose.day.timeIntervalSince1970))|\(dose.slotIndex)"
        let digest = Insecure.MD5.hash(data: Data(key.utf8))
        return digest.withUnsafeBytes { UUID(uuid: $0.load(as: uuid_t.self)) }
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
