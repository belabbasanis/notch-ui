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
        MenuBarExtra("IslandF1", systemImage: "flag.checkered.2.crossed") {
            NotchMenuContent(delegate: appDelegate)
        }
        .menuBarExtraStyle(.menu)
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

    /// True while a live (not replay) feed is attached.
    private(set) var isLiveAttached = false

    /// Set when the user started live from a menu rather than the schedule.
    /// Auto-arm leaves those alone — a manual "Start live" outside a window is
    /// a deliberate act, not something to tidy away a minute later.
    private var isManualLive = false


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
        Task { @MainActor [weak self] in
            await OpenF1Auth.shared.restoreSession()
            self?.attachWeekend()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        director.detach()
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

    /// Give the notch keyboard focus. Only the sign-in form asks for this.
    func focusNotch() {
        NSApp.activate(ignoringOtherApps: true)
        window?.acceptsKey = true
        window?.makeKey()
    }

    /// Drop keyboard focus once the form is gone, so ordinary clicks on the
    /// island stop making the panel key and flickering the glass.
    func releaseNotchFocus() {
        window?.relinquishKey()
    }

    /// Whether a window-local point lands on the morphing island, not the
    /// empty canvas around it.
    func islandContains(windowPoint: NSPoint) -> Bool {
        guard let vm = viewModel, let window else { return false }
        let size = vm.size
        let bounds = window.contentView?.bounds ?? window.frame
        let island = NSRect(
            x: (bounds.width - size.width) / 2,
            y: bounds.height - size.height,
            width: size.width,
            height: size.height
        )
        return island.contains(windowPoint)
    }

    // MARK: - Session feed

    /// The default attachment, and what every "stop" returns to.
    ///
    /// `WeekendFeed` supervises the whole weekend rather than one session: it
    /// attaches live timing while a session runs, holds the last finished
    /// session's classification in between, and only reports dormant outside
    /// the weekend entirely. Nothing here needs to poll a schedule any more —
    /// that decision moved into the feed, where the OpenF1 calendar is.
    func attachWeekend() {
        isLiveAttached = false
        isManualLive = false
        director.attach(WeekendFeed(season: data.season, race: data.race)) {
            [weak self] phase in
            self?.viewModel?.apply(phase)
        }
    }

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

        director.detach()
        isLiveAttached = false
        isManualLive = false

        director.attach(feed) { [weak self] notchPhase in
            self?.viewModel?.apply(notchPhase)
        }
    }

    func stopReplay() {
        attachWeekend()
    }

    // MARK: - Live feed

    func startLive(silent: Bool = false, manual: Bool = false) async {
        if isLiveAttached { return }
        isManualLive = manual

        do {
            let feed = try await LiveFeed.resolve(season: data.season, race: data.race)
            attachLive(feed)
        } catch {
            logLiveError(error)
            if !silent { presentError(error) }
        }
    }

    func startHistoricalLive() {
        guard !isLiveAttached else { return }
        isManualLive = true
        attachLive(.historical())
    }

    func stopLive() {
        guard isLiveAttached else { return }
        attachWeekend()
    }

    private func attachLive(_ feed: LiveFeed) {
        director.detach()
        isLiveAttached = true

        feed.onDetached = { [weak self] in
            self?.isLiveAttached = false
            self?.isManualLive = false
        }

        director.attach(feed) { [weak self] notchPhase in
            self?.viewModel?.apply(notchPhase)
        }
    }

    func signInOpenF1() async {
        NSApp.activate(ignoringOtherApps: true)
        guard let credentials = OpenF1SignInPresenter.prompt() else { return }

        do {
            try await OpenF1Auth.shared.signIn(
                username: credentials.username,
                password: credentials.password
            )
            // Re-attach rather than force a live feed: the weekend feed will
            // pick a session up on its next pass now that the token entitles
            // us to one, and will keep showing results if none is running.
            attachWeekend()
        } catch {
            presentError(error)
        }
    }

    func signOutOpenF1() {
        OpenF1Auth.shared.signOut()
        attachWeekend()
    }

    /// AppKit menu — SwiftUI `.contextMenu` does not fire on this panel.
    func popNotchMenu(with event: NSEvent) {
        guard let view = window?.contentView else { return }

        let menu = NSMenu()
        menu.addItem(menuItem("Sign in to OpenF1…", #selector(menuSignIn)))
        menu.addItem(menuItem("Sign out of OpenF1", #selector(menuSignOut)))
        menu.addItem(.separator())
        menu.addItem(menuItem("Start live", #selector(menuStartLive)))
        menu.addItem(menuItem("Stop live", #selector(menuStopLive)))
        #if DEBUG
        menu.addItem(menuItem("Live (historical Zandvoort 9916)", #selector(menuHistorical)))
        #endif
        menu.addItem(.separator())
        menu.addItem(menuItem("Replay from Q1 start", #selector(menuReplayQ1)))
        menu.addItem(menuItem("Replay Q1 finish", #selector(menuReplayQ1Finish)))
        menu.addItem(menuItem("Stop replay", #selector(menuStopReplay)))
        menu.addItem(.separator())
        menu.addItem(menuItem("Quit", #selector(menuQuit)))

        menu.popUp(
            positioning: nil,
            at: view.convert(event.locationInWindow, from: nil),
            in: view
        )
    }

    private func menuItem(_ title: String, _ selector: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func menuSignIn() { Task { await signInOpenF1() } }
    @objc private func menuSignOut() { signOutOpenF1() }
    @objc private func menuStartLive() { Task { await startLive(manual: true) } }
    @objc private func menuStopLive() { stopLive() }
    @objc private func menuHistorical() { startHistoricalLive() }
    @objc private func menuReplayQ1() { startReplay(phase: .q1) }
    @objc private func menuReplayQ1Finish() { startReplay(phase: .q1, lastSeconds: 90) }
    @objc private func menuStopReplay() { stopReplay() }
    @objc private func menuQuit() { NSApplication.shared.terminate(nil) }

    private func logLiveError(_ error: Error) {
        NSLog("IslandF1 live: \(error.localizedDescription)")
    }

    private func presentError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "OpenF1"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }

    /// Push a synthetic state into the notch. Detaches any running feed first,
    /// so a replay does not overwrite the demo on its next tick.
    ///
    /// Pass nil to return to dormant.
    func demo(_ state: SessionState?) {
        guard let state else {
            attachWeekend()
            return
        }
        director.detach()
        isLiveAttached = false
        isManualLive = false
        viewModel?.apply(.live(state))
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
