//
//  MedSignAlarmBundle.swift
//  MedSignAlarm
//
//  Created by Fatimah Aljifry on 15/07/1448 AH.
//

import WidgetKit
import SwiftUI

@main
struct MedSignAlarmBundle: WidgetBundle {
    var body: some Widget {
        MedSignAlarm()
        NextDoseWidget()
        MedicineWidget()
    }
}
