//
//  AlarmHaptics.swift
//  MedSign
//
//  Service: the "3 taps" vibration that signals it's time to take a medicine.
//  Apps can only play custom vibrations while they're open; when MedSign is closed,
//  the system alarm uses the iPhone's standard (continuous) alarm vibration.
//

import CoreHaptics

final class AlarmHaptics {
    /// Pause between each group of 3 taps while the alarm rings.
    static let repeatInterval: Duration = .seconds(2)
    private static let tapCount = 3
    private static let tapSpacing: TimeInterval = 0.3

    private var engine: CHHapticEngine?

    /// Three strong, separate taps: tap · tap · tap.
    func playThreeTaps() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            let engine = try engine ?? CHHapticEngine()
            self.engine = engine
            try engine.start()
            let events = (0..<Self.tapCount).map { index in
                CHHapticEvent(
                    eventType: .hapticTransient,
                    parameters: [
                        CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                        CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.7)
                    ],
                    relativeTime: Double(index) * Self.tapSpacing
                )
            }
            let player = try engine.makePlayer(with: CHHapticPattern(events: events, parameters: []))
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            // Haptics are an extra signal; the alarm itself still shows and vibrates.
        }
    }
}
