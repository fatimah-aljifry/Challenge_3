//
//  DoseAlarmIntents.swift
//  MedSign
//
//  Intents: what the ringing alarm's buttons do. They run in the app, in the background.
//  - Taken: marks the dose taken and turns the alarm off.
//  - Stop (system slider): not taken yet → rings again in 10 minutes, up to 3 times.
//

import AppIntents
import Foundation

/// The dose an alarm belongs to, passed to the intents as plain values.
struct DoseAlarmIntentDose {
    let medicationID: UUID
    let day: Date
    let slotIndex: Int
}

struct MarkDoseTakenIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Mark dose taken"
    static let isDiscoverable = false

    @Parameter(title: "Medicine") var medicationID: String
    @Parameter(title: "Day") var day: Date
    @Parameter(title: "Dose") var slotIndex: Int

    init() {}

    init(dose: ScheduledDose) {
        medicationID = dose.medicationID.uuidString
        day = dose.day
        slotIndex = dose.slotIndex
    }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: medicationID) {
            await AlarmScheduler.shared.markTaken(DoseAlarmIntentDose(medicationID: id, day: day, slotIndex: slotIndex))
        }
        return .result()
    }
}

struct RemindAgainIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Remind me again"
    static let isDiscoverable = false

    @Parameter(title: "Medicine") var medicationID: String
    @Parameter(title: "Day") var day: Date
    @Parameter(title: "Dose") var slotIndex: Int
    /// 0 for the dose's own alarm, then 1, 2, 3 for the reminders.
    @Parameter(title: "Reminder") var reminder: Int

    init() {}

    init(dose: ScheduledDose, reminder: Int) {
        medicationID = dose.medicationID.uuidString
        day = dose.day
        slotIndex = dose.slotIndex
        self.reminder = reminder
    }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: medicationID) {
            await AlarmScheduler.shared.remindAgain(
                DoseAlarmIntentDose(medicationID: id, day: day, slotIndex: slotIndex),
                after: reminder
            )
        }
        return .result()
    }
}
