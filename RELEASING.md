# Releasing MenuBarEQ

You need a Mac with Xcode 26. Pick **one** path below: without or with an
Apple Developer account. The difference is what people see when they open
the app they downloaded.

| | Without a developer account (free) | With a developer account ($99/year) |
|---|---|---|
| Opening the app | macOS blocks it the first time. People approve it once in System Settings. | Opens normally, no warning. |
| Updates | macOS may ask for the audio permission again after each update. | The permission is kept across updates. |

## 1. Pick a version number

Use `1.0.0` for the first release. After that: `1.0.1` for fixes, `1.1.0` for
new features.

## 2. Build the release

### A. Without a developer account

    ./scripts/release.sh 1.0.0

### B. With a developer account (one-time setup first)

A1. In Xcode: **Settings > Accounts**, sign in with your Apple ID, select your
team, click **Manage Certificates…**, then **+ > Developer ID Application**.

A2. Create an app-specific password at [account.apple.com](https://account.apple.com)
(Sign-In and Security > App-Specific Passwords), then save it for the
notarization tool. Your Team ID is shown at
[developer.apple.com/account](https://developer.apple.com/account) under Membership.

    xcrun notarytool store-credentials "MenuBarEQ-notary" \
        --apple-id "you@example.com" --team-id "TEAMID"
    # it asks for the app-specific password

A3. Find your signing identity's exact name:

    security find-identity -v -p codesigning
    # look for: "Developer ID Application: Your Name (TEAMID)"

Then for each release:

    export DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)"
    export NOTARY_PROFILE="MenuBarEQ-notary"
    ./scripts/release.sh 1.0.0

The result is `release/MenuBarEQ-1.0.0.zip`.

## 3. Test it before publishing

Unzip it somewhere else (e.g. Downloads), open it, turn the EQ on, and check
you hear the change. If you ran `scripts/build-app.sh` before, quit that copy
first.

## 4. Publish on GitHub

1. Commit and push everything you want in the release.
2. Go to the repo on GitHub, then **Releases** (right sidebar) > **Draft a new release**.
3. **Choose a tag** > type `v1.0.0` > **Create new tag on publish**.
4. Title: `MenuBarEQ 1.0.0`.
5. Drag `release/MenuBarEQ-1.0.0.zip` into the attachments box.
6. Paste release notes (template below), then **Publish release**.

## Release notes template

    ## MenuBarEQ 1.0.0

    A menu bar equalizer for macOS with AutoEQ headphone presets.

    - Browse and apply AutoEQ presets for ~9,000 headphones
    - 3-band tone controls stacked on top of the preset
    - Remembers EQ settings per output device and switches automatically

    **Requires macOS 26 (Tahoe) or later.**

    ### Install
    1. Download `MenuBarEQ-1.0.0.zip`, unzip it, and move MenuBarEQ to Applications.
    2. Open it. It appears in the menu bar, not the Dock.
    3. Turn the EQ on and allow **System Audio Recording** when asked.

Add this to the Install steps **only for releases without a developer account**:

    If macOS says the app "can't be opened" or "Apple could not verify" it:
    open System Settings > Privacy & Security, scroll down, and click
    **Open Anyway** next to MenuBarEQ. You only need to do this once.
