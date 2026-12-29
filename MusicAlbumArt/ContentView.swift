import SwiftUI

/// The phone screen: today's album, artwork, Play, Skip, Connect/Disconnect.
struct ContentView: View {
    @State private var store = AppStore()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Text("Today's album")
                        .foregroundStyle(.secondary)

                    if store.isLoading {
                        ProgressView()
                            .accessibilityLabel("Loading today's album")
                    }

                    if let album = store.album {
                        artwork(for: album)

                        VStack(spacing: 4) {
                            Text(album.title)
                                .font(.headline)
                                .multilineTextAlignment(.center)
                            Text(album.artist)
                                .multilineTextAlignment(.center)
                            Text(meta(for: album))
                                .foregroundStyle(.secondary)
                        }

                        if store.poolSize > 0 {
                            Text(
                                "Day \(store.cycleDay) of \(store.poolSize) saved albums"
                            )
                            .foregroundStyle(.secondary)
                        }
                    }

                    if !store.message.isEmpty {
                        Text(store.message)
                            .multilineTextAlignment(.center)
                    }

                    if store.album != nil {
                        Button("Play in Spotify") {
                            Task { await store.play() }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(store.isBusy)

                        Button("Skip this album") {
                            Task { await store.skip() }
                        }
                        .buttonStyle(.bordered)
                        .disabled(store.isBusy)
                    }

                    if !store.playMessage.isEmpty {
                        Text(store.playMessage)
                            .multilineTextAlignment(.center)
                    }
                    if !store.problem.isEmpty {
                        Text(store.problem)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                    }

                    if store.isConnected {
                        Text("Connected to Spotify.")
                            .foregroundStyle(.secondary)
                        Button("Disconnect Spotify") {
                            Task { await store.disconnect() }
                        }
                        .disabled(store.isBusy)
                    } else {
                        Button("Connect Spotify") {
                            Task { await store.connect() }
                        }
                        .disabled(store.isBusy)
                    }
                }
                .frame(maxWidth: 560)
                .padding(16)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Music Album Art")
        }
        .task {
            await store.load()
            // Roll over at local midnight if the screen stays open.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                await store.refreshIfDayChanged()
            }
        }
    }

    @ViewBuilder
    private func artwork(for album: Album) -> some View {
        if let url = URL(string: album.artworkURL), !album.artworkURL.isEmpty {
            AsyncImage(url: url) { image in
                image.resizable().scaledToFit()
            } placeholder: {
                placeholderArtwork
            }
            .frame(width: 280, height: 280)
            .accessibilityLabel("Album artwork for \(album.title)")
        } else {
            placeholderArtwork
                .accessibilityLabel("Album artwork placeholder")
        }
    }

    private var placeholderArtwork: some View {
        Image(systemName: "play.fill")
            .font(.system(size: 64))
            .foregroundStyle(.secondary)
            .frame(width: 280, height: 280)
            .background(Color.secondary.opacity(0.12))
    }

    private func meta(for album: Album) -> String {
        guard album.trackCount > 0 else { return album.year }
        let tracks = album.trackCount == 1
            ? "1 track" : "\(album.trackCount) tracks"
        return album.year.isEmpty ? tracks : "\(album.year) · \(tracks)"
    }
}

#Preview {
    ContentView()
}
