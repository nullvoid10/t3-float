import CoreGraphics
import Foundation
import Testing

@testable import FloatCore

private let now = parseDate("2026-12-29T12:00:00.000Z")!

/// A finished thread you have not opened since; each test changes only what it is about.
private func thread(_ id: String = "a", _ change: (inout T3Thread) -> Void = { _ in }) -> T3Thread {
    var thread = T3Thread(id: id, projectId: "p", title: id, status: "completed")
    thread.latestRunStartedAt = "2026-12-29T11:00:00.000Z"
    thread.latestRunCompletedAt = "2026-12-29T11:30:00.000Z"
    thread.lastVisitedAt = "2026-12-29T11:00:00.000Z"
    change(&thread)
    return thread
}

private func board(_ threads: T3Thread...) -> Board {
    var phases: [String: Phase] = [:]
    return Board(threads: threads, projects: ["p": "Project"], now: now, phases: &phases)
}

private func running(_ thread: inout T3Thread) {
    thread.status = "running"
    thread.latestRunCompletedAt = nil
}

@Suite struct BoardTests {
    @Test func finishedStaysDoneUntilOpened() {
        #expect(board(thread()).done.map(\.id) == ["a"])
        let opened = board(thread { $0.lastVisitedAt = "2026-12-29T11:30:00.020Z" })
        #expect(opened.done.isEmpty)
        #expect(opened.recent.map(\.id) == ["a"])
    }

    @Test func stoppingByHandIsNotDone() {
        for status in ["interrupted", "cancelled"] {
            #expect(board(thread { $0.status = status }).isQuiet)
        }
        #expect(board(thread { $0.latestRunQuiet = true }).isQuiet)
    }

    @Test func backgroundAgentsKeepItWorkingButADevServerDoesNot() {
        let agent = thread { $0.pendingBackgroundTasks = [.init(kind: "subagent")] }
        #expect(board(agent).working.count == 1)
        let server = thread { $0.pendingBackgroundTasks = [.init(kind: "command")] }
        #expect(board(server).done.count == 1)
        let awaited = thread { $0.pendingBackgroundTasks = [.init(kind: "command", awaited: true)] }
        #expect(board(awaited).working.count == 1)
    }

    @Test func questionsWinOverWorking() {
        let asking = thread {
            running(&$0)
            $0.pendingRuntimeRequest = .init(kind: "user_input")
        }
        #expect(board(asking).needsYou.map(\.label) == ["Has a question"])
        #expect(board(asking).working.isEmpty)
        let refreshing = thread {
            running(&$0)
            $0.pendingRuntimeRequest = .init(kind: "auth_refresh")
        }
        #expect(board(refreshing).working.count == 1)
    }

    @Test func subagentsAreNotRowsButTheirApprovalsReachTheParent() {
        let child = thread("child") {
            running(&$0)
            $0.lineage = .init(parentThreadId: "a", relationshipToParent: "subagent")
            $0.pendingRuntimeRequest = .init(kind: "command")
        }
        let result = board(thread("a", running), child)
        #expect(result.needsYou.map(\.id) == ["a"])
        #expect(result.working.isEmpty)
    }

    @Test func settledAndSnoozedStayOutOfTheWay() {
        #expect(board(thread { $0.settledOverride = "settled" }).isQuiet)
        let snoozed = thread {
            $0.snoozedUntil = "2026-12-30T00:00:00.000Z"
            $0.snoozedAt = "2026-12-29T11:45:00.000Z"
        }
        #expect(board(snoozed).isQuiet)
        var asksAgain = snoozed
        asksAgain.pendingRuntimeRequest = .init(
            kind: "user_input", createdAt: "2026-12-29T11:50:00.000Z")
        #expect(board(asksAgain).needsYou.count == 1)
    }

    @Test func onlyRealChangesAreNews() {
        let working: [String: Phase] = ["a": .working("Working")]
        #expect(Board.newsworthy(from: working, to: ["a": .finished("Done")]) == ["a"])
        #expect(Board.newsworthy(from: working, to: ["a": .idle]).isEmpty)
        #expect(Board.newsworthy(from: [:], to: ["a": .finished("Done")]).isEmpty)
        let asking: [String: Phase] = ["a": .needsYou("Has a question")]
        #expect(Board.newsworthy(from: working, to: asking) == ["a"])
        #expect(Board.newsworthy(from: asking, to: asking).isEmpty)
    }
}

@Suite struct FeedTests {
    @Test @MainActor func repositoryRefreshDoesNotEmptyTheList() throws {
        let feed = Feed()
        func receive(_ json: String) throws -> Bool {
            let item = try JSONDecoder().decode(StreamItem.self, from: Data(json.utf8))
            return feed.apply(item)
        }
        let row = #"{"id":"a","projectId":"p","title":"A","status":"running","somethingNew":{"x":1}}"#
        #expect(
            try receive(
                #"{"kind":"snapshot","snapshot":{"threads":[\#(row),{"broken":true}],"projects":[{"id":"p","title":"P"}]}}"#
            ))
        #expect(feed.threads.keys.sorted() == ["a"])
        #expect(
            try !receive(
                #"{"kind":"snapshot","resolvedRepositoryIdentityRoots":["/x"],"snapshot":{"threads":[],"projects":[]}}"#
            ))
        #expect(feed.threads.count == 1)
        #expect(try receive(#"{"kind":"thread.updated","location":"archive","thread":\#(row)}"#))
        #expect(feed.threads.isEmpty)
    }
}

@Suite struct DockTests {
    // A second display to the left, so coordinates are negative.
    let area = CGRect(x: -1920, y: 100, width: 1920, height: 1000)

    @Test func snapsToTheNearestSideAtTheSameHeight() {
        let dropped = CGRect(x: -1500, y: 500, width: 46, height: 66)
        let dock = Dock(droppedAt: dropped, in: area)
        #expect(dock.side == .left)
        #expect(dock.frame(size: dropped.size, in: area).origin == CGPoint(x: -1920, y: 500))
    }

    @Test func aTallListStaysOnScreen() {
        let list = CGSize(width: 312, height: 480)
        let frame = Dock.bottomRight.frame(size: list, in: area)
        #expect(frame.maxX == area.maxX)
        #expect(area.contains(frame))
    }
}
