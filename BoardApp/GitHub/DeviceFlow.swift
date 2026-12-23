import Foundation

/// Signs in the way a TV does: the app shows a short code and the person enters it on github.com.
/// The app never sees a password, and needs no server or secret of its own.
nonisolated struct DeviceFlow: Sendable {
    struct Code: Decodable, Equatable, Sendable {
        var deviceCode: String
        var userCode: String
        var verificationUri: URL
        var expiresIn: Int
        var interval: Int
    }

    enum Failure: LocalizedError, Equatable {
        case expired, declined, refused(String)

        var errorDescription: String? {
            switch self {
            case .expired: "The code ran out. Try again to get a new one."
            case .declined: "The sign-in was cancelled on GitHub."
            case .refused(let reason): "GitHub refused the sign-in: \(reason)"
            }
        }
    }

    var clientID: String
    var scopes: [String]
    var session = URLSession.shared
    var pause: @Sendable (Int) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }

    func start() async throws -> Code {
        let data = try await post("https://github.com/login/device/code", ["client_id": clientID, "scope": scopes.joined(separator: " ")])
        if let code = try? Self.decoder.decode(Code.self, from: data) { return code }
        let reply = try? Self.decoder.decode(Reply.self, from: data)
        throw Failure.refused(reply?.errorDescription ?? "no code came back")
    }

    /// Waits until the person has entered the code, then returns the token.
    func token(for code: Code) async throws -> String {
        var interval = max(code.interval, 1)
        let deadline = Date.now.addingTimeInterval(Double(code.expiresIn))
        while Date.now < deadline {
            try await pause(interval)
            let reply: Reply
            do {
                let data = try await post("https://github.com/login/oauth/access_token", [
                    "client_id": clientID, "device_code": code.deviceCode,
                    "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
                ])
                reply = try Self.decoder.decode(Reply.self, from: data)
            } catch is URLError {
                // iPhone drops connections while the person is over in the browser.
                try Task.checkCancellation()
                continue
            }
            if let token = reply.accessToken { return token }
            switch reply.error {
            case "authorization_pending": continue
            case "slow_down": interval = reply.interval ?? interval + 5
            case "expired_token": throw Failure.expired
            case "access_denied": throw Failure.declined
            default: throw Failure.refused(reply.errorDescription ?? "unknown reason")
            }
        }
        throw Failure.expired
    }

    private struct Reply: Decodable {
        var accessToken: String?
        var error: String?
        var errorDescription: String?
        var interval: Int?
    }

    private static let decoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    private func post(_ address: String, _ form: [String: String]) async throws -> Data {
        var request = URLRequest(url: URL(string: address)!, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(form)
        return try await session.data(for: request).0
    }
}
