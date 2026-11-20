import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class AppState {
    private(set) var session: JellyfinSession?
    private(set) var isRestoringSession = true
    private(set) var libraries: [JellyfinItem] = []
    var errorMessage: String?

    private let credentialStore = CredentialStore()

    init() {
        do {
            session = try credentialStore.load()
        } catch {
            errorMessage = error.localizedDescription
        }
        isRestoringSession = false
    }

    var client: JellyfinClient? {
        session.map { JellyfinClient(session: $0) }
    }

    func signIn(server: String, username: String, password: String) async throws {
        guard let serverURL = JellyfinURL.normalizedServerURL(from: server) else {
            throw JellyfinClientError.invalidServerURL
        }
        let deviceID = UserDefaults.standard.string(forKey: "easyfin.deviceIdentifier") ?? UUID().uuidString
        UserDefaults.standard.set(deviceID, forKey: "easyfin.deviceIdentifier")
        let newSession = try await JellyfinClient.signIn(
            serverURL: serverURL,
            username: username,
            password: password,
            deviceID: deviceID
        )
        try credentialStore.save(newSession)
        session = newSession
        errorMessage = nil
    }

    func loadLibraries() async {
        guard let client else { return }
        do {
            libraries = try await client.libraries()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func signOut() {
        do {
            try credentialStore.delete()
            session = nil
            libraries = []
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
