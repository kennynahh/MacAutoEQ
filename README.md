# MenuBarEQ (prototype)

A SwiftUI menu bar app (MenuBarExtra, no Dock icon) that applies AutoEQ
presets to everything playing on a selected output device.

## Run it

Needs macOS 26 and Xcode 26 (`xcrun --show-sdk-version` should print 26.x).

**Recommended: build the .app** so macOS asks for audio permission in
MenuBarEQ's own name:

    cd MenuBarEQ
    ./scripts/build-app.sh
    open build/MenuBarEQ.app

Quick dev loop (permission gets attributed to Terminal or Xcode instead):

    swift run
    swift test                     # parser, filter math, AutoEQ index tests (offline)
    AUTOEQ_LIVE=1 swift test       # also hits AutoEQ on GitHub once

Engine logs:

    log stream --predicate 'subsystem == "MenuBarEQ"'

## First run

1. Turn the Equalizer switch on. macOS asks to allow **System Audio
   Recording**. Allow it.
2. If you allowed it but hear **nothing**, check System Settings > Privacy &
   Security > Screen & System Audio Recording and make sure MenuBarEQ (or
   Terminal/Xcode for `swift run`) is on under "System Audio Recording Only",
   then toggle EQ off and on. While the EQ is on, the original sound is muted
   and replaced by the EQ'd copy, so if capture is blocked you get silence.
3. Turning the switch off restores normal audio right away.

Easy check that it works: import an AutoEQ preset, play music, and flip the
switch. Or make a test preset with one big filter, e.g. a file containing
`Preamp: -12 dB` and `Filter 1: ON LSC Fc 100 Hz Gain 12 dB Q 0.7`.

## How the engine works

`TapEQEngine.swift`:

1. Creates a Core Audio **process tap** of all apps except MenuBarEQ, scoped
   to the chosen output device, with `mutedWhenTapped` so the original sound
   stops while we're reading it.
2. Builds a private **aggregate device** = the real output + the tap.
3. In the aggregate's IOProc, applies the AutoEQ **preamp + biquad filters**
   (`EQProcessor.swift`, Audio EQ Cookbook formulas) and writes the result to
   the device.

Preset changes are applied live without restarting audio. A sample-rate change
rebuilds the tap. Unplugging the device turns the EQ off and shows an error.

## Releasing

See [RELEASING.md](RELEASING.md). Short version: `./scripts/release.sh 1.0.0`,
then upload `release/MenuBarEQ-1.0.0.zip` to a new GitHub release.

## What's in it

| File | What it does |
|---|---|
| `MenuBarEQApp.swift` | MenuBarExtra scene, hides Dock icon |
| `MenuContentView.swift` | Liquid Glass UI: switch, preset and output menus, import |
| `AppState.swift` | Selections, preset list, import, device hot-plug |
| `EQModels.swift` | Preset/band model + AutoEQ ParametricEQ.txt parser |
| `AudioDevices.swift` | Lists output devices |
| `CoreAudioSupport.swift` | Core Audio helpers and errors |
| `EQProcessor.swift` | Real-time-safe preamp + biquad cascade |
| `TapEQEngine.swift` | Tap + aggregate device + IOProc |
| `EQEngine.swift` | Engine protocol, plus a logging stub for UI work |
| `AutoEQBrowserModel.swift` / `AutoEQBrowserView.swift` | Browse AutoEQ: search by headphone name, one click to add |
| `ToneControls.swift` | 3-band tone EQ (low shelf, mid peak, high shelf) stacked on the preset |
| `PresetStore.swift` | Saves presets and choices between launches |
| `Sources/AutoEQImporter/` | AutoEQ index search + ParametricEQ.txt download and parsing |

## Known gaps and guesses to test

- **Per-device settings:** on/off, preset and tone are saved for each output
  device. With Output set to **Automatic**, the EQ follows the Mac's current
  output and loads that device's settings when it changes (e.g. headphones
  connect). Picking a specific device pins it instead. New devices start with
  the EQ off.
- **Tone section (guesses):** bass shelf at 100 Hz, mid bell at 1 kHz
  (Q 0.7), treble shelf at 8 kHz, ±12 dB each. It runs after the preset's
  filters. The output level drops by the largest tone boost so it can't clip.

- **Not built in the cloud.** There's no Swift compiler there, so the first
  compile is on your Mac. Send any errors and I'll fix them.
- **Headsets with a mic (AirPods).** The aggregate device includes the
  headphones' mic stream. The code turns that stream off so the mic shouldn't
  open (which would switch Bluetooth headphones into low-quality call mode).
  Please check that the orange mic dot does **not** appear.
- **Conflicts:** if SoundSource or another tap-based EQ is running on the same
  device, starting may hang or fail.
- **Latency:** expected about one audio buffer (a few ms), plus Bluetooth delay.
- **Saved between launches:** your presets go in
  `~/Library/Application Support/MenuBarEQ/presets.json`; per-device
  settings in UserDefaults. The previous single global setting is carried
  over to the device it was used on.
- **Stereo only:** surround outputs get L/R on the first two channels.
- **Browse AutoEQ** reads AutoEQ's results from GitHub (`master` branch). The
  list (~9,000 models) is downloaded once per launch and kept in memory only.
  When a model has several measurements, oratory1990 is listed first, then
  crinacle, then others.
