import SwiftUI
import AppKit

@main
struct MenuBarEQApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var state = AppState()

    var body: some Scene {
        MenuBarExtra {
            MenuContentView()
                .environmentObject(state)
        } label: {
            // Icon changes with the on/off toggle so you can see state at a glance.
            Image(systemName: state.isEnabled ? "slider.vertical.3" : "speaker.wave.2")
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // No Dock icon, no app menu. When this becomes an Xcode app target,
        // set LSUIElement = YES in Info.plist instead and drop this line.
        NSApp.setActivationPolicy(.accessory)
    }
}
