//
//  OpenF1SignIn.swift
//
//  In-island sign-in. Fields live here because NSAlert on a non-activating
//  agent panel never becomes visible.
//

import AppKit
import SwiftUI

@MainActor
enum OpenF1SignInPresenter {

    static func prompt() -> (username: String, password: String)? {
        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.messageText = "Sign in to OpenF1"
        alert.informativeText = "Use your OpenF1 account. The token is stored only on this Mac."
        alert.addButton(withTitle: "Sign In")
        alert.addButton(withTitle: "Cancel")

        let username = NSTextField(frame: NSRect(x: 0, y: 28, width: 280, height: 24))
        username.placeholderString = "Username"

        let password = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        password.placeholderString = "Password"

        let stack = NSStackView(frame: NSRect(x: 0, y: 0, width: 280, height: 56))
        stack.orientation = .vertical
        stack.spacing = 8
        stack.addArrangedSubview(username)
        stack.addArrangedSubview(password)
        alert.accessoryView = stack

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }

        let name = username.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = password.stringValue
        guard !name.isEmpty, !secret.isEmpty else { return nil }
        return (name, secret)
    }
}

/// First-hover card inside the expanded island.
struct OpenF1SignInPanel: View {
    @State private var username = ""
    @State private var password = ""
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        VStack(spacing: 10) {
            Text("OPENF1")
                .font(F1Theme.mono(9, .semibold))
                .tracking(1.2)
                .foregroundStyle(F1Theme.f1)

            Text("Sign in for live timing")
                .font(F1Theme.ui(16, .semibold))
                .foregroundStyle(F1Theme.ink)

            Text("OpenF1 email and password. Not your Mac login.")
                .font(F1Theme.ui(11))
                .foregroundStyle(F1Theme.inkMuted)
                .multilineTextAlignment(.center)

            field(placeholder: "Username", text: $username, secure: false)
            field(placeholder: "Password", text: $password, secure: true)

            if let error {
                Text(error)
                    .font(F1Theme.ui(10, .medium))
                    .foregroundStyle(F1Theme.f1)
                    .multilineTextAlignment(.center)
            }

            Button(action: submit) {
                Text(busy ? "Signing in…" : "Sign in")
                    .font(F1Theme.ui(13, .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(F1Theme.f1, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(busy || username.isEmpty || password.isEmpty)
            .opacity(busy || username.isEmpty || password.isEmpty ? 0.55 : 1)
        }
        .padding(.horizontal, 28)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .onAppear {
            NSApp.activate(ignoringOtherApps: true)
            AppDelegate.current?.focusNotch()
        }
    }

    private func field(placeholder: String, text: Binding<String>, secure: Bool) -> some View {
        Group {
            if secure {
                SecureField(placeholder, text: text)
            } else {
                TextField(placeholder, text: text)
            }
        }
        .textFieldStyle(.plain)
        .font(F1Theme.ui(13))
        .foregroundStyle(F1Theme.ink)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
        )
    }

    private func submit() {
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !password.isEmpty else { return }

        busy = true
        error = nil

        Task {
            do {
                try await OpenF1Auth.shared.signIn(username: name, password: password)
                password = ""
                await AppDelegate.current?.startLive(silent: true)
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
        }
    }
}
