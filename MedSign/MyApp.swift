import AlarmKit
import SwiftData
import SwiftUI

@main struct MyApp: App {
    init() {
        AppLanguage.clearOldSwitchChoice()
        #if DEBUG
        MedSignStore.resetIfRequested()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(MedSignStore.container)
    }
}

/// The app's one SwiftData store, shared by the screens and the alarm buttons (Taken / Stop),
/// so a dose marked taken from the alarm shows on Home straight away.
enum MedSignStore {
    static let container: ModelContainer = {
        do {
            return try ModelContainer(for: Medication.self, DoseLog.self)
        } catch {
            fatalError("Couldn't open the medicine store: \(error)")
        }
    }()

    #if DEBUG
    /// Testing only: launching with `-resetData` deletes every medicine and taken dose, cancels all alarms,
    /// and plays the intro video again as on a first launch.
    static func resetIfRequested() {
        guard CommandLine.arguments.contains("-resetData") else { return }
        UserDefaults.standard.removeObject(forKey: HomeViewModel.introSeenKey)
        let context = container.mainContext
        try? context.delete(model: DoseLog.self)
        try? context.delete(model: Medication.self)
        try? context.save()
        for alarm in (try? AlarmManager.shared.alarms) ?? [] {
            try? AlarmManager.shared.cancel(id: alarm.id)
        }
        print("MedSign: all data deleted")
    }
    #endif
}
