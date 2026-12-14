import SwiftUI
import AutoEQImporter

/// Search AutoEQ by headphone name and add a preset in one click.
/// Shown in place of the main panel content.
struct AutoEQBrowserView: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject var model: AutoEQBrowserModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button("Back", systemImage: "chevron.left") {
                    withAnimation(.smooth) { state.isBrowsingAutoEQ = false }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .keyboardShortcut(.cancelAction)

                Text("Browse AutoEQ")
                    .font(.title3.weight(.semibold))
                Spacer()
                if model.isLoadingIndex {
                    ProgressView().controlSize(.small)
                }
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Headphone model, e.g. HD 650", text: $model.query)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .onSubmit {
                        if let first = model.results.first { pick(first) }
                    }
                if !model.query.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { model.query = "" }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .glassEffect(.regular, in: .capsule)

            content
                .frame(height: 300)

            if let error = model.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Text("Presets from the AutoEQ project. Several entries for one model are different measurements; the first one is usually best.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear {
            model.prepare()
            searchFocused = true
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.query.trimmingCharacters(in: .whitespaces).isEmpty {
            placeholder("Type a headphone or earbud name.", systemImage: "headphones")
        } else if model.results.isEmpty && !model.isLoadingIndex {
            placeholder("No matches for \u{201C}\(model.query)\u{201D}.", systemImage: "questionmark.circle")
        } else {
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(model.results) { entry in
                        ResultRow(
                            entry: entry,
                            isDownloading: model.downloading == entry,
                            isSaved: isSaved(entry)
                        ) { pick(entry) }
                        .disabled(model.downloading != nil)
                    }
                }
            }
            .scrollIndicators(.automatic)
        }
    }

    private func placeholder(_ text: String, systemImage: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.title)
                .foregroundStyle(.tertiary)
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func isSaved(_ entry: AutoEQEntry) -> Bool {
        state.presets.contains { $0.origin == .autoEQ && $0.name == entry.name && $0.source == entry.source }
    }

    private func pick(_ entry: AutoEQEntry) {
        Task {
            guard let preset = await model.download(entry) else { return }
            state.addAndSelect(preset)
            withAnimation(.smooth) { state.isBrowsingAutoEQ = false }
        }
    }
}

private struct ResultRow: View {
    let entry: AutoEQEntry
    let isDownloading: Bool
    let isSaved: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.name)
                        .lineLimit(1)
                    Text([entry.source, entry.rig].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if isDownloading {
                    ProgressView().controlSize(.small)
                } else if isSaved {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .help("Already in your presets")
                } else {
                    Image(systemName: "plus.circle")
                        .foregroundStyle(isHovered ? .primary : .secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .contentShape(.rect)
            .background(isHovered ? AnyShapeStyle(.fill.tertiary) : AnyShapeStyle(.clear),
                        in: .rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
