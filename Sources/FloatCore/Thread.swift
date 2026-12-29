import Foundation

/// The fields of a T3 Code thread row this app reads. Everything the server may leave out is
/// optional, so a newer or older T3 Code still decodes.
public struct T3Thread: Decodable, Sendable {
    public struct Lineage: Decodable, Sendable {
        public var parentThreadId: String?
        public var relationshipToParent: String?
        public var sideChat: Bool?
        public var workflowStep: Bool?
    }
    public struct Request: Decodable, Sendable {
        public var kind: String
        public var createdAt: String?
    }
    public struct BackgroundTask: Decodable, Sendable {
        public var kind: String
        public var taskId: String?
        public var awaited: Bool?
        public var needsUserAction: Bool?
        public var needsUserActionAt: String?
    }

    public var id: String
    public var projectId: String
    public var title: String
    public var status: String
    public var lineage: Lineage?
    public var interactionMode: String?
    public var activityRunStatus: String?
    public var activityRunStartedAt: String?
    public var latestRunRequestedAt: String?
    public var latestRunStartedAt: String?
    public var latestRunCompletedAt: String?
    public var latestRunQuiet: Bool?
    public var latestRunBackgroundWake: Bool?
    public var blockedOnThreadWait: Bool?
    public var lastErrorClass: String?
    public var pendingRuntimeRequest: Request?
    public var pendingGuestMessageCount: Int?
    public var pendingBackgroundTasks: [BackgroundTask]?
    public var hasActionableProposedPlan: Bool?
    public var lastVisitedAt: String?
    public var archivedAt: String?
    public var deletedAt: String?
    public var settledOverride: String?
    public var snoozedUntil: String?
    public var snoozedAt: String?
}

public struct T3Project: Decodable, Sendable {
    public var id: String
    public var title: String
}

func parseDate(_ text: String?) -> Date? {
    guard let text else { return nil }
    return (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        ?? (try? Date(text, strategy: .iso8601))
}

/// What a thread is doing, before asking whether you have already seen it.
public enum Phase: Equatable, Sendable {
    case needsYou(String)
    case working(String)
    case failed(String)
    case finished(String)
    /// Stopped by hand, never run, or a scheduled check with nothing to say.
    case idle

    public var isActive: Bool {
        switch self {
        case .needsYou, .working: true
        default: false
        }
    }
}

extension T3Thread {
    /// Subagents, side chats and workflow steps show inside their parent in T3 Code, never as rows.
    var isListed: Bool {
        lineage?.relationshipToParent != "subagent" && lineage?.sideChat != true
            && lineage?.workflowStep != true && archivedAt == nil && deletedAt == nil
    }

    var tasks: [BackgroundTask] { pendingBackgroundTasks ?? [] }

    /// Commands and monitors are often a dev server left running, so they count only when awaited.
    var backgroundWorkHolds: Bool {
        tasks.contains { $0.awaited == true || !["command", "monitor"].contains($0.kind) }
    }

    /// A monitor wakes the agent once per line. Those short runs are progress, not a finish.
    var isMonitorWake: Bool {
        latestRunBackgroundWake == true
            && tasks.contains {
                $0.kind == "monitor" && $0.taskId?.hasPrefix("pull-request-watch:") != true
            }
    }

    /// Follows T3 Code's own sidebar rules (`threadStatus.ts`, `models.ts`).
    func phase(childRequest: Request?) -> Phase {
        for request in [pendingRuntimeRequest, childRequest].compactMap(\.self) {
            switch request.kind {
            case "auth_refresh": continue
            case "user_input": return .needsYou("Has a question")
            default: return .needsYou("Needs approval")
            }
        }
        if tasks.contains(where: { $0.needsUserAction == true }) { return .needsYou("Needs you") }
        if (pendingGuestMessageCount ?? 0) > 0 { return .needsYou("Guest message") }

        if backgroundWorkHolds && status != "failed" { return .working("Background work") }
        switch activityRunStatus ?? status {
        case "running":
            return .working(blockedOnThreadWait == true ? "Waiting on a thread" : "Working")
        case "preparing", "queued", "starting": return .working("Starting")
        case "waiting": return .working("Working")
        case "failed": return .failed(lastErrorClass == "usage_limit" ? "Usage limit" : "Failed")
        case "completed", "idle":
            guard latestRunCompletedAt != nil, latestRunQuiet != true else { return .idle }
            let planReady = interactionMode == "plan" && hasActionableProposedPlan == true
            return .finished(planReady ? "Plan ready" : "Done")
        default: return .idle
        }
    }

    var startedAt: Date? {
        parseDate(activityRunStartedAt) ?? parseDate(latestRunStartedAt)
            ?? parseDate(latestRunRequestedAt)
    }

    var endedAt: Date? { parseDate(latestRunCompletedAt) ?? startedAt }

    /// T3 Code moves `lastVisitedAt` only while its window is focused on the thread.
    var isUnseen: Bool {
        guard let visited = parseDate(lastVisitedAt) else { return status == "failed" }
        guard let endedAt else { return false }
        return endedAt > visited
    }

    func isSnoozed(now: Date, phase: Phase, childRequest: Request?) -> Bool {
        guard let until = parseDate(snoozedUntil), until > now else { return false }
        let snoozed = parseDate(snoozedAt) ?? .distantPast
        switch phase {
        case .needsYou:
            // Snoozing a question means "ask me later"; only a newer one breaks through.
            let asks =
                [pendingRuntimeRequest?.createdAt, childRequest?.createdAt]
                + tasks.map(\.needsUserActionAt)
            guard let newest = asks.compactMap(parseDate).max() else { return false }
            return newest <= snoozed
        case .failed: return (endedAt ?? .distantPast) <= snoozed
        default: return true
        }
    }
}
