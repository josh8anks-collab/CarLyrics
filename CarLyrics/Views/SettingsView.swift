import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var session: LyricsSession
    @EnvironmentObject private var auth: SpotifyAuth
    @Environment(\.dismiss) private var dismiss

    @AppStorage("lyricsLead") private var lead: Double = 0.15
    @AppStorage("keepAliveInBackground") private var keepAlive = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper(value: $session.trackOffset, in: -5...5, step: 0.1) {
                        Text("Timing: \(String(format: "%+.1f", session.trackOffset)) s")
                    }
                    .disabled(session.track == nil)
                } header: {
                    Text("This song")
                } footer: {
                    Text("If the lyrics for this song are late, go positive. If they're early, go negative. Saved for this song only.")
                }

                Section {
                    VStack(alignment: .leading) {
                        Text("Show lines early by \(String(format: "%.2f", lead)) s")
                        Slider(value: $lead, in: 0...0.6, step: 0.05)
                    }
                    Toggle("Keep running when phone is locked", isOn: $keepAlive)
                } header: {
                    Text("All songs")
                } footer: {
                    Text("Keeping it running uses background location (nothing is stored or sent) so CarPlay lyrics keep updating while your phone is locked. It uses more battery, so keep the phone charging. Changes apply the next time you start Car Mode.")
                }

                Section {
                    Button("Clear saved lyrics") { session.clearCache() }
                    Button("Sign out of Spotify", role: .destructive) {
                        session.stop()
                        auth.signOut()
                        dismiss()
                    }
                }

                Section {
                    Text("Lyrics come from LRCLIB (lrclib.net), a free, community-made lyrics library. Playback info comes from the Spotify Web API.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
