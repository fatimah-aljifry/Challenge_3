//
//  WidgetSnapshotWriter.swift
//  MedSign
//
//  Service: keeps the Home Screen widgets up to date. Writes the upcoming doses (and each
//  medicine's small box photo) into the shared App Group folder, then asks WidgetKit to reload.
//  Called when Home's medicines or taken doses change, and after "Taken" on an alarm or widget.
//

import Foundation
import SwiftData
import WidgetKit

enum WidgetSnapshotWriter {
    /// Days of doses after today, so the widget stays right for a while even if the app isn't opened.
    static let daysAhead = 3

    static func update(with medications: [Medication], now: Date = .now, calendar: Calendar = .current) {
        WidgetStore.write(snapshot(for: medications, now: now, calendar: calendar),
                          photos: Dictionary(medications.map { ($0.id, $0.thumbnailData) },
                                             uniquingKeysWith: { first, _ in first }))
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetStore.nextDoseKind)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetStore.medicineKind)
    }

    /// Same, reading every medicine from the store (for the alarm and widget "Taken" buttons).
    static func update(in context: ModelContext) {
        let medications = (try? context.fetch(FetchDescriptor<Medication>())) ?? []
        update(with: medications)
    }

    /// Scheduled doses from today to `daysAhead` days later, each on the day it's due, in time order.
    /// "As needed" medicines have no times, so they're not on the widget.
    static func snapshot(for medications: [Medication], now: Date, calendar: Calendar) -> WidgetSnapshot {
        let today = calendar.startOfDay(for: now)
        // Ticks made on the widget that the app hasn't logged yet still show as taken,
        // and ticks undone on the widget still show as not taken.
        func key(_ id: UUID, _ day: Date, _ slot: Int) -> String { "\(id)|\(day.timeIntervalSince1970)|\(slot)" }
        let ticked = Dictionary(WidgetStore.pendingTicks().map { (key($0.medicationID, $0.day, $0.slotIndex), $0.takenAt) },
                                uniquingKeysWith: { first, _ in first })
        let unticked = Set(WidgetStore.pendingUnticks().map { key($0.medicationID, $0.day, $0.slotIndex) })
        var doses: [WidgetSnapshot.Dose] = []
        for medication in medications where medication.frequency.isScheduled {
            // Same sun / moon as the profile page: "N times daily" uses its default parts of the day
            // (e.g. twice daily after meal = noon, night); "every N hours" goes by the clock.
            let slots = TimeOfDay.defaultSlots(for: medication.frequency, timing: medication.mealTiming)
            for offset in 0...daysAhead {
                guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
                doses += medication.doses(dueOn: day, calendar: calendar).map { dose in
                    let doseKey = key(medication.id, dose.day, dose.slotIndex)
                    let takenAt = unticked.contains(doseKey)
                        ? nil
                        : (ticked[doseKey] ?? (dose.isTaken ? medication.log(for: dose, calendar: calendar)?.takenAt : nil))
                    return WidgetSnapshot.Dose(
                        medicationID: medication.id, day: dose.day, slotIndex: dose.slotIndex,
                        time: dose.time,
                        isTaken: !unticked.contains(doseKey) && (dose.isTaken || ticked[doseKey] != nil),
                        name: medication.name,
                        mealTiming: medication.mealTiming.rawValue, pillHalves: medication.pillCount.halves,
                        timeOfDay: (slots.indices.contains(dose.slotIndex)
                                    ? slots[dose.slotIndex]
                                    : TimeOfDay(date: dose.time, calendar: calendar)).rawValue,
                        takenAt: takenAt
                    )
                }
            }
        }
        return WidgetSnapshot(doses: doses.sorted { $0.time < $1.time })
    }
}
