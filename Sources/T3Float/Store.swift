import AppKit
import FloatCore
import Observation

/// A label that slides out of the tab when something finishes or needs you.
struct Toast: Equatable {
    var row: Row
    var headline: String
}

@MainActor @Observable
final class Store {
    private(set) var board = Board()
    private(set) var connection: Connection = .connecting
    private(set) var toast: Toast?
    var isExpanded = false {
        didSet {
            guard isExpanded != oldValue else { return }
            if isExpanded { dismissToast() }
            onLayoutChange?()
        }
    }
    /// Which side the widget is on, and whether it is loose under the pointer.
    var side: Side = .right
    var isDragging = false

    @ObservationIgnored var onLayoutChange: (() -> Void)?

    @ObservationIgnored private let feed: Feed?
    @ObservationIgnored private var phases: [String: Phase] = [:]
    @ObservationIgnored private var hasBaseline = false
    @ObservationIgnored private var waitingToasts: [Toast] = []
    @ObservationIgnored private var toastTimer: Task<Void, Never>?

    /// Agents often start the next run right away. Waiting this long keeps that from reading as done.
    private static let settleDelay: Duration = .milliseconds(1500)
    private static let toastDuration: Duration = .seconds(7)

    init(feed: Feed?) {
        self.feed = feed
        guard let feed else { return }
        feed.onChange = { [weak self] in self?.refresh() }
        Task { await feed.run() }
        // Snoozes end and "recent" rows age out without any update from the server.
        Task { [weak self] in
            while (try? await Task.sleep(for: .seconds(60))) != nil { self?.refresh() }
        }
    }

    private func refresh() {
        guard let feed else { return }
        var next: [String: Phase] = [:]
        let board = Board(
            threads: feed.threads.values, projects: feed.projects, now: .now, phases: &next)
        show(board, phases: next, connection: feed.connection)
    }

    func show(_ next: Board, phases nextPhases: [String: Phase], connection nextConnection: Connection) {
        let previous = phases
        // Reconnecting keeps the last known phases, so a finish during a restart still shows.
        if nextConnection == .live { phases = nextPhases }
        let changed = board != next || connection != nextConnection
        if board != next { board = next }
        if connection != nextConnection { connection = nextConnection }
        if changed { onLayoutChange?() }

        guard nextConnection == .live else { return }
        guard hasBaseline else {
            hasBaseline = true
            return
        }
        for id in Board.newsworthy(from: previous, to: nextPhases) {
            Task {
                try? await Task.sleep(for: Self.settleDelay)
                announce(id)
            }
        }
    }

    private func announce(_ id: String) {
        guard let phase = phases[id] else { return }
        let rows = board.needsYou + board.failed + board.done + board.recent
        guard let row = rows.first(where: { $0.id == id }) else { return }
        switch phase {
        case .needsYou(let label), .failed(let label): enqueue(Toast(row: row, headline: label))
        case .finished(let label):
            let isLast = board.working.isEmpty && board.needsYou.isEmpty
            enqueue(Toast(row: row, headline: isLast && label == "Done" ? "All done" : label))
        case .working, .idle: return
        }
        if Preferences.playsSound { NSSound(named: "Glass")?.play() }
    }

    private func enqueue(_ next: Toast) {
        guard !isExpanded else { return }
        waitingToasts.removeAll { $0.row.id == next.row.id }
        waitingToasts.append(next)
        if toast == nil { showNextToast() }
    }

    private func showNextToast() {
        toastTimer?.cancel()
        toast = waitingToasts.isEmpty ? nil : waitingToasts.removeFirst()
        onLayoutChange?()
        guard toast != nil else { return }
        toastTimer = Task {
            try? await Task.sleep(for: Self.toastDuration)
            if !Task.isCancelled { showNextToast() }
        }
    }

    private func dismissToast() {
        toastTimer?.cancel()
        waitingToasts = []
        toast = nil
    }

    func open(_ row: Row) {
        if toast?.row.id == row.id { showNextToast() }
        isExpanded = false
        guard let environment = feed?.environmentId,
            let url = URL(string: "t3code://threads/\(environment)/\(row.id)")
        else { return }
        NSWorkspace.shared.open(url)
    }

    func openT3Code() {
        guard
            let app = NSWorkspace.shared.urlForApplication(
                withBundleIdentifier: "com.t3tools.t3code")
        else { return }
        NSWorkspace.shared.openApplication(at: app, configuration: .init())
    }
}

enum Preferences {
    static var playsSound: Bool {
        get { UserDefaults.standard.bool(forKey: "playsSound") }
        set { UserDefaults.standard.set(newValue, forKey: "playsSound") }
    }

    static var dock: Dock {
        get {
            guard let side = UserDefaults.standard.string(forKey: "dockSide").flatMap(Side.init),
                let top = UserDefaults.standard.object(forKey: "dockTop") as? Double
            else { return .bottomRight }
            return Dock(side: side, top: top)
        }
        set {
            UserDefaults.standard.set(newValue.side.rawValue, forKey: "dockSide")
            UserDefaults.standard.set(newValue.top, forKey: "dockTop")
        }
    }

    /// The display it was last dropped on, so it goes back there when that display returns.
    static var screen: String? {
        get { UserDefaults.standard.string(forKey: "dockScreen") }
        set { UserDefaults.standard.set(newValue, forKey: "dockScreen") }
    }
}
