//
//  NotchApp.swift
//
//  Entry point and window lifecycle.
//
//  The SwiftUI `App` owns no windows of its own — it exists only to host a
//  MenuBarExtra and install the AppDelegate. The notch window is created and
//  positioned imperatively, because SwiftUI's window scenes give you no control
//  over level, collection behaviour, or activation policy.
//

import AppKit
import SwiftUI

@main
struct NotchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("Notch", systemImage: "sparkle") {
            Button("Toggle") {
                Task { @MainActor in appDelegate.toggle() }
            }
            .keyboardShortcut("t")

            Divider()

            #if DEBUG
            // Synthetic states, pushed straight into the real notch. No
            // fixture, no network — the fastest way to look at a layout on the
            // actual hardware. Debug-only so a release build cannot show
            // invented lap times.
            Menu("Demo state") {
                ForEach(QualifyingState.previewAll, id: \.name) { item in
                    Button(item.name) {
                        Task { @MainActor in appDelegate.demo(item.state) }
                    }
                }
                Divider()
                Button("Dormant") {
                    Task { @MainActor in appDelegate.demo(nil) }
                }
            }
            #endif

            // Replay controls. The next qualifying session is weeks away, so
            // this is how the live states are actually exercised against real
            // data. "Q1 finish" drops you 90 seconds from the flag, which is
            // the only part of the session where the layout is under real
            // pressure.
            Button("Replay from Q1 start") {
                Task { @MainActor in appDelegate.startReplay(phase: .q1) }
            }
            Button("Replay Q1 finish") {
                Task { @MainActor in appDelegate.startReplay(phase: .q1, lastSeconds: 90) }
            }
            Button("Replay from Q3 start") {
                Task { @MainActor in appDelegate.startReplay(phase: .q3) }
            }
            Button("Stop replay") {
                Task { @MainActor in appDelegate.stopReplay() }
            }

            Divider()

            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {

    private var window: NotchWindow?
    private var viewModel: NotchViewModel?

    /// The Grid Atlas export. Loaded once — it is a static build resource, and
    /// the countdown inside it is computed from `Date.now`, not from load time.
    private let data = NotchData.load()

    /// Owns whichever session feed is attached.
    private let director = SessionDirector()

    /// Snapshot of the display configuration, used to detect real changes.
    /// `didChangeScreenParametersNotification` fires for plenty of things that
    /// are not layout changes, so diff before tearing anything down.
    private var previousScreens: [CGRect] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        buildWindow()
        previousScreens = NSScreen.screens.map(\.frame)
    }

    func applicationWillTerminate(_ notification: Notification) {
        NotificationCenter.default.removeObserver(self)
        teardownWindow()
    }

    /// Keep running with no visible windows.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // MARK: - Window lifecycle

    private func buildWindow() {
        guard let screen = targetScreen() else { return }

        let vm = NotchViewModel(screenUUID: screen.displayUUID)

        #if DEBUG
        // Tapping the island steps through the synthetic states. Stop any
        // replay first, or its next tick overwrites the selection.
        vm.onEnterDemo = { [weak self] in self?.director.detach() }
        #endif

        let window = NotchWindow(
            content: NotchContentView(data: data).environmentObject(vm)
        )

        window.position(on: screen)
        window.orderFrontRegardless()

        self.viewModel = vm
        self.window = window
    }

    private func teardownWindow() {
        window?.close()
        window = nil
        viewModel = nil
    }

    /// Prefer a screen with a real notch; otherwise the main screen.
    private func targetScreen() -> NSScreen? {
        NSScreen.screens.first(where: \.hasPhysicalNotch) ?? NSScreen.main
    }

    func toggle() {
        viewModel?.toggle()
    }

    // MARK: - Session feed

    /// Play the bundled fixture back into the notch.
    ///
    /// - Parameters:
    ///   - phase: which segment to begin at.
    ///   - lastSeconds: if set, begin this many seconds before that phase's
    ///     scheduled end instead of at its start.
    func startReplay(phase: QualifyingPhase, lastSeconds: TimeInterval? = nil) {
        guard let feed = ReplayFeed.bundled() else { return }

        // Phase durations differ between segments, so the cue point is taken
        // from the recording rather than assumed.
        feed.seek(to: feed.beginning(of: phase, lastSeconds: lastSeconds))

        director.attach(feed) { [weak self] notchPhase in
            self?.viewModel?.apply(notchPhase)
        }
    }

    func stopReplay() {
        director.detach()
        viewModel?.apply(.dormant)
    }

    /// Push a synthetic state into the notch. Detaches any running feed first,
    /// so a replay does not overwrite the demo on its next tick.
    ///
    /// Pass nil to return to dormant.
    func demo(_ state: QualifyingState?) {
        director.detach()
        viewModel?.apply(state.map(NotchPhase.live) ?? .dormant)
    }

    // MARK: - Display reconfiguration

    @objc private func screenParametersChanged() {
        let current = NSScreen.screens.map(\.frame)
        guard current != previousScreens else { return }
        previousScreens = current

        // Rebuild rather than reposition. NSScreen instances are replaced on
        // reconfiguration and a window can end up orphaned on a display that
        // no longer exists; recreating is cheap and avoids a class of bugs
        // that are miserable to reproduce.
        teardownWindow()
        buildWindow()
    }
}
