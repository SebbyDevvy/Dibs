import SwiftUI

/// Opens a new issue about the app on GitHub, which the person can read and change before posting.
struct FeedbackLink: View {
    var body: some View {
        Link(destination: Feedback.page(build: Feedback.build, device: Feedback.device)) {
            Label("Send Feedback", systemImage: "exclamationmark.bubble")
        }
    }
}

enum Feedback {
    /// Holds only the build and device, never anything from the account or its projects.
    static func page(build: String, device: String) -> URL {
        let body = """
            <!-- Leave out anything private, such as task titles in a screenshot. Other people may be able to read this. -->
            **What happened?**


            **What did you expect?**


            ---
            \(AppConfig.name) \(build) on \(device)
            """
        let github = URL(string: "https://github.com")!
        let issue = github.appending(path: "\(AppConfig.repository)/issues/new").appending(queryItems: [URLQueryItem(name: "body", value: body)])
        // Goes by way of the sign-in page: without it, a private repository looks like a missing page to anyone signed out.
        return github.appending(path: "login").appending(queryItems: [URLQueryItem(name: "return_to", value: issue.absoluteString)])
    }

    static var build: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] ?? "?") (\(info?["CFBundleVersion"] ?? "?"))"
    }

    /// Such as "iPhone".
    static var deviceKind: String {
        #if os(macOS)
        "Mac"
        #else
        UIDevice.current.model
        #endif
    }

    /// Such as "iPhone, iOS 26.1".
    static var device: String {
        #if os(macOS)
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(deviceKind), macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        #else
        return "\(deviceKind), \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
        #endif
    }
}
