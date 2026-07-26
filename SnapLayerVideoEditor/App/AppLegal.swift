import Foundation

enum AppLegal {
    static let siteBaseURL = URL(string: "https://harpreetsingh309.github.io/snaplayer-legal")!
    static let privacyURL = siteBaseURL.appending(path: "privacy.html")
    static let supportURL = siteBaseURL.appending(path: "support.html")
    static let issuesURL = URL(string: "https://github.com/harpreetsingh309/SnapLayerVideoEditor/issues")!
}
