import Foundation
import Synchronization
import Testing
@testable import Dibs

struct GitHubTests {
    private let project = Project(
        id: "P", title: "", owner: "", number: 1, url: Demo.url, canEdit: true,
        fields: [
            Field(id: "own", name: "Status", kind: .singleSelect([])),
            Field(id: "shared", name: "Effort", kind: .number, issueFieldID: "IF"),
        ], views: []
    )
    private let card = Card(
        id: "item", contentID: "issue", kind: .issue, number: 1, title: "A", labels: [Demo.labels[0], Demo.labels[1]], assignees: [Demo.people[0]]
    )

    private func requests(_ edit: Edit, _ card: Card? = nil) throws -> [GitHubService.Request] {
        try GitHubService.requests(for: edit, card: card ?? self.card, project: project)
    }

    @Test func projectFieldsAndSharedFieldsSaveDifferently() throws {
        #expect(try requests(.field("own", .option("o"))) == [.init(mutation: .updateProjectV2ItemFieldValue, input: [
            "projectId": "P", "itemId": "item", "fieldId": "own", "value": .object(["singleSelectOptionId": "o"]),
        ])])
        #expect(try requests(.field("own", nil)).first?.mutation == .clearProjectV2ItemFieldValue)
        #expect(try requests(.field("shared", .number(3))) == [.init(mutation: .setIssueFieldValue, input: [
            "issueId": "issue", "issueFields": .array([.object(["fieldId": "IF", "numberValue": .double(3)])]),
        ])])
        #expect(try requests(.field("shared", nil)).first?.input["issueFields"] == .array([.object(["fieldId": "IF", "delete": .bool(true)])]))
    }

    @Test func onlyTheDifferenceInLabelsIsSent() throws {
        #expect(try requests(.labels([Demo.labels[1], Demo.labels[2]])) == [
            .init(mutation: .addLabelsToLabelable, input: ["labelableId": "issue", "labelIds": .strings(["l3"])]),
            .init(mutation: .removeLabelsFromLabelable, input: ["labelableId": "issue", "labelIds": .strings(["l1"])]),
        ])
        #expect(try requests(.labels(card.labels)).isEmpty)
    }

    @Test func closingSaysWhy() throws {
        #expect(try requests(.state(.notPlanned)) == [.init(mutation: .closeIssue, input: ["issueId": "issue", "stateReason": "NOT_PLANNED"])])
        #expect(try requests(.state(.open)).first?.mutation == .reopenIssue)
    }

    @Test func draftsHaveTheirOwnCalls() throws {
        var draft = card
        draft.kind = .draft
        #expect(try requests(.title("B"), draft) == [.init(mutation: .updateProjectV2DraftIssue, input: ["draftIssueId": "issue", "title": "B"])])
        #expect(!Edit.field("shared", .number(1)).isAllowed(on: draft, in: project))
        #expect(!Edit.state(.completed).isAllowed(on: draft, in: project))
    }

    private struct Reply: Decodable { var ok: Bool }

    private func decode(_ json: String, status: Int = 200, headers: [String: String] = [:], partial: Bool = false) throws -> Reply {
        let response = HTTPURLResponse(url: Demo.url, statusCode: status, httpVersion: nil, headerFields: headers)!
        return try GraphQLClient.decode(Data(json.utf8), response, allowsPartial: partial)
    }

    @Test func repliesAndErrors() throws {
        #expect(try decode(#"{"data":{"ok":true}}"#).ok)
        #expect(throws: GitHubError.signedOut) { try decode(#"{"message":"Bad credentials"}"#, status: 401) }
        #expect(throws: GitHubError.api("nope")) { try decode(#"{"data":{"ok":true},"errors":[{"message":"nope"}]}"#) }
        #expect(try decode(#"{"data":{"ok":true},"errors":[{"message":"nope"}]}"#, partial: true).ok)
        #expect(throws: GitHubError.rateLimited(until: Date(timeIntervalSince1970: 60))) {
            try decode(#"{"errors":[{"type":"RATE_LIMITED","message":"slow"}]}"#, headers: ["x-ratelimit-reset": "60"])
        }
        #expect(throws: GitHubError.rateLimited(until: nil)) {
            try decode(#"{"errors":[{"type":"RATE_LIMIT","code":"graphql_rate_limit","message":"slow"}]}"#)
        }
    }

    /// GitHub charges for what could come back, so a list inside each of a card's 50 values is far too expensive.
    @Test func cardValuesHoldNoLists() throws {
        let values = try #require(Queries.items.range(of: "fieldValues(first: 50)"))
        let content = try #require(Queries.items.range(of: "content {"))
        #expect(!Queries.items[values.upperBound..<content.lowerBound].contains("(first:"))
    }

    @Test func linkedPullRequestsAreRead() throws {
        let json = #"""
        {"id":"i","type":"DRAFT_ISSUE","fieldValues":{"nodes":[]},
         "linkedPullRequests":{"pullRequests":{"nodes":[{"number":7,"url":"https://example.com/7","state":"OPEN","isDraft":false}]}}}
        """#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let item = try decoder.decode(ItemNode.self, from: Data(json.utf8))
        #expect(item.linkedPullRequests?.pullRequests?.nodes.map(\.number) == [7])
    }

    @Test func createdThingsReturnTheirID() throws {
        let reply = try JSONDecoder().decode(CreatedReply.self, from: Data(#"{"createIssue":{"issue":{"id":"I1"}}}"#.utf8))
        #expect(reply.id == "I1")
        #expect(try JSONDecoder().decode(CreatedReply.self, from: Data(#"{"closeIssue":{"clientMutationId":null}}"#.utf8)).id == nil)
    }

    @Test func updatesMergeByCard() {
        var changed = card
        changed.title = "New title"
        let other = Card(id: "other", kind: .draft, title: "B")
        let added = Card(id: "added", kind: .draft, title: "C")
        #expect(GitHubService.merge([changed, added], into: [other, card]).map(\.title) == ["B", "New title", "C"])
    }

    @Test func signInWaitsUntilApproved() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeGitHub.self]
        FakeGitHub.replies.withLock { $0 = [
            #"{"device_code":"d","user_code":"ABCD-1234","verification_uri":"https://github.com/login/device","expires_in":900,"interval":5}"#,
            #"{"error":"authorization_pending"}"#, #"{"error":"slow_down","interval":10}"#, #"{"access_token":"token","token_type":"bearer"}"#,
        ] }
        let pauses = Mutex<[Int]>([])
        let flow = DeviceFlow(clientID: "id", scopes: ["repo"], session: URLSession(configuration: configuration)) { seconds in
            pauses.withLock { $0.append(seconds) }
        }
        let code = try await flow.start()
        #expect(code.userCode == "ABCD-1234")
        #expect(try await flow.token(for: code) == "token")
        #expect(pauses.withLock { $0 } == [5, 5, 10])
    }
}

/// Answers sign-in requests from a list, so the tests never reach the network.
private final class FakeGitHub: URLProtocol, @unchecked Sendable {
    static let replies = Mutex<[String]>([])

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let body = Self.replies.withLock { $0.isEmpty ? "{}" : $0.removeFirst() }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
