//
//  IntroVideoView.swift
//  MedSign
//
//  View: the intro video that shows how MedSign works. It plays by itself, full screen,
//  the first time the app opens, and again from the ▶ button on Home.
//  "Skip" leaves early; once the video ends the button becomes "Start".
//

import AVKit
import SwiftUI

struct IntroVideoView: View {
    /// Called by Skip / Start.
    let onFinish: () -> Void

    @State private var player: AVPlayer?
    @State private var isReady = false
    @State private var hasEnded = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            PlayerLayerView(player: player) { isReady = true }
                .aspectRatio(Self.videoAspectRatio, contentMode: .fit)
                .opacity(isReady ? 1 : 0)
                .animation(.easeIn(duration: 0.3), value: isReady)
                .accessibilityLabel(Text("How Ara Dawai works", comment: "Intro video: title / accessibility label of the video"))
        }
        .overlay(alignment: .bottom) {
            Button(action: onFinish) {
                Group {
                    if hasEnded {
                        Text("Start", comment: "Intro video: button shown when the video has ended; goes to the app")
                    } else {
                        Text("Skip", comment: "Intro video: button that leaves the video before it ends")
                    }
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
                .frame(minHeight: Layout.buttonHeight)
            }
            // Blue once the video has ended, so "Start" stands out; quieter while it plays.
            .buttonStyle(.glassProminent)
            .tint(hasEnded ? Color(.brandPrimary) : Color.white.opacity(0.2))
            .padding(.horizontal, Layout.padding)
            .padding(.bottom, Layout.padding)
            .animation(.smooth, value: hasEnded)
        }
        .task {
            guard let url = SignVideo.intro.url else {
                onFinish() // Nothing to show.
                return
            }
            let player = AVPlayer(url: url)
            self.player = player
            player.play()
            // Plays once; when it ends the button turns into "Start".
            for await _ in NotificationCenter.default.notifications(named: AVPlayerItem.didPlayToEndTimeNotification,
                                                                     object: player.currentItem) {
                hasEnded = true
            }
        }
        .onDisappear { player?.pause() }
        .sensoryFeedback(.success, trigger: hasEnded) { _, ended in ended }
    }

    /// The intro video is 16:9 (1024 × 576).
    private static let videoAspectRatio: CGFloat = 16 / 9

    private enum Layout {
        static let padding: CGFloat = 20
        static let buttonHeight: CGFloat = 44
    }
}

#Preview {
    IntroVideoView {}
}
