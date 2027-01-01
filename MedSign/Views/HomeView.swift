//
//  HomeView.swift
//  MedSign
//
//  View: Home screen (date, today's progress, medicine list, add button).
//

import Charts
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct HomeView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Medication.startDate) private var medications: [Medication]
    @State private var viewModel = HomeViewModel()
    /// Links each row's photo to the full-screen photo, for the zoom transition.
    @Namespace private var photoZoom

    var body: some View {
        let rows = viewModel.rows(for: medications)
        NavigationStack {
            Group {
                if rows.isEmpty {
                    emptyState
                } else {
                    // A plain List (styled like the design) so rows can be swiped to delete on iOS 26 too.
                    List {
                        VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
                            header
                            TodayCard(progress: viewModel.progress(for: medications))
                        }
                        // Rows carry their own vertical padding; subtract it so the gap matches the others.
                        .padding(.top, Layout.sectionSpacing)
                        .padding(.bottom, Layout.sectionSpacing - Layout.rowVerticalPadding)
                        .listRowInsets(Layout.listRowInsets)
                        .listRowSeparator(.hidden)
                        medicineList(rows)
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .environment(\.defaultMinListRowHeight, 0)
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: Layout.rowSpacing) {
                    if let undo = viewModel.pendingUndo {
                        undoBar(for: undo)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                            // Hides itself after a few seconds; restarts when another dose is checked off.
                            .task(id: undo.id) {
                                guard (try? await Task.sleep(for: HomeViewModel.undoDuration)) != nil else { return }
                                viewModel.undoExpired(undo.id)
                            }
                    }
                    addButton
                }
                .animation(.smooth, value: viewModel.pendingUndo?.id)
            }
            .toolbarVisibility(.hidden, for: .navigationBar)
            // A buzz for each change: success when a dose is taken, a softer tap when it's undone.
            .sensoryFeedback(trigger: viewModel.pendingUndo?.id) { _, new in
                guard new != nil, let undo = viewModel.pendingUndo else { return nil }
                if case .taken = undo.change { return .success }
                return .impact(weight: .medium)
            }
            .alert(
                Text("Something went wrong", comment: "Error alert title"),
                isPresented: isShowingError,
                presenting: viewModel.errorMessage
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { message in
                Text(message)
            }
            // Swipe → Delete: confirm first, because it also stops the medicine's alarms.
            .alert(
                Text("Delete this medicine?", comment: "Title when deleting a medicine from Home"),
                isPresented: isConfirmingDelete,
                presenting: viewModel.medicationToDelete
            ) { _ in
                Button(role: .destructive) {
                    viewModel.deleteConfirmed(in: modelContext)
                } label: {
                    Text("Delete", comment: "Button that deletes a medicine")
                }
                Button(role: .cancel) {} label: {
                    Text("Cancel", comment: "Button that closes the delete question without deleting")
                }
            } message: { medication in
                medication.name.isEmpty
                    ? Text("Its reminders will stop.", comment: "Message when deleting a medicine that has no name")
                    : Text("\(medication.name) and its reminders will be removed.",
                           comment: "Message when deleting a medicine; the argument is its name")
            }
            .fullScreenCover(item: $viewModel.zoomedPhoto) { medication in
                PhotoViewer(photoData: medication.photoData, name: medication.name)
                    .navigationTransition(.zoom(sourceID: medication.id, in: photoZoom))
            }
            .navigationDestination(isPresented: $viewModel.isHistoryPresented) {
                HistoryView()
            }
        }
        // Flow: Home → "Add – Choose" sheet → Pharmacist → New medicine form.
        .sheet(isPresented: $viewModel.isAddSheetPresented) {
            viewModel.addSheetDismissed()
        } content: {
            AddMedicineSheet(
                isPresented: $viewModel.isAddSheetPresented,
                onPharmacist: { viewModel.sourceChosen(.pharmacist) },
                onPrescription: { viewModel.sourceChosen(.prescription) }
            )
        }
        .fullScreenCover(isPresented: $viewModel.isMedicineFormPresented) {
            MedicineFormView()
        }
        // Prescription → Files picker → "Reading…" → pre-filled form per medicine.
        .fileImporter(isPresented: $viewModel.isPrescriptionPickerPresented, allowedContentTypes: [.pdf]) { result in
            viewModel.prescriptionPicked(result)
        }
        .fullScreenCover(item: $viewModel.prescriptionRequest) { request in
            PrescriptionFlowView(fileURL: request.fileURL)
        }
        // First launch: the intro video plays by itself (once); the ▶ in the header replays it.
        .fullScreenCover(isPresented: $viewModel.isIntroPresented) {
            IntroVideoView { viewModel.introFinished() }
        }
        .onOpenURL { url in
            viewModel.fileOpened(url)
        }
        // Flow: Home → tap a medicine → Medicine profile sheet.
        .sheet(item: $viewModel.selectedMedication) { medication in
            MedicineProfileView(medication: medication)
                .presentationDragIndicator(.visible)
        }
        // Roll over to the new day when the app comes back, or when the clock passes midnight.
        // Also logs any doses ticked on the Home Screen widget meanwhile.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                viewModel.applyWidgetTicks(in: modelContext)
                viewModel.refreshDate()
            }
        }
        .task {
            viewModel.applyWidgetTicks(in: modelContext)
        }
        // Re-books the alarms on launch and whenever a medicine is added or a dose is checked off / undone.
        // On launch also re-writes the alarm text in the phone's current language.
        .task(id: viewModel.alarmSyncKey(for: medications)) {
            await viewModel.updateAlarms(for: medications)
        }
        .task {
            for await _ in NotificationCenter.default.notifications(named: UIApplication.significantTimeChangeNotification) {
                viewModel.refreshDate()
            }
        }
        // Once a minute, so a finished course leaves Home 24 hours after its last dose
        // even if the app stays open.
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                viewModel.refreshDate()
            }
        }
    }

    // MARK: Sections

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: Layout.headerSpacing) {
                Text(viewModel.today, format: .dateTime.weekday(.wide).day().month(.abbreviated))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("My medicines", comment: "Home screen title")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: Layout.rowSpacing)
            HStack(spacing: Layout.tagSpacing) {
                introButton
                historyButton
            }
        }
    }

    /// No medicines yet: the teammate's illustration; tapping it does the same as "+".
    private var emptyState: some View {
        VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
            header
            Button {
                viewModel.addMedicineTapped()
            } label: {
                MedicineJarIllustration()
                    .frame(width: Layout.illustrationWidth)
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true) // Same action as the + button.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, Layout.screenPadding)
        .padding(.top, Layout.sectionSpacing)
    }

    private func medicineList(_ rows: [HomeViewModel.Row]) -> some View {
        ForEach(rows) { row in
            MedicineRow(
                row: row,
                photoZoom: photoZoom,
                onStatusTap: { viewModel.statusTapped(row, in: modelContext) },
                onPhotoTap: { viewModel.photoTapped(row) }
            )
            // Tap the row → its profile. The photo and the dose circle keep their own taps.
            .contentShape(.rect)
            .onTapGesture { viewModel.medicineTapped(row.medication) }
            .accessibilityAction(named: Text("Show details", comment: "Accessibility action that opens a medicine's profile")) {
                viewModel.medicineTapped(row.medication)
            }
            .listRowInsets(Layout.listRowInsets)
            .listRowSeparator(.hidden, edges: .top)
            .listRowSeparator(row.id == rows.last?.id ? .hidden : .visible, edges: .bottom)
            // Separator starts under the tags, like the design.
            .alignmentGuide(.listRowSeparatorLeading) { _ in Layout.photoSize + Layout.rowSpacing }
            .alignmentGuide(.listRowSeparatorTrailing) { $0.width }
            // Swipe from the leading edge: undo the last dose taken today (same yellow button as History).
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                if viewModel.canMarkNotTaken(row) {
                    Button {
                        viewModel.markNotTakenSwiped(row, in: modelContext)
                    } label: {
                        Label {
                            Text("Not taken", comment: "Button that marks the last dose as not taken")
                        } icon: {
                            Image(systemName: "arrow.uturn.backward")
                        }
                    }
                    .tint(Color(.signAccent))
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button(role: .destructive) {
                    viewModel.deleteSwiped(row)
                } label: {
                    Label {
                        Text("Delete", comment: "Button that deletes a medicine")
                    } icon: {
                        Image(systemName: "trash")
                    }
                }
            }
        }
    }

    /// "Dose taken · Undo" after checking a dose off, or "Marked not taken · Undo" after
    /// tapping a done row's ✓ (or swiping it); shown for a few seconds.
    private func undoBar(for undo: HomeViewModel.PendingUndo) -> some View {
        HStack(spacing: Layout.rowSpacing) {
            Group {
                switch undo.change {
                case .taken:
                    Label {
                        Text("Dose taken", comment: "Confirmation after checking a dose off on Home")
                    } icon: {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                case .notTaken:
                    Label {
                        Text("Marked not taken", comment: "Confirmation after un-checking a dose on Home")
                    } icon: {
                        Image(systemName: "arrow.uturn.backward.circle.fill")
                            .foregroundStyle(Color(.signAccent))
                    }
                }
            }
            .font(.subheadline.weight(.medium))
            Spacer(minLength: 0)
            Button {
                viewModel.undoTapped(in: modelContext)
            } label: {
                Text("Undo", comment: "Button that cancels the dose just checked off")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.glass)
        }
        .padding(.leading, Layout.cardPadding)
        .padding(.trailing, Layout.rowSpacing)
        .padding(.vertical, Layout.tagSpacing)
        .glassEffect(.regular, in: .capsule)
        .padding(.horizontal, Layout.screenPadding)
    }

    private var isShowingError: Binding<Bool> {
        Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )
    }

    private var isConfirmingDelete: Binding<Bool> {
        Binding(
            get: { viewModel.medicationToDelete != nil },
            set: { if !$0 { viewModel.medicationToDelete = nil } }
        )
    }

    private var addButton: some View {
        Button {
            viewModel.addMedicineTapped()
        } label: {
            Image(systemName: "plus")
                .font(.title3.weight(.semibold))
                .frame(maxWidth: .infinity)
                .frame(minHeight: Layout.minimumTapSize)
        }
        .buttonStyle(.glassProminent)
        .tint(Color(.brandPrimary))
        .accessibilityLabel(Text("Add medicine", comment: "Accessibility label for the add medicine button"))
        .padding(.horizontal, Layout.screenPadding)
        .padding(.bottom, Layout.bottomPadding)
    }

    /// ▶ in the header: plays the intro video (how MedSign works) again.
    private var introButton: some View {
        Button {
            viewModel.introTapped()
        } label: {
            Label {
                Text("How Ara Dawai works", comment: "Intro video: title / accessibility label of the video")
            } icon: {
                Image(systemName: "play.fill")
                    .font(.title3)
                    .foregroundStyle(Color(.brandPrimary))
                    .frame(minWidth: Layout.headerButtonHeight, minHeight: Layout.headerButtonHeight)
            }
            .labelStyle(.iconOnly)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
    }

    /// Clock in the header: opens History (doses taken and missed, newest day first).
    private var historyButton: some View {
        Button {
            viewModel.historyTapped()
        } label: {
            Label {
                Text("History", comment: "History screen title, and the label of the button that opens it")
            } icon: {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.title3)
                    .foregroundStyle(Color(.brandPrimary))
                    // Same height as the EN | ع button beside it.
                    .frame(minWidth: Layout.headerButtonHeight, minHeight: Layout.headerButtonHeight)
            }
            .labelStyle(.iconOnly)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
    }
}

// MARK: - Layout

/// Spacing and sizes for this screen (4-point grid).
private enum Layout {
    static let screenPadding: CGFloat = 20
    static let listRowInsets = EdgeInsets(top: 0, leading: screenPadding, bottom: 0, trailing: screenPadding)
    static let sectionSpacing: CGFloat = 24
    static let headerSpacing: CGFloat = 4
    static let bottomPadding: CGFloat = 8
    static let rowSpacing: CGFloat = 12
    static let rowVerticalPadding: CGFloat = 16
    static let tagSpacing: CGFloat = 8
    static let tagIconSpacing: CGFloat = 4
    static let tagHorizontalPadding: CGFloat = 10
    static let tagVerticalPadding: CGFloat = 6
    static let photoSize: CGFloat = 64
    static let photoCornerRadius: CGFloat = 16
    static let statusSize: CGFloat = 36
    static let statusStrokeWidth: CGFloat = 2.5
    static let cardPadding: CGFloat = 20
    static let cardCornerRadius: CGFloat = 24
    static let doseDotSize: CGFloat = 30
    static let doseDotSpacing: CGFloat = 6
    static let pieInset: CGFloat = 1.5
    /// Pie slices for doses not due today are a lighter grey than ones still to take.
    static let notDueSliceOpacity: Double = 0.35
    static let maxPillIcons = 3
    static let minimumTapSize: CGFloat = 44
    /// Content height of the header's glass buttons.
    static let headerButtonHeight: CGFloat = 32
    static let illustrationWidth: CGFloat = 300
    /// Extra tap area around the 36 pt status circle → 44 pt.
    static let tapAreaOutset: CGFloat = (minimumTapSize - statusSize) / 2
}

// MARK: - Today card

/// Blue card: "Today 2 / 6" plus one circle per dose (✓ taken, pill = still due).
private struct TodayCard: View {
    let progress: HomeViewModel.Progress

    var body: some View {
        HStack(spacing: Layout.rowSpacing) {
            VStack(alignment: .leading, spacing: Layout.headerSpacing) {
                Text("Today", comment: "Home progress card title")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.85))
                Text("\(progress.takenCount) / \(progress.totalCount)",
                     comment: "Home progress: doses taken / doses scheduled today")
                    .font(.largeTitle.bold())
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
            DoseBelt(doses: progress.doses)
                .padding(.leading, Layout.rowSpacing)
                .accessibilityHidden(true)
        }
        .padding(Layout.cardPadding)
        .background(Color(.brandPrimary), in: .rect(cornerRadius: Layout.cardCornerRadius))
        .accessibilityElement(children: .combine)
    }
}

/// One circle per dose. When they don't all fit, they move slowly past like a conveyor belt
/// (looping, faded at the edges) instead of squeezing into a line.
/// With Reduce Motion on, the belt stands still and can be swiped instead.
private struct DoseBelt: View {
    let doses: [ScheduledDose]

    /// Belt speed, in points per second.
    private static let speed: CGFloat = 16
    private static let edgeFade: CGFloat = 16

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var dotsWidth: CGFloat = 0
    @State private var availableWidth: CGFloat = 0
    @State private var beltShift: CGFloat = 0

    private var fits: Bool { dotsWidth <= availableWidth }

    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: Layout.doseDotSize)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
            .overlay(alignment: .trailing) {
                if fits {
                    dots
                } else if reduceMotion {
                    ScrollView(.horizontal) { dots }
                        .scrollIndicators(.hidden)
                        .mask(fadedEdges)
                } else {
                    belt
                }
            }
            // Measures the full row of circles, whether or not it fits.
            .background(alignment: .trailing) {
                dots
                    .fixedSize()
                    .hidden()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { dotsWidth = $0 }
            }
    }

    private var dots: some View {
        HStack(spacing: Layout.doseDotSpacing) {
            ForEach(doses) { dose in
                DoseDot(isTaken: dose.isTaken)
            }
        }
    }

    /// Two copies side by side sliding one copy's width, then starting again: at that moment the
    /// second copy is exactly where the first started, so the loop has no visible jump.
    private var belt: some View {
        let cycle = dotsWidth + Layout.doseDotSpacing
        return HStack(spacing: Layout.doseDotSpacing) {
            beltCopy
            beltCopy
        }
        .fixedSize()
        .offset(x: -beltShift)
        .frame(width: availableWidth, alignment: .leading)
        // Laid out left to right so the loop is the same in both languages;
        // in Arabic the circles are reversed so they still read from the right.
        .environment(\.layoutDirection, .leftToRight)
        .clipped()
        .mask(fadedEdges)
        .task(id: cycle) {
            beltShift = 0
            withAnimation(.linear(duration: Double(cycle / Self.speed)).repeatForever(autoreverses: false)) {
                beltShift = cycle
            }
        }
    }

    private var beltCopy: some View {
        HStack(spacing: Layout.doseDotSpacing) {
            ForEach(layoutDirection == .rightToLeft ? Array(doses.reversed()) : doses) { dose in
                DoseDot(isTaken: dose.isTaken)
            }
        }
    }

    private var fadedEdges: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: Self.edgeFade)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: Self.edgeFade)
        }
    }
}

private struct DoseDot: View {
    let isTaken: Bool

    var body: some View {
        Image(systemName: isTaken ? "checkmark" : "pill")
            .font(.caption.weight(.bold))
            .foregroundStyle(.white)
            .frame(width: Layout.doseDotSize, height: Layout.doseDotSize)
            .background(isTaken ? Color.green : Color.white.opacity(0.15), in: .circle)
            .overlay {
                if !isTaken {
                    Circle().strokeBorder(.white.opacity(0.5), lineWidth: 1)
                }
            }
    }
}

// MARK: - Medicine row

/// Box photo, timing tag, pill count tag, and today's status.
private struct MedicineRow: View {
    let row: HomeViewModel.Row
    let photoZoom: Namespace.ID
    /// Tapping the circle / pie checks off the next due dose.
    let onStatusTap: () -> Void
    /// Tapping the photo opens it full screen.
    let onPhotoTap: () -> Void

    private var isComplete: Bool { row.status == .complete }

    var body: some View {
        HStack(spacing: Layout.rowSpacing) {
            photo
                .grayscale(isComplete ? 1 : 0)
                .opacity(isComplete ? 0.6 : 1)
            HStack(spacing: Layout.tagSpacing) {
                TimingTag(timing: row.medication.mealTiming)
                PillCountTag(count: row.medication.pillCount)
            }
            // Done for today: fades to grey so the due ones stand out.
            .grayscale(isComplete ? 1 : 0)
            .opacity(isComplete ? 0.6 : 1)
            Spacer(minLength: 0)
            StatusIndicator(status: row.status, doses: row.doses,
                            dosesPerDay: row.medication.dosesPerDay, onTap: onStatusTap)
        }
        .padding(.vertical, Layout.rowVerticalPadding)
        // Keeps the status button its own VoiceOver element so it can be activated.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(row.medication.name))
    }

    /// With a photo it's a button that zooms the photo open; without one, just the placeholder.
    @ViewBuilder private var photo: some View {
        if row.medication.photoData.isEmpty {
            MedicinePhoto(thumbnailData: row.medication.thumbnailData)
        } else {
            Button {
                onPhotoTap()
            } label: {
                MedicinePhoto(thumbnailData: row.medication.thumbnailData)
            }
            .buttonStyle(.plain)
            .matchedTransitionSource(id: row.medication.id, in: photoZoom)
            .accessibilityLabel(Text("Show the box photo", comment: "Accessibility label for a medicine's photo on Home"))
        }
    }
}

private struct MedicinePhoto: View {
    let thumbnailData: Data

    var body: some View {
        Group {
            if let image = UIImage(data: thumbnailData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                // No photo yet (photo optional while testing).
                Image(systemName: "pills")
                    .font(.title2)
                    .foregroundStyle(Color(.brandPrimary))
            }
        }
        .frame(width: Layout.photoSize, height: Layout.photoSize)
        .background(Color(.surface))
        .clipShape(.rect(cornerRadius: Layout.photoCornerRadius))
        .accessibilityHidden(true)
    }
}

/// "When" as icons: e.g. fork → pill = after a meal, pill → fork = before a meal.
private struct TimingTag: View {
    let timing: MealTiming

    var body: some View {
        HStack(spacing: Layout.tagIconSpacing) {
            first
            // "forward" mirrors in right-to-left, so the arrow always points from first to second.
            Image(systemName: "arrow.forward")
                .font(.caption.weight(.bold))
                .foregroundStyle(.primary)
            second
        }
        .font(.subheadline)
        .foregroundStyle(Color(.whenIcon))
        .padding(.horizontal, Layout.tagHorizontalPadding)
        .padding(.vertical, Layout.tagVerticalPadding)
        .background(Color(.bannerBackground), in: .capsule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(timing.title))
    }

    @ViewBuilder private var first: some View {
        switch timing {
        case .afterMeal: Image(systemName: "fork.knife")
        case .emptyStomach: EmptyStomachIcon()
        case .beforeMeal, .beforeSleep: Image(systemName: "pill")
        }
    }

    @ViewBuilder private var second: some View {
        switch timing {
        case .afterMeal, .emptyStomach: Image(systemName: "pill")
        case .beforeMeal: Image(systemName: "fork.knife")
        case .beforeSleep: Image(systemName: "bed.double")
        }
    }
}

/// Custom stomach icon (SF Symbols has none). Template vector asset, so it takes the
/// tag's #B7791F color; scales with Dynamic Type to stay the same size as the symbols beside it.
private struct EmptyStomachIcon: View {
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 18

    var body: some View {
        Image(.emptyStomach)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
    }
}

/// Pill icons for the dose size: up to 3 icons, "pill ×5" above that, "½ pill" for a half.
private struct PillCountTag: View {
    let count: PillCount

    var body: some View {
        HStack(spacing: Layout.tagIconSpacing / 2) {
            if count.isHalf {
                Text(verbatim: "½")
                Image(systemName: "pill")
            } else if count.wholePills <= Layout.maxPillIcons {
                ForEach(0..<count.wholePills, id: \.self) { _ in
                    Image(systemName: "pill")
                }
            } else {
                Image(systemName: "pill")
                Text("×\(count.wholePills)", comment: "Pill count tag when there are more than 3 pills, e.g. ×5")
                    .monospacedDigit()
            }
        }
        .font(.subheadline)
        .foregroundStyle(Color(.brandPrimary))
        .padding(.horizontal, Layout.tagHorizontalPadding)
        .padding(.vertical, Layout.tagVerticalPadding)
        .background(Color(.surface), in: .capsule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(count.label))
    }
}

/// Trailing indicator. For scheduled medicines it's a button that checks off the next due dose;
/// "as needed" medicines show today's count.
private struct StatusIndicator: View {
    let status: HomeViewModel.DoseStatus
    let doses: [ScheduledDose]
    /// Doses in a full day of this medicine, so the pie always has that many slices.
    let dosesPerDay: Int
    let onTap: () -> Void

    var body: some View {
        switch status {
        case .pending, .partial:
            Button {
                onTap()
            } label: {
                // Several doses a day: a pie with one slice per dose. One dose: an empty circle.
                Group {
                    if max(doses.count, dosesPerDay) > 1 {
                        DosePie(doses: doses, slices: dosesPerDay)
                    } else {
                        Circle()
                            .strokeBorder(Color(.systemGray4), lineWidth: Layout.statusStrokeWidth)
                            .frame(width: Layout.statusSize, height: Layout.statusSize)
                    }
                }
                // 44 pt tap area without moving the 36 pt drawing out of line with the other rows.
                .padding(Layout.tapAreaOutset)
                .contentShape(.circle)
                .padding(-Layout.tapAreaOutset)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(statusLabel)
            .accessibilityHint(Text("Marks the next dose as taken", comment: "Accessibility hint for the dose circle"))
        case .upcoming(let day):
            // "Once a week" on a day without a dose: the weekday of the next one, e.g. "Thu".
            Text(day, format: .dateTime.weekday(.abbreviated))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .accessibilityLabel(Text("Next dose \(Text(day, format: .dateTime.weekday(.wide)))",
                                         comment: "Accessibility label for a weekly medicine's next dose day, e.g. Next dose Thursday"))
        case .asNeeded(let takenToday):
            // How many times it was taken today; nothing until the first dose.
            if takenToday > 0 {
                Text("×\(takenToday)", comment: "How many times an as-needed medicine was taken today, e.g. ×2")
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        case .complete:
            // Tapping the ✓ marks the last dose not taken (with Undo in the bar).
            Button {
                onTap()
            } label: {
                Image(systemName: "checkmark.circle.fill")
                    .resizable()
                    .foregroundStyle(.white, Color(.systemGray2))
                    .frame(width: Layout.statusSize, height: Layout.statusSize)
                    .padding(Layout.tapAreaOutset)
                    .contentShape(.circle)
                    .padding(-Layout.tapAreaOutset)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("All doses taken", comment: "Accessibility label for a medicine with every dose taken today"))
            .accessibilityHint(Text("Marks the last dose as not taken", comment: "Accessibility hint for the grey check of a medicine that's done"))
        }
    }

    private var statusLabel: Text {
        let taken = doses.filter(\.isTaken).count
        return Text("\(taken) of \(doses.count) doses taken today",
                    comment: "Accessibility label for a medicine's progress today")
    }
}

/// One slice per dose of the medicine's day (4 for "4 times daily"), filled green when taken.
/// Slices for doses that aren't due today (e.g. ones before the medicine was added, or one that
/// falls after midnight) come first and are drawn faint, so the circle always shows the full day.
private struct DosePie: View {
    let doses: [ScheduledDose]
    let slices: Int

    private enum Slice {
        case notDueToday
        case due(isTaken: Bool)
    }

    private var allSlices: [Slice] {
        let notDue = max(slices - doses.count, 0)
        return Array(repeating: .notDueToday, count: notDue) + doses.map { .due(isTaken: $0.isTaken) }
    }

    var body: some View {
        Chart(Array(allSlices.enumerated()), id: \.offset) { _, slice in
            SectorMark(angle: .value("Dose", 1), angularInset: Layout.pieInset)
                .foregroundStyle(color(for: slice))
        }
        .chartLegend(.hidden)
        .frame(width: Layout.statusSize, height: Layout.statusSize)
    }

    private func color(for slice: Slice) -> Color {
        switch slice {
        case .notDueToday: Color(.systemGray5).opacity(Layout.notDueSliceOpacity)
        case .due(let isTaken): isTaken ? Color.green : Color(.systemGray5)
        }
    }
}

// MARK: - Previews

#Preview("No medicines") {
    HomeView()
        .modelContainer(for: [Medication.self, DoseLog.self], inMemory: true)
}

#Preview("Today") {
    HomeView()
        .modelContainer(HomePreviewData.container())
}

#Preview("Many doses") {
    HomeView()
        .modelContainer(HomePreviewData.container(busy: true))
}

#Preview("Arabic (RTL)") {
    HomeView()
        .modelContainer(HomePreviewData.container())
        .environment(\.locale, Locale(identifier: "ar"))
        .environment(\.layoutDirection, .rightToLeft)
}

/// The design's sample day: 2 of 6 doses taken.
private enum HomePreviewData {
    /// `busy`: three more medicines every 4 hours, so the circles don't fit and move.
    static func container(busy: Bool = false) -> ModelContainer {
        let container = try! ModelContainer(
            for: Medication.self, DoseLog.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        /// A plain coloured square standing in for a box photo.
        func photo(_ color: UIColor) -> Data {
            UIGraphicsImageRenderer(size: CGSize(width: 120, height: 120)).jpegData(withCompressionQuality: 0.8) {
                color.setFill()
                $0.fill(CGRect(x: 0, y: 0, width: 120, height: 120))
            }
        }
        func add(_ name: String, _ frequency: Frequency, _ timing: MealTiming, pills: Int,
                 hour: Int, taken: [Int?], photo: Data = Data()) {
            let medication = Medication(
                name: name, strength: "", mealTiming: timing, pillCount: PillCount(halves: pills * 2),
                frequency: frequency, firstDoseMinute: hour * 60, courseDuration: .standard,
                // Added yesterday, so all of today's doses are due.
                startDate: Calendar.current.date(byAdding: .day, value: -1, to: .now) ?? .now,
                photoData: photo, thumbnailData: photo
            )
            context.insert(medication)
            for slot in taken {
                medication.logDose(slotIndex: slot, on: .now)
            }
        }
        // Inserted out of order on purpose; Home lists them by time: 7, 8, 13, 22, then as needed.
        add("Melatonin", .onceDaily, .beforeSleep, pills: 3, hour: 22, taken: [])
        add("Amoxicillin", .onceDaily, .afterMeal, pills: 1, hour: 13, taken: [], photo: photo(.systemOrange))
        add("Omeprazole", .threeTimesDaily, .emptyStomach, pills: 2, hour: 7, taken: [0], photo: photo(.systemTeal))
        add("Paracetamol", .onceDaily, .afterMeal, pills: 2, hour: 8, taken: [0])
        add("Ibuprofen", .asNeeded, .afterMeal, pills: 1, hour: 8, taken: [nil])
        if busy {
            add("Vitamin C", .every4Hours, .afterMeal, pills: 1, hour: 6, taken: [])
            add("Zinc", .every4Hours, .afterMeal, pills: 1, hour: 7, taken: [])
            add("Iron", .every6Hours, .afterMeal, pills: 1, hour: 9, taken: [])
        }
        return container
    }
}
