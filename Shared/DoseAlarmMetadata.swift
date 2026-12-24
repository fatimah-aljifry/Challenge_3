//
//  DoseAlarmMetadata.swift
//  MedSign (shared by the app and the MedSignAlarm extension)
//
//  Model: the extra data each medicine alarm carries to its Lock Screen / Dynamic Island view.
//

import AlarmKit
import Foundation
import SwiftUI

nonisolated struct DoseAlarmMetadata: AlarmMetadata {
    let medicationID: UUID
    let slotIndex: Int
    let doseTime: Date
    /// Tiny JPEG of the medicine box. Live Activity data must stay under 4 KB, so this is ~2 KB at most.
    let photo: Data?
}

extension Color {
    /// MedSign blue (#4862D1). Defined in code because the extension can't read the app's color assets.
    nonisolated static let medSignBrand = Color(red: 0x48 / 255, green: 0x62 / 255, blue: 0xD1 / 255)
}
