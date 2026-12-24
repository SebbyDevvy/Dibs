import Foundation

nonisolated enum GitHubError: LocalizedError, Equatable {
    case signedOut
    case offline
    case rateLimited(until: Date?)
    case api(String)
    case unexpectedReply(String)

    var errorDescription: String? {
        switch self {
        case .signedOut: "GitHub no longer accepts your sign-in. Sign in again to keep working."
        case .offline: "You appear to be offline."
        case .rateLimited(let date?): "GitHub's hourly limit is used up. It resets at \(date.formatted(date: .omitted, time: .shortened))."
        case .rateLimited(nil): "GitHub asked the app to slow down. Try again in a minute."
        case .api(let message): "GitHub said: \(message)"
        case .unexpectedReply(let detail): "GitHub sent something the app doesn't understand (\(detail))."
        }
    }
}

nonisolated struct GraphQLClient: Sendable {
    var token: String
    var endpoint = URL(string: "https://api.github.com/graphql")!
    var session = URLSession.shared

    /// - Parameter allowsPartial: Accepts a reply where some parts failed, such as one organization in
    ///   a list that needs a separate sign-in. Never use it for changes.
    func send<Reply: Decodable>(
        _ query: String, _ variables: [String: JSONValue] = [:], as type: Reply.Type = Reply.self, allowsPartial: Bool = false
    ) async throws -> Reply {
        var request = URLRequest(url: endpoint, timeoutInterval: 40)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Dibs", forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONEncoder().encode(JSONValue.object(["query": .string(query), "variables": .object(variables)]))

        let (data, response) = try await load(request)
        return try Self.decode(data, response, allowsPartial: allowsPartial)
    }

    private func load(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse else { throw GitHubError.unexpectedReply("no status") }
            return (data, response)
        } catch let error as URLError where [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed].contains(error.code) {
            throw GitHubError.offline
        }
    }

    static func decode<Reply: Decodable>(_ data: Data, _ response: HTTPURLResponse, allowsPartial: Bool) throws -> Reply {
        if response.statusCode == 401 { throw GitHubError.signedOut }
        let problems = (try? JSONDecoder().decode(Problems.self, from: data))?.errors ?? []
        let isLimited = response.value(forHTTPHeaderField: "x-ratelimit-remaining") == "0" || response.statusCode == 429
            || problems.contains { ["RATE_LIMIT", "RATE_LIMITED"].contains($0.type) }
        if isLimited, response.statusCode != 200 || !problems.isEmpty {
            let reset = response.value(forHTTPHeaderField: "x-ratelimit-reset").flatMap(TimeInterval.init)
            throw GitHubError.rateLimited(until: reset.map(Date.init(timeIntervalSince1970:)))
        }
        guard response.statusCode == 200 else {
            let message = (try? JSONDecoder().decode(Message.self, from: data))?.message
            throw GitHubError.api(message ?? "error \(response.statusCode)")
        }
        if let problem = problems.first, !allowsPartial { throw GitHubError.api(problem.message) }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(Success<Reply>.self, from: data).data
        } catch {
            if let problem = problems.first { throw GitHubError.api(problem.message) }
            throw GitHubError.unexpectedReply(String(describing: error))
        }
    }

    private struct Success<Reply: Decodable>: Decodable { var data: Reply }
    private struct Message: Decodable { var message: String }
    private struct Problems: Decodable {
        struct Problem: Decodable { var message: String; var type: String? }
        var errors: [Problem]
    }
}

nonisolated enum JSONValue: Encodable, Equatable, Sendable, ExpressibleByStringLiteral {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    init(stringLiteral value: String) { self = .string(value) }
    init(_ value: String?) { self = value.map(JSONValue.string) ?? .null }

    static func strings(_ values: [String]) -> JSONValue { .array(values.map(JSONValue.string)) }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .double(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }
}
