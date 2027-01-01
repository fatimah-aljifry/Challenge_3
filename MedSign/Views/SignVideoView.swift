//
//  SignVideoView.swift
//  MedSign
//
//  View: plays a sign-language video explaining an instruction (opened from the ▶ buttons
//  on the medicine profile). Shows "coming soon" until the video file is in the app.
//

import AVKit
import SwiftUI

struct SignVideoView: View {
    let video: SignVideo
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVQueuePlayer?
    /// Plays the video again and again, so the sign can be watched as many times as needed.
    @State private var looper: AVPlayerLooper?
    /// Width ÷ height of the video, so the player fits it with no black bars.
    @State private var videoAspectRatio: CGFloat?
    /// `false` until the first frame can be drawn: the video fades in then, with no black flash.
    @State private var isReady = false

    var body: some View {
        NavigationStack {
            Group {
                // Checks the file, not the player, so "coming soon" never flashes while the video loads.
                if video.url != nil {
                    PlayerLayerView(player: player) { isReady = true }
                        .aspectRatio(videoAspectRatio ?? Layout.defaultAspectRatio, contentMode: .fit)
                        .clipShape(.rect(cornerRadius: Layout.cornerRadius))
                        .opacity(isReady ? 1 : 0)
                        .animation(.easeIn(duration: 0.2), value: isReady)
                        .padding(Layout.padding)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        // Tap to pause or play.
                        .contentShape(.rect)
                        .onTapGesture {
                            guard let player else { return }
                            if player.timeControlStatus == .paused { player.play() } else { player.pause() }
                        }
                        .accessibilityElement()
                        .accessibilityLabel(Text(video.title))
                        .accessibilityAddTraits(.startsMediaSession)
                } else {
                    ContentUnavailableView {
                        Label {
                            Text("Video coming soon", comment: "Sign-language video screen: the video isn't in the app yet")
                        } icon: {
                            Image(systemName: "hand.raised.fill")
                        }
                    } description: {
                        Text("The sign-language video for this step will be here.",
                             comment: "Sign-language video screen: explains that the video will be added")
                    }
                }
            }
            // Grey page, so the white video stands out as a card.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGroupedBackground))
            .navigationTitle(Text(video.title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) {
                        dismiss()
                    }
                }
            }
        }
        // Half-height sheet: just the title and the video, with the profile still showing behind.
        .presentationDetents([.medium])
        .task {
            // Starts playing as soon as the screen opens.
            guard let url = video.url else { return }
            // The shape as shown (a phone video can be stored sideways and turned when played).
            if let track = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first,
               let (size, transform) = try? await track.load(.naturalSize, .preferredTransform) {
                let shown = size.applying(transform)
                if shown.height != 0 { videoAspectRatio = abs(shown.width / shown.height) }
            }
            let player = AVQueuePlayer()
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
            self.player = player
            player.play()
        }
        .onDisappear { player?.pause() }
    }

    private enum Layout {
        static let cornerRadius: CGFloat = 24
        static let padding: CGFloat = 20
        /// Used for the moment before the video's own shape is known.
        static let defaultAspectRatio: CGFloat = 16 / 9
    }
}

/// The video on its own, with no playback controls over it.
/// Tells the view once the first frame is ready, so nothing black shows before it.
/// Also used by the intro video.
struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer?
    let onReady: () -> Void

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.playerLayer.videoGravity = .resizeAspect
        view.onReady = onReady
        return view
    }

    func updateUIView(_ view: PlayerUIView, context: Context) {
        if view.playerLayer.player !== player {
            view.playerLayer.player = player
        }
    }

    final class PlayerUIView: UIView {
        var onReady: (() -> Void)?
        private var observation: NSKeyValueObservation?

        override static var layerClass: AnyClass { AVPlayerLayer.self }

        var playerLayer: AVPlayerLayer {
            // `layerClass` makes the view's layer an AVPlayerLayer.
            layer as! AVPlayerLayer
        }

        override init(frame: CGRect) {
            super.init(frame: frame)
            observation = playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
                guard layer.isReadyForDisplay, let self else { return }
                Task { @MainActor in self.onReady?() }
            }
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) is not used")
        }
    }
}

/// The round blue ▶ in the corner of a card: opens the sign-language video for it.
struct SignVideoButton: View {
    let video: SignVideo
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "play")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(Color(.brandPrimary), in: .circle)
                .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Watch in sign language: \(Text(video.title))",
                                 comment: "Medicine profile: button that plays the sign-language video, e.g. Watch in sign language: After meal"))
    }
}

#Preview("As a sheet") {
    Color(.systemBackground)
        .sheet(isPresented: .constant(true)) {
            SignVideoView(video: .afterMeal)
        }
}

#Preview("Before meal") {
    SignVideoView(video: .beforeMeal)
}

#Preview("After meal") {
    SignVideoView(video: .afterMeal)
}

#Preview("Empty stomach") {
    SignVideoView(video: .emptyStomach)
}

#Preview("Before sleep") {
    SignVideoView(video: .beforeSleep)
}

#Preview("How long") {
    SignVideoView(video: .courseLength)
}
