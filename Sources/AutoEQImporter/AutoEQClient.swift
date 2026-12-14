import Foundation

/// Abstraction over the network so tests can inject canned responses.
public protocol HTTPFetching: Sendable {
    func fetchData(from url: URL) async throws -> Data
}

extension URLSession: HTTPFetching {
    public func fetchData(from url: URL) async throws -> Data {
        let (data, response) = try await self.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw AutoEQClientError.httpStatus(http.statusCode, url)
        }
        return data
    }
}

public enum AutoEQClientError: Error, Equatable {
    case httpStatus(Int, URL)
    case invalidURL(String)
    case notUTF8(URL)
}

/// Searches AutoEQ's published results and downloads parametric presets.
///
/// Data comes straight from the AutoEq GitHub repository via raw.githubusercontent.com:
///   - index:  results/INDEX.md
///   - preset: results/<source>/<rig/type>/<name>/<name> ParametricEQ.txt
///
/// GUESS: we read from the `master` branch. AutoEQ has kept results there for years, but
/// if the repo restructures we only need to change `baseURL`.
public actor AutoEQClient {
    public static let defaultBaseURL = URL(string: "https://raw.githubusercontent.com/jaakkopasanen/AutoEq/master/results/")!

    private let baseURL: URL
    private let fetcher: HTTPFetching
    private var cachedIndex: AutoEQIndex?

    public init(baseURL: URL = AutoEQClient.defaultBaseURL, fetcher: HTTPFetching = URLSession.shared) {
        self.baseURL = baseURL
        self.fetcher = fetcher
    }

    /// Downloads INDEX.md once per client and caches it in memory.
    /// Pass `refresh: true` to fetch it again.
    public func index(refresh: Bool = false) async throws -> AutoEQIndex {
        if !refresh, let cachedIndex { return cachedIndex }
        let url = baseURL.appendingPathComponent("INDEX.md")
        let text = try await fetchText(url)
        let index = AutoEQIndex(markdown: text)
        cachedIndex = index
        return index
    }

    /// Searches by headphone name, e.g. "HD 650" or "airpods pro".
    public func search(_ query: String, limit: Int = 50) async throws -> [AutoEQEntry] {
        try await index().search(query, limit: limit)
    }

    /// Downloads and parses the parametric EQ for one entry.
    public func parametricPreset(for entry: AutoEQEntry) async throws -> ParametricPreset {
        let url = try parametricURL(for: entry)
        return try ParametricEQParser.parse(try await fetchText(url))
    }

    /// The raw.githubusercontent.com URL of an entry's "<name> ParametricEQ.txt".
    /// The file is named after the folder, which is the last path component.
    public nonisolated func parametricURL(for entry: AutoEQEntry) throws -> URL {
        var components = entry.path.split(separator: "/").map(String.init)
        guard let folder = components.last else { throw AutoEQClientError.invalidURL(entry.path) }
        components.append("\(folder) ParametricEQ.txt")

        // Encode each component on its own so characters like '#', '?' and '%' in names are escaped.
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#%;")
        let encoded = try components.map { part -> String in
            guard let e = part.addingPercentEncoding(withAllowedCharacters: allowed) else {
                throw AutoEQClientError.invalidURL(entry.path)
            }
            return e
        }.joined(separator: "/")

        // Plain string join rather than URL(string:relativeTo:), so a ':' in a name can't be read as a scheme.
        let base = baseURL.absoluteString.hasSuffix("/") ? baseURL.absoluteString : baseURL.absoluteString + "/"
        guard let url = URL(string: base + encoded) else {
            throw AutoEQClientError.invalidURL(entry.path)
        }
        return url
    }

    private func fetchText(_ url: URL) async throws -> String {
        let data = try await fetcher.fetchData(from: url)
        guard let text = String(data: data, encoding: .utf8) else { throw AutoEQClientError.notUTF8(url) }
        return text
    }
}
