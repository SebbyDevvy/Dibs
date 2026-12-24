import Foundation

nonisolated struct GitHubService: BoardService {
    var client: GraphQLClient
    /// Set for a fine-grained token, which reaches one organization. Otherwise everything the account can see is listed.
    var organization: String?

    // MARK: Loading

    func projects() async throws -> (viewer: Person, projects: [ProjectSummary]) {
        if let organization {
            let reply = try await client.send(
                Queries.organizationProjects, ["organization": .string(organization)], as: ProjectsReply.self, allowsPartial: true
            )
            return (reply.person, reply.projects)
        }
        // One organization may need its own sign-in. The others should still show.
        let reply = try await client.send(Queries.projects, as: ProjectsReply.self, allowsPartial: true)
        return (reply.person, reply.projects)
    }

    func load(projectID: String, partial: @escaping @Sendable (Snapshot) async -> Void) async throws -> Snapshot {
        let started = Date.now
        // GitHub hands out one page after another, so asking for separate kinds side by side is much faster.
        async let node = projectNode(projectID)
        async let openItems = items(projectID, filter: "is:open")
        async let closedIssues = items(projectID, filter: "is:closed is:issue")
        async let closedRequests = items(projectID, filter: "is:closed is:pr")
        async let drafts = items(projectID, filter: "is:draft")

        let (project, total) = try await (node.project, node.items.totalCount ?? 0)
        let open = try await openItems
        await partial(Snapshot(project: project, cards: open.map { $0.card(in: project) }, loadedAt: started))

        var all = Self.unique(open + (try await closedIssues + closedRequests + drafts))
        // Should GitHub's filters ever leave a card out, fall back to asking for everything.
        if all.count != total { all = Self.unique(try await items(projectID, filter: nil)) }
        return Snapshot(project: project, cards: all.map { $0.card(in: project) }, loadedAt: started)
    }

    func update(_ snapshot: Snapshot) async throws -> Snapshot? {
        let started = Date.now
        // The filter works in whole days, in a time zone GitHub picks. A day of overlap covers any of them.
        let since = CalendarDay(snapshot.loadedAt, timeZone: .gmt).adding(days: -1).text
        async let node = projectNode(snapshot.project.id)
        async let changedItems = items(snapshot.project.id, filter: "updated:>=\(since)")

        let (project, total) = try await (node.project, node.items.totalCount ?? 0)
        let changed = try await changedItems.map { $0.card(in: project) }
        let cards = Self.merge(changed, into: snapshot.cards)
        // A different count means cards were removed, which "changed since" can't show.
        guard cards.count == total else { return nil }
        return Snapshot(project: project, cards: cards, loadedAt: started)
    }

    static func merge(_ changed: [Card], into cards: [Card]) -> [Card] {
        var changed = Dictionary(changed.map { ($0.id, $0) }) { $1 }
        let kept = cards.map { changed.removeValue(forKey: $0.id) ?? $0 }
        return kept + changed.values.sorted { ($0.created ?? .distantPast) < ($1.created ?? .distantPast) }
    }

    private func projectNode(_ id: String) async throws -> ProjectNode {
        guard let node = try await client.send(Queries.project, ["id": .string(id)], as: NodeReply<ProjectNode>.self, allowsPartial: true).node else {
            throw GitHubError.api("This project no longer exists, or your account can't see it.")
        }
        return node
    }

    private func items(_ projectID: String, filter: String?) async throws -> [ItemNode] {
        var found: [ItemNode] = []
        var after: String?
        repeat {
            let variables: [String: JSONValue] = ["id": .string(projectID), "filter": JSONValue(filter), "after": JSONValue(after)]
            guard let page = try await client.send(Queries.items, variables, as: NodeReply<ItemsNode>.self, allowsPartial: true).node?.items else {
                throw GitHubError.unexpectedReply("no cards")
            }
            found += (page.nodes ?? []).compactMap(\.self)
            after = page.pageInfo?.hasNextPage == true ? page.pageInfo?.endCursor : nil
        } while after != nil
        return found
    }

    /// A card can shift onto the next page if the project changes while it loads.
    private static func unique(_ items: [ItemNode]) -> [ItemNode] {
        var seen: Set<String> = []
        return items.filter { seen.insert($0.id).inserted }
    }

    func detail(of card: Card) async throws -> CardDetail {
        guard let id = card.contentID else { throw GitHubError.api("Your account can't see this card.") }
        guard let node = try await client.send(Queries.detail, ["id": .string(id)], as: NodeReply<DetailNode>.self, allowsPartial: true).node else {
            throw GitHubError.api("This card no longer exists.")
        }
        return node.detail
    }

    func body(of card: Card) async throws -> String {
        guard let id = card.contentID else { return "" }
        struct Body: Decodable { var body: String? }
        return try await client.send(Queries.body, ["id": .string(id)], as: NodeReply<Body>.self).node?.body ?? ""
    }

    func repositories() async throws -> [String] {
        let reply = if let organization {
            try await client.send(
                Queries.organizationRepositories, ["organization": .string(organization)], as: MyRepositoriesReply.self, allowsPartial: true
            )
        } else {
            try await client.send(Queries.myRepositories, as: MyRepositoriesReply.self, allowsPartial: true)
        }
        return reply.names
    }

    func repository(_ name: String) async throws -> RepositoryInfo {
        let parts = name.split(separator: "/").map(String.init)
        guard parts.count == 2 else { throw GitHubError.api("\(name) isn't a repository.") }
        // Issue types don't exist outside organizations, and people may be hidden.
        return try await client.send(
            Queries.repository, ["owner": .string(parts[0]), "name": .string(parts[1])], as: RepositoryReply.self, allowsPartial: true
        ).info
    }

    // MARK: Changing

    struct Request: Equatable, Sendable {
        var mutation: Mutation
        var input: [String: JSONValue]
    }

    @discardableResult
    private func perform(_ mutation: Mutation, _ input: [String: JSONValue]) async throws -> CreatedReply {
        try await client.send(mutation.query, ["input": .object(input)])
    }

    private func create(_ mutation: Mutation, _ input: [String: JSONValue]) async throws -> String {
        guard let id = try await perform(mutation, input).id else { throw GitHubError.unexpectedReply("no id for the new card") }
        return id
    }

    func save(_ edit: Edit, card: Card, project: Project) async throws {
        for request in try Self.requests(for: edit, card: card, project: project) {
            try await perform(request.mutation, request.input)
        }
    }

    /// Turns an edit into the calls that save it.
    static func requests(for edit: Edit, card: Card, project: Project) throws -> [Request] {
        guard let content = card.contentID else { throw GitHubError.api("Your account can't change this card.") }
        switch edit {
        case .field(let id, let value):
            guard let field = project.field(id) else { throw GitHubError.api("That field no longer exists.") }
            return [fieldRequest(field, value, card: card, content: content, project: project)]
        case .title(let title):
            return [card.kind == .draft
                ? Request(mutation: .updateProjectV2DraftIssue, input: ["draftIssueId": .string(content), "title": .string(title)])
                : Request(mutation: .updateIssue, input: ["id": .string(content), "title": .string(title)])]
        case .state(let state):
            guard state != .open else { return [Request(mutation: .reopenIssue, input: ["issueId": .string(content)])] }
            let reason: JSONValue = state == .notPlanned ? "NOT_PLANNED" : "COMPLETED"
            return [Request(mutation: .closeIssue, input: ["issueId": .string(content), "stateReason": reason])]
        case .type(let type):
            return [Request(mutation: .updateIssueIssueType, input: ["issueId": .string(content), "issueTypeId": JSONValue(type?.id)])]
        case .labels(let labels):
            // Sending only the difference leaves alone anything someone else changed meanwhile.
            let (added, removed) = difference(from: card.labels.map(\.id), to: labels.map(\.id))
            return [
                added.isEmpty ? nil : Request(mutation: .addLabelsToLabelable, input: ["labelableId": .string(content), "labelIds": .strings(added)]),
                removed.isEmpty ? nil : Request(mutation: .removeLabelsFromLabelable, input: ["labelableId": .string(content), "labelIds": .strings(removed)]),
            ].compactMap(\.self)
        case .assignees(let people):
            if card.kind == .draft {
                return [Request(mutation: .updateProjectV2DraftIssue, input: ["draftIssueId": .string(content), "assigneeIds": .strings(people.map(\.id))])]
            }
            let (added, removed) = difference(from: card.assignees.map(\.id), to: people.map(\.id))
            return [
                added.isEmpty ? nil : Request(mutation: .addAssigneesToAssignable, input: ["assignableId": .string(content), "assigneeIds": .strings(added)]),
                removed.isEmpty ? nil : Request(mutation: .removeAssigneesFromAssignable, input: ["assignableId": .string(content), "assigneeIds": .strings(removed)]),
            ].compactMap(\.self)
        }
    }

    private static func difference(from old: [String], to new: [String]) -> (added: [String], removed: [String]) {
        (new.filter { !old.contains($0) }, old.filter { !new.contains($0) })
    }

    private static func fieldRequest(_ field: Field, _ value: FieldValue?, card: Card, content: String, project: Project) -> Request {
        if let issueField = field.issueFieldID {
            var update: [String: JSONValue] = ["fieldId": .string(issueField)]
            switch value {
            case .text(let text): update["textValue"] = .string(text)
            case .number(let number): update["numberValue"] = .double(number)
            case .date(let day): update["dateValue"] = .string(day.text)
            case .option(let id): update["singleSelectOptionId"] = .string(id)
            case .iteration, nil: update["delete"] = .bool(true)
            }
            return Request(mutation: .setIssueFieldValue, input: ["issueId": .string(content), "issueFields": .array([.object(update)])])
        }
        var input: [String: JSONValue] = ["projectId": .string(project.id), "itemId": .string(card.id), "fieldId": .string(field.id)]
        guard let value else { return Request(mutation: .clearProjectV2ItemFieldValue, input: input) }
        input["value"] = switch value {
        case .text(let text): .object(["text": .string(text)])
        case .number(let number): .object(["number": .double(number)])
        case .date(let day): .object(["date": .string(day.text)])
        case .option(let id): .object(["singleSelectOptionId": .string(id)])
        case .iteration(let id): .object(["iterationId": .string(id)])
        }
        return Request(mutation: .updateProjectV2ItemFieldValue, input: input)
    }

    func saveBody(_ body: String, of card: Card) async throws {
        guard let id = card.contentID else { return }
        if card.kind == .draft {
            try await perform(.updateProjectV2DraftIssue, ["draftIssueId": .string(id), "body": .string(body)])
        } else {
            try await perform(.updateIssue, ["id": .string(id), "body": .string(body)])
        }
    }

    func move(cardID: String, after: String?, projectID: String) async throws {
        try await perform(.updateProjectV2ItemPosition, ["projectId": .string(projectID), "itemId": .string(cardID), "afterId": JSONValue(after)])
    }

    func create(_ new: NewCard, in project: Project) async throws -> CreatedCard {
        var made = new.made
        do {
            if made == nil, let repository = new.repository {
                var input: [String: JSONValue] = [
                    "repositoryId": .string(repository.id), "title": .string(new.title), "body": .string(new.body),
                    "labelIds": .strings(new.labels.map(\.id)), "assigneeIds": .strings(new.assignees.map(\.id)),
                ]
                if let type = new.type { input["issueTypeId"] = .string(type.id) }
                if let parent = new.parentID { input["parentIssueId"] = .string(parent) }
                made = .issue(try await create(.createIssue, input))
            }
            let itemID: String
            switch made {
            case .card(let id): itemID = id
            case .issue(let id):
                // Adding an issue twice is harmless. GitHub answers with the card it already has.
                itemID = try await create(.addProjectV2ItemById, ["projectId": .string(project.id), "contentId": .string(id)])
            case nil:
                itemID = try await create(.addProjectV2DraftIssue, [
                    "projectId": .string(project.id), "title": .string(new.title), "body": .string(new.body),
                    "assigneeIds": .strings(new.assignees.map(\.id)),
                ])
            }
            made = .card(itemID)
            return await fill(try await item(itemID, project), with: new.values, in: project)
        } catch {
            guard let made else { throw error }
            throw UnfinishedCard(made: made, reason: error)
        }
    }

    /// Saves the fields of a new card. One that fails doesn't take the card or the other fields with it.
    private func fill(_ card: Card, with values: [String: FieldValue], in project: Project) async -> CreatedCard {
        var created = CreatedCard(card: card)
        for field in project.editableFields where card.canEdit(field) {
            guard let value = values[field.id] else { continue }
            // Only a refusal is about this one field. Offline or over the limit, the rest would fail too.
            if let problem = created.problem {
                guard case .api = problem as? GitHubError else {
                    created.unsavedFields.append(field.name)
                    continue
                }
            }
            let edit = Edit.field(field.id, value)
            do {
                try await save(edit, card: created.card, project: project)
                edit.apply(to: &created.card)
            } catch {
                created.unsavedFields.append(field.name)
                created.problem = error
            }
        }
        return created
    }

    private func item(_ id: String, _ project: Project) async throws -> Card {
        guard let node = try await client.send(Queries.singleItem, ["id": .string(id)], as: NodeReply<ItemNode>.self).node else {
            throw GitHubError.unexpectedReply("the new card is missing")
        }
        return node.card(in: project)
    }

    func archive(cardID: String, projectID: String) async throws {
        try await perform(.archiveProjectV2Item, ["projectId": .string(projectID), "itemId": .string(cardID)])
    }

    func unarchive(cardID: String, projectID: String) async throws {
        try await perform(.unarchiveProjectV2Item, ["projectId": .string(projectID), "itemId": .string(cardID)])
    }

    func addComment(_ body: String, to card: Card) async throws {
        guard let id = card.contentID else { return }
        try await perform(.addComment, ["subjectId": .string(id), "body": .string(body)])
    }

    func editComment(id: String, body: String) async throws {
        try await perform(.updateIssueComment, ["id": .string(id), "body": .string(body)])
    }

    func deleteComment(id: String) async throws {
        try await perform(.deleteIssueComment, ["id": .string(id)])
    }

    func createView(name: String, layout: SavedView.Layout, filter: String, projectID: String) async throws {
        let id = try await create(.createProjectV2View, [
            "projectId": .string(projectID), "name": .string(name), "layout": .string("\(layout.rawValue.uppercased())_LAYOUT"),
        ])
        if !filter.isEmpty { try await perform(.updateProjectV2View, ["viewId": .string(id), "filter": .string(filter)]) }
    }
}
