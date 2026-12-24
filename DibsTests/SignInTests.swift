import Foundation
import Testing
@testable import Dibs

@MainActor struct SignInTests {
    @Test func tokenPageOpensFilledIn() throws {
        let page = AccessToken.fineGrainedPage(organization: "acme", device: "iPhone")
        let parts = try #require(URLComponents(url: page, resolvingAgainstBaseURL: false))
        #expect(parts.path == "/settings/personal-access-tokens/new")
        let values = Dictionary(uniqueKeysWithValues: (parts.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(values == [
            "name": "Dibs on iPhone", "target_name": "acme", "expires_in": "90", "metadata": "read", "issues": "write",
            "pull_requests": "write", "organization_projects": "write", "issue_types": "read",
        ])
    }

    @Test func tellsTheKindsOfTokenApart() {
        #expect(AccessToken.isFineGrained("github_pat_11ABC"))
        #expect(!AccessToken.isFineGrained("ghp_abc"))
        #expect(!AccessToken.isFineGrained("gho_abc"))
    }

    @Test func fineGrainedTokenNeedsAnOrganization() async {
        await #expect(throws: AppModel.SignInProblem.needsOrganization) {
            try await AppModel(tokens: TokenStore(service: "dibs.tests")).signIn(token: " github_pat_x\n", organization: " ")
        }
    }

    @Test func listsTheOpenProjectsOfOneOrganization() throws {
        let reply = try JSONDecoder().decode(ProjectsReply.self, from: Data("""
            {"viewer":{"id":"u","login":"robin"},"organization":{"login":"acme","projectsV2":{"nodes":[
              {"id":"a","title":"Roadmap","number":1,"closed":false},{"id":"b","title":"Old","number":2,"closed":true}]}}}
            """.utf8))
        #expect(reply.projects.map(\.id) == ["a"])
        #expect(reply.projects.first?.owner == "acme")
    }

    @Test func anOrganizationTheTokenCannotSeeHasNoProjects() throws {
        let reply = try JSONDecoder().decode(ProjectsReply.self, from: Data(#"{"viewer":{"id":"u","login":"robin"},"organization":null}"#.utf8))
        #expect(reply.projects.isEmpty)
    }
}
