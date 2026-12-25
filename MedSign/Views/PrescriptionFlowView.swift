//
//  PrescriptionFlowView.swift
//  MedSign
//
//  View: add medicines from a prescription PDF (picked in Files on Home, or shared to MedSign).
//  "Reading your prescription…" → New medicine form pre-filled, one per medicine.
//

import SwiftData
import SwiftUI

struct PrescriptionFlowView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel = PrescriptionImportViewModel()

    let fileURL: URL

    var body: some View {
        Group {
            if let item = viewModel.currentItem {
                MedicineFormView(
                    prescriptionItem: item,
                    position: viewModel.position,
                    onSaved: { viewModel.medicineSaved() },
                    onClose: { dismiss() }
                )
                // A fresh form for each medicine.
                .id(item.id)
                .transition(.move(edge: .trailing))
            } else {
                readingScreen
            }
        }
        .animation(.default, value: viewModel.currentItem?.id)
        // The PDF couldn't be read: say so, then go back to Home.
        .alert(
            Text("Something went wrong", comment: "Error alert title"),
            isPresented: isShowingError,
            presenting: viewModel.errorMessage
        ) { _ in
            Button("OK", role: .cancel) { dismiss() }
        } message: { message in
            Text(message)
        }
        .onChange(of: viewModel.isFinished) { _, isFinished in
            if isFinished { dismiss() }
        }
        .task {
            await viewModel.readPDF(at: fileURL)
        }
    }

    private var readingScreen: some View {
        VStack(spacing: Layout.rowSpacing) {
            ProgressView()
                .controlSize(.large)
            Text("Reading your prescription…", comment: "Shown while the prescription is being read")
                .font(.headline)
        }
        .padding(Layout.padding)
        .glassEffect(.regular, in: .rect(cornerRadius: Layout.cornerRadius))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
    }

    private var isShowingError: Binding<Bool> {
        Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )
    }
}

// MARK: - Layout

private enum Layout {
    static let padding: CGFloat = 40
    static let cornerRadius: CGFloat = 20
    static let rowSpacing: CGFloat = 12
}

#Preview {
    PrescriptionFlowView(fileURL: URL(filePath: "/missing.pdf"))
        .modelContainer(for: [Medication.self, DoseLog.self], inMemory: true)
}
