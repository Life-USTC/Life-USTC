import Foundation

struct FeedCatalog: Decodable {
    struct Source: Decodable {
        let url: URL
        let locales: Locales
        let description: String?
        let icons: Icons?
        let color: String?

        struct Locales: Decodable {
            let zh: String
        }

        struct Icons: Decodable {
            let symbol: String?

            enum CodingKeys: String, CodingKey {
                case symbol = "sf-symbols"
            }
        }
    }

    let sources: [Source]

    static func load(from url: URL, session: URLSession) async throws -> [Source] {
        let data = try await session.feedData(from: url)
        let catalog = try JSONDecoder().decode(Self.self, from: data)
        var urls = Set<URL>()
        for source in catalog.sources {
            guard isWebURL(source.url), urls.insert(source.url).inserted,
                  !source.locales.zh.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw URLError(.cannotParseResponse)
            }
        }
        return catalog.sources
    }

    static func isWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return false }
        return url.host?.isEmpty == false
    }
}

extension URLSession {
    func feedData(from url: URL) async throws -> Data {
        let (data, response) = try await data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        try Task.checkCancellation()
        return data
    }
}
