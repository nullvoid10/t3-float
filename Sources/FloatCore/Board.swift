import Foundation

public struct Row: Identifiable, Equatable, Sendable {
    public enum Kind: Sendable { case needsYou, failed, working, done, recent }
    public var id: String
    public var title: String
    public var project: String
    public var kind: Kind
    public var label: String
    /// When work started for a working row, when it ended for a finished one.
    public var since: Date?

    public init(
        id: String, title: String, project: String, kind: Kind, label: String, since: Date?
    ) {
        self.id = id
        self.title = title
        self.project = project
        self.kind = kind
        self.label = label
        self.since = since
    }
}

/// Everything the widget shows, already sorted.
public struct Board: Equatable, Sendable {
    public var needsYou: [Row] = []
    public var failed: [Row] = []
    public var working: [Row] = []
    public var done: [Row] = []
    /// Finished and already opened in T3 Code.
    public var recent: [Row] = []

    public init() {}

    static let recentLimit = 5
    static let recentWindow: TimeInterval = 24 * 60 * 60

    public init(
        threads: some Collection<T3Thread>, projects: [String: String], now: Date,
        phases: inout [String: Phase]
    ) {
        var childRequests: [String: T3Thread.Request] = [:]
        for thread in threads where thread.lineage?.relationshipToParent == "subagent" {
            guard let parent = thread.lineage?.parentThreadId,
                let request = thread.pendingRuntimeRequest
            else { continue }
            childRequests[parent] = request
        }

        phases = [:]
        for thread in threads where thread.isListed {
            let childRequest = childRequests[thread.id]
            let phase = thread.phase(childRequest: childRequest)
            guard !thread.isSnoozed(now: now, phase: phase, childRequest: childRequest) else {
                continue
            }
            phases[thread.id] = phase
            func row(_ kind: Row.Kind, _ label: String, _ since: Date?) -> Row {
                Row(
                    id: thread.id, title: thread.title, project: projects[thread.projectId] ?? "",
                    kind: kind, label: label, since: since)
            }
            let isSettled = thread.settledOverride == "settled"
            switch phase {
            case .needsYou(let label): needsYou.append(row(.needsYou, label, nil))
            case .working(let label): working.append(row(.working, label, thread.startedAt))
            case .failed(let label) where !isSettled && thread.isUnseen:
                failed.append(row(.failed, label, thread.endedAt))
            case .finished(let label) where !isSettled:
                if thread.isUnseen {
                    done.append(row(.done, label, thread.endedAt))
                } else if let ended = thread.endedAt,
                    now.timeIntervalSince(ended) < Self.recentWindow
                {
                    recent.append(row(.recent, "Opened", ended))
                }
            default: break
            }
        }

        // Working keeps the longest runner on top, so rows do not shuffle as new ones start.
        working.sort { ($0.since ?? .distantFuture, $0.id) < ($1.since ?? .distantFuture, $1.id) }
        needsYou.sort { $0.id < $1.id }
        let newestFirst: (Row, Row) -> Bool = {
            ($0.since ?? .distantPast, $0.id) > ($1.since ?? .distantPast, $1.id)
        }
        failed.sort(by: newestFirst)
        done.sort(by: newestFirst)
        recent = Array(recent.sorted(by: newestFirst).prefix(Self.recentLimit))
    }

    public var isQuiet: Bool {
        needsYou.isEmpty && failed.isEmpty && working.isEmpty && done.isEmpty
    }

    /// Threads whose state changed in a way worth a pop-out label.
    public static func newsworthy(from old: [String: Phase], to new: [String: Phase]) -> [String] {
        new.compactMap { id, phase in
            let before = old[id]
            switch phase {
            case .needsYou:
                if case .needsYou = before { return nil }
                return id
            case .finished, .failed: return before?.isActive == true ? id : nil
            case .working, .idle: return nil
            }
        }.sorted()
    }
}

public func shortDuration(_ seconds: TimeInterval) -> String {
    let total = max(0, Int(seconds))
    if total < 60 { return "\(total)s" }
    let minutes = total / 60
    if minutes < 60 { return "\(minutes)m" }
    let hours = minutes / 60
    if hours < 24 { return minutes % 60 == 0 ? "\(hours)h" : "\(hours)h \(minutes % 60)m" }
    return "\(hours / 24)d"
}
