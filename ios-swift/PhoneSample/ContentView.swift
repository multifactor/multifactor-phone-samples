// The sample's one screen: a button that connects an account through
// Multifactor's window, then what the server's confirm answered. The words
// on it are this sample developer's own.

import AuthenticationServices
import SwiftUI

@main
struct PhoneSampleApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

enum ScreenState: Equatable {
    case ready
    case working
    case connected(Connected)
    case nothingShared
}

struct ContentView: View {
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var state: ScreenState
    private let server: SampleServer

    init(state: ScreenState = .ready, server: SampleServer = .fromBundle()) {
        _state = State(initialValue: state)
        self.server = server
    }

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            switch state {
            case let .connected(connected):
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(connected.service) is connected").font(.headline)
                        Text(accessLine(access: connected.access, expiresAt: connected.expiresAt))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(20)
                .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))
                Text("You can also stop sharing in Multifactor.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            case .nothingShared:
                Text("Nothing was shared").font(.headline)
            case .ready, .working:
                EmptyView()
            }
            Spacer()
            Button {
                Task { await connect() }
            } label: {
                Text("Connect with Multifactor").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(state == .working)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
    }

    private func connect() async {
        state = .working
        let appValue = AppValue.make()
        do {
            let portal = try await server.startPortal(fingerprint: appValue.fingerprint)
            // multifactor-docs:start open-sheet
            // Open the window in the phone's own browser sheet: the shared kind,
            // never a private one and never a web view of the app's own.
            let returned: URL?
            do {
                returned = try await webAuthenticationSession.authenticate(
                    using: portal.url,
                    callback: .https(host: server.returnHost, path: server.returnPath),
                    preferredBrowserSession: .shared,
                    additionalHeaderFields: [:]
                )
            } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
                returned = nil // Cancel: nothing was shared.
            }
            // multifactor-docs:end
            // multifactor-docs:start take-return
            // Take the portal and the receipt only from the sheet's own result,
            // then confirm on your server with the receipt and the app's value.
            switch SheetReturn.read(returned, openedPortal: portal.portal) {
            case .nothingShared:
                state = .nothingShared
            case let .shared(portalId, receipt):
                let connected = try await server.confirm(
                    portal: portalId, receipt: receipt, appValue: appValue.value
                )
                state = .connected(connected)
            }
            // multifactor-docs:end
        } catch {
            state = .nothingShared
        }
    }
}

#Preview("Connected") {
    ContentView(state: .connected(Connected(
        service: "Amazon", access: "full", expiresAt: Date().addingTimeInterval(86_400)
    )))
}
