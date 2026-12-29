import Foundation

/// The read-only T3 Code session this app signs in with. It can list threads and nothing else.
public struct SessionStore: Sendable {
    struct Saved: Codable { var token: String }

    public struct IssueError: LocalizedError {
        public var errorDescription: String?
    }

    let file: URL
    let command: URL

    public init(
        file: URL = .applicationSupportDirectory.appending(path: "T3 Float/session.json"),
        command: URL = .homeDirectory.appending(path: ".t3/bin/t3")
    ) {
        self.file = file
        self.command = command
    }

    public func savedToken() -> String? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Saved.self, from: data).token
    }

    /// Asks the installed T3 Code for a new session. You can revoke it in T3 Code under
    /// Settings → Sharing & access.
    public func issueToken() async throws -> String {
        guard FileManager.default.isExecutableFile(atPath: command.path) else {
            throw IssueError(errorDescription: "The t3 command is missing. Open T3 Code once.")
        }
        let process = Process()
        process.executableURL = command
        process.arguments = [
            "auth", "session", "issue", "--scope", "orchestration:read",
            "--label", "T3 Float (status widget)", "--ttl", "365d", "--json",
        ]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = try await Task.detached {
            let data = try output.fileHandleForReading.readToEnd() ?? Data()
            process.waitUntilExit()
            return data
        }.value
        guard process.terminationStatus == 0,
            let saved = try? JSONDecoder().decode(Saved.self, from: data)
        else {
            throw IssueError(errorDescription: "T3 Code did not give this app access.")
        }
        try save(data)
        return saved.token
    }

    private func save(_ data: Data) throws {
        let manager = FileManager.default
        try manager.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        // Created private, so the token is never readable by others, even for a moment.
        try? manager.removeItem(at: file)
        guard
            manager.createFile(
                atPath: file.path, contents: data, attributes: [.posixPermissions: 0o600])
        else { throw CocoaError(.fileWriteUnknown) }
    }
}
