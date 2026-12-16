import AuthenticationServices
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var auth: SpotifyAuth
    @EnvironmentObject private var session: LyricsSession
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if auth.isSignedIn {
                NowPlayingView()
            } else {
                ConnectView()
            }
        }
        .preferredColorScheme(.dark)
        .task {
            if auth.isSignedIn { session.start() }
        }
        .onChange(of: auth.isSignedIn) { _, signedIn in
            if signedIn { session.start() } else { session.stop() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && auth.isSignedIn { session.pollNow() }
        }
    }
}

// MARK: - First-run screen

struct ConnectView: View {
    @EnvironmentObject private var auth: SpotifyAuth
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var errorMessage: String?
    @State private var isWorking = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("CarLyrics shows synced lyrics for whatever you're playing on Spotify, on your phone and on the CarPlay Dashboard.")
                }

                Section {
                    TextField("Paste your Client ID", text: $auth.clientID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.body.monospaced())
                } header: {
                    Text("Spotify Client ID")
                } footer: {
                    Text("From developer.spotify.com/dashboard → your app → Settings.")
                }

                Section {
                    LabeledContent("Redirect URI", value: SpotifyAuth.redirectURI)
                    Button("Copy redirect URI") {
                        UIPasteboard.general.string = SpotifyAuth.redirectURI
                    }
                } footer: {
                    Text("Add this exact redirect URI to your Spotify app's settings.")
                }

                Section {
                    Button {
                        Task { await connect() }
                    } label: {
                        HStack {
                            Text("Connect Spotify").bold()
                            Spacer()
                            if isWorking { ProgressView() }
                        }
                    }
                    .disabled(isWorking || auth.clientID.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("CarLyrics")
        }
    }

    private func connect() async {
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        do {
            try await auth.signIn(using: webAuthenticationSession)
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            // User closed the sign-in sheet; nothing to show.
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
