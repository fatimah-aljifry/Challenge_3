//
//  MarkDoseTakenIntent.swift
//  MedSign (shared by the app and the MedSignAlarm extension)
//
//  Intent: "Taken" — on the ringing alarm and on the medium Home Screen widget's ✓.
//  A Live Activity intent always runs in the app's process (in the background), even when
//  tapped on a widget, so it can save to the app's database and turn the alarm off.
//  The widget extension only needs the type to build its button.
//

import AppIntents
import Foundation

struct MarkDoseTakenIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Mark dose taken"
    static let isDiscoverable = false

    @Parameter(title: "Medicine") var medicationID: String
    @Parameter(title: "Day") var day: Date
    @Parameter(title: "Dose") var slotIndex: Int

    init() {}

    init(medicationID: UUID, day: Date, slotIndex: Int) {
        self.medicationID = medicationID.uuidString
        self.day = day
        self.slotIndex = slotIndex
    }

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        if let id = UUID(uuidString: medicationID) {
            await AlarmScheduler.shared.markTaken(DoseAlarmIntentDose(medicationID: id, day: day, slotIndex: slotIndex))
        }
        #endif
        return .result()
    }
}

#if !WIDGET_EXTENSION
extension MarkDoseTakenIntent {
    init(dose: ScheduledDose) {
        self.init(medicationID: dose.medicationID, day: dose.day, slotIndex: dose.slotIndex)
    }
}
#endif
