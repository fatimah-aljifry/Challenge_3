//
//  SignVideoButton.swift
//  MedSign
//
//  View: yellow glass button that plays the sign language explanation of a screen.
//

import SwiftUI

struct SignVideoButton: View {
    /// Plays the screen's sign language clip — connected when the clips are recorded.
    var action: () -> Void = {}

    private let iconSize: CGFloat = 24

    var body: some View {
        Button {
            action()
        } label: {
            Label {
                Text("Sign language video", comment: "Button that plays a sign language explanation")
            } icon: {
                // Template vector asset, so it follows the button's foreground color.
                Image(.signLanguage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: iconSize, height: iconSize)
            }
            .labelStyle(.iconOnly)
            // Black on yellow everywhere (prominent glass would default to white).
            .foregroundStyle(.black)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.circle)
        .tint(Color(.signAccent))
    }
}

#Preview {
    SignVideoButton()
}
