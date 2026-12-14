import SwiftUI

/// A 3-band tone EQ that stacks on top of the selected preset: bass shelf,
/// mid bell and treble shelf at fixed frequencies, one gain slider each.
struct ToneSettings: Codable, Equatable {
    struct Band: Codable, Equatable {
        var gain: Double = 0
    }

    var isEnabled = true
    var low = Band()
    var mid = Band()
    var high = Band()

    // GUESS: fixed centre frequencies, like a hi-fi tone stack.
    static let lowFrequency = 100.0
    static let midFrequency = 1_000.0
    static let highFrequency = 8_000.0
    static let shelfQ = 0.707
    static let midQ = 0.7   // wide, so one knob shapes the whole midrange

    static let gainRange: ClosedRange<Double> = -12...12
    static let `default` = ToneSettings()

    var isFlat: Bool { low.gain == 0 && mid.gain == 0 && high.gain == 0 }

    /// Always three bands, so turning the section on and off never changes the
    /// filter count (that would reset the filters and click). Off = 0 dB.
    var bands: [EQBand] {
        let g = isEnabled ? 1.0 : 0.0
        return [
            EQBand(type: .lowShelf, frequency: Self.lowFrequency, gain: low.gain * g, q: Self.shelfQ),
            EQBand(type: .peaking, frequency: Self.midFrequency, gain: mid.gain * g, q: Self.midQ),
            EQBand(type: .highShelf, frequency: Self.highFrequency, gain: high.gain * g, q: Self.shelfQ),
        ]
    }

    /// GUESS: automatic headroom. The preset's preamp already covers its own
    /// boosts, so lower the level by the largest boost here to avoid clipping.
    var headroom: Double {
        guard isEnabled else { return 0 }
        return -max(0, low.gain, mid.gain, high.gain)
    }
}

extension EQPreset {
    /// The preset with the tone bands added after its own filters.
    func stacked(with tone: ToneSettings) -> EQPreset {
        var result = self
        result.preamp += tone.headroom
        result.bands += tone.bands
        return result
    }
}

// MARK: - View

struct ToneControlsView: View {
    @Binding var tone: ToneSettings
    @AppStorage("toneExpanded") private var isExpanded = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                DisclosureLabel(title: "Tone", systemImage: "dial.medium", isExpanded: $isExpanded)

                Spacer()

                if !tone.isFlat {
                    Button("Reset", systemImage: "arrow.counterclockwise") {
                        withAnimation(.smooth) {
                            tone.low.gain = 0
                            tone.mid.gain = 0
                            tone.high.gain = 0
                        }
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .controlSize(.small)
                    .help("Set all three bands to 0 dB")
                }

                Toggle("Tone", isOn: $tone.isEnabled)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.mini)
                    .help("Stack these bands on top of the preset")
            }

            if isExpanded {
                HStack(spacing: 8) {
                    BandColumn(title: "Bass", frequency: ToneSettings.lowFrequency, gain: $tone.low.gain)
                    BandColumn(title: "Mid", frequency: ToneSettings.midFrequency, gain: $tone.mid.gain)
                    BandColumn(title: "Treble", frequency: ToneSettings.highFrequency, gain: $tone.high.gain)
                }
                .disabled(!tone.isEnabled)
                .opacity(tone.isEnabled ? 1 : 0.5)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

/// Chevron + label that expands or collapses a section.
struct DisclosureLabel: View {
    let title: String
    let systemImage: String
    @Binding var isExpanded: Bool

    var body: some View {
        Button {
            withAnimation(.smooth) { isExpanded.toggle() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                Label(title, systemImage: systemImage)
            }
            .foregroundStyle(.secondary)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private struct BandColumn: View {
    let title: String
    let frequency: Double
    @Binding var gain: Double

    var body: some View {
        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.caption.weight(.semibold))
                Spacer()
                Text(gain == 0 ? "0 dB" : String(format: "%+.1f", gain))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(gain == 0 ? .secondary : .primary)
            }

            // No `step:` here: a stepped Slider draws tick marks and a tall
            // thumb on macOS. Round to 0.5 dB in the binding instead.
            Slider(value: Binding(
                get: { gain },
                set: { gain = ($0 * 2).rounded() / 2 }
            ), in: ToneSettings.gainRange)
            .controlSize(.mini)

            Text(frequency >= 1_000 ? String(format: "%.0f kHz", frequency / 1_000) : String(format: "%.0f Hz", frequency))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .background(.fill.quaternary, in: .rect(cornerRadius: 12))
    }
}
