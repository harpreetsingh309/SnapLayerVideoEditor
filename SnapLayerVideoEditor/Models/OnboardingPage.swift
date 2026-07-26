import Foundation
import SwiftUI

struct OnboardingPage: Identifiable, Equatable {
    let id: Int
    let symbol: String
    let title: String
    let message: String
    let accent: Color
}

enum OnboardingContent {
    static let pages: [OnboardingPage] = [
        OnboardingPage(
            id: 0,
            symbol: "lock.shield.fill",
            title: "Private by design",
            message: "Every edit stays on your device. No uploads, no accounts, no tracking.",
            accent: Color(red: 0.18, green: 0.85, blue: 0.92)
        ),
        OnboardingPage(
            id: 1,
            symbol: "text.below.photo.fill",
            title: "Layer text & stickers",
            message: "Drag, pinch, and rotate overlays right on your video canvas.",
            accent: Color(red: 1.0, green: 0.78, blue: 0.22)
        ),
        OnboardingPage(
            id: 2,
            symbol: "camera.filters",
            title: "Instant filters",
            message: "Preview Noir, Chrome, Vintage, Warm, and Vivid in real time before you export.",
            accent: Color(red: 0.45, green: 0.72, blue: 1.0)
        ),
        OnboardingPage(
            id: 3,
            symbol: "bolt.fill",
            title: "Export on-device",
            message: "Burn overlays into an MP4 and save to Photos. You get 3 free exports every day.",
            accent: Color(red: 1.0, green: 0.55, blue: 0.2)
        )
    ]
}

enum OnboardingStore {
    private static let key = "snaplayer.hasCompletedOnboarding"

    static var hasCompleted: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}
