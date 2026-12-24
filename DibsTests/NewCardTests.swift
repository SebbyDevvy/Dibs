import Foundation
import Synchronization
import Testing
@testable import Dibs

/// Making a task takes several calls. These check what happens when one in the middle fails.
@Suite(.serialized) struct NewCardTests {
    private let project = Project(
        id: "P", title: "", owner: "", number: 1, url: Demo.url, canEdit: true,
        fields: [Field(id: "a", name: "Effort", kind: .number), Field(id: "b", name: "Value", kind: .number)], views: []
    )
    private let issue = NewCard(
        title: "Fresh", repository: RepositoryInfo(id: "R", name: "demo/trailhead", labels: [], people: [], types: []),
        values: ["a": .number(1), "b": .number(2)]
    )
    private let service: GitHubService

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeProject.self]
        service = GitHubService(client: GraphQLClient(token: "t", session: URLSession(configuration: configuration)))
        FakeProject.state.withLock { $0 = .init() }
    }

    private func fail(_ calls: String...) { FakeProject.state.withLock { $0.failing = calls } }
    private var calls: [String] { FakeProject.state.withLock { $0.calls } }

    @Test func anIssueIsNotMadeTwice() async throws {
        fail("addProjectV2ItemById")
        let unfinished = await #expect(throws: UnfinishedCard.self) { try await service.create(issue, in: project) }
        #expect(unfinished?.made == .issue("I1"))

        var again = issue
        again.made = unfinished?.made
        let created = try await service.create(again, in: project)
        #expect(created.unsavedFields.isEmpty && created.card.values == issue.values)
        #expect(calls.count { $0 == "createIssue" } == 1)
    }

    @Test func aDraftIsNotMadeTwice() async throws {
        var draft = NewCard(title: "Fresh")
        fail("node")
        let unfinished = await #expect(throws: UnfinishedCard.self) { try await service.create(draft, in: project) }
        #expect(unfinished?.made == .card("C1"))
        draft.made = unfinished?.made
        #expect(try await service.create(draft, in: project).card.id == "C1")
        #expect(calls == ["addProjectV2DraftIssue", "node", "node"])
    }

    @Test func aRefusedFieldLeavesTheRest() async throws {
        fail("updateProjectV2ItemFieldValue")
        let created = try await service.create(issue, in: project)
        #expect(created.unsavedFields == ["Effort"])
        #expect(created.card.values == ["b": .number(2)])
    }

    @Test func nothingMadeIsAnOrdinaryError() async {
        fail("createIssue")
        await #expect(throws: GitHubError.api("no")) { try await service.create(issue, in: project) }
    }
}

/// Answers like a project with one new card. Each name in `failing` makes one call of that kind fail.
private final class FakeProject: URLProtocol, @unchecked Sendable {
    struct State { var failing: [String] = []; var calls: [String] = [] }
    static let state = Mutex(State())

    private static let replies = [
        "createIssue": #"{"createIssue":{"issue":{"id":"I1"}}}"#,
        "addProjectV2ItemById": #"{"addProjectV2ItemById":{"item":{"id":"C1"}}}"#,
        "addProjectV2DraftIssue": #"{"addProjectV2DraftIssue":{"projectItem":{"id":"C1"}}}"#,
        "updateProjectV2ItemFieldValue": #"{"updateProjectV2ItemFieldValue":{"clientMutationId":null}}"#,
        "node": #"{"node":{"id":"C1","fieldValues":{"nodes":[]},"content":{"__typename":"Issue","id":"I1","number":1,"title":"Fresh"}}}"#,
    ]

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let query = Self.text(of: request)
        let call = Self.replies.keys.first { query.contains("\($0)(") } ?? ""
        let fails = Self.state.withLock { state in
            state.calls.append(call)
            guard let index = state.failing.firstIndex(of: call) else { return false }
            state.failing.remove(at: index)
            return true
        }
        let body = fails ? #"{"data":null,"errors":[{"message":"no"}]}"# : #"{"data":\#(Self.replies[call] ?? "null")}"#
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    /// URLSession hands the body over as a stream.
    private static func text(of request: URLRequest) -> String {
        guard let stream = request.httpBodyStream else { return String(decoding: request.httpBody ?? Data(), as: UTF8.self) }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(contentsOf: buffer[..<count]) }
        return String(decoding: data, as: UTF8.self)
    }
}
