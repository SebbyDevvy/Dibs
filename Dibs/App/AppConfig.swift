import Foundation

/// The values to change when you make your own copy of the app.
nonisolated enum AppConfig {
    /// The app's name on screen.
    static let name = "Dibs"

    /// The GitHub repository that gets feedback about the app.
    static let repository = "SebbyDevvy/Dibs"

    /// The client id of a GitHub OAuth app with "Device Flow" turned on. It isn't a secret.
    /// Leave it empty and people sign in with a personal access token instead.
    /// See docs/SIGN-IN.md for how to make one.
    static let gitHubClientID = ""

    /// What a one-time code or classic token may do: projects, issues (including private ones) and organization names.
    static let gitHubScopes = ["project", "repo", "read:org"]

    #if DEBUG
    /// Sends requests somewhere else while developing, such as a local stand-in for GitHub.
    static let developmentEndpoint = ProcessInfo.processInfo.environment["DIBS_ENDPOINT"].flatMap(URL.init(string:))
    #endif
}
