//
//  MedicineFormViewModel.swift
//  MedSign
//
//  ViewModel: New medicine form — field state, photo + box check, saving, and prescription pre-fill.
//

import Foundation
import ImageIO
import Observation
import SwiftData
import UIKit

@Observable
final class MedicineFormViewModel {
    /// Longest side of the stored box photo, in pixels.
    private static let photoMaxPixelSize: CGFloat = 1200
    /// Longest side of the list/widget thumbnail, in pixels.
    private static let thumbnailMaxPixelSize: CGFloat = 240
    private static let jpegQuality: CGFloat = 0.8
    private static let defaultFirstDoseMinute = 8 * 60

    // MARK: Fields

    var name = ""
    var mealTiming: MealTiming = .afterMeal
    var pillCount: PillCount = .one {
        didSet { needsReview.remove(.pillCount) }
    }
    var frequency: Frequency = .onceDaily {
        didSet { needsReview.remove(.frequency) }
    }
    var firstDoseTime: Date
    private(set) var courseDuration: CourseDuration = .standard {
        didSet { needsReview.remove(.courseDuration) }
    }

    // MARK: Prescription

    /// Fields read from a prescription that the user should check (shown in yellow).
    /// A field leaves this set as soon as the user changes it.
    private(set) var needsReview: Set<PrescriptionItem.Field> = []
    /// The prescription's own instructions, shown so the user can compare.
    private(set) var prescriptionInstructions: String?

    var isFromPrescription: Bool { prescriptionInstructions != nil }

    /// Number column of the "How long" wheel (1–30).
    var courseValue: Int {
        get { courseDuration.value }
        set { courseDuration = CourseDuration(value: newValue, unit: courseDuration.unit) }
    }

    /// Days / Weeks / Months column of the "How long" wheel.
    var courseUnit: CourseDuration.Unit {
        get { courseDuration.unit }
        set { courseDuration.unit = newValue }
    }

    // MARK: Photo

    /// Downsized box photo shown in the camera box.
    private(set) var photo: UIImage?
    private(set) var isPreparingPhoto = false
    var isCameraPresented = false

    // MARK: Box check

    enum BoxCheck {
        case checking, matches, doesNotMatch
    }

    /// Text read from the box photo; `nil` until read (or if it couldn't be read).
    private var boxText: [String]?
    private var isReadingBox = false

    /// ✓ / ✗ on the box photo: does the box show the medicine name?
    /// `nil` without a photo or a name. Follows the name as it's edited.
    var boxCheck: BoxCheck? {
        guard photo != nil else { return nil }
        if isReadingBox { return .checking }
        guard let boxText, let shows = BoxLabelChecker.boxShows(name: name, in: boxText) else { return nil }
        return shows ? .matches : .doesNotMatch
    }

    // MARK: Status

    private(set) var isSaving = false
    var errorMessage: String?

    // MARK: Derived

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Required: How often, How many and How long — they always hold a value (pickers with defaults).
    /// Optional: photo, name, time and When. So ✓ only waits for a photo being processed or a save in progress.
    var canSave: Bool { !isPreparingPhoto && !isSaving }

    /// "As needed" medicines have no first dose time.
    var showsFirstDoseTime: Bool { frequency.isScheduled }

    private let calendar: Calendar

    /// Pass a `prescriptionItem` to start with the values read from a prescription.
    init(prescriptionItem: PrescriptionItem? = nil, calendar: Calendar = .current) {
        self.calendar = calendar
        self.firstDoseTime = calendar.date(
            byAdding: .minute,
            value: Self.defaultFirstDoseMinute,
            to: calendar.startOfDay(for: .now)
        ) ?? .now
        if let prescriptionItem {
            name = prescriptionItem.name
            mealTiming = prescriptionItem.mealTiming
            pillCount = prescriptionItem.pillCount
            frequency = prescriptionItem.frequency
            courseDuration = prescriptionItem.courseDuration
            // Set last: the assignments above would otherwise clear it.
            needsReview = prescriptionItem.needsReview
            prescriptionInstructions = prescriptionItem.instructions
        }
    }

    // MARK: Intents

    func cameraTapped() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            errorMessage = String(localized: "The camera isn't available on this device.",
                                  comment: "Error when the device has no camera, e.g. the simulator")
            return
        }
        isCameraPresented = true
    }

    /// Downsizes the captured photo off the main thread so a full-resolution image is never kept.
    func photoCaptured(_ image: UIImage) async {
        isPreparingPhoto = true
        let size = Self.fittedSize(of: image, maxPixelSize: Self.photoMaxPixelSize)
        let photo = await image.byPreparingThumbnail(ofSize: size) ?? image
        self.photo = photo
        isPreparingPhoto = false
        await readBox(photo)
    }

    /// Reads the words on the box so they can be compared with the name.
    private func readBox(_ photo: UIImage) async {
        boxText = nil
        guard let cgImage = photo.cgImage else { return }
        isReadingBox = true
        defer { isReadingBox = false }
        let text = try? await BoxLabelChecker.text(on: cgImage,
                                                   orientation: CGImagePropertyOrientation(photo.imageOrientation))
        // Ignore the result if the photo was retaken meanwhile.
        if self.photo === photo { boxText = text }
    }

    /// Saves the medicine into `context`. Returns `true` on success so the view can dismiss.
    func save(in context: ModelContext) async -> Bool {
        guard canSave else { return false }
        isSaving = true
        defer { isSaving = false }

        // The photo is optional; without one, empty data is stored and Home shows a placeholder.
        var photoData = Data()
        var thumbnailData = Data()
        if let photo {
            let thumbnailSize = Self.fittedSize(of: photo, maxPixelSize: Self.thumbnailMaxPixelSize)
            let thumbnail = await photo.byPreparingThumbnail(ofSize: thumbnailSize) ?? photo
            guard let encodedPhoto = photo.jpegData(compressionQuality: Self.jpegQuality),
                  let encodedThumbnail = thumbnail.jpegData(compressionQuality: Self.jpegQuality) else {
                errorMessage = String(localized: "The photo couldn't be saved. Please take it again.",
                                      comment: "Error when the box photo can't be encoded")
                return false
            }
            photoData = encodedPhoto
            thumbnailData = encodedThumbnail
        }

        let medication = Medication(
            name: trimmedName,
            strength: "", // Not asked on the form; kept in the model for stored data.
            mealTiming: mealTiming,
            pillCount: pillCount,
            frequency: frequency,
            firstDoseMinute: minuteOfDay(firstDoseTime),
            courseDuration: courseDuration,
            photoData: photoData,
            thumbnailData: thumbnailData
        )

        context.insert(medication)
        do {
            try context.save()
            return true
        } catch {
            context.delete(medication)
            errorMessage = error.localizedDescription
            return false
        }
    }

    // MARK: Private

    private func minuteOfDay(_ date: Date) -> Int {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }

    /// Size that fits `image` within `maxPixelSize` on its longest side, keeping its aspect ratio.
    private static func fittedSize(of image: UIImage, maxPixelSize: CGFloat) -> CGSize {
        let pixelWidth = image.size.width * image.scale
        let pixelHeight = image.size.height * image.scale
        let longestSide = max(pixelWidth, pixelHeight)
        guard longestSide > maxPixelSize else { return CGSize(width: pixelWidth, height: pixelHeight) }
        let ratio = maxPixelSize / longestSide
        return CGSize(width: (pixelWidth * ratio).rounded(), height: (pixelHeight * ratio).rounded())
    }
}

private extension CGImagePropertyOrientation {
    /// Vision needs the photo's orientation to read sideways or upside-down text.
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
