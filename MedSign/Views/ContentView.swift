import SwiftData
import SwiftUI

struct ContentView: View {
    var body: some View {
        // The language (and right-to-left for Arabic) follows the phone's settings.
        HomeView()
            // While the app is open, a ringing alarm also plays the 3-tap vibration.
            .task {
                await AlarmScheduler.shared.watchRingingAlarms()
            }
    }
}

#Preview {
    ContentView()
        .modelContainer(for: [Medication.self, DoseLog.self], inMemory: true)
}
