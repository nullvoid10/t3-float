import FloatCore
import Foundation

/// Made-up threads for checking the look without a running agent:
/// `T3_FLOAT_DEMO=busy|list|finish|quiet|closed "dist/T3 Float.app/Contents/MacOS/T3 Float"`.
@MainActor
enum Demo {
    static func play(_ scene: String, on store: Store) {
        switch scene {
        case "quiet": show(store, [])
        case "closed": store.show(Board(), phases: [:], connection: .appClosed)
        case "finish":
            show(store, [fix, tests])
            Task {
                try? await Task.sleep(for: .seconds(2))
                show(store, [fix, ended(tests)])
                try? await Task.sleep(for: .seconds(10))
                show(store, [ended(fix), ended(tests)])
            }
        default:
            show(store, [question, fix, tests, failed, finished, opened])
            store.isExpanded = scene == "list"
        }
    }

    private static func ago(_ seconds: TimeInterval) -> Date { .now.addingTimeInterval(-seconds) }

    private static let question = Row(
        id: "1", title: "Plan the database move", project: "Storefront", kind: .needsYou,
        label: "Has a question", since: nil)
    private static let fix = Row(
        id: "2", title: "Fix checkout totals when a coupon and a refund land on one order",
        project: "Storefront", kind: .working, label: "Working", since: ago(754))
    private static let tests = Row(
        id: "3", title: "Speed up the test suite", project: "Mobile app", kind: .working,
        label: "Working", since: ago(38))
    private static let failed = Row(
        id: "4", title: "Upgrade the image pipeline", project: "Website", kind: .failed,
        label: "Failed", since: ago(400))
    private static let finished = Row(
        id: "5", title: "Write release notes", project: "Website", kind: .done, label: "Done",
        since: ago(130))
    private static let opened = Row(
        id: "6", title: "Rename the settings page", project: "Mobile app", kind: .recent,
        label: "Opened", since: ago(5_400))

    private static func ended(_ row: Row) -> Row {
        var row = row
        row.kind = .done
        row.label = "Done"
        row.since = .now
        return row
    }

    private static func show(_ store: Store, _ rows: [Row]) {
        var board = Board()
        board.needsYou = rows.filter { $0.kind == .needsYou }
        board.failed = rows.filter { $0.kind == .failed }
        board.working = rows.filter { $0.kind == .working }
        board.done = rows.filter { $0.kind == .done }
        board.recent = rows.filter { $0.kind == .recent }
        let phases = rows.map { row -> (String, Phase) in
            switch row.kind {
            case .needsYou: (row.id, .needsYou(row.label))
            case .failed: (row.id, .failed(row.label))
            case .working: (row.id, .working(row.label))
            case .done, .recent: (row.id, .finished(row.label))
            }
        }
        store.show(board, phases: Dictionary(uniqueKeysWithValues: phases), connection: .live)
    }
}
