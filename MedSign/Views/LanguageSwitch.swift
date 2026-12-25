//
//  LanguageSwitch.swift
//  MedSign
//
//  View: "EN | ع" glass button on Home; tapping it switches the app between English and Arabic.
//

import SwiftUI

struct LanguageSwitch: View {
    @AppStorage(AppLanguage.storageKey) private var language = AppLanguage.system

    private let height: CGFloat = 32

    var body: some View {
        Button {
            language = language.toggled
        } label: {
            HStack(spacing: 6) {
                option(.english)
                Text(verbatim: "|")
                    .foregroundStyle(.tertiary)
                option(.arabic)
            }
            .font(.subheadline)
            .frame(minHeight: height)
            // Always "EN | ع", also in Arabic.
            .environment(\.layoutDirection, .leftToRight)
        }
        .buttonStyle(.glass)
        .accessibilityLabel(Text("Language", comment: "Accessibility label for the EN | ع language switch"))
        .accessibilityValue(Text(verbatim: language == .arabic ? "العربية" : "English"))
        .accessibilityHint(Text("Switches between English and Arabic", comment: "Accessibility hint for the language switch"))
        .sensoryFeedback(.selection, trigger: language)
    }

    /// The current language is bold and in the brand color.
    private func option(_ option: AppLanguage) -> some View {
        Text(verbatim: option.label)
            .fontWeight(option == language ? .bold : .regular)
            .foregroundStyle(option == language ? Color(.brandPrimary) : Color.secondary)
    }
}

#Preview {
    LanguageSwitch()
}
