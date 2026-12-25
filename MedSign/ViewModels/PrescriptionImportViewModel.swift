//
//  PrescriptionImportViewModel.swift
//  MedSign
//
//  ViewModel: Prescription upload and review.
//  PDF (Files / "Open in MedSign") → read on-device → one pre-filled form per medicine.
//

import Foundation
import Observation

@Observable
final class PrescriptionImportViewModel {
    private(set) var items: [PrescriptionItem] = []
    private(set) var currentIndex = 0
    private(set) var isReading = false
    /// Every medicine was saved — the view closes.
    private(set) var isFinished = false

    var errorMessage: String?

    /// The medicine whose form is showing, or `nil` while reading the prescription.
    var currentItem: PrescriptionItem? {
        items.indices.contains(currentIndex) ? items[currentIndex] : nil
    }

    var position: MedicineFormView.Position {
        MedicineFormView.Position(number: currentIndex + 1, total: items.count)
    }

    // MARK: Intents

    func readPDF(at url: URL) async {
        isReading = true
        defer { isReading = false }
        do {
            items = try await PrescriptionReader.rows(inPDFAt: url).map {
                PrescriptionParser.item(medication: $0.medication, instructions: $0.instructions)
            }
            currentIndex = 0
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// The current medicine was saved: show the next one, or finish.
    func medicineSaved() {
        if currentIndex + 1 < items.count {
            currentIndex += 1
        } else {
            isFinished = true
        }
    }
}
