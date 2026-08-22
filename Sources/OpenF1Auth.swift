//
//  OpenF1Auth.swift
//
//  OAuth2 for OpenF1 live data. Username, password and the current token are
//  stored in Application Support on this Mac so a debug rebuild does not
//  re-prompt. Nothing here goes in the git repo.
//
//  Source: https://openf1.org/auth.html
//

import Combine
import Foundation
import os

private let log = Logger(subsystem: "island-f1", category: "openf1-auth")

enum OpenF1AuthError: LocalizedError {
    case invalidCredentials
    case network(String)

    var errorDescription: String? {
        switch self {
        case .invalidCredentials:
            return "OpenF1 sign-in failed — check username and password."
        case .network(let detail):
            return detail
        }
    }
}

@MainActor
final class OpenF1Auth: ObservableObject {

    static let shared = OpenF1Auth()

    @Published private(set) var isSignedIn = false

    private var accessToken: String?
    private var expiresAt: Date?
    private var username: String?
    private var password: String?

    private init() {
        if let stored = CredentialStore.load() {
            username = stored.username
            password = stored.password
            accessToken = stored.token
            expiresAt = stored.expiryDate
            // Credentials on disk count as signed in — refresh happens in
            // restoreSession() before the weekend feed attaches.
            isSignedIn = stored.password != nil
        }
    }

    /// Refresh an expired token from the stored password. Call once at launch.
    func restoreSession() async {
        guard let username, let password else { return }

        if let accessToken, !isExpiringSoon {
            isSignedIn = true
            return
        }

        do {
            try await signIn(username: username, password: password)
        } catch {
            log.error("Silent restore failed: \(error.localizedDescription)")
            isSignedIn = false
        }
    }

    func bearerToken() async throws -> String? {
        if let accessToken, !isExpiringSoon {
            return accessToken
        }
        if let username, let password {
            try await signIn(username: username, password: password)
            return accessToken
        }
        return accessToken
    }

    func signIn(username: String, password: String) async throws {
        let token = try await fetchToken(username: username, password: password)
        apply(token: token.accessToken, expiresIn: token.expiresIn, username: username)
        self.password = password
        isSignedIn = true
        CredentialStore.save(
            username: username,
            password: password,
            token: token.accessToken,
            expiresAt: expiresAt
        )
        log.info("OpenF1 sign-in succeeded")
    }

    func signOut() {
        accessToken = nil
        expiresAt = nil
        username = nil
        password = nil
        isSignedIn = false
        CredentialStore.clear()
        log.info("OpenF1 signed out")
    }

    func handleUnauthorized() {
        accessToken = nil
        expiresAt = nil
        CredentialStore.clearTokenKeepingPassword()
        log.notice("OpenF1 token cleared after 401")
    }

    // MARK: - Token exchange

    private struct TokenResponse: Decodable {
        let access_token: String
        let expires_in: Int

        enum CodingKeys: String, CodingKey {
            case access_token, expires_in
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            access_token = try c.decode(String.self, forKey: .access_token)
            if let value = try? c.decode(Int.self, forKey: .expires_in) {
                expires_in = value
            } else if let raw = try? c.decode(String.self, forKey: .expires_in),
                      let value = Int(raw) {
                expires_in = value
            } else {
                expires_in = 3600
            }
        }
    }

    private func fetchToken(username: String, password: String) async throws -> (accessToken: String, expiresIn: Int) {
        var request = URLRequest(url: URL(string: "https://api.openf1.org/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = formBody(["username": username, "password": password])

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw OpenF1AuthError.network("No HTTP response")
        }

        switch http.statusCode {
        case 200:
            do {
                let decoded = try JSONDecoder().decode(TokenResponse.self, from: data)
                return (decoded.access_token, decoded.expires_in)
            } catch {
                let body = String(data: data, encoding: .utf8) ?? ""
                log.error("Token JSON mismatch: \(body.prefix(200), privacy: .public)")
                throw OpenF1AuthError.network("OpenF1 returned an unexpected token response.")
            }
        case 401, 403:
            throw OpenF1AuthError.invalidCredentials
        default:
            let body = String(data: data, encoding: .utf8) ?? ""
            throw OpenF1AuthError.network("Token request failed (\(http.statusCode)): \(body)")
        }
    }

    private func apply(token: String, expiresIn: Int, username: String) {
        accessToken = token
        expiresAt = Date().addingTimeInterval(TimeInterval(expiresIn))
        self.username = username
    }

    private var isExpiringSoon: Bool {
        guard let expiresAt else { return true }
        return expiresAt.timeIntervalSinceNow < 60
    }
}

// MARK: - Local credential file

/// ~/Library/Application Support/IslandF1/openf1-credentials.json
/// Mode 0600. Not Keychain — ad-hoc signed debug builds cannot own those items.
private enum CredentialStore {
    static var url: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("IslandF1", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("openf1-credentials.json")
    }

    struct Record: Codable {
        var username: String?
        var password: String?
        var token: String?
        var expiresAtEpoch: TimeInterval?

        var expiryDate: Date? {
            expiresAtEpoch.map { Date(timeIntervalSince1970: $0) }
        }
    }

    static func load() -> Record? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Record.self, from: data)
    }

    static func save(
        username: String?,
        password: String?,
        token: String?,
        expiresAt: Date?
    ) {
        let record = Record(
            username: username,
            password: password,
            token: token,
            expiresAtEpoch: expiresAt?.timeIntervalSince1970
        )
        guard let data = try? JSONEncoder().encode(record) else { return }
        try? data.write(to: url, options: [.atomic])
        try? FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: url.path
        )
    }

    static func clearTokenKeepingPassword() {
        guard let record = load() else { return }
        save(
            username: record.username,
            password: record.password,
            token: nil,
            expiresAt: nil
        )
    }

    static func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}

private func formBody(_ fields: [String: String]) -> Data {
    let encoded = fields.map { key, value in
        "\(key.formEncoded)=\(value.formEncoded)"
    }.joined(separator: "&")
    return Data(encoded.utf8)
}

private extension String {
    var formEncoded: String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._*")
        return addingPercentEncoding(withAllowedCharacters: allowed)?
            .replacingOccurrences(of: " ", with: "+") ?? self
    }
}
