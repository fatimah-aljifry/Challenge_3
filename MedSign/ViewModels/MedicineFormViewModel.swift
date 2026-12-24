//
//  MedicineFormViewModel.swift
//  MedSign
//
//  ViewModel: New medicine form — field state, −/+ logic, photo, and saving.
//

import Foundation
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
    var pillCount: PillCount = .one
    var frequency: Frequency = .onceDaily
    var firstDoseTime: Date
    private(set) var courseDuration: CourseDuration = .standard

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

    init(calendar: Calendar = .current) {
        self.calendar = calendar
        self.firstDoseTime = calendar.date(
            byAdding: .minute,
            value: Self.defaultFirstDoseMinute,
            to: calendar.startOfDay(for: .now)
        ) ?? .now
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
        defer { isPreparingPhoto = false }
        let size = Self.fittedSize(of: image, maxPixelSize: Self.photoMaxPixelSize)
        photo = await image.byPreparingThumbnail(ofSize: size) ?? image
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
