import SwiftData
import SwiftUI

struct ContentView: View {
    var body: some View {
        // Temporary: shows the New medicine screen until Home is built.
        MedicineFormView()
    }
}

#Preview {
    ContentView()
        .modelContainer(for: Medication.self, inMemory: true)
}
