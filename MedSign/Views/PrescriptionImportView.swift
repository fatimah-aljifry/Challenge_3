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
    static let blueCircle = Color(hex: 0xDEE6F8)
    static let blue = Color(hex: 0x3B5EC5)
    static let crescent = Color(hex: 0xD45453)

    // "+" capsule button
    static let addButton = Color(hex: 0x2F5FCC)

    // Prescription card
    static let yellowCard = Color(hex: 0xFCF3DD)
    static let yellow = Color(hex: 0xEEC361)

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
        .padding(.top, 3)
    }

    private var addButton: some View {
        Button { isAddPresented = true } label: {
            Image(systemName: "plus")
                .font(.system(size: 26, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
        }
       
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
        .tint(Theme.addButton)
        .frame(width: Metrics.addButtonWidth)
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

// MARK: - Icons (drawn in a 72 x 72 pt space)

private struct PharmacistIcon: View {
    var body: some View {
        ZStack {
            Circle().fill(Theme.blueCircle)

            // Head
            Circle()
                .stroke(Theme.blue, lineWidth: 2.6)
                .frame(width: 12.8, height: 12.8)
                .position(x: 32.3, y: 26.1)

            // Shoulders
            Path { path in
                path.addArc(
                    center: CGPoint(x: 32.3, y: 51.4),
                    radius: 13.6,
                    startAngle: .degrees(180),
                    endAngle: .degrees(300),
                    clockwise: false
                )
            }
            .stroke(Theme.blue, style: StrokeStyle(lineWidth: 2.6, lineCap: .round))

            // Red crescent badge
            ZStack {
                Circle().fill(Color.white)
                Circle()
                    .fill(Theme.crescent)
                    .frame(width: 11.3, height: 11.3)
                Circle()
                    .fill(Color.white)
                    .frame(width: 10.6, height: 10.6)
                    .offset(x: 2.6)
                Circle().strokeBorder(Theme.blue, lineWidth: 2)
            }
            .frame(width: 20, height: 20)
            .position(x: 46, y: 45.3)
        }
        .frame(width: 72, height: 72)
        .environment(\.layoutDirection, .leftToRight)
    }
}

private struct PrescriptionIcon: View {
    var body: some View {
        ZStack {
            Circle().fill(Theme.yellow)

            ScanCorners(arm: 9, radius: 3)
                .stroke(
                    Theme.text,
                    style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
                )
                .frame(width: 34, height: 34)

            RoundedRectangle(cornerRadius: 3)
                .fill(Color.white)
                .overlay {
                    RoundedRectangle(cornerRadius: 3)
                        .strokeBorder(Theme.text, lineWidth: 2)
                }
                .overlay {
                    VStack(alignment: .leading, spacing: 3) {
                        Capsule().frame(width: 12, height: 2)
                        Capsule().frame(width: 12, height: 2)
                        Capsule().frame(width: 8, height: 2)
                    }
                    .foregroundColor(Theme.text)
                }
                .frame(width: 20, height: 24)
        }
        .frame(width: 72, height: 72)
    }
}

private struct ScanCorners: Shape {
    let arm: CGFloat
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()

        func corner(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat, _ dy: CGFloat) {
            path.move(to: CGPoint(x: x, y: y + dy * arm))
            path.addLine(to: CGPoint(x: x, y: y + dy * radius))
            path.addQuadCurve(
                to: CGPoint(x: x + dx * radius, y: y),
                control: CGPoint(x: x, y: y)
            )
            path.addLine(to: CGPoint(x: x + dx * arm, y: y))
        }

        corner(rect.minX, rect.minY, 1, 1)
        corner(rect.maxX, rect.minY, -1, 1)
        corner(rect.minX, rect.maxY, 1, -1)
        corner(rect.maxX, rect.maxY, -1, -1)
        return path
    }
}

/// Yellow circle with two signing hands drawn as outlines.
/// The back hand is drawn first; the front hand is filled yellow so it hides the overlap.
private struct SignLanguageIcon: View {
    var body: some View {
        GeometryReader { proxy in
            let line = StrokeStyle(
                lineWidth: proxy.size.width * 0.038,
                lineCap: .round,
                lineJoin: .round
            )
            ZStack {
                Circle().fill(Theme.yellow)
                SignHandShape(part: .backHand).stroke(Theme.text, style: line)
                SignHandShape(part: .frontHand).fill(Theme.yellow)
                SignHandShape(part: .frontHand).stroke(Theme.text, style: line)
                SignHandShape(part: .fingerLines).stroke(Theme.text, style: line)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// Points are traced from a 554 x 554 reference drawing of the icon.
private struct SignHandShape: Shape {
    enum Part { case backHand, frontHand, fingerLines }
    let part: Part

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 554
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + (x - 39) * scale, y: rect.minY + (y - 168) * scale)
        }

        var path = Path()
        switch part {
        case .backHand:
            // Thumb pointing up, fingers pointing up-left
            path.move(to: p(440, 490))
            path.addQuadCurve(to: p(462, 405), control: p(470, 450))
            path.addLine(to: p(410, 290))
            path.addQuadCurve(to: p(380, 300), control: p(390, 260))
            path.addLine(to: p(385, 342))
            // Index finger
            path.addLine(to: p(290, 272))
            path.addQuadCurve(to: p(268, 302), control: p(255, 272))
            // Middle finger
            path.addLine(to: p(250, 292))
            path.addQuadCurve(to: p(235, 330), control: p(212, 300))
            // Ring finger
            path.addLine(to: p(225, 336))
            path.addQuadCurve(to: p(228, 374), control: p(195, 350))
            // Little finger (mostly hidden behind the front hand)
            path.addLine(to: p(238, 392))
            path.addQuadCurve(to: p(245, 430), control: p(210, 415))
            path.addLine(to: p(330, 480))
            path.closeSubpath()

            // Lines between the back hand's fingers
            path.move(to: p(268, 302)); path.addLine(to: p(335, 352))
            path.move(to: p(235, 330)); path.addLine(to: p(318, 385))
            path.move(to: p(228, 374)); path.addLine(to: p(300, 412))

        case .frontHand:
            // Thumb and fingers pointing left
            path.move(to: p(330, 465))
            path.addLine(to: p(195, 465))
            path.addQuadCurve(to: p(192, 500), control: p(170, 482))
            path.addLine(to: p(185, 500))
            path.addQuadCurve(to: p(185, 540), control: p(160, 520))
            path.addLine(to: p(198, 540))
            path.addQuadCurve(to: p(198, 578), control: p(174, 559))
            path.addLine(to: p(242, 578))
            path.addQuadCurve(to: p(242, 615), control: p(218, 596))
            path.addLine(to: p(320, 618))
            path.addQuadCurve(to: p(442, 560), control: p(415, 610))
            path.addLine(to: p(445, 510))
            path.addQuadCurve(to: p(400, 452), control: p(440, 470))
            path.addLine(to: p(300, 405))
            // Thumb
            path.addQuadCurve(to: p(250, 432), control: p(222, 398))
            path.addLine(to: p(330, 465))
            path.closeSubpath()

        case .fingerLines:
            // Lines between the front hand's fingers
            path.move(to: p(192, 500)); path.addLine(to: p(290, 500))
            path.move(to: p(185, 540)); path.addLine(to: p(290, 540))
            path.move(to: p(198, 578)); path.addLine(to: p(290, 578))
        }
        return path
    }
}

// MARK: - Medicine jar illustration

/// Vector drawing with a transparent background, so no image asset is needed.
/// Coordinates are those of the original 1052 x 788 artwork, cropped to `artwork`.
struct MedicineJarIllustration: View {
    private static let artwork = CGRect(x: 128, y: 88, width: 794, height: 622)

    private static let blobPoints: [(CGFloat, CGFloat)] = [
        (908, 420), (918, 462), (918, 505), (908, 546), (889, 584), (864, 618), (830, 644),
        (791, 664), (751, 677), (713, 686), (642, 695), (579, 700), (520, 702), (459, 706),
        (427, 707), (393, 706), (357, 703), (320, 695), (282, 684), (245, 668), (210, 646),
        (177, 618), (152, 584), (136, 545), (130, 503), (136, 460), (155, 420), (182, 385),
        (210, 354), (231, 326), (238, 295), (240, 258), (248, 223), (268, 193), (292, 167),
        (320, 145), (351, 127), (383, 112), (416, 101), (451, 94), (485, 90), (520, 90),
        (554, 94), (588, 101), (620, 111), (651, 126), (679, 144), (704, 166), (725, 193),
        (743, 219), (759, 247), (776, 272), (796, 297), (824, 321), (861, 348), (890, 381)
    ]

    private let strong = Color(hex: 0x6482DF)
    private let medium = Color(hex: 0x869FE8)

    var body: some View {
        Canvas { context, size in
            let scale = size.width / Self.artwork.width
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -Self.artwork.minX, y: -Self.artwork.minY)

            drawBackground(in: context)
            drawJar(in: context)
            drawPill(in: context, center: CGPoint(x: 264, y: 592), length: 162, width: 76,
                     degrees: -28, left: .white, right: strong)
            drawPill(in: context, center: CGPoint(x: 802, y: 613.5), length: 131, width: 64,
                     degrees: 22, left: medium, right: .white)
        }
        .aspectRatio(Self.artwork.width / Self.artwork.height, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func drawBackground(in context: GraphicsContext) {
        context.fill(Self.blob, with: .color(Color(hex: 0xE4EAF9)))
        context.fill(Path(ellipseIn: CGRect(x: 234, y: 334, width: 38, height: 38)), with: .color(.white))
        context.fill(Path(ellipseIn: CGRect(x: 826, y: 426, width: 28, height: 28)), with: .color(.white))

        var sparks = Path()
        sparks.move(to: CGPoint(x: 704, y: 174))
        sparks.addLine(to: CGPoint(x: 731, y: 135.5))
        sparks.move(to: CGPoint(x: 742, y: 157.5))
        sparks.addLine(to: CGPoint(x: 764, y: 116.5))
        sparks.move(to: CGPoint(x: 753, y: 212))
        sparks.addLine(to: CGPoint(x: 794, y: 195.5))
        context.stroke(sparks, with: .color(strong), style: StrokeStyle(lineWidth: 11, lineCap: .round))
    }

    private func drawJar(in context: GraphicsContext) {
        // Cap
        context.fill(rounded(383.5, 190, 260.5, 70, radius: 22), with: .color(strong))
        context.fill(rounded(400, 212, 228, 16, radius: 8), with: .color(medium))

        // Body and label, clipped to the jar outline
        var jar = context
        jar.clip(to: rounded(356, 255, 315.5, 397, radius: 41))
        jar.fill(Path(CGRect(x: 356, y: 255, width: 158, height: 397)), with: .color(Color(hex: 0xADBFF1)))
        jar.fill(Path(CGRect(x: 514, y: 255, width: 158, height: 397)), with: .color(Color(hex: 0x94ACED)))
        jar.fill(Path(CGRect(x: 356, y: 364, width: 158, height: 179)), with: .color(.white))
        jar.fill(Path(CGRect(x: 514, y: 364, width: 158, height: 179)), with: .color(Color(hex: 0xEFF3FC)))

        // Plus
        context.fill(rounded(449, 440, 130, 27, radius: 13.5), with: .color(strong))
        context.fill(rounded(500.5, 388.5, 27, 130, radius: 13.5), with: .color(strong))
    }

    private func drawPill(
        in context: GraphicsContext, center: CGPoint, length: CGFloat, width: CGFloat,
        degrees: Double, left: Color, right: Color
    ) {
        var pill = context
        pill.translateBy(x: center.x, y: center.y)
        pill.rotate(by: .degrees(degrees))
        pill.clip(to: rounded(-length / 2, -width / 2, length, width, radius: width / 2))
        pill.fill(Path(CGRect(x: -length / 2, y: -width / 2, width: length / 2, height: width)), with: .color(left))
        pill.fill(Path(CGRect(x: 0, y: -width / 2, width: length / 2, height: width)), with: .color(right))
    }

    private func rounded(
        _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, radius: CGFloat
    ) -> Path {
        Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: radius)
    }

    /// Smooth closed curve through `blobPoints`.
    private static let blob: Path = {
        let points = blobPoints.map { CGPoint(x: $0.0, y: $0.1) }
        let count = points.count
        var path = Path()
        path.move(to: points[0])
        for index in 0..<count {
            let previous = points[(index + count - 1) % count]
            let start = points[index]
            let end = points[(index + 1) % count]
            let next = points[(index + 2) % count]
            path.addCurve(
                to: end,
                control1: CGPoint(
                    x: start.x + (end.x - previous.x) / 6,
                    y: start.y + (end.y - previous.y) / 6
                ),
                control2: CGPoint(
                    x: end.x - (next.x - start.x) / 6,
                    y: end.y - (next.y - start.y) / 6
                )
            )
        }
        path.closeSubpath()
        return path
    }()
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
