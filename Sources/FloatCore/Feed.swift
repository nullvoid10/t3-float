import Foundation

public enum Connection: Equatable, Sendable {
    case connecting
    case live
    case appClosed
    case problem(String)
}

/// Follows the thread list of the T3 Code server on this Mac over its WebSocket.
@MainActor
public final class Feed {
    public private(set) var threads: [String: T3Thread] = [:]
    public private(set) var projects: [String: String] = [:]
    public private(set) var environmentId: String?
    public private(set) var connection: Connection = .connecting

    public var onChange: (() -> Void)?

    private let session: SessionStore
    private let runtimeFile: URL
    /// One new sign-in per outage, so a server that keeps refusing cannot pile up sessions.
    private var mayIssueToken = true

    public init(
        session: SessionStore = SessionStore(),
        runtimeFile: URL = .homeDirectory.appending(path: ".t3/userdata/server-runtime.json")
    ) {
        self.session = session
        self.runtimeFile = runtimeFile
    }

    public func run() async {
        var failures = 0
        while !Task.isCancelled {
            do {
                try await follow { failures = 0 }
            } catch let error as SessionStore.IssueError {
                set(.problem(error.localizedDescription))
            } catch FeedError.appClosed {
                set(.appClosed)
            } catch FeedError.refused(let status) where status == 401 || status == 403 {
                if mayIssueToken {
                    mayIssueToken = false
                    if (try? await session.issueToken()) != nil { continue }
                }
                set(.problem("T3 Code refused access."))
            } catch FeedError.refused(426) {
                set(.problem("This T3 Code version needs a newer T3 Float."))
            } catch {
                // A dropped socket usually means T3 Code quit or is restarting after an update.
                if failures > 0 { set(.appClosed) }
            }
            failures += 1
            try? await Task.sleep(for: .seconds(failures == 1 ? 1 : 4))
        }
    }

    private enum FeedError: Error {
        case appClosed
        case refused(Int)
        case ended
    }

    private struct Runtime: Decodable { var origin: URL }
    private struct Descriptor: Decodable { var environmentId: String }

    private func follow(onLive: () -> Void) async throws {
        guard let data = try? Data(contentsOf: runtimeFile),
            let runtime = try? JSONDecoder().decode(Runtime.self, from: data)
        else { throw FeedError.appClosed }

        let descriptor: Descriptor
        do {
            let url = runtime.origin.appending(path: ".well-known/t3/environment")
            let request = URLRequest(
                url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
            descriptor = try JSONDecoder().decode(
                Descriptor.self, from: try await URLSession.shared.data(for: request).0)
        } catch { throw FeedError.appClosed }
        environmentId = descriptor.environmentId

        let token: String
        if let saved = session.savedToken() {
            token = saved
        } else {
            token = try await session.issueToken()
        }

        var parts = URLComponents(
            url: runtime.origin.appending(path: "ws"), resolvingAgainstBaseURL: false)!
        parts.scheme = parts.scheme == "https" ? "wss" : "ws"
        parts.queryItems = [URLQueryItem(name: "orchestrationProtocol", value: "2")]
        var request = URLRequest(url: parts.url!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let socket = URLSession.shared.webSocketTask(with: request)
        socket.maximumMessageSize = 64 * 1024 * 1024
        socket.resume()
        defer { socket.cancel(with: .goingAway, reason: nil) }

        let heartbeat = Task { await Self.keepAlive(socket) }
        defer { heartbeat.cancel() }

        do {
            try await socket.send(.string(Self.subscribe))
            while true {
                let data: Data
                switch try await socket.receive() {
                case .string(let text): data = Data(text.utf8)
                case .data(let bytes): data = bytes
                @unknown default: continue
                }
                for message in try JSONDecoder().decode(OneOrMany<RPCMessage>.self, from: data).items
                {
                    guard message._tag == "Chunk" else {
                        if message._tag == "Exit" || message._tag == "Defect" {
                            throw FeedError.ended
                        }
                        continue
                    }
                    var changed = false
                    for item in message.values ?? [] {
                        if let item = item.value, apply(item) { changed = true }
                    }
                    if changed {
                        if connection != .live {
                            connection = .live
                            mayIssueToken = true
                            onLive()
                        }
                        onChange?()
                    }
                    // The server sends the next chunk only after this one is acknowledged.
                    try await socket.send(.string(Self.acknowledge))
                }
            }
        } catch {
            if let http = socket.response as? HTTPURLResponse, http.statusCode >= 400 {
                throw FeedError.refused(http.statusCode)
            }
            throw error
        }
    }

    private static let subscribe =
        #"{"_tag":"Request","id":"1","tag":"orchestration.subscribeShell","payload":{"omitIdleSubagents":true,"omitOlderSettled":true},"headers":[]}"#
    private static let acknowledge = #"{"_tag":"Ack","requestId":"1"}"#

    /// Ends a socket that stopped answering, which a sleeping or hung server can leave behind.
    private nonisolated static func keepAlive(_ socket: URLSessionWebSocketTask) async {
        while (try? await Task.sleep(for: .seconds(20))) != nil {
            let deadline = Task {
                try await Task.sleep(for: .seconds(10))
                socket.cancel(with: .abnormalClosure, reason: nil)
            }
            socket.sendPing { error in
                deadline.cancel()
                if error != nil { socket.cancel(with: .abnormalClosure, reason: nil) }
            }
        }
    }

    func apply(_ item: StreamItem) -> Bool {
        switch item.kind {
        case "snapshot":
            // A repository refresh is also a "snapshot", with an empty thread list to ignore.
            guard let snapshot = item.snapshot, item.resolvedRepositoryIdentityRoots == nil else {
                return false
            }
            threads = Dictionary(
                snapshot.threads.compactMap(\.value).map { ($0.id, $0) }, uniquingKeysWith: { $1 })
            projects = Dictionary(
                snapshot.projects.compactMap(\.value).map { ($0.id, $0.title) },
                uniquingKeysWith: { $1 })
        case "thread.updated":
            guard let thread = item.thread else { return false }
            threads[thread.id] = item.location == "archive" ? nil : thread
        case "thread.removed":
            guard let id = item.threadId else { return false }
            threads[id] = nil
        case "project.updated":
            guard let project = item.project else { return false }
            projects[project.id] = project.title
        case "project.removed":
            guard let id = item.projectId else { return false }
            projects[id] = nil
        default: return false
        }
        return true
    }

    private func set(_ next: Connection) {
        guard connection != next else { return }
        connection = next
        threads = [:]
        onChange?()
    }
}

/// Skips one row the app cannot read instead of losing the whole list.
struct Lossy<Value: Decodable & Sendable>: Decodable, Sendable {
    var value: Value?
    init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
}

struct OneOrMany<Value: Decodable>: Decodable {
    var items: [Value]
    init(from decoder: Decoder) throws {
        items = try (try? [Value](from: decoder)) ?? [Value(from: decoder)]
    }
}

struct RPCMessage: Decodable {
    var _tag: String
    var values: [Lossy<StreamItem>]?
}

struct StreamItem: Decodable, Sendable {
    struct Snapshot: Decodable, Sendable {
        var threads: [Lossy<T3Thread>]
        var projects: [Lossy<T3Project>]
    }
    var kind: String
    var snapshot: Snapshot?
    var resolvedRepositoryIdentityRoots: [String]?
    var location: String?
    var thread: T3Thread?
    var threadId: String?
    var project: T3Project?
    var projectId: String?
}
