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
    @Namespace private var photoZoom
    /// Height of the sheet's scrolling area, and of the boxes under the photo.
    @State private var visibleHeight: CGFloat = 0
    @State private var boxesHeight: CGFloat = 0

    init(medication: Medication) {
        _viewModel = State(initialValue: MedicineProfileViewModel(medication: medication))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Layout.sectionSpacing) {
                photo
                VStack(spacing: Layout.sectionSpacing) {
                    doseCard
                    MealCard(steps: viewModel.mealSteps,
                             count: viewModel.pillCount,
                             timing: viewModel.medication.mealTiming)
                        .overlay(alignment: .topTrailing) { videoButton(viewModel.mealVideo) }
                    CourseCard(course: viewModel.course,
                               currentDay: viewModel.courseCurrentDay,
                               totalDays: viewModel.courseTotalDays)
                        .overlay(alignment: .topTrailing) { videoButton(.courseLength) }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { boxesHeight = $0 }
            }
            .padding(.horizontal, Layout.screenPadding)
            .padding(.vertical, Layout.screenPadding)
        }
        // The visible height, without the ✏️ ✕ row and the bottom safe area.
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height - proxy.safeAreaInsets.top - proxy.safeAreaInsets.bottom
        } action: { height in
            visibleHeight = height
        }
        // Anything the bigger photo can't fill goes mostly below: the group sits a little above
        // the middle, so the photo starts near the top without the boxes hugging it.
        .defaultScrollAnchor(UnitPoint(x: 0.5, y: Layout.contentVerticalPosition), for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
        // The ✏️ and ✕ stay at the top, outside the scrolling content.
        .safeAreaInset(edge: .top, spacing: 0) {
            header
                .padding(.horizontal, Layout.screenPadding)
                .padding(.top, Layout.topPadding)
        }
        // Same form as adding; the profile shows the changes as soon as it's saved.
        .sheet(isPresented: $viewModel.isEditPresented) {
            MedicineFormView(editing: viewModel.medication)
        }
        .sheet(item: $viewModel.presentedVideo) { video in
            SignVideoView(video: video)
        }
        .fullScreenCover(isPresented: $viewModel.isPhotoPresented) {
            PhotoViewer(photoData: viewModel.medication.photoData, name: viewModel.medication.name)
                .navigationTransition(.zoom(sourceID: viewModel.medication.id, in: photoZoom))
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { viewModel.refreshDate() }
        }
    }

    /// The box photo; tapping it opens it full screen to zoom in (like on Home).
    @ViewBuilder private var photo: some View {
        if viewModel.hasPhoto {
            Button {
                viewModel.photoTapped()
            } label: {
                MedicinePhoto(photoData: viewModel.medication.photoData, height: photoHeight)
            }
            .buttonStyle(.plain)
            .matchedTransitionSource(id: viewModel.medication.id, in: photoZoom)
            .accessibilityLabel(Text("Medicine box photo", comment: "Medicine profile: button that opens the box photo full screen"))
            .accessibilityHint(Text("Opens the photo to zoom in", comment: "Medicine profile: hint for the box photo button"))
        } else {
            MedicinePhoto(photoData: viewModel.medication.photoData, height: photoHeight)
                .accessibilityHidden(true)
        }
    }

    /// The photo grows into space the boxes leave free (short profiles get a bigger photo),
    /// between its normal size and a maximum, so the sheet has no big empty gap.
    private var photoHeight: CGFloat {
        let spare = visibleHeight - boxesHeight - Layout.sectionSpacing - Layout.screenPadding * 2
        return min(max(spare, Layout.photoHeight), Layout.maxPhotoHeight)
    }

    // MARK: Sections

    private var header: some View {
        // ✕ first (top left, or top right in Arabic) like the other screens' close button; ✏️ on the other side.
        HStack {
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
            Spacer()
            Button {
                viewModel.editTapped()
            } label: {
                Image(systemName: "pencil")
                    .font(.body.weight(.semibold))
                    .frame(width: Layout.minimumTapSize, height: Layout.minimumTapSize)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel(Text("Edit", comment: "Opens the form to change a saved medicine"))
        }
    }

    /// One card for all the doses: a short title on top (e.g. "2 pills · Twice daily"),
    /// like the meal and course cards, then a row per dose time.
    private var doseCard: some View {
        VStack(spacing: Layout.rowSpacing) {
            HStack(spacing: Layout.pillSpacing) {
                Text(viewModel.pillCount.label)
                Text(verbatim: "·")
                Text(viewModel.medication.frequency.title)
            }
            .font(.headline)
            .foregroundStyle(.primary)
            .accessibilityElement(children: .combine)
            doseList
        }
        .frame(maxWidth: .infinity)
        .padding(Layout.cardPadding)
        .background(Color(.surface), in: .rect(cornerRadius: Layout.cardCornerRadius))
    }

    /// The blue ▶ on a card's top corner, sitting half over the edge (like the design).
    private func videoButton(_ video: SignVideo) -> some View {
        SignVideoButton(video: video) {
            viewModel.signVideoTapped(video)
        }
        // Negative padding (not an offset), so it moves to the left corner in Arabic too.
        .padding(.top, -Layout.videoButtonOverhang)
        .padding(.trailing, -Layout.videoButtonOverhang)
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
                // Drawn behind the rows, so it only shows in the gaps between the time badges.
                Rectangle()
                    .fill(Color(.systemGray4))
                    .frame(width: Layout.timelineWidth)
                    .padding(.vertical, Layout.doseRowHeight / 2)
                    .padding(.leading, timelineCenter - Layout.timelineWidth / 2)
                    .frame(maxHeight: .infinity)
            }
        }
    }

    /// Middle of the time badges: the circle, or the wider tile when the rows show the hour.
    private var timelineCenter: CGFloat {
        let hasHours = viewModel.doseRows.contains { $0.time != nil }
        return (hasHours ? Layout.timeTileWidth : Layout.timeBadgeSize) / 2
    }
}

// MARK: - Layout

/// Spacing and sizes for this screen (4-point grid), matching Home.
private enum Layout {
    static let screenPadding: CGFloat = 20
    static let topPadding: CGFloat = 16
    static let sectionSpacing: CGFloat = 16
    static let rowSpacing: CGFloat = 12
    /// Height of one dose row inside the dose card (fits the time tile with the hour).
    static let doseRowHeight: CGFloat = 60
    static let cardPadding: CGFloat = 16
    static let cardCornerRadius: CGFloat = 24
    static let minimumTapSize: CGFloat = 44
    static let photoHeight: CGFloat = 160
    static let maxPhotoHeight: CGFloat = 280
    /// Where short content sits in the sheet: 0 = top, 0.5 = middle.
    static let contentVerticalPosition: CGFloat = 0.2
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
    static let courseLineHeight: CGFloat = 6
    /// How far the ▶ video button sits past the card's corner.
    static let videoButtonOverhang: CGFloat = 10
}

// MARK: - Photo

/// The real medicine box, so the patient can match the screen to the box in their hand.
private struct MedicinePhoto: View {
    let photoData: Data
    var height: CGFloat = Layout.photoHeight

    var body: some View {
        Group {
            if let image = UIImage(data: photoData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(.rect(cornerRadius: Layout.photoCornerRadius))
                    .frame(maxHeight: height)
            } else {
                // No photo yet (photo optional while testing): show the pill instead.
                Image(.pillCapsule)
                    .resizable()
                    .scaledToFit()
                    .frame(width: Layout.placeholderPillWidth)
                    .frame(width: height, height: height)
                    .background(Color(.surface), in: .rect(cornerRadius: Layout.photoCornerRadius))
            }
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Dose rows

/// When (time-of-day symbol, plus the hour for "every N hours") and how many pills.
private struct DoseRowView: View {
    let row: MedicineProfileViewModel.DoseRow
    let count: PillCount

    var body: some View {
        // The sun/moon badge stays at the start of the row; the pills sit in the middle of the card.
        // Equal room on both sides of the pills (the badge's width) keeps them centred without
        // ever overlapping the badge. The rows share the dose card's background.
        ZStack(alignment: .leading) {
            DoseCapsule(count: count)
                .padding(.horizontal, badgeSpace)
                .frame(maxWidth: .infinity)
            // "As needed" has no time, so the row shows only the pills.
            if row.timeOfDay != nil {
                TimeBadge(row: row)
            }
        }
        .frame(minHeight: Layout.doseRowHeight)
        .accessibilityElement(children: .combine)
    }

    /// Room kept free on each side of the pills: the badge (circle or hour tile) plus a gap.
    private var badgeSpace: CGFloat {
        guard row.timeOfDay != nil else { return 0 }
        return (row.time != nil ? Layout.timeTileWidth : Layout.timeBadgeSize) + Layout.rowSpacing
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
                // Solid base under the soft tint, so the timeline doesn't show through the badge.
                .background(Color(.surface), in: .rect(cornerRadius: Layout.timeTileCornerRadius))
            } else {
                symbol
                    .frame(width: Layout.timeBadgeSize, height: Layout.timeBadgeSize)
                    .background(tint, in: .circle)
                    .background(Color(.surface), in: .circle)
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
        VStack(spacing: Layout.rowSpacing) {
            // A short title in plain words, e.g. "Before meal", for patients who can read it.
            Text(timing.title)
                .font(.headline)
                .foregroundStyle(Color(.whenIcon))
            HStack(spacing: Layout.sectionSpacing * 2) {
                StepTile(step: steps.first, count: count)
                // "forward" mirrors in right-to-left, so the arrow always points from the first step to the second.
                Image(systemName: "arrow.forward")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.primary)
                StepTile(step: steps.second, count: count)
            }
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
        VStack(spacing: Layout.rowSpacing) {
            // A short title, e.g. "Day 3 of 7", like the meal card.
            dayText
                .font(.headline)
                .foregroundStyle(Color(.brandPrimary))
            days
        }
        .padding(Layout.cardPadding)
        .background(Color(.surface), in: .rect(cornerRadius: Layout.cardCornerRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(dayText)
    }

    private var dayText: Text {
        Text("Day \(min(max(currentDay, 1), totalDays)) of \(totalDays)",
             comment: "Medicine profile: course progress, e.g. Day 3 of 7")
    }

    private var days: some View {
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
            case .progress(let done, let total, let isTodayTaken):
                CourseLine(done: done, total: total, isTodayTaken: isTodayTaken)
            }
        }
    }
}

/// Long courses (e.g. a month): a line filled up to today, with the "today" circle sitting on it
/// at the patient's place in the course. Fills from the right in Arabic.
private struct CourseLine: View {
    let done: Int
    let total: Int
    let isTodayTaken: Bool

    /// Where the circle sits, 0…1: the middle of today's stretch of the line (the end once finished).
    private var position: CGFloat {
        guard total > 0 else { return 0 }
        guard done < total else { return 1 }
        return (CGFloat(done) + 0.5) / CGFloat(total)
    }

    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: Layout.daySize)
            .overlay {
                GeometryReader { proxy in
                    // The circle's centre runs from one end of the line to the other.
                    let travel = max(proxy.size.width - Layout.daySize, 0)
                    let markerLeading = travel * position
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color(.systemGray4))
                            .frame(height: Layout.courseLineHeight)
                        Capsule()
                            .fill(Color.green)
                            .frame(width: markerLeading + Layout.daySize / 2, height: Layout.courseLineHeight)
                        DayCircle(state: done < total ? (isTodayTaken ? .todayTaken : .today) : .done)
                            .frame(width: Layout.daySize, height: Layout.daySize)
                            .background(Color(.surface), in: .circle)
                            .padding(.leading, markerLeading)
                    }
                    .frame(maxHeight: .infinity)
                }
            }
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
            case .todayTaken:
                // Green ✓ like the past days, still ringed in blue so today stays easy to find.
                Circle().fill(Color.green)
                Circle().strokeBorder(Color(.brandPrimary), lineWidth: 2.5)
                Image(systemName: "checkmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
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

#Preview("Month course · photo") {
    MedicineProfileView(medication: ProfilePreviewData.medication(.onceDaily, .afterMeal,
                                                                  course: CourseDuration(value: 1, unit: .months),
                                                                  daysAgo: 11, withPhoto: true))
        .modelContainer(ProfilePreviewData.container)
}

#Preview("Arabic (RTL)") {
    MedicineProfileView(medication: ProfilePreviewData.medication(.twiceDaily, .beforeMeal))
        .modelContainer(ProfilePreviewData.container)
        .environment(\.locale, Locale(identifier: "ar"))
        .environment(\.layoutDirection, .rightToLeft)
}

#Preview("3 times daily · 2 pills") {
    MedicineProfileView(medication: ProfilePreviewData.medication(.threeTimesDaily, .afterMeal))
        .modelContainer(ProfilePreviewData.container)
}

#Preview("Once daily · 3 pills") {
    MedicineProfileView(medication: ProfilePreviewData.medication(.onceDaily, .beforeMeal, halves: 6))
        .modelContainer(ProfilePreviewData.container)
}

#Preview("Today's doses taken") {
    let medication = ProfilePreviewData.medication(.twiceDaily, .afterMeal)
    for dose in medication.doses(dueOn: .now) {
        medication.logDose(slotIndex: dose.slotIndex, on: dose.day)
    }
    return MedicineProfileView(medication: medication)
        .modelContainer(ProfilePreviewData.container)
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
                           halves: Int = 4, firstHour: Int = 8,
                           course: CourseDuration = .standard, daysAgo: Int = 2,
                           withPhoto: Bool = false) -> Medication {
        let start = Calendar.current.date(byAdding: .day, value: -daysAgo, to: .now) ?? .now
        // A plain coloured block standing in for a box photo.
        let photo = withPhoto
            ? UIGraphicsImageRenderer(size: CGSize(width: 400, height: 260)).jpegData(withCompressionQuality: 0.8) {
                UIColor.systemTeal.setFill()
                $0.fill(CGRect(x: 0, y: 0, width: 400, height: 260))
            }
            : Data()
        let medication = Medication(
            name: "Panadol", strength: "500 mg", mealTiming: timing, pillCount: PillCount(halves: halves),
            frequency: frequency, firstDoseMinute: firstHour * 60, courseDuration: course,
            startDate: start, photoData: photo, thumbnailData: photo
        )
        container.mainContext.insert(medication)
        return medication
    }
}
