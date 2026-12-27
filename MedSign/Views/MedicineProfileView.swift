//
//  MedicineProfileView.swift
//  MedSign
//
//  View: Medicine profile (box photo, dose times, steps, course progress).
//  Shown as a sheet from Home. Display only: pictures instead of text, because the
//  patient may not read Arabic. Only the course row changes as the days pass.
//

import SwiftData
import SwiftUI

struct MedicineProfileView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel: MedicineProfileViewModel

    init(medication: Medication) {
        _viewModel = State(initialValue: MedicineProfileViewModel(medication: medication))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Layout.sectionSpacing) {
                header
                MedicinePhoto(photoData: viewModel.medication.photoData)
                doseList
                MealCard(steps: viewModel.mealSteps,
                         count: viewModel.pillCount,
                         timing: viewModel.medication.mealTiming)
                CourseCard(course: viewModel.course,
                           currentDay: viewModel.courseCurrentDay,
                           totalDays: viewModel.courseTotalDays)
            }
            .padding(.horizontal, Layout.screenPadding)
            .padding(.top, Layout.topPadding)
            .padding(.bottom, Layout.screenPadding)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { viewModel.refreshDate() }
        }
    }

    // MARK: Sections

    private var header: some View {
        HStack {
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: Layout.minimumTapSize, height: Layout.minimumTapSize)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel(Text("Close", comment: "Closes the medicine profile"))
        }
    }

    /// The rows, joined by a thin line from the first dose to the last.
    private var doseList: some View {
        VStack(spacing: Layout.rowSpacing) {
            ForEach(viewModel.doseRows) { row in
                DoseRowView(row: row, count: viewModel.pillCount)
            }
        }
        .background(alignment: .topLeading) {
            if viewModel.showsTimeline {
                // Drawn behind the rows, so it only shows in the gaps between them.
                Rectangle()
                    .fill(Color(.systemGray4))
                    .frame(width: Layout.timelineWidth)
                    .padding(.vertical, Layout.rowHeight / 2)
                    .padding(.leading, Layout.rowPadding + Layout.timeBadgeSize / 2 - Layout.timelineWidth / 2)
                    .frame(maxHeight: .infinity)
            }
        }
    }
}

// MARK: - Layout

/// Spacing and sizes for this screen (4-point grid), matching Home.
private enum Layout {
    static let screenPadding: CGFloat = 20
    static let topPadding: CGFloat = 16
    static let sectionSpacing: CGFloat = 16
    static let rowSpacing: CGFloat = 12
    static let rowPadding: CGFloat = 14
    static let rowHeight: CGFloat = 76
    static let cardPadding: CGFloat = 16
    static let cardCornerRadius: CGFloat = 24
    static let minimumTapSize: CGFloat = 44
    static let photoHeight: CGFloat = 160
    static let photoCornerRadius: CGFloat = 24
    static let placeholderPillWidth: CGFloat = 96
    static let timeBadgeSize: CGFloat = 48
    static let timeTileWidth: CGFloat = 60
    static let timeTileCornerRadius: CGFloat = 16
    static let timelineWidth: CGFloat = 2
    static let capsuleHorizontalPadding: CGFloat = 14
    static let capsuleVerticalPadding: CGFloat = 12
    static let rowPillWidth: CGFloat = 40
    static let stepPillWidth: CGFloat = 44
    static let pillSpacing: CGFloat = 6
    static let maxPillIcons = 3
    static let stepSize: CGFloat = 76
    static let stepPadding: CGFloat = 8
    static let stepCornerRadius: CGFloat = 16
    static let stepIconSize: CGFloat = 32
    static let daySize: CGFloat = 34
    static let daySpacing: CGFloat = 8
    static let dayPillWidth: CGFloat = 16
    static let daysPerLine = 7
}

// MARK: - Photo

/// The real medicine box, so the patient can match the screen to the box in their hand.
private struct MedicinePhoto: View {
    let photoData: Data

    var body: some View {
        Group {
            if let image = UIImage(data: photoData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(.rect(cornerRadius: Layout.photoCornerRadius))
                    .frame(maxHeight: Layout.photoHeight)
            } else {
                // No photo yet (photo optional while testing): show the pill instead.
                Image(.pillCapsule)
                    .resizable()
                    .scaledToFit()
                    .frame(width: Layout.placeholderPillWidth)
                    .frame(width: Layout.photoHeight, height: Layout.photoHeight)
                    .background(Color(.surface), in: .rect(cornerRadius: Layout.photoCornerRadius))
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }
}

// MARK: - Dose rows

/// When (time-of-day symbol, plus the hour for "every N hours") and how many pills.
private struct DoseRowView: View {
    let row: MedicineProfileViewModel.DoseRow
    let count: PillCount

    var body: some View {
        HStack(spacing: Layout.rowSpacing) {
            // "As needed" has no time, so the row shows only the pills, centered.
            if row.timeOfDay != nil {
                TimeBadge(row: row)
            } else {
                Spacer(minLength: 0)
            }
            DoseCapsule(count: count)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Layout.rowPadding)
        .frame(minHeight: Layout.rowHeight)
        .background(Color(.surface), in: .rect(cornerRadius: Layout.cardCornerRadius))
        .accessibilityElement(children: .combine)
    }
}

/// A circle with the sun or moon; a taller tile with the hour underneath for "every N hours".
private struct TimeBadge: View {
    let row: MedicineProfileViewModel.DoseRow

    var body: some View {
        Group {
            if let time = row.time {
                VStack(spacing: 2) {
                    symbol
                    Text(time, format: .dateTime.hour())
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                }
                .frame(width: Layout.timeTileWidth, height: Layout.timeTileWidth)
                .background(tint, in: .rect(cornerRadius: Layout.timeTileCornerRadius))
            } else {
                symbol
                    .frame(width: Layout.timeBadgeSize, height: Layout.timeBadgeSize)
                    .background(tint, in: .circle)
            }
        }
        .foregroundStyle(.primary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var symbol: some View {
        Image(systemName: row.timeOfDay?.symbolName ?? "pills")
            .font(.title3)
    }

    private var tint: Color {
        row.timeOfDay?.tint ?? Color(.systemGray5)
    }

    private var accessibilityText: Text {
        guard let timeOfDay = row.timeOfDay else {
            return Text("As needed", comment: "Medicine profile: dose with no fixed time")
        }
        if let time = row.time {
            return Text("\(Text(timeOfDay.title)), \(Text(time, format: .dateTime.hour()))",
                        comment: "Medicine profile: dose time, e.g. Morning, 6 AM")
        }
        return Text(timeOfDay.title)
    }
}

private extension TimeOfDay {
    var symbolName: String {
        switch self {
        case .morning: "sunrise"
        case .noon: "sun.max"
        case .evening: "sunset"
        case .night: "moon"
        }
    }

    /// Soft tints that work in light and dark mode: warm for day, purple for night.
    var tint: Color {
        switch self {
        case .morning, .noon: Color.yellow.opacity(0.22)
        case .evening: Color.orange.opacity(0.22)
        case .night: Color.indigo.opacity(0.16)
        }
    }
}

/// White capsule holding the pills to take each time.
private struct DoseCapsule: View {
    let count: PillCount

    var body: some View {
        PillIcons(count: count, width: Layout.rowPillWidth, axis: .horizontal)
            .padding(.horizontal, Layout.capsuleHorizontalPadding)
            .padding(.vertical, Layout.capsuleVerticalPadding)
            .background(Color(.systemBackground), in: .capsule)
            .overlay {
                Capsule().strokeBorder(Color(.systemGray4), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(count.label))
    }
}

/// The red and yellow capsule, repeated for the dose: up to 3, "×5" above that, "½" for a half.
private struct PillIcons: View {
    let count: PillCount
    let width: CGFloat
    let axis: Axis

    var body: some View {
        let layout = axis == .horizontal
            ? AnyLayout(HStackLayout(spacing: Layout.pillSpacing))
            : AnyLayout(VStackLayout(spacing: Layout.pillSpacing / 2))
        layout {
            if count.isHalf {
                Text(verbatim: "½")
                    .font(.headline)
                capsule
            } else if count.wholePills <= Layout.maxPillIcons {
                ForEach(0..<count.wholePills, id: \.self) { _ in
                    capsule
                }
            } else {
                capsule
                Text("×\(count.wholePills)", comment: "Pill count tag when there are more than 3 pills, e.g. ×5")
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(Color(.brandPrimary))
            }
        }
    }

    private var capsule: some View {
        Image(.pillCapsule)
            .resizable()
            .scaledToFit()
            .frame(width: width)
    }
}

// MARK: - Meal card

/// When to take it compared with food or sleep, as two pictures and an arrow.
private struct MealCard: View {
    let steps: (first: MedicineProfileViewModel.MealStep, second: MedicineProfileViewModel.MealStep)
    let count: PillCount
    let timing: MealTiming

    var body: some View {
        HStack(spacing: Layout.sectionSpacing * 2) {
            StepTile(step: steps.first, count: count)
            // "forward" mirrors in right-to-left, so the arrow always points from the first step to the second.
            Image(systemName: "arrow.forward")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.primary)
            StepTile(step: steps.second, count: count)
        }
        .frame(maxWidth: .infinity)
        .padding(Layout.cardPadding)
        .background(Color(.bannerBackground), in: .rect(cornerRadius: Layout.cardCornerRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(timing.title))
    }
}

private struct StepTile: View {
    let step: MedicineProfileViewModel.MealStep
    let count: PillCount

    var body: some View {
        content
            .padding(Layout.stepPadding)
            .frame(minWidth: Layout.stepSize, minHeight: Layout.stepSize)
            .background(Color(.systemBackground), in: .rect(cornerRadius: Layout.stepCornerRadius))
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .pills:
            PillIcons(count: count, width: Layout.stepPillWidth, axis: .vertical)
        case .meal:
            Image(systemName: "fork.knife")
                .font(.system(size: Layout.stepIconSize))
                .foregroundStyle(Color(.whenIcon))
        case .sleep:
            Image(systemName: "bed.double.fill")
                .font(.system(size: Layout.stepIconSize))
                .foregroundStyle(Color(.whenIcon))
        case .emptyStomach:
            // Template vector asset, so it takes the brown "when" color like the symbols.
            Image(.emptyStomach)
                .resizable()
                .scaledToFit()
                .frame(width: Layout.stepIconSize + 8, height: Layout.stepIconSize + 8)
                .foregroundStyle(Color(.whenIcon))
        }
    }
}

// MARK: - Course

/// How long the course is and where the patient is in it: ✓ past days, blue ring today, grey later.
private struct CourseCard: View {
    let course: MedicineProfileViewModel.Course
    let currentDay: Int
    let totalDays: Int

    var body: some View {
        HStack(spacing: Layout.rowSpacing) {
            Image(systemName: "calendar")
                .font(.title2)
                .foregroundStyle(Color(.brandPrimary))
            switch course {
            case .days(let days):
                // One line for up to 7 days, two lines for 8–14.
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Layout.daySpacing),
                                         count: min(days.count, Layout.daysPerLine)),
                          spacing: Layout.daySpacing) {
                    ForEach(Array(days.enumerated()), id: \.offset) { _, state in
                        DayCircle(state: state)
                    }
                }
            case .progress(let done, let total):
                ProgressView(value: Double(done), total: Double(total))
                    .tint(Color(.brandPrimary))
            }
        }
        .padding(Layout.cardPadding)
        .background(Color(.surface), in: .rect(cornerRadius: Layout.cardCornerRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Day \(min(max(currentDay, 1), totalDays)) of \(totalDays)",
                                 comment: "Medicine profile: course progress, e.g. Day 3 of 7"))
    }
}

private struct DayCircle: View {
    let state: MedicineProfileViewModel.DayState

    var body: some View {
        ZStack {
            switch state {
            case .done:
                Circle().fill(Color.green)
                Image(systemName: "checkmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
            case .today:
                Circle().strokeBorder(Color(.brandPrimary), lineWidth: 2.5)
                pill
            case .upcoming:
                Circle().strokeBorder(Color(.systemGray4), lineWidth: 1.5)
                pill.opacity(0.5)
            }
        }
        .frame(maxWidth: Layout.daySize)
        .aspectRatio(1, contentMode: .fit)
    }

    private var pill: some View {
        Image(.pillCapsule)
            .resizable()
            .scaledToFit()
            .frame(width: Layout.dayPillWidth)
    }
}

// MARK: - Previews

#Preview("Twice daily · after meal") {
    MedicineProfileView(medication: ProfilePreviewData.medication(.twiceDaily, .afterMeal))
        .modelContainer(ProfilePreviewData.container)
}

#Preview("Every 6 hours · empty stomach") {
    MedicineProfileView(medication: ProfilePreviewData.medication(.every6Hours, .emptyStomach, firstHour: 6))
        .modelContainer(ProfilePreviewData.container)
}

#Preview("Once daily · before sleep · ½ pill") {
    MedicineProfileView(medication: ProfilePreviewData.medication(.onceDaily, .beforeSleep, halves: 1))
        .modelContainer(ProfilePreviewData.container)
}

#Preview("Arabic (RTL)") {
    MedicineProfileView(medication: ProfilePreviewData.medication(.twiceDaily, .beforeMeal))
        .modelContainer(ProfilePreviewData.container)
        .environment(\.locale, Locale(identifier: "ar"))
        .environment(\.layoutDirection, .rightToLeft)
}

/// Sample medicines like the design: 2 pills, 7-day course started 2 days ago (day 3 of 7).
private enum ProfilePreviewData {
    static let container: ModelContainer = {
        try! ModelContainer(
            for: Medication.self, DoseLog.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
    }()

    static func medication(_ frequency: Frequency, _ timing: MealTiming,
                           halves: Int = 4, firstHour: Int = 8) -> Medication {
        let start = Calendar.current.date(byAdding: .day, value: -2, to: .now) ?? .now
        let medication = Medication(
            name: "Panadol", strength: "500 mg", mealTiming: timing, pillCount: PillCount(halves: halves),
            frequency: frequency, firstDoseMinute: firstHour * 60, courseDuration: .standard,
            startDate: start, photoData: Data(), thumbnailData: Data()
        )
        container.mainContext.insert(medication)
        return medication
    }
}
