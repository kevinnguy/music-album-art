import Foundation

/// The Spotify Web API calls the app makes: the saved-albums pool and the
/// playback fallback. Playback normally goes through App Remote
/// (`SpotifyRemote`); the Web API path covers builds/devices where App
/// Remote cannot connect.
struct SpotifyAPI: Sendable {
    enum APIError: LocalizedError {
        case http(Int)

        var errorDescription: String? {
            switch self {
            case .http(let status): "Spotify request failed (HTTP \(status))."
            }
        }
    }

    private struct SavedAlbumsPage: Decodable {
        struct Item: Decodable {
            var album: SpotifyAlbum?
        }
        var items: [Item]
        var next: String?
    }

    private struct SpotifyAlbum: Decodable {
        struct Artist: Decodable { var name: String }
        struct Image: Decodable { var url: String }

        var id: String
        var uri: String
        var name: String
        var artists: [Artist]
        var releaseDate: String?
        var totalTracks: Int?
        var images: [Image]?
        var albumType: String?

        enum CodingKeys: String, CodingKey {
            case id, uri, name, artists, images
            case releaseDate = "release_date"
            case totalTracks = "total_tracks"
            case albumType = "album_type"
        }

        var album: Album {
            Album(
                id: id,
                uri: uri,
                title: name,
                artist: artists.map(\.name).filter { !$0.isEmpty }
                    .joined(separator: ", "),
                year: String((releaseDate ?? "").prefix(4)),
                trackCount: totalTracks ?? 0,
                artworkURL: images?.first?.url ?? "",
                albumType: albumType ?? "")
        }
    }

    /// Every album saved in the library, following `GET /me/albums`
    /// pagination.
    func fetchSavedAlbums(accessToken: String) async throws -> [Album] {
        var albums: [Album] = []
        var nextURL: URL? = URL(
            string: "https://api.spotify.com/v1/me/albums?limit=50")
        while let url = nextURL {
            var request = URLRequest(url: url)
            request.setValue(
                "Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  http.statusCode == 200
            else {
                throw APIError.http(
                    (response as? HTTPURLResponse)?.statusCode ?? 0)
            }
            let page = try JSONDecoder().decode(SavedAlbumsPage.self, from: data)
            albums += page.items.compactMap { $0.album?.album }
            nextURL = page.next.flatMap(URL.init(string:))
        }
        return albums.filter { !$0.id.isEmpty }
    }

    /// Start playback on the active Spotify device (Premium; needs Spotify
    /// open on some device). Returns nil on success, or the message to show.
    func playViaWebAPI(accessToken: String, albumURI: String) async -> String? {
        var request = URLRequest(
            url: URL(string: "https://api.spotify.com/v1/me/player/play")!)
        request.httpMethod = "PUT"
        request.setValue(
            "Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(
            withJSONObject: ["context_uri": albumURI])
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return "Couldn't start playback. Is Spotify open?"
            }
            if (200..<300).contains(http.statusCode) { return nil }
            return http.statusCode == 404
                ? "No active Spotify device. Open Spotify on this phone, then tap Play again."
                : "Spotify refused playback (HTTP \(http.statusCode))."
        } catch {
            return "Couldn't start playback. Is Spotify open?"
        }
    }
}
