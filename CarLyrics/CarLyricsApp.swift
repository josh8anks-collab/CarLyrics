import SwiftUI

@main
struct CarLyricsApp: App {
    @StateObject private var auth: SpotifyAuth
    @StateObject private var session: LyricsSession

    init() {
        let auth = SpotifyAuth()
        _auth = StateObject(wrappedValue: auth)
        _session = StateObject(wrappedValue: LyricsSession(auth: auth))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(auth)
                .environmentObject(session)
        }
    }
}
