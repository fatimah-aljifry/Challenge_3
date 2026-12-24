//
//  PrescriptionImportView.swift
//  MedSign
//
//  View: Prescription upload, review, and box photo scan.
//

import SwiftUI
import UIKit

// "My medicines" page (empty state) + "Add – Choose v3" sheet
// Sizes are in points, measured from a 393 x 852 pt artboard. Minimum iOS 16.

// MARK: - Design tokens (edit colors and sizes here)

private enum Theme {
    // Sheet
    static let sheet = Color(hex: 0xFFFFFF)
    static let grabber = Color(hex: 0xD6DAE2)
    static let text = Color(hex: 0x1A1C21)
    static let chevron = Color(hex: 0x9CA3B1)

    // Pharmacist card
    static let blueCard = Color(hex: 0xF2F5FC)

    // "+" capsule button
    static let addButton = Color(hex: 0x2F5FCC)

    // Prescription card
    static let yellowCard = Color(hex: 0xFCF3DD)

    // Estimates: the design only shows these underneath the dim layer
    static let background = Color(hex: 0xFFFFFF)
    static let titleText = Color(hex: 0x03030D)
    static let dateText = Color(hex: 0x5B667A)
    static let dim = Color(hex: 0x292F3D).opacity(0.5)
}

private enum Metrics {
    static let screenPadding: CGFloat = 20
    static let sheetRadius: CGFloat = 32
    static let cardRadius: CGFloat = 20
    static let cardHeight: CGFloat = 126
    static let cardSpacing: CGFloat = 18
    static let cardsTop: CGFloat = 56
    static let cardsBottom: CGFloat = 12 // plus the home indicator area
    static let iconCircle: CGFloat = 72
    static let avatar: CGFloat = 48

    // Empty state
    static let illustrationWidth: CGFloat = 300
    static let addButtonWidth: CGFloat = 353
    static let addButtonHeight: CGFloat = 58
    static let addButtonBottom: CGFloat = 16
}

// MARK: - Screen

struct MyMedicinesScreen: View {
    @Binding var isAddPresented: Bool
    var date: Date = .now
    var onSignLanguage: () -> Void = {}
    var onPharmacist: () -> Void = {}
    var onPrescription: () -> Void = {}

    var body: some View {
        ZStack(alignment: .top) {
            Theme.background.ignoresSafeArea()

            Button { isAddPresented = true } label: {
                MedicineJarIllustration()
                    .frame(width: Metrics.illustrationWidth)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableCardStyle())
            .accessibilityHidden(true) // same action as the + button
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            header
        }
        .overlay(alignment: .bottom) { addButton }
        .accessibilityHidden(isAddPresented)
        .overlay {
            AddMedicineSheet(
                isPresented: $isAddPresented,
                onPharmacist: onPharmacist,
                onPrescription: onPrescription
            )
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                Text(Self.dateFormatter.string(from: date))
                    .font(.system(size: 14))
                    .foregroundColor(Theme.dateText)
                Text("My Medicines")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundColor(Theme.titleText)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer()
            Button(action: onSignLanguage) {
                SignLanguageIcon()
                    .frame(width: Metrics.avatar, height: Metrics.avatar)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Sign language")
        }
        .padding(.horizontal, Metrics.screenPadding)
        .padding(.top, 38)
    }

    private var addButton: some View {
        Button { isAddPresented = true } label: {
            Image(systemName: "plus")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: Metrics.addButtonWidth, height: Metrics.addButtonHeight)
                // Solid fill keeps the exact button color (system glass tints shift it)…
                .background(Theme.addButton, in: Capsule())
                // …while Liquid Glass adds Apple's edge highlight and press response.
                .glassEffect(.clear.interactive(), in: Capsule())
        }
        .buttonStyle(.plain)
        .padding(.bottom, Metrics.addButtonBottom)
        .accessibilityLabel("Add medicine")
    }

    // Always Gregorian, as in the design, even if the phone uses the Hijri calendar.
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "EEEE, d MMM"
        return formatter
    }()
}

// MARK: - Bottom sheet

struct AddMedicineSheet: View {
    @Binding var isPresented: Bool
    var onPharmacist: () -> Void
    var onPrescription: () -> Void

    @State private var dragOffset: CGFloat = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            if isPresented {
                Theme.dim
                    .ignoresSafeArea()
                    .onTapGesture { dismiss() }
                    .accessibilityHidden(true)
                    .transition(.opacity)

                sheet
                    .offset(y: dragOffset)
                    .gesture(dragToDismiss)
                    .transition(.move(edge: .bottom))
                    .onAppear { dragOffset = 0 }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .animation(.spring(response: 0.35, dampingFraction: 0.9), value: isPresented)
    }

    private var sheet: some View {
        VStack(spacing: Metrics.cardSpacing) {
            ChoiceCard(title: "Pharmacist", background: Theme.blueCard) {
                PharmacistIcon()
            } action: {
                choose(onPharmacist)
            }

            ChoiceCard(title: "Prescription", background: Theme.yellowCard) {
                PrescriptionIcon()
            } action: {
                choose(onPrescription)
            }
        }
        .padding(.top, Metrics.cardsTop)
        .padding(.bottom, Metrics.cardsBottom)
        .padding(.horizontal, Metrics.screenPadding)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) {
            Capsule()
                .fill(Theme.grabber)
                .frame(width: 37, height: 5)
                .padding(.top, 12)
                .accessibilityHidden(true)
        }
        .background {
            // Extends below the screen so the bottom corners stay square.
            RoundedRectangle(cornerRadius: Metrics.sheetRadius, style: .continuous)
                .fill(Theme.sheet)
                .padding(.bottom, -100)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { dismiss() }
    }

    private var dragToDismiss: some Gesture {
        DragGesture()
            .onChanged { dragOffset = max(0, $0.translation.height) }
            .onEnded { value in
                if value.translation.height > 100 || value.predictedEndTranslation.height > 200 {
                    dismiss()
                } else {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        dragOffset = 0
                    }
                }
            }
    }

    private func dismiss() {
        isPresented = false
    }

    private func choose(_ action: () -> Void) {
        dismiss()
        action()
    }
}

// MARK: - Card

private struct ChoiceCard<Icon: View>: View {
    let title: LocalizedStringKey
    let background: Color
    @ViewBuilder let icon: Icon
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                icon
                    .frame(width: Metrics.iconCircle, height: Metrics.iconCircle)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Theme.text)
            }
            .frame(maxWidth: .infinity)
            .frame(height: Metrics.cardHeight)
            .overlay(alignment: .trailing) {
                Image(systemName: "chevron.forward") // flips in Arabic
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Theme.chevron)
                    .padding(.trailing, 17)
                    .accessibilityHidden(true)
            }
            .background(
                background,
                in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
            )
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

// MARK: - Icons (images from Assets.xcassets)

private struct PharmacistIcon: View {
    var body: some View {
        Image("pharm")
            .resizable()
            .scaledToFit()
    }
}

private struct PrescriptionIcon: View {
    var body: some View {
        Image("scan")
            .resizable()
            .scaledToFit()
    }
}

/// The "signhands" picture from Assets.xcassets (yellow circle with two hands).
private struct SignLanguageIcon: View {
    var body: some View {
        Image("signhands")
            .resizable()
            .scaledToFit()
    }
}

// MARK: - Medicine jar illustration

/// The "medimage" picture from Assets.xcassets (transparent background).
struct MedicineJarIllustration: View {
    var body: some View {
        Image("medimage")
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
    }
}

// MARK: - Helpers

private extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

// MARK: - Preview

private struct PreviewHost: View {
    @State private var isAddPresented = false

    var body: some View {
        MyMedicinesScreen(isAddPresented: $isAddPresented)
    }
}

struct MyMedicinesScreen_Previews: PreviewProvider {
    static var previews: some View {
        PreviewHost()
    }
}
