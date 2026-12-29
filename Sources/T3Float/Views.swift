import FloatCore
import SwiftUI

enum Metrics {
    static let tabWidth: CGFloat = 46
    static let countHeight: CGFloat = 26
    static let tabPadding: CGFloat = 7
    static let toastWidth: CGFloat = 230
    static let toastHeight: CGFloat = 54
    static let listWidth: CGFloat = 312
    static let headerHeight: CGFloat = 40
    static let sectionHeight: CGFloat = 26
    static let rowHeight: CGFloat = 46
    static let listPadding: CGFloat = 8
    static let messageHeight: CGFloat = 92
    static let maxListHeight: CGFloat = 440
    static let radius: CGFloat = 14

    @MainActor static func size(for store: Store) -> CGSize {
        if store.isExpanded {
            let sections = store.sections
            let content =
                sections.isEmpty
                ? messageHeight
                : sections.reduce(0) { $0 + sectionHeight + CGFloat($1.rows.count) * rowHeight }
                    + listPadding
            return CGSize(width: listWidth, height: headerHeight + min(content, maxListHeight))
        }
        let tab = CGFloat(max(1, store.counts.count)) * countHeight + tabPadding * 2
        guard store.toast != nil else { return CGSize(width: tabWidth, height: tab) }
        return CGSize(width: tabWidth + toastWidth, height: max(tab, toastHeight))
    }
}

struct BoardSection: Identifiable {
    var id: String { title }
    var title: String
    var rows: [Row]
}

extension Store {
    var sections: [BoardSection] {
        guard connection == .live else { return [] }
        return [
            BoardSection(title: "Needs you", rows: board.needsYou),
            BoardSection(title: "Failed", rows: board.failed),
            BoardSection(title: "Working", rows: board.working),
            BoardSection(title: "Done", rows: board.done),
            BoardSection(title: "Earlier", rows: board.recent),
        ].filter { !$0.rows.isEmpty }
    }

    /// What the tab counts, most urgent first. Zeroes are left out.
    var counts: [(kind: Row.Kind, count: Int)] {
        guard connection == .live else { return [] }
        return [
            (.needsYou, board.needsYou.count), (.failed, board.failed.count),
            (.working, board.working.count), (.done, board.done.count),
        ].filter { $0.count > 0 }
    }

    var summary: String {
        switch connection {
        case .connecting: return "Connecting"
        case .appClosed: return "T3 Code is closed"
        case .problem: return "Can't read T3 Code"
        case .live: break
        }
        let parts = counts.map { kind, count in
            switch kind {
            case .needsYou: count == 1 ? "1 needs you" : "\(count) need you"
            case .failed: "\(count) failed"
            case .working: "\(count) working"
            case .done, .recent: "\(count) done"
            }
        }
        return parts.isEmpty ? "Nothing running" : parts.joined(separator: ", ")
    }
}

extension Color {
    // T3 Code's sidebar status colours on dark.
    static let working = Color(red: 0.49, green: 0.83, blue: 0.99)
    static let finished = Color(red: 0.43, green: 0.91, blue: 0.72)
    static let attention = Color(red: 0.99, green: 0.83, blue: 0.30)
    static let failure = Color(red: 0.99, green: 0.65, blue: 0.65)
    static let ink = Color(white: 0.95)
    static let faint = Color(white: 0.64)
    static let surface = Color(white: 0.055)
}

extension Row.Kind {
    var color: Color {
        switch self {
        case .needsYou: .attention
        case .failed: .failure
        case .working: .working
        case .done: .finished
        case .recent: .faint
        }
    }
}

struct RootView: View {
    var store: Store

    var body: some View {
        let edge: Alignment = store.side == .left ? .topLeading : .topTrailing
        ZStack(alignment: edge) {
            if store.isExpanded {
                ListPanel(store: store)
                    .frame(width: Metrics.listWidth)
                    .transition(.opacity)
            } else {
                TabPanel(store: store).transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge)
        .background(Color.surface.opacity(0.94))
        .clipShape(outline)
        .overlay(outline.strokeBorder(.white.opacity(0.16), lineWidth: 1))
        .opacity(isResting ? 0.55 : 1)
        .animation(.easeOut(duration: 0.18), value: store.isExpanded)
        .animation(.easeOut(duration: 0.18), value: store.toast)
        .environment(\.colorScheme, .dark)
    }

    /// With nothing to report it fades back so it stays out of the way of a video.
    private var isResting: Bool {
        !store.isExpanded && !store.isDragging && store.toast == nil && store.counts.isEmpty
    }

    /// Square against the screen edge when docked, a loose pill while dragged.
    private var outline: UnevenRoundedRectangle {
        let left = store.side == .right || store.isDragging ? Metrics.radius : 0
        let right = store.side == .left || store.isDragging ? Metrics.radius : 0
        return UnevenRoundedRectangle(
            topLeadingRadius: left, bottomLeadingRadius: left, bottomTrailingRadius: right,
            topTrailingRadius: right, style: .continuous)
    }
}

private struct TabPanel: View {
    var store: Store

    var body: some View {
        HStack(spacing: 0) {
            if store.side == .left { tab }
            if let toast = store.toast {
                ToastLabel(toast: toast) { store.open(toast.row) }
                    .frame(width: Metrics.toastWidth)
                    .transition(.opacity)
            }
            if store.side == .right { tab }
        }
        .frame(maxHeight: .infinity)
    }

    private var tab: some View {
        Button {
            store.isExpanded = true
        } label: {
            VStack(spacing: 0) {
                if store.counts.isEmpty {
                    RestingIcon(connection: store.connection).frame(height: Metrics.countHeight)
                }
                ForEach(store.counts, id: \.kind) { kind, count in
                    HStack(spacing: 5) {
                        StatusIcon(kind: kind)
                        Text("\(count)")
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Color.ink)
                            .contentTransition(.numericText())
                    }
                    .frame(height: Metrics.countHeight)
                }
            }
            .frame(width: Metrics.tabWidth)
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("T3 Code: \(store.summary)")
        .accessibilityHint("Shows the list")
    }
}

private struct RestingIcon: View {
    var connection: Connection

    var body: some View {
        switch connection {
        case .live: symbol("checkmark")
        case .connecting: symbol("ellipsis")
        case .appClosed: symbol("moon.fill")
        case .problem: symbol("exclamationmark.triangle.fill")
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(Color.faint)
    }
}

private struct ToastLabel: View {
    var toast: Toast
    var open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 2) {
                Text(toast.headline)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(toast.row.kind == .recent ? .finished : toast.row.kind.color)
                Text(toast.row.title)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens it in T3 Code")
    }
}

private struct ListPanel: View {
    var store: Store

    var body: some View {
        VStack(spacing: 0) {
            header
            if store.sections.isEmpty {
                message.frame(height: Metrics.messageHeight)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(store.sections) { section in
                            Text(section.title)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Color.faint)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .frame(height: Metrics.sectionHeight)
                                .padding(.horizontal, 14)
                                .accessibilityAddTraits(.isHeader)
                            ForEach(section.rows) { row in
                                RowView(row: row) { store.open(row) }
                            }
                        }
                    }
                    .padding(.bottom, Metrics.listPadding)
                }
                .scrollIndicators(.never)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var header: some View {
        Button {
            store.isExpanded = false
        } label: {
            HStack {
                Text(store.summary)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                Spacer()
                Image(systemName: store.side == .right ? "chevron.right" : "chevron.left")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.faint)
            }
            .padding(.horizontal, 14)
            .frame(height: Metrics.headerHeight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { Color.white.opacity(0.08).frame(height: 1) }
        .accessibilityHint("Collapses the list")
    }

    private var message: some View {
        VStack(spacing: 10) {
            Text(explanation)
                .font(.system(size: 12))
                .foregroundStyle(Color.faint)
                .multilineTextAlignment(.center)
            if store.connection == .appClosed {
                Button("Open T3 Code") { store.openT3Code() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.working)
            }
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
    }

    private var explanation: String {
        switch store.connection {
        case .live: "Threads show up here when they start working."
        case .connecting: "Looking for T3 Code on this Mac."
        case .appClosed: "Your threads show up here once it's running."
        case .problem(let text): text
        }
    }
}

private struct RowView: View {
    var row: Row
    var open: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                StatusIcon(kind: row.kind).frame(width: 14)
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(row.kind == .recent ? Color.faint : .ink)
                        .lineLimit(1)
                    Text(row.project)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.faint)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                trailing
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(row.kind == .recent ? Color.faint : row.kind.color)
            }
            .padding(.horizontal, 14)
            .frame(height: Metrics.rowHeight)
            .background(.white.opacity(isHovered ? 0.07 : 0))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(row.title)
        .accessibilityHint("Opens it in T3 Code")
    }

    @ViewBuilder private var trailing: some View {
        switch row.kind {
        case .needsYou: Text(row.label)
        case .working where row.label != "Working": Text(row.label)
        case .working:
            TimelineView(.periodic(from: row.since ?? .now, by: 1)) { context in
                Text(row.since.map { shortDuration(context.date.timeIntervalSince($0)) } ?? "")
            }
        case .failed where row.label != "Failed", .done where row.label != "Done": Text(row.label)
        case .failed, .done, .recent:
            TimelineView(.periodic(from: .now, by: 30)) { context in
                Text(
                    row.since.map { "\(shortDuration(context.date.timeIntervalSince($0))) ago" }
                        ?? "")
            }
        }
    }
}

struct StatusIcon: View {
    var kind: Row.Kind

    var body: some View {
        switch kind {
        case .working: Spinner().frame(width: 12, height: 12)
        case .needsYou: symbol("exclamationmark.bubble.fill")
        case .failed: symbol("xmark")
        case .done, .recent: symbol("checkmark")
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(kind.color)
            .frame(width: 14)
    }
}

/// Core Animation turns the ring in the window server, so a widget that is always on screen
/// costs this app no CPU per frame.
private struct Spinner: NSViewRepresentable {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> SpinnerView { SpinnerView() }
    func updateNSView(_ view: SpinnerView, context: Context) { view.spins = !reduceMotion }
}

private final class SpinnerView: NSView {
    private let track = CAShapeLayer()
    private let arc = CAShapeLayer()
    var spins = true { didSet { updateSpin() } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for ring in [track, arc] {
            ring.fillColor = nil
            ring.lineWidth = 2
            ring.lineCap = .round
            ring.strokeColor = NSColor(Color.working).cgColor
            layer?.addSublayer(ring)
        }
        track.opacity = 0.25
        arc.strokeEnd = 0.3
    }

    required init?(coder: NSCoder) { fatalError("Built in code only") }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for ring in [track, arc] {
            ring.frame = bounds
            ring.path = CGPath(ellipseIn: bounds.insetBy(dx: 1, dy: 1), transform: nil)
        }
        CATransaction.commit()
    }

    // Leaving a window drops the animation, so it starts again on every arrival.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateSpin()
    }

    private func updateSpin() {
        guard spins, window != nil else { return arc.removeAnimation(forKey: "spin") }
        guard arc.animation(forKey: "spin") == nil else { return }
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0
        spin.toValue = -2 * Double.pi
        spin.duration = 1
        spin.repeatCount = .infinity
        spin.isRemovedOnCompletion = false
        arc.add(spin, forKey: "spin")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
