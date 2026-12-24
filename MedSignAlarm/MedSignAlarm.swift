//
//  MedSignAlarm.swift
//  MedSignAlarm
//
//  View: Lock Screen and Dynamic Island for a medicine alarm (AlarmKit Live Activity).
//  Shows the medicine box photo and, after "Remind me later", the countdown to the next ring.
//  No text needed to understand it: photo + bell + timer.
//

import AlarmKit
import SwiftUI
import UIKit
import WidgetKit

struct MedSignAlarm: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<DoseAlarmMetadata>.self) { context in
            LockScreenView(attributes: context.attributes, state: context.state)
                .padding(Layout.padding)
                .activityBackgroundTint(.white)
                .activitySystemActionForegroundColor(.medSignBrand)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    MedicinePhoto(data: context.attributes.metadata?.photo, size: Layout.expandedPhotoSize)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    StatusView(state: context.state)
                        .font(.title2.weight(.semibold))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.attributes.presentation.alert.title)
                        .font(.headline)
                }
            } compactLeading: {
                MedicinePhoto(data: context.attributes.metadata?.photo, size: Layout.compactPhotoSize)
            } compactTrailing: {
                StatusView(state: context.state)
                    .frame(maxWidth: Layout.compactTimerWidth)
            } minimal: {
                Image(systemName: "pills.fill")
                    .foregroundStyle(Color.medSignBrand)
            }
            .keylineTint(.medSignBrand)
        }
    }
}

// MARK: - Layout

private enum Layout {
    static let padding: CGFloat = 16
    static let spacing: CGFloat = 12
    static let photoSize: CGFloat = 56
    static let expandedPhotoSize: CGFloat = 44
    static let compactPhotoSize: CGFloat = 24
    static let compactTimerWidth: CGFloat = 52
    static let photoCornerRadius: CGFloat = 12
}

// MARK: - Lock Screen

private struct LockScreenView: View {
    let attributes: AlarmAttributes<DoseAlarmMetadata>
    let state: AlarmPresentationState

    var body: some View {
        HStack(spacing: Layout.spacing) {
            MedicinePhoto(data: attributes.metadata?.photo, size: Layout.photoSize)
            Text(attributes.presentation.alert.title)
                .font(.headline)
                .foregroundStyle(.black)
            Spacer(minLength: 0)
            StatusView(state: state)
                .font(.title2.weight(.semibold))
                .foregroundStyle(Color.medSignBrand)
        }
    }
}

/// Countdown to the next ring after "Remind me later"; a bell while it rings.
private struct StatusView: View {
    let state: AlarmPresentationState

    var body: some View {
        switch state.mode {
        case .countdown(let countdown):
            Text(timerInterval: Date.now...countdown.fireDate, countsDown: true)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        default:
            Image(systemName: "bell.and.waves.left.and.right.fill")
                .symbolEffect(.wiggle, options: .repeating)
        }
    }
}

/// The medicine box photo (or a pills icon when the medicine has none).
private struct MedicinePhoto: View {
    let data: Data?
    let size: CGFloat

    var body: some View {
        Group {
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "pills.fill")
                    .resizable()
                    .scaledToFit()
                    .padding(size / 5)
                    .foregroundStyle(Color.medSignBrand)
            }
        }
        .frame(width: size, height: size)
        .background(Color.medSignBrand.opacity(0.1))
        .clipShape(.rect(cornerRadius: Layout.photoCornerRadius * size / Layout.photoSize))
        .accessibilityHidden(true)
    }
}
