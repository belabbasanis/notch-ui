//
//  NotchMenu.swift
//
//  Shared menu for the menu-bar extra and the notch right-click menu.
//

import AppKit
import SwiftUI

/// Commands surfaced in the menu bar and on the notch itself.
@MainActor
struct NotchMenuContent: View {
    let delegate: AppDelegate

    var body: some View {
        Button("Toggle") {
            delegate.toggle()
        }
        .keyboardShortcut("t")

        Divider()

        #if DEBUG
        Menu("Demo state") {
            ForEach(SessionState.previewAll, id: \.name) { item in
                Button(item.name) {
                    delegate.demo(item.state)
                }
            }
            Divider()
            Button("Dormant") {
                delegate.demo(nil)
            }
        }
        #endif

        Button("Replay from Q1 start") {
            delegate.startReplay(phase: .q1)
        }
        Button("Replay Q1 finish") {
            delegate.startReplay(phase: .q1, lastSeconds: 90)
        }
        Button("Replay from Q3 start") {
            delegate.startReplay(phase: .q3)
        }
        Button("Stop replay") {
            delegate.stopReplay()
        }

        Divider()

        Button("Sign in to OpenF1…") {
            Task { await delegate.signInOpenF1() }
        }
        Button("Sign out of OpenF1") {
            delegate.signOutOpenF1()
        }

        Button("Start live") {
            Task { await delegate.startLive(manual: true) }
        }
        Button("Stop live") {
            delegate.stopLive()
        }

        #if DEBUG
        Button("Live (historical Zandvoort 9916)") {
            delegate.startHistoricalLive()
        }
        #endif

        Divider()

        Button("Quit") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}

extension AppDelegate {
    /// Resolved from `NSApplication.shared.delegate` for views that cannot
    /// receive the delegate through SwiftUI's environment.
    static var current: AppDelegate? {
        NSApplication.shared.delegate as? AppDelegate
    }
}
