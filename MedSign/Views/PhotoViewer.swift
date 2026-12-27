//
//  PhotoViewer.swift
//  MedSign
//
//  View: the medicine box photo full screen. Pinch or double-tap to zoom, drag to move,
//  swipe down or ✕ to close.
//

import SwiftUI

struct PhotoViewer: View {
    let photoData: Data
    let name: String

    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    private let maxScale: CGFloat = 5
    private let doubleTapScale: CGFloat = 2.5

    var body: some View {
        NavigationStack {
            Group {
                if let image = UIImage(data: photoData) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(scale)
                        .offset(offset)
                        .gesture(magnify.simultaneously(with: pan))
                        .onTapGesture(count: 2, perform: toggleZoom)
                        .accessibilityLabel(Text(verbatim: name))
                        .accessibilityAddTraits(.isImage)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.black)
            .navigationTitle(Text(verbatim: name))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) {
                        dismiss()
                    }
                }
            }
        }
    }

    // MARK: Gestures

    private var magnify: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                scale = min(max(lastScale * value.magnification, 1), maxScale)
            }
            .onEnded { _ in
                lastScale = scale
                if scale == 1 { resetPosition() }
            }
    }

    /// Moving the photo only makes sense while zoomed in.
    private var pan: some Gesture {
        DragGesture()
            .onChanged { value in
                guard scale > 1 else { return }
                offset = CGSize(width: lastOffset.width + value.translation.width,
                                height: lastOffset.height + value.translation.height)
            }
            .onEnded { _ in
                lastOffset = offset
            }
    }

    private func toggleZoom() {
        withAnimation(.snappy) {
            if scale > 1 {
                scale = 1
                lastScale = 1
                resetPosition()
            } else {
                scale = doubleTapScale
                lastScale = doubleTapScale
            }
        }
    }

    private func resetPosition() {
        offset = .zero
        lastOffset = .zero
    }
}

#Preview {
    let photo = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 400)).jpegData(withCompressionQuality: 0.8) {
        UIColor.systemTeal.setFill()
        $0.fill(CGRect(x: 0, y: 0, width: 300, height: 400))
    }
    PhotoViewer(photoData: photo, name: "Glucare XR")
}
