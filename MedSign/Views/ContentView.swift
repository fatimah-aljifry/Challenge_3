import SwiftData
import SwiftUI

struct ContentView: View {
    var body: some View {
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
