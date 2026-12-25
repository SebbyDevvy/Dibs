import SwiftUI

struct SignInView: View {
    var model: AppModel

    @State private var code: DeviceFlow.Code?
    @State private var isUsingToken = AppConfig.gitHubClientID.isEmpty
    @State private var organization = ""
    @State private var token = ""
    @State private var isWorking = false
    @State private var error: String?
    @State private var attempt: Task<Void, Never>?
    @Environment(\.openURL) private var openURL

    private var organizationName: String { organization.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                VStack(spacing: 10) {
                    Image(systemName: "rectangle.split.3x1.fill")
                        // a11y:ignore: the logo is decoration, so it keeps its size
                        .font(.system(size: 52))
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    Text("Your GitHub Projects, as an app").font(.title.bold()).multilineTextAlignment(.center)
                    Text("Plan sprints, move cards and write tasks. Everything stays on GitHub.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                if let code { waiting(code) } else if isUsingToken { tokenForm } else { signInButton }

                if let error {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red).textSelection(.enabled)
                }

                Button("Look Around with a Demo Project") {
                    attempt?.cancel()
                    model.startDemo()
                }
                .buttonStyle(.bordered)

                FeedbackLink().font(.callout)
            }
            .padding(32)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .background(Color.page)
        .onDisappear { attempt?.cancel() }
    }

    private var signInButton: some View {
        VStack(spacing: 14) {
            Button(action: startDeviceFlow) {
                Text(isWorking ? "Contacting GitHub…" : "Connect GitHub").frame(maxWidth: 260)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.extraLarge)
            .disabled(isWorking)
            Button("Use an access token instead") { isUsingToken = true }.buttonStyle(.bordered)
        }
    }

    private func waiting(_ code: DeviceFlow.Code) -> some View {
        VStack(spacing: 14) {
            Text("Enter this code on GitHub").font(.headline)
            Text(code.userCode).font(.system(.largeTitle, design: .monospaced).bold()).textSelection(.enabled)
            Button("Copy Code and Open GitHub") {
                Clipboard.copy(code.userCode)
                openURL(code.verificationUri)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Waiting for GitHub").foregroundStyle(.secondary)
            }
            Button("Cancel", action: cancel).buttonStyle(.bordered)
        }
    }

    private var tokenForm: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("1. Which organization are your projects in? Use its name from the address, as in github.com/name.")
            TextField("Organization", text: $organization)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
            Text("2. Make an access token on GitHub. The permissions are filled in. Under Repository access, choose the repositories on your board.")
            Link(destination: AccessToken.fineGrainedPage(organization: organizationName, device: Feedback.deviceKind)) {
                Label("Open GitHub", systemImage: "arrow.up.right.square")
            }
            .disabled(organizationName.isEmpty)
            Text("3. Paste it here. It's kept in this device's Keychain and sent only to GitHub.")
            SecureField("Access token", text: $token)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .onSubmit(useToken)
            HStack {
                Button(action: useToken) { Text(isWorking ? "Checking…" : "Connect GitHub") }
                    .buttonStyle(.borderedProminent)
                    .disabled(token.isEmpty || isWorking)
                if !AppConfig.gitHubClientID.isEmpty {
                    Button("Back") { isUsingToken = false }.buttonStyle(.bordered)
                }
            }
            .controlSize(.large)
            VStack(alignment: .leading, spacing: 4) {
                Text("For projects in a personal account, GitHub only allows a classic token.").foregroundStyle(.secondary)
                Link("Make a Classic Token", destination: AccessToken.classicPage)
            }
            .font(.callout)
        }
        .padding(20)
        .background(Color.surface, in: .rect(cornerRadius: 20))
    }

    private func startDeviceFlow() {
        run {
            let flow = DeviceFlow(clientID: AppConfig.gitHubClientID, scopes: AppConfig.gitHubScopes)
            let code = try await flow.start()
            self.code = code
            try await model.signIn(token: flow.token(for: code))
        }
    }

    private func useToken() { run { try await model.signIn(token: token, organization: organization) } }

    private func cancel() {
        attempt?.cancel()
        code = nil
    }

    private func run(_ work: @escaping () async throws -> Void) {
        attempt?.cancel()
        error = nil
        isWorking = true
        attempt = Task {
            do { try await work() } catch {
                if !Task.isCancelled {
                    self.error = error as? GitHubError == .signedOut ? "GitHub didn't accept that token. Check that you copied all of it." : error.localizedDescription
                    code = nil
                }
            }
            isWorking = false
        }
    }
}

enum Clipboard {
    static func copy(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}

#if DEBUG
#Preview { SignInView(model: AppModel()) }
#endif
