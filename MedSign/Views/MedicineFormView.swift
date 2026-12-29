//
//  MedicineFormView.swift
//  MedSign
//
//  View: New medicine form (box photo, name, when, how many, how often, first dose, how long).
//

import SwiftData
import SwiftUI

struct MedicineFormView: View {
    /// "Medicine 1 of 2" when adding several medicines from a prescription.
    struct Position {
        let number: Int
        let total: Int
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: MedicineFormViewModel

    private let position: Position?
    private let onSaved: (() -> Void)?
    private let onClose: (() -> Void)?

    /// - Parameters:
    ///   - prescriptionItem: values read from a prescription; uncertain fields are highlighted.
    ///   - onSaved / onClose: replace the default "dismiss" (used to step through several medicines).
    init(prescriptionItem: PrescriptionItem? = nil,
         position: Position? = nil,
         onSaved: (() -> Void)? = nil,
         onClose: (() -> Void)? = nil) {
        _viewModel = State(initialValue: MedicineFormViewModel(prescriptionItem: prescriptionItem))
        self.position = position
        self.onSaved = onSaved
        self.onClose = onClose
    }

    /// Edit: the same form, filled in with the medicine's saved values.
    init(editing medication: Medication) {
        _viewModel = State(initialValue: MedicineFormViewModel(editing: medication))
        self.position = nil
        self.onSaved = nil
        self.onClose = nil
    }

    var body: some View {
        NavigationStack {
            // Fixed layout — the whole form fits on one screen, so there's no scrolling.
            VStack(spacing: Layout.sectionSpacing) {
                // The pharmacist note only; a form from a prescription has no banner.
                if !viewModel.isFromPrescription && !viewModel.isEditing {
                    pharmacistBanner
                }
                cameraBox
                nameCard
                doseCard
                scheduleCard
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Layout.screenPadding)
            .padding(.top, Layout.topPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemBackground))
            .safeAreaInset(edge: .bottom) { confirmButton }
            // Keep the layout still when the keyboard appears for the name field.
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .fullScreenCover(isPresented: $viewModel.isCameraPresented) {
                CameraView { image in
                    Task { await viewModel.photoCaptured(image) }
                }
                .ignoresSafeArea()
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
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            // System close button: renders as a Liquid Glass "xmark".
            Button(role: .close) {
                if let onClose { onClose() } else { dismiss() }
            }
        }
    }

    // MARK: Sections

    private var pharmacistBanner: some View {
        HStack(spacing: Layout.rowSpacing) {
            Image(systemName: "ear.trianglebadge.exclamationmark")
                .font(.body)
                .foregroundStyle(Color(.bannerIcon))
                .frame(width: Layout.iconWidth)
                .accessibilityHidden(true)
            Text("Hello pharmacist, I am deaf. Please fill in my medicine with me.",
                 comment: "Banner the patient shows to the pharmacist")
                .font(.footnote.weight(.medium))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Layout.cardPadding)
        .background(Color(.bannerBackground), in: .rect(cornerRadius: Layout.cornerRadius))
        .accessibilityElement(children: .combine)
    }

    private var cameraBox: some View {
        ZStack {
            if let photo = viewModel.photo {
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFill()
                    .accessibilityHidden(true)
            }
            if viewModel.isPreparingPhoto {
                ProgressView()
            } else {
                // Native Liquid Glass button; stays over the photo so it can be retaken.
                Button {
                    viewModel.cameraTapped()
                } label: {
                    Image(systemName: "camera")
                        .font(.title2)
                        .frame(width: Layout.cameraIconSize, height: Layout.cameraIconSize)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.circle)
                .tint(Color(.brandPrimary))
                .accessibilityLabel(
                    viewModel.photo == nil
                        ? Text("Take a photo of the medicine box", comment: "Accessibility label for the empty camera box")
                        : Text("Retake the medicine box photo", comment: "Accessibility label for the camera box with a photo")
                )
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Layout.cameraBoxHeight)
        .background(Color(.surface))
        .clipShape(.rect(cornerRadius: Layout.cornerRadius))
        .overlay {
            // Dashed outline until a photo is taken.
            RoundedRectangle(cornerRadius: Layout.cornerRadius)
                .strokeBorder(
                    Color(.brandPrimary),
                    style: StrokeStyle(lineWidth: Layout.borderWidth,
                                       dash: viewModel.photo == nil ? Layout.dash : [])
                )
        }
        .overlay(alignment: .topTrailing) {
            if let boxCheck = viewModel.boxCheck {
                BoxCheckBadge(check: boxCheck)
                    .padding(Layout.badgePadding)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.default, value: viewModel.boxCheck)
        // A buzz as well as the colour, so the result is felt too.
        .sensoryFeedback(trigger: viewModel.boxCheck) { _, check in
            switch check {
            case .matches: .success
            case .doesNotMatch: .error
            case .checking, nil: nil
            }
        }
    }

    private var nameCard: some View {
        Card {
            HStack(spacing: Layout.rowSpacing) {
                RowIcon(systemImage: "cross.case")
                // iOS puts its own placeholder on the side of the language the app launched in,
                // so after the EN | ع switch it sat on the wrong side. The field has no placeholder
                // of its own; the one below follows the chosen language.
                TextField(text: $viewModel.name) { EmptyView() }
                .fontWeight(.medium)
                .accessibilityLabel(Text("Medicine name", comment: "Placeholder for the medicine name field"))
                .overlay(alignment: .leading) {
                    if viewModel.name.isEmpty {
                        Text("Medicine name", comment: "Placeholder for the medicine name field")
                            .fontWeight(.medium)
                            .foregroundStyle(.tertiary)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .textInputAutocapitalization(.words)
                .submitLabel(.done)
            }
            .frame(minHeight: Layout.rowHeight)
        }
    }

    private var doseCard: some View {
        Card {
            MenuRow(systemImage: "alarm",
                    title: Text("When", comment: "Form row: when to take the medicine"),
                    value: viewModel.mealTiming.map { Text($0.title) } ?? Self.choosePrompt,
                    isMissing: viewModel.mealTiming == nil) {
                Picker(selection: $viewModel.mealTiming) {
                    ForEach(MealTiming.allCases) { timing in
                        Text(timing.title).tag(Optional(timing))
                    }
                } label: {
                    Text("When", comment: "Form row: when to take the medicine")
                }
            }
            RowDivider()
            WheelRow(systemImage: "pill",
                     title: Text("How many", comment: "Form row: pills per dose"),
                     value: viewModel.pillCount.map { Text($0.label) } ?? Self.choosePrompt,
                     isMissing: viewModel.pillCount == nil) {
                Picker(selection: $viewModel.pillCount) {
                    ForEach(PillCount.steps, id: \.self) { count in
                        Text(count.label).tag(Optional(count))
                    }
                } label: {
                    Text("How many", comment: "Form row: pills per dose")
                }
                .pickerStyle(.wheel)
                .onAppear { viewModel.pillCountWheelOpened() }
            }
            .needsReview(viewModel.needsReview.contains(.pillCount))
        }
    }

    private var scheduleCard: some View {
        Card {
            MenuRow(systemImage: "arrow.triangle.2.circlepath",
                    title: Text("How often", comment: "Form row: how often to take the medicine"),
                    value: Text(viewModel.frequency.title)) {
                Picker(selection: $viewModel.frequency) {
                    ForEach(Self.frequencyGroups, id: \.self) { group in
                        Section {
                            ForEach(group) { frequency in
                                Text(frequency.title).tag(frequency)
                            }
                        }
                    }
                } label: {
                    Text("How often", comment: "Form row: how often to take the medicine")
                }
            }
            .needsReview(viewModel.needsReview.contains(.frequency))
            // Time of the first dose (the others follow from "How often"); "as needed" has no fixed time.
            if viewModel.showsFirstDoseTime {
                RowDivider()
                WheelRow(systemImage: "alarm",
                         title: Text("First dose", comment: "Form row: time of the first dose of the day"),
                         value: viewModel.firstDoseTime.map { Text($0, format: .dateTime.hour().minute()) }
                            ?? Self.noAlarmPrompt) { // Optional: left empty, nothing rings.
                    VStack(spacing: 0) {
                        DatePicker(selection: firstDoseSelection, displayedComponents: .hourAndMinute) {
                            Text("First dose", comment: "Form row: time of the first dose of the day")
                        }
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .onAppear { viewModel.firstDoseWheelOpened() }
                        NoAlarmButton { viewModel.removeAlarmTapped() }
                    }
                }
            }
            RowDivider()
            WheelRow(systemImage: "calendar",
                     title: Text("How long", comment: "Form row: length of the course"),
                     value: Text(viewModel.courseDuration.label)) {
                // Two-column wheel: number (1–30) and Days / Weeks / Months.
                HStack(spacing: 0) {
                    Picker(selection: $viewModel.courseValue) {
                        ForEach(CourseDuration.valueRange, id: \.self) { value in
                            Text(value, format: .number).tag(value)
                        }
                    } label: {
                        Text("Duration", comment: "Accessibility label for the How long number wheel")
                    }
                    Picker(selection: $viewModel.courseUnit) {
                        ForEach(CourseDuration.Unit.allCases) { unit in
                            Text(unit.title).tag(unit)
                        }
                    } label: {
                        Text("Duration unit", comment: "Accessibility label for the Days / Weeks / Months wheel")
                    }
                }
                .pickerStyle(.wheel)
            }
            .needsReview(viewModel.needsReview.contains(.courseDuration))
        }
        .animation(.default, value: viewModel.showsFirstDoseTime)
    }

    private var confirmButton: some View {
        Button {
            Task {
                if await viewModel.save(in: modelContext) {
                    if let onSaved { onSaved() } else { dismiss() }
                }
            }
        } label: {
            Image(systemName: "checkmark")
                .font(.title3.weight(.semibold))
                .frame(maxWidth: .infinity)
                .frame(minHeight: Layout.minimumTapSize)
        }
        .buttonStyle(.glassProminent)
        .tint(Color(.brandPrimary))
        .disabled(!viewModel.canSave)
        .accessibilityLabel(Text("Save medicine", comment: "Accessibility label for the confirm button"))
        .padding(.horizontal, Layout.screenPadding)
        .padding(.bottom, Layout.bottomPadding)
    }

    // MARK: Helpers

    private var title: Text {
        if viewModel.isEditing {
            Text("Edit medicine", comment: "Title of the screen that changes a saved medicine")
        } else if let position {
            Text("Medicine \(position.number) of \(position.total)",
                 comment: "Form title when adding several medicines from a prescription, e.g. Medicine 1 of 2")
        } else {
            Text("New medicine", comment: "Title of the add medicine screen")
        }
    }

    /// Value shown on a required row that hasn't been picked yet.
    private static let choosePrompt = Text("Choose", comment: "Form row value before the pharmacist picks one (required)")
    /// First dose left empty: the medicine has no alarm (shown grey, like other optional rows).
    private static let noAlarmPrompt = Text("No alarm", comment: "Form row value: First dose left empty, so no alarm rings")

    /// Groups shown as separate sections in the "How often" menu.
    private static let frequencyGroups: [[Frequency]] = [
        [.onceDaily, .twiceDaily, .threeTimesDaily, .fourTimesDaily],
        [.every4Hours, .every6Hours, .every8Hours, .every12Hours],
        [.onceWeekly],
        [.asNeeded]
    ]

    /// The wheel needs a time to show; it's only open after `firstDoseWheelOpened()` has set one.
    private var firstDoseSelection: Binding<Date> {
        Binding(
            get: { viewModel.firstDoseTime ?? .now },
            set: { viewModel.firstDoseTime = $0 }
        )
    }

    private var isShowingError: Binding<Bool> {
        Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )
    }
}

// MARK: - Layout

/// Spacing and sizes for this screen (4-point grid).
private enum Layout {
    static let screenPadding: CGFloat = 20
    static let topPadding: CGFloat = 8
    static let bottomPadding: CGFloat = 8
    static let sectionSpacing: CGFloat = 24
    static let cardPadding: CGFloat = 16
    static let rowSpacing: CGFloat = 12
    static let rowHeight: CGFloat = 56
    static let cornerRadius: CGFloat = 20
    static let borderWidth: CGFloat = 1.5
    static let dash: [CGFloat] = [5, 4]
    static let cameraBoxHeight: CGFloat = 112
    /// Icon frame inside the camera button; the glass circle adds its own padding (~64pt total).
    static let cameraIconSize: CGFloat = 44
    static let iconWidth: CGFloat = 24
    static let minimumTapSize: CGFloat = 44
    static let wheelWidth: CGFloat = 260
    static let badgePadding: CGFloat = 8
    static let badgeSize: CGFloat = 40
}

// MARK: - Components

/// Grey rounded card that groups related rows.
private struct Card<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .padding(.horizontal, Layout.cardPadding)
        .background(Color(.surface))
        // Clips the yellow "check this" rows to the card's rounded corners.
        .clipShape(.rect(cornerRadius: Layout.cornerRadius))
    }
}

private extension View {
    /// Yellow row background for a value read from a prescription that the user should check.
    /// Spans the full card width (the card's side padding is added back inside the highlight).
    func needsReview(_ isOn: Bool) -> some View {
        padding(.horizontal, Layout.cardPadding)
            .background(isOn ? Color(.bannerBackground) : .clear)
            .padding(.horizontal, -Layout.cardPadding)
            .animation(.default, value: isOn)
    }
}

/// Green ✓ when the box photo shows the medicine name, red ✗ when it doesn't.
private struct BoxCheckBadge: View {
    let check: MedicineFormViewModel.BoxCheck

    var body: some View {
        Group {
            switch check {
            case .checking:
                ProgressView()
                    .frame(width: Layout.badgeSize, height: Layout.badgeSize)
                    .background(.white, in: .circle)
                    .accessibilityLabel(Text("Checking the box…",
                                             comment: "Accessibility label while the box photo is compared with the medicine name"))
            case .matches:
                Image(systemName: "checkmark.circle.fill")
                    .resizable()
                    .foregroundStyle(.white, .green)
                    .accessibilityLabel(Text("The box matches the medicine name",
                                             comment: "Accessibility label for the green check on the box photo"))
            case .doesNotMatch:
                Image(systemName: "xmark.circle.fill")
                    .resizable()
                    .foregroundStyle(.white, .red)
                    .accessibilityLabel(Text("The box doesn't match the medicine name",
                                             comment: "Accessibility label for the red cross on the box photo"))
            }
        }
        .frame(width: Layout.badgeSize, height: Layout.badgeSize)
        .shadow(radius: 2)
    }
}

/// Leading row symbol in the brand color.
private struct RowIcon: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.body)
            .foregroundStyle(Color(.brandPrimary))
            .frame(width: Layout.iconWidth)
            .accessibilityHidden(true)
    }
}

/// Separator inset to line up with the row titles, like a native list.
private struct RowDivider: View {
    var body: some View {
        Divider()
            .padding(.leading, Layout.iconWidth + Layout.rowSpacing)
    }
}

/// A full-width row that opens a native menu: icon, title, and the current value with ⌃⌄.
private struct MenuRow<MenuContent: View>: View {
    let systemImage: String
    let title: Text
    let value: Text
    var isMissing = false
    @ViewBuilder let content: MenuContent

    var body: some View {
        Menu {
            content
        } label: {
            RowLabel(systemImage: systemImage, title: title, value: value, isMissing: isMissing)
        }
        .menuOrder(.fixed)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}

/// A full-width row that opens a native wheel picker in a popover anchored to the row.
private struct WheelRow<WheelContent: View>: View {
    let systemImage: String
    let title: Text
    let value: Text
    var isMissing = false
    @ViewBuilder let content: WheelContent

    var body: some View {
        WheelButton {
            RowLabel(systemImage: systemImage, title: title, value: value, isMissing: isMissing)
        } content: {
            content
        }
        // Full-width list rows stay plain; glass is for standalone controls.
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}

/// Under the First dose wheel: clears the time so the medicine has no alarm, and closes the wheel.
private struct NoAlarmButton: View {
    let action: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button(role: .destructive) {
            action()
            dismiss()
        } label: {
            Label {
                Text("No alarm", comment: "Button under the First dose wheel: remove the alarm")
            } icon: {
                Image(systemName: "bell.slash")
            }
        }
        .padding(.bottom)
    }
}

/// A button that opens a native wheel picker in a popover anchored to itself.
private struct WheelButton<ButtonLabel: View, WheelContent: View>: View {
    @ViewBuilder let label: ButtonLabel
    @ViewBuilder let content: WheelContent

    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            label
        }
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            content
                .frame(width: Layout.wheelWidth)
                .padding(.horizontal)
                // Show as a popover on iPhone too, instead of a full sheet.
                .presentationCompactAdaptation(.popover)
        }
    }
}

/// Shared row layout: icon, title, and the current value with ⌃⌄.
private struct RowLabel: View {
    let systemImage: String
    let title: Text
    let value: Text
    var isMissing = false

    var body: some View {
        HStack(spacing: Layout.rowSpacing) {
            RowIcon(systemImage: systemImage)
            // Concrete colors: hierarchical styles would resolve against a menu's tint.
            title
                .foregroundStyle(Color.primary)
            Spacer(minLength: Layout.rowSpacing)
            ValueLabel(value: value, isMissing: isMissing)
        }
        .frame(minHeight: Layout.rowHeight)
        .contentShape(.rect)
    }
}

/// Trailing grey value with ⌃⌄, e.g. "After meal ⌃⌄".
/// A required row not picked yet shows "Choose" in the brand colour.
private struct ValueLabel: View {
    let value: Text
    var isMissing = false

    var body: some View {
        HStack(spacing: 4) {
            value
                .monospacedDigit()
            Image(systemName: "chevron.up.chevron.down")
                .imageScale(.small)
        }
        .foregroundStyle(isMissing ? Color(.brandPrimary) : Color.secondary)
        .fontWeight(isMissing ? .semibold : nil)
    }
}

#Preview("English") {
    MedicineFormView()
        .modelContainer(for: Medication.self, inMemory: true)
}

#Preview("From prescription") {
    MedicineFormView(
        prescriptionItem: PrescriptionParser.item(
            medication: "isotretinoin 20 mg capsule, roaccutane, blister pack",
            instructions: "20 mg, daily, Oral for 60 Day"
        ),
        position: MedicineFormView.Position(number: 1, total: 2)
    )
    .modelContainer(for: Medication.self, inMemory: true)
}

#Preview("Arabic (RTL)") {
    MedicineFormView()
        .modelContainer(for: Medication.self, inMemory: true)
        .environment(\.locale, Locale(identifier: "ar"))
        .environment(\.layoutDirection, .rightToLeft)
}
