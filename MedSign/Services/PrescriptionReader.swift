//
//  PrescriptionReader.swift
//  MedSign
//
//  Service: finds the drugs table in a prescription PDF or camera scan (on-device, Vision).
//
//  How
//  - PDF pages are drawn as images, so PDFs and paper scans go through the same reader.
//  - Vision's RecognizeDocumentsRequest finds tables and splits them into rows and cells.
//  - The drugs table is the one whose header has "Medication / الدواء" and "Instructions / التعليمات".
//  - Only the medicine columns are read; patient details on the prescription are ignored.
//

import Foundation
import PDFKit
import UIKit
import Vision

nonisolated enum PrescriptionReader {
    /// One medicine row of the drugs table, as written on the prescription.
    struct Row: Sendable {
        let medication: String
        let instructions: String
    }

    enum ReadError: LocalizedError {
        case unreadableFile
        case noMedicines

        var errorDescription: String? {
            switch self {
            case .unreadableFile:
                AppLanguage.current.string(LocalizedStringResource(
                    "This file couldn't be opened. Please choose the prescription PDF.",
                    comment: "Error when the chosen prescription file can't be read"))
            case .noMedicines:
                AppLanguage.current.string(LocalizedStringResource(
                    "No medicines were found. Try again, or add the medicine with your pharmacist.",
                    comment: "Error when no medicine table is found in the prescription"))
            }
        }
    }

    /// PDF pages are drawn at 3× so small table text stays sharp for recognition.
    private static let renderScale: CGFloat = 3
    private static let maximumPages = 5

    @concurrent
    static func rows(inPDFAt url: URL) async throws -> [Row] {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        guard let document = PDFDocument(url: url), document.pageCount > 0 else {
            throw ReadError.unreadableFile
        }
        let images = (0..<min(document.pageCount, maximumPages)).compactMap { index -> CGImage? in
            guard let page = document.page(at: index) else { return nil }
            let bounds = page.bounds(for: .mediaBox)
            let size = CGSize(width: bounds.width * renderScale, height: bounds.height * renderScale)
            return page.thumbnail(of: size, for: .mediaBox).cgImage
        }
        return try await rows(in: images)
    }

    @concurrent
    static func rows(in images: [CGImage]) async throws -> [Row] {
        var request = RecognizeDocumentsRequest()
        request.textRecognitionOptions.recognitionLanguages = [
            Locale.Language(identifier: "en"), Locale.Language(identifier: "ar")
        ]
        var rows: [Row] = []
        for image in images {
            let observations = try await request.perform(on: image)
            for table in observations.flatMap(\.document.tables) {
                rows += medicineRows(in: table)
            }
        }
        guard !rows.isEmpty else { throw ReadError.noMedicines }
        return rows
    }

    /// The rows under the "Medication" / "Instructions" header, or none if this isn't the drugs table.
    private static func medicineRows(in table: DocumentObservation.Container.Table) -> [Row] {
        let cells = table.rows.map { row in
            row.map { $0.content.text.transcript.replacingOccurrences(of: "\n", with: " ") }
        }
        for (headerIndex, header) in cells.enumerated() {
            let lowercased = header.map { $0.lowercased() }
            guard let medicationColumn = lowercased.firstIndex(where: { $0.contains("medication") || $0.contains("الدواء") }),
                  let instructionsColumn = lowercased.firstIndex(where: { $0.contains("instruction") || $0.contains("التعليمات") })
            else { continue }

            return cells.dropFirst(headerIndex + 1).compactMap { row in
                guard row.indices.contains(medicationColumn), row.indices.contains(instructionsColumn) else { return nil }
                let medication = row[medicationColumn].trimmingCharacters(in: .whitespacesAndNewlines)
                guard !medication.isEmpty else { return nil }
                return Row(medication: medication, instructions: row[instructionsColumn])
            }
        }
        return []
    }
}
