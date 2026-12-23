import Foundation
import Testing
@testable import Dibs

@MainActor struct FeedbackTests {
    @Test func opensANewIssueAboutTheAppWithTheBuildAndDevice() throws {
        let page = Feedback.page(build: "1.0 (20261223.2335)", device: "iPhone, iOS 26.1")
        let signIn = try #require(URLComponents(url: page, resolvingAgainstBaseURL: false))
        #expect(signIn.host == "github.com")
        #expect(signIn.path == "/login")
        #expect(signIn.queryItems?.map(\.name) == ["return_to"])
        let parts = try #require(URLComponents(string: signIn.queryItems?.first?.value ?? ""))
        #expect(parts.host == "github.com")
        #expect(parts.path == "/\(AppConfig.repository)/issues/new")
        #expect(parts.queryItems?.map(\.name) == ["body"])
        let body = try #require(parts.queryItems?.first?.value)
        #expect(body.hasSuffix("\n---\nDibs 1.0 (20261223.2335) on iPhone, iOS 26.1"))
        #expect(body.contains("**What happened?**\n\n"))
    }

    @Test func knowsTheRunningBuildAndDevice() {
        #expect(!Feedback.build.contains("?"))
        #expect(Feedback.device.contains("OS "))
    }
}
