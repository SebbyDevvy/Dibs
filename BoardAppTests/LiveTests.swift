import Foundation
import Testing
@testable import BoardApp

nonisolated enum Live {
    static let environment = ProcessInfo.processInfo.environment
    static let project = environment["BOARDAPP_PROJECT"].flatMap { $0.isEmpty ? nil : $0 }
    static let endpoint = environment["BOARDAPP_ENDPOINT"].flatMap(URL.init(string:))
}

/// Reads a real project and changes nothing. Off unless you point it at one; see CONTRIBUTING.md.
@Suite(.enabled(if: Live.project != nil), .timeLimit(.minutes(1)))
struct LiveTests {
    private let service = GitHubService(client: GraphQLClient(token: "development", endpoint: Live.endpoint ?? Demo.url))

    @Test func everythingLoads() async throws {
        let snapshot = try await service.load(projectID: Live.project!) { _ in }
        print("LIVE cards \(snapshot.cards.count), hidden \(snapshot.cards.count { $0.kind == .hidden }), fields \(snapshot.project.fields.count), views \(snapshot.project.views.count)")
        #expect(snapshot.project.fields.allSatisfy { $0.kind != .unsupported || $0.name == "Reviewers" })

        var older = snapshot
        older.cards.removeLast()
        let updated = try #require(try await service.update(snapshot))
        print("LIVE update \(updated.cards.count), missing card noticed \(try await service.update(older)?.cards.count ?? -1)")
        #expect(updated.cards.count == snapshot.cards.count)

        // Real descriptions are the best test there is for the Markdown reader.
        let busy = snapshot.cards.filter { $0.kind == .issue }.sorted { $0.commentCount > $1.commentCount }.prefix(24)
        let details = try await withThrowingTaskGroup(of: (Card, CardDetail).self) { group in
            for card in busy { group.addTask { (card, try await service.detail(of: card)) } }
            return try await group.reduce(into: []) { $0.append($1) }
        }
        var (blocks, tasks, comments) = (0, 0, 0)
        for (card, detail) in details {
            comments += detail.comments.count
            for text in [detail.body] + detail.comments.map(\.body) {
                let document = MarkdownDocument(text, repository: card.repository)
                blocks += document.blocks.count
                tasks += document.taskCount
                #expect(text.isEmpty || !document.blocks.isEmpty)
                if document.taskCount > 0 {
                    // Checking a box twice has to give back exactly what was there.
                    let once = MarkdownSource.toggleTask(0, of: document.taskCount, in: text)
                    #expect(once != nil, "#\(card.number ?? 0): checkboxes don't line up")
                    #expect(once.flatMap { MarkdownSource.toggleTask(0, of: document.taskCount, in: $0) }?.lowercased() == text.replacing("\r\n", with: "\n").lowercased())
                }
            }
        }
        print("LIVE \(details.count) cards, \(comments) comments, \(blocks) blocks, \(tasks) checkboxes")
        let name = try #require(busy.first?.repository)
        let repository = try await service.repository(name)
        print("LIVE repository labels \(repository.labels.count), people \(repository.people.count), types \(repository.types.count); repositories \(try await service.repositories().count)")
    }
}
