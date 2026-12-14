import Foundation
import AutoEQImporter

/// Search state for the AutoEQ browser. Downloads AutoEQ's index once per
/// launch (about 9,000 headphones), searches it locally as you type, and
/// downloads one ParametricEQ.txt when you pick a result.
@MainActor
final class AutoEQBrowserModel: ObservableObject {
    @Published var query = "" { didSet { scheduleSearch() } }
    @Published private(set) var results: [AutoEQEntry] = []
    @Published private(set) var isLoadingIndex = false
    @Published private(set) var downloading: AutoEQEntry?
    @Published var errorMessage: String?

    private let client = AutoEQClient()
    private var searchTask: Task<Void, Never>?

    /// Starts fetching the index as soon as the browser opens, so the first
    /// search is instant.
    func prepare() {
        guard !isLoadingIndex else { return }
        isLoadingIndex = true
        Task {
            defer { isLoadingIndex = false }
            do {
                _ = try await client.index()
                errorMessage = nil
                if !query.isEmpty { scheduleSearch() }
            } catch {
                errorMessage = "Couldn't load the AutoEQ list. Check your internet connection."
            }
        }
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        let text = query
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else {
            results = []
            return
        }
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(200))   // debounce typing
            guard !Task.isCancelled else { return }
            do {
                let hits = try await client.search(text, limit: 60)
                guard !Task.isCancelled else { return }
                results = hits
                errorMessage = nil
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = "Couldn't search AutoEQ. Check your internet connection."
            }
        }
    }

    /// Downloads and converts one result.
    func download(_ entry: AutoEQEntry) async -> EQPreset? {
        downloading = entry
        defer { downloading = nil }
        do {
            let parametric = try await client.parametricPreset(for: entry)
            errorMessage = nil
            return try EQPreset(parametric: parametric, name: entry.name, origin: .autoEQ, source: entry.source)
        } catch let error as LocalizedError where error.errorDescription != nil {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = "Couldn't download the preset for \(entry.name)."
        }
        return nil
    }
}

extension AutoEQEntry: @retroactive Identifiable {
    public var id: String { path }
}
