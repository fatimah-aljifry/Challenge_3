//
//  PrescriptionImportView.swift
//  MedSign
//
//  View: "My medicines" empty state + "Add – Choose" sheet (Pharmacist / Prescription).
//  Uses the same colors, fonts, buttons and spacing as HomeView and MedicineFormView.
//

import SwiftUI

// MARK: - Layout

/// Spacing and sizes for this screen (4-point grid, same values as Home).
private enum Layout {
    static let screenPadding: CGFloat = 20
    static let sectionSpacing: CGFloat = 24
    static let headerSpacing: CGFloat = 4
    static let bottomPadding: CGFloat = 8
    static let rowSpacing: CGFloat = 12
    static let minimumTapSize: CGFloat = 44

    // Empty state
    static let illustrationWidth: CGFloat = 300

    // Sheet
    static let sheetTopPadding: CGFloat = 32
    static let cardSpacing: CGFloat = 16
    static let cardCornerRadius: CGFloat = 20
    static let cardHeight: CGFloat = 128
    static let cardContentSpacing: CGFloat = 8
    static let cardIconSize: CGFloat = 72
    static let chevronPadding: CGFloat = 16
}

// MARK: - Screen

struct MyMedicinesScreen: View {
    @Binding var isAddPresented: Bool
    var date: Date = .now
    var onSignLanguage: () -> Void = {}
    var onPharmacist: () -> Void = {}
    var onPrescription: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
            header
            illustration
        }
        .padding(.horizontal, Layout.screenPadding)
        .padding(.top, Layout.sectionSpacing)
        .safeAreaInset(edge: .bottom) { addButton }
        .sheet(isPresented: $isAddPresented) {
            AddMedicineSheet(
                isPresented: $isAddPresented,
                onPharmacist: onPharmacist,
                onPrescription: onPrescription
            )
        }
    }

    /// Same header as Home: date, title and the sign language button.
    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: Layout.headerSpacing) {
                Text(date, format: .dateTime.weekday(.wide).day().month(.abbreviated))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("My medicines", comment: "Home screen title")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: Layout.rowSpacing)
            SignVideoButton { onSignLanguage() }
        }
    }

    private var illustration: some View {
        Button {
            isAddPresented = true
        } label: {
            MedicineJarIllustration()
                .frame(width: Layout.illustrationWidth)
                .contentShape(.rect)
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityHidden(true) // Same action as the + button.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Same add button as Home.
    private var addButton: some View {
        Button {
            isAddPresented = true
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
}

// MARK: - Bottom sheet

/// Content of the native "Add medicine" sheet; sized to fit its two cards.
struct AddMedicineSheet: View {
    @Binding var isPresented: Bool
    var onPharmacist: () -> Void
    var onPrescription: () -> Void

    @State private var contentHeight: CGFloat = 0

    var body: some View {
        VStack(spacing: Layout.cardSpacing) {
            ChoiceCard(background: Color(.surface)) {
                Text("Pharmacist", comment: "Add medicine option: a pharmacist fills in the medicine")
            } icon: {
                Image(.pharm).resizable().scaledToFit()
            } action: {
                choose(onPharmacist)
            }

            ChoiceCard(background: Color(.bannerBackground)) {
                Text("Prescription", comment: "Add medicine option: scan a prescription")
            } icon: {
                Image(.scan).resizable().scaledToFit()
            } action: {
                choose(onPrescription)
            }
        }
        .padding(.top, Layout.sheetTopPadding)
        .padding(.horizontal, Layout.screenPadding)
        .padding(.bottom, Layout.bottomPadding)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        .presentationDetents(contentHeight > 0 ? [.height(contentHeight)] : [.medium])
        .presentationDragIndicator(.visible)
    }

    private func choose(_ action: () -> Void) {
        isPresented = false
        action()
    }
}

// MARK: - Card

private struct ChoiceCard<Title: View, Icon: View>: View {
    let background: Color
    @ViewBuilder let title: Title
    @ViewBuilder let icon: Icon
    let action: () -> Void

    var body: some View {
        Button {
            action()
        } label: {
            VStack(spacing: Layout.cardContentSpacing) {
                icon
                    .frame(width: Layout.cardIconSize, height: Layout.cardIconSize)
                    .accessibilityHidden(true)
                title
                    .font(.headline)
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: Layout.cardHeight)
            .overlay(alignment: .trailing) {
                Image(systemName: "chevron.forward") // Flips in Arabic.
                    .font(.headline)
                    .foregroundStyle(.tertiary)
                    .padding(.trailing, Layout.chevronPadding)
                    .accessibilityHidden(true)
            }
            .background(background, in: .rect(cornerRadius: Layout.cardCornerRadius))
        }
        .buttonStyle(PressableCardStyle())
    }
}

private struct PressableCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

// MARK: - Medicine jar illustration

/// The "medimage" picture from Assets.xcassets (transparent background).
struct MedicineJarIllustration: View {
    var body: some View {
        Image(.medimage)
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
    }
}

// MARK: - Previews

#Preview("Empty") {
    @Previewable @State var isAddPresented = false
    MyMedicinesScreen(isAddPresented: $isAddPresented)
}

#Preview("Add sheet") {
    @Previewable @State var isAddPresented = true
    MyMedicinesScreen(isAddPresented: $isAddPresented)
}

#Preview("Arabic (RTL)") {
    @Previewable @State var isAddPresented = true
    MyMedicinesScreen(isAddPresented: $isAddPresented)
        .environment(\.locale, Locale(identifier: "ar"))
        .environment(\.layoutDirection, .rightToLeft)
}
