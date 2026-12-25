import SwiftData
import SwiftUI

struct ContentView: View {
    @AppStorage(AppLanguage.storageKey) private var language = AppLanguage.system

    var body: some View {
        HomeView()
            // While the app is open, a ringing alarm also plays the 3-tap vibration.
            .task {
                await AlarmScheduler.shared.watchRingingAlarms()
            }
            // EN | ع switch on Home: the whole app follows, including right-to-left for Arabic.
            .environment(\.locale, language.locale)
            .environment(\.layoutDirection, language.layoutDirection)
            .onChange(of: language, initial: true) { _, language in
                language.applyToSystem()
            }
    }
}

#Preview {
    ContentView()
        .modelContainer(for: [Medication.self, DoseLog.self], inMemory: true)
}
