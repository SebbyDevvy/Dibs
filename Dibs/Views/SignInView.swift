import SwiftUI

struct SignInView: View {
    var model: AppModel

    @State private var code: DeviceFlow.Code?
    @State private var isUsingToken: Bool
    @State private var organization = ""
    @State private var token = ""
    @State private var isWorking = false
    @State private var error: String?
    @State private var attempt: Task<Void, Never>?
    @Environment(\.openURL) private var openURL

    private var organizationName: String { organization.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Without an app registered on GitHub, a token is the only way in.
    private var hasDeviceFlow: Bool { !AppConfig.gitHubClientID.isEmpty }

    /// - Parameter showsTokenSteps: Opens on the steps for a token, for previews.
    init(model: AppModel, showsTokenSteps: Bool = false) {
        self.model = model
        _isUsingToken = State(initialValue: showsTokenSteps)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                if let code {
                    waiting(code)
                } else if isUsingToken {
                    tokenForm
                } else {
                    welcome
                }
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red).textSelection(.enabled)
                }
                // A Mac colors links blue whatever the app's accent is.
                FeedbackLink().font(.callout).foregroundStyle(.tint)
            }
            .padding(32)
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .background(Color.page)
        .onDisappear { attempt?.cancel() }
    }

    /// The first thing anyone sees: what the app is, and the two ways in.
    private var welcome: some View {
        VStack(spacing: 28) {
            VStack(spacing: 12) {
                AppMark().padding(.bottom, 6)
                Text("Your GitHub Projects, as an app").font(.title.bold()).multilineTextAlignment(.center)
                Text("Plan sprints, move cards and write tasks. Everything stays on GitHub.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            VStack(spacing: 10) {
                Button {
                    if hasDeviceFlow { startDeviceFlow() } else { isUsingToken = true }
                } label: {
                    Text(isWorking ? "Contacting GitHub…" : "Connect GitHub").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isWorking)
                Button(action: startDemo) { Text("Try the Demo Project").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                    .help("A made-up project to look around in. Nothing is sent to GitHub.")
            }
            .controlSize(.extraLarge)
            .frame(maxWidth: 300)
            if hasDeviceFlow {
                Button("Use an access token instead") { isUsingToken = true }.buttonStyle(.borderless)
            }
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
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Connect with an access token").font(.title2.bold())
                Text("Three steps, about a minute. The token is kept in this device's Keychain and sent only to GitHub.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            step(1, "Name the organization your projects are in", "Its name from the address, as in github.com/name.") {
                TextField("Organization", text: $organization)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
            }
            step(2, "Make a token on GitHub", "The permissions are filled in. Under Repository access, choose the repositories on your board.") {
                Link(destination: AccessToken.fineGrainedPage(organization: organizationName, device: Feedback.deviceKind)) {
                    Label("Open GitHub", systemImage: "arrow.up.right.square")
                }
                .buttonStyle(.bordered)
                .disabled(organizationName.isEmpty)
            }
            step(3, "Paste it here", nil) {
                SecureField("Access token", text: $token)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .onSubmit(useToken)
            }
            HStack(spacing: 10) {
                Button(action: useToken) { Text(isWorking ? "Checking…" : "Connect GitHub") }
                    .buttonStyle(.borderedProminent)
                    .disabled(token.isEmpty || isWorking)
                Button("Back") {
                    attempt?.cancel()
                    error = nil
                    isUsingToken = false
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
            VStack(alignment: .leading, spacing: 4) {
                Text("For projects in a personal account, GitHub only allows a classic token.").foregroundStyle(.secondary)
                Link("Make a Classic Token", destination: AccessToken.classicPage).foregroundStyle(.tint)
            }
            .font(.callout)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// One numbered step: what to do, a line of help, and the control that does it.
    private func step(_ number: Int, _ title: String, _ detail: String?, @ViewBuilder control: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(number, format: .number)
                .font(.callout.weight(.semibold)).monospacedDigit()
                .foregroundStyle(.tint)
                .frame(width: 26, height: 26)
                .background(.accent(.soft), in: .circle)
                .accessibilityLabel("Step \(number)")
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).fontWeight(.semibold)
                    if let detail { Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                }
                control()
            }
        }
    }

    private func startDemo() {
        attempt?.cancel()
        model.startDemo()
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

/// The app's icon, drawn small: three columns of cards, the lower ones fainter.
struct AppMark: View {
    var size: CGFloat = 84

    var body: some View {
        Canvas { context, canvas in
            // Measured on the icon's own 1024-point grid, and in its own two blues.
            let scale = canvas.width / 1024
            func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat) -> Path {
                Path(roundedRect: CGRect(x: x * scale, y: y * scale, width: width * scale, height: height * scale), cornerRadius: radius * scale, style: .continuous)
            }
            let blues = Gradient(colors: [Color(.displayP3, red: 0.33, green: 0.56, blue: 1), Color(.displayP3, red: 0.28, green: 0.24, blue: 0.86)])
            context.fill(box(0, 0, 1024, 1024, 232), with: .linearGradient(blues, startPoint: .zero, endPoint: CGPoint(x: 0, y: canvas.height)))
            for card in [box(212, 252, 176, 230, 44), box(424, 252, 176, 340, 44), box(636, 252, 176, 150, 44)] {
                context.fill(card, with: .color(.white))
            }
            for card in [box(212, 518, 176, 254, 44), box(424, 628, 176, 144, 44)] {
                context.fill(card, with: .color(.white.opacity(0.62)))
            }
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.18), radius: 10, y: 5)
        .accessibilityHidden(true)
    }
}

#if DEBUG
/// Keeps its own sign-in and settings, so a preview never touches the account of an installed copy.
@MainActor private var previewModel: AppModel { AppModel(tokens: TokenStore(service: "dibs.previews"), defaults: UserDefaults(suiteName: "dibs.previews")!) }

#Preview("Sign in", traits: .fixedLayout(width: 900, height: 700)) { SignInView(model: previewModel) }
#Preview("Token steps", traits: .fixedLayout(width: 900, height: 700)) { SignInView(model: previewModel, showsTokenSteps: true) }
#endif
