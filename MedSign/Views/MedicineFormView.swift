//
//  MedicineFormView.swift
//  MedSign
//
//  View: New medicine form (box photo, name, strength, when, how many, how often, how long).
//

import SwiftData
import SwiftUI

struct MedicineFormView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel = MedicineFormViewModel()

    var body: some View {
        NavigationStack {
            // Fixed layout — the whole form fits on one screen, so there's no scrolling.
            VStack(spacing: Layout.sectionSpacing) {
                pharmacistBanner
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
            .navigationTitle(Text("New medicine", comment: "Title of the add medicine screen"))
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
                dismiss()
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                // Sign language video — added when the clips are recorded.
            } label: {
                Label {
                    Text("Sign language video", comment: "Button that plays a sign language explanation")
                } icon: {
                    // Template vector asset, so it follows the toolbar's foreground color.
                    Image(.signLanguage)
                        .resizable()
                        .scaledToFit()
                        .frame(width: Layout.toolbarIconSize, height: Layout.toolbarIconSize)
                }
            }
            .buttonStyle(.glassProminent)
            .tint(Color(.signAccent))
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
    }

    private var nameCard: some View {
        Card {
            HStack(spacing: Layout.rowSpacing) {
                RowIcon(systemImage: "cross.case")
                TextField(text: $viewModel.name) {
                    Text("Medicine name", comment: "Placeholder for the medicine name field")
                }
                .fontWeight(.medium)
                .textInputAutocapitalization(.words)
                .submitLabel(.done)
            }
            .frame(minHeight: Layout.rowHeight)
            RowDivider()
            // Strength: type the number inline, pick the unit from a wheel.
            HStack(spacing: Layout.rowSpacing) {
                RowIcon(systemImage: "scalemass")
                TextField(text: $viewModel.strengthAmount) {
                    Text("Strength", comment: "Placeholder for the strength number field")
                }
                .fontWeight(.medium)
                .keyboardType(.decimalPad)
                WheelButton {
                    ValueLabel(value: Text(viewModel.strengthUnit.symbol))
                } content: {
                    Picker(selection: $viewModel.strengthUnit) {
                        ForEach(StrengthUnit.allCases) { unit in
                            Text(unit.title).tag(unit)
                        }
                    } label: {
                        Text("Strength unit", comment: "Accessibility label for the strength unit wheel")
                    }
                    .pickerStyle(.wheel)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Strength unit", comment: "Accessibility label for the strength unit wheel"))
                .accessibilityValue(Text(viewModel.strengthUnit.title))
            }
            .frame(minHeight: Layout.rowHeight)
        }
    }

    private var doseCard: some View {
        Card {
            MenuRow(systemImage: "alarm",
                    title: Text("When", comment: "Form row: when to take the medicine"),
                    value: Text(viewModel.mealTiming.title)) {
                Picker(selection: $viewModel.mealTiming) {
                    ForEach(MealTiming.allCases) { timing in
                        Text(timing.title).tag(timing)
                    }
                } label: {
                    Text("When", comment: "Form row: when to take the medicine")
                }
            }
            RowDivider()
            WheelRow(systemImage: "pills",
                     title: Text("How many", comment: "Form row: pills per dose"),
                     value: Text(viewModel.pillCount.label)) {
                Picker(selection: $viewModel.pillCount) {
                    ForEach(PillCount.steps, id: \.self) { count in
                        Text(count.label).tag(count)
                    }
                } label: {
                    Text("How many", comment: "Form row: pills per dose")
                }
                .pickerStyle(.wheel)
            }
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
        }
    }

    private var confirmButton: some View {
        Button {
            Task {
                if await viewModel.save(in: modelContext) {
                    dismiss()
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

    /// Groups shown as separate sections in the "How often" menu.
    private static let frequencyGroups: [[Frequency]] = [
        [.onceDaily, .twiceDaily, .threeTimesDaily, .fourTimesDaily],
        [.every4Hours, .every6Hours, .every8Hours, .every12Hours],
        [.asNeeded]
    ]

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
    static let toolbarIconSize: CGFloat = 24
    static let wheelWidth: CGFloat = 260}

// MARK: - Components

/// Grey rounded card that groups related rows.
private struct Card<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .padding(.horizontal, Layout.cardPadding)
        .background(Color(.surface), in: .rect(cornerRadius: Layout.cornerRadius))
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
    @ViewBuilder let content: MenuContent

    var body: some View {
        Menu {
            content
        } label: {
            RowLabel(systemImage: systemImage, title: title, value: value)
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
    @ViewBuilder let content: WheelContent

    var body: some View {
        WheelButton {
            RowLabel(systemImage: systemImage, title: title, value: value)
        } content: {
            content
        }
        // Full-width list rows stay plain; glass is for standalone controls.
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(value)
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

    var body: some View {
        HStack(spacing: Layout.rowSpacing) {
            RowIcon(systemImage: systemImage)
            // Concrete colors: hierarchical styles would resolve against a menu's tint.
            title
                .foregroundStyle(Color.primary)
            Spacer(minLength: Layout.rowSpacing)
            ValueLabel(value: value)
        }
        .frame(minHeight: Layout.rowHeight)
        .contentShape(.rect)
    }
}

/// Trailing grey value with ⌃⌄, e.g. "After meal ⌃⌄".
private struct ValueLabel: View {
    let value: Text

    var body: some View {
        HStack(spacing: 4) {
            value
                .monospacedDigit()
            Image(systemName: "chevron.up.chevron.down")
                .imageScale(.small)
        }
        .foregroundStyle(Color.secondary)
    }
}

#Preview("English") {
    MedicineFormView()
        .modelContainer(for: Medication.self, inMemory: true)
}

#Preview("Arabic (RTL)") {
    MedicineFormView()
        .modelContainer(for: Medication.self, inMemory: true)
        .environment(\.locale, Locale(identifier: "ar"))
        .environment(\.layoutDirection, .rightToLeft)
}
