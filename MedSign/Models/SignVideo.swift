//
//  SignVideo.swift
//  MedSign
//
//  Model: the sign-language videos that explain a medicine's instructions
//  (when to take it, and for how long). Each one is a video file in the app bundle.
//

import Foundation

nonisolated enum SignVideo: String, CaseIterable, Identifiable, Sendable {
    case beforeMeal
    case afterMeal
    case emptyStomach
    case beforeSleep
    /// For how long to take the medicine (the course).
    case courseLength
    /// How MedSign works: plays the first time the app opens, and from the ▶ on Home.
    case intro

    var id: Self { self }

    /// The video explaining the medicine's "When" option.
    init(timing: MealTiming) {
        switch timing {
        case .beforeMeal: self = .beforeMeal
        case .afterMeal: self = .afterMeal
        case .emptyStomach: self = .emptyStomach
        case .beforeSleep: self = .beforeSleep
        }
    }

    /// File name of the video in the app bundle (an .mp4 or .mov with this name, e.g. "SignBeforeMeal.mp4").
    var resourceName: String {
        switch self {
        case .beforeMeal: "SignBeforeMeal"
        case .afterMeal: "SignAfterMeal"
        case .emptyStomach: "SignEmptyStomach"
        case .beforeSleep: "SignBeforeSleep"
        case .courseLength: "SignCourseLength"
        case .intro: "IntroVideo"
        }
    }

    /// The video file, once it has been added to the app (`nil` until then).
    var url: URL? {
        Bundle.main.url(forResource: resourceName, withExtension: "mp4")
            ?? Bundle.main.url(forResource: resourceName, withExtension: "mov")
    }

    var title: LocalizedStringResource {
        switch self {
        case .beforeMeal: MealTiming.beforeMeal.title
        case .afterMeal: MealTiming.afterMeal.title
        case .emptyStomach: MealTiming.emptyStomach.title
        case .beforeSleep: MealTiming.beforeSleep.title
        case .courseLength:
            LocalizedStringResource("How long to take it", comment: "Sign-language video title: how many days to take the medicine")
        case .intro:
            LocalizedStringResource("How Ara Dawai works", comment: "Intro video: title / accessibility label of the video")
        }
    }
}
