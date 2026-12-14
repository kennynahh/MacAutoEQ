import SwiftUI
import AppKit

struct MenuContentView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        Group {
            if state.isBrowsingAutoEQ {
                AutoEQBrowserView(model: state.browser)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                mainPanel
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .padding(16)
        .frame(width: 340)
        .onAppear { state.refreshDevices() }
    }

    /// "Automatic" (follow the Mac's output) plus every output device.
    private var outputChoices: [OutputChoice] {
        let current = state.activeOutput?.name ?? "None"
        return [OutputChoice(id: OutputChoice.automaticID, label: "Auto · \(current)")]
            + state.outputs.map { OutputChoice(id: $0.uid, label: $0.name) }
    }

    private var mainPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            GlassEffectContainer(spacing: 10) {
                VStack(spacing: 10) {
                    SettingRow(title: "Preset", systemImage: "slider.vertical.3") {
                        GlassMenuPicker(
                            selection: $state.selectedPresetID,
                            items: state.presets,
                            id: \.id,
                            label: \.menuLabel
                        )
                    }

                    SettingRow(title: "Output", systemImage: "hifispeaker") {
                        GlassMenuPicker(
                            selection: Binding(
                                get: { state.followSystemOutput ? OutputChoice.automaticID : (state.activeOutputUID ?? "") },
                                set: { id in
                                    if id == OutputChoice.automaticID { state.followSystem() } else { state.pin(id) }
                                }
                            ),
                            items: outputChoices,
                            id: \.id,
                            label: \.label
                        )
                    }
                }
            }

            PresetSummary(preset: state.selectedPreset)

            ToneControlsView(tone: $state.tone)

            HStack(spacing: 8) {
                Button("Browse AutoEQ", systemImage: "magnifyingglass") {
                    withAnimation(.smooth) { state.isBrowsingAutoEQ = true }
                }
                .help("Search the AutoEQ database by headphone model")

                Button("Import…", systemImage: "square.and.arrow.down") {
                    state.importPresetFromFile()
                }
                .help("Import an AutoEQ ParametricEQ.txt file")

                Spacer()

                if state.selectedPreset.isUserPreset {
                    Button("Remove preset", systemImage: "trash") {
                        state.removeSelectedPreset()
                    }
                    .labelStyle(.iconOnly)
                    .help("Remove \(state.selectedPreset.name) from your presets")
                }
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)

            if let error = state.lastError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Divider().opacity(0.5)

            HStack {
                Button("Refresh", systemImage: "arrow.clockwise") { state.refreshDevices() }
                    .labelStyle(.iconOnly)
                    .help("Refresh output devices")
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Equalizer")
                    .font(.title3.weight(.semibold))
                Text(state.isEnabled ? "On · \(state.activeOutput?.name ?? "No output")" : "Off")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .contentTransition(.opacity)
            }
            Spacer()
            Toggle("Equalizer", isOn: $state.isEnabled.animation(.smooth))
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.large)
        }
    }
}

/// A label on the left and a control on the right, matching the grouped
/// rows in macOS 26 System Settings and Control Center.
private struct SettingRow<Control: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder var control: Control

    var body: some View {
        HStack {
            Label(title, systemImage: systemImage)
                .foregroundStyle(.secondary)
                .fixedSize()            // never truncate "Output"
                .layoutPriority(1)
            Spacer(minLength: 12)
            control
        }
    }
}

/// The newer pull-down look: a glass capsule button that opens a menu with a
/// checkmark on the current choice, in place of the old blue-chevron popup.
private struct GlassMenuPicker<Item, ID: Hashable>: View {
    @Binding var selection: ID
    let items: [Item]
    let id: KeyPath<Item, ID>
    let label: KeyPath<Item, String>

    private var currentLabel: String {
        items.first { $0[keyPath: id] == selection }?[keyPath: label] ?? "None"
    }

    var body: some View {
        Menu {
            Picker(selection: $selection) {
                ForEach(items.indices, id: \.self) { index in
                    Text(items[index][keyPath: label]).tag(items[index][keyPath: id])
                }
            } label: { EmptyView() }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 6) {
                Text(currentLabel)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: 190, alignment: .trailing)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .fixedSize(horizontal: false, vertical: true)   // long names truncate instead of pushing the label out
    }
}

private struct OutputChoice {
    static let automaticID = "automatic"
    let id: String
    let label: String
}

/// One-line summary of the preset; the filter list opens on click.
private struct PresetSummary: View {
    let preset: EQPreset
    @AppStorage("presetDetailsExpanded") private var isExpanded = false

    private var summary: String {
        var text = String(format: "Preamp %.1f dB · %d filters", preset.preamp, preset.bands.count)
        if let source = preset.source { text += " · \(source)" }
        return text
    }

    var body: some View {
        if preset.bands.isEmpty {
            Text("No filters (flat)")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    withAnimation(.smooth) { isExpanded.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        Text(summary)
                            .font(.caption)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(.secondary)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(isExpanded ? "Hide filters" : "Show filters")

                if isExpanded {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(preset.bands.enumerated()), id: \.offset) { _, band in
                            Text("\(band.type.rawValue)  \(Int(band.frequency)) Hz  \(band.gain, specifier: "%+.1f") dB  Q \(band.q, specifier: "%.2f")")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.leading, 16)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.fill.quaternary, in: .rect(cornerRadius: 12))
        }
    }
}
