// Three-column main window: sidebar categories and filters over the same rows
// the panel shows (AppModel.rows), plus the automation selection.
import Foundation

public enum MainCategory: String, CaseIterable, Sendable, Hashable {
    case why
    case all, tmux, agents, apps, orphans, system
    case needsAction, growing

    public var isFilter: Bool { self == .needsAction || self == .growing }

    public func title(_ language: Language) -> String {
        switch self {
        case .why: L10n.text(.whyCategory, language)
        case .all: L10n.text(.categoryAll, language)
        case .tmux: "tmux"
        case .agents: L10n.text(.categoryAgents, language)
        case .apps: L10n.text(.categoryApps, language)
        case .orphans: L10n.text(.categoryOrphans, language)
        case .system: L10n.text(.categorySystem, language)
        case .needsAction: L10n.text(.filterNeedsAction, language)
        case .growing: L10n.text(.filterGrowing, language)
        }
    }

    public var symbol: String {
        switch self {
        case .why: "questionmark.circle"
        case .all: "square.stack.3d.up"
        case .tmux: "terminal"
        case .agents: "bubble.left.and.text.bubble.right"
        case .apps: "app.dashed"
        case .orphans: "exclamationmark.triangle"
        case .system: "gearshape.2"
        case .needsAction: "hand.raised"
        case .growing: "chart.line.uptrend.xyaxis"
        }
    }
}

public enum MainWindowModel {
    /// Bundle ids shown as browsers (WHOATE_UI_SELECT=kind:browser, browser details).
    public static let browsers: Set<String> = [
        "com.brave.Browser", "com.google.Chrome", "com.apple.Safari", "org.mozilla.firefox",
        "com.microsoft.edgemac", "company.thebrowser.Browser",
    ]

    public static func isBrowser(_ row: PanelRow) -> Bool {
        row.kind == .app && browsers.contains(String(row.id.dropFirst("app:".count)))
    }

    /// R24 (owner 2026-10-26): AI desktop apps, listed whole under "AI & Agent" with the
    /// sessions instead of under "Apps". The one place this list lives. Each id is the
    /// app's CFBundleIdentifier (`defaults read /Applications/<App>.app/Contents/Info
    /// CFBundleIdentifier`); to add an app, append its id. The owner's first list,
    /// 2026-10-26; ChatGPT ships as com.openai.codex on the owner's Mac.
    public static let aiApps: Set<String> = [
        "com.openai.chat", "com.openai.codex", "com.anthropic.claudefordesktop", "com.anysphere.sand",
        "com.moonshot.kimichat", "com.google.Gemini", "ai.perplexity.mac",
        // Owner 2026-11-15: Open Design and the Hermes desktop app.
        "io.open-design.desktop", "com.nousresearch.hermes",
    ]

    public static func isAIApp(_ row: PanelRow) -> Bool {
        row.kind == .app && aiApps.contains(String(row.id.dropFirst("app:".count)))
    }

    /// Owner 2026-11-15: background services that are an AI tool's engine, listed under
    /// "AI & Agent" instead of "System". Each is a launchd job label, which is the row's
    /// title. The Hermes gateway runs the agents; the Hermes app is only its window.
    public static let aiServices: Set<String> = ["ai.hermes.gateway"]

    public static func isAIService(_ row: PanelRow) -> Bool {
        row.kind == .service && aiServices.contains(row.title)
    }

    /// The engine's verdict rules the "growing" filter (and its notifications) mean.
    public static let growingRules: Set<String> = ["fast-growth", "leak-suspect"]

    /// Owner kinds a category lists; swarms appear under "all" and the two filters only.
    /// Reads the row's own kind and rule: no owner lookup per row.

    public static func matches(_ row: PanelRow, _ category: MainCategory) -> Bool {
        switch category {
        case .why: return false
        case .all: return true
        case .needsAction: return row.level == .watch || row.level == .act
        case .growing: return row.rule.map(growingRules.contains) ?? false
        // Owner 2026-11-13: tmux adds what runs in an open pane, sessions included, so a
        // session there is listed under both tmux and AI & Agent. `category(of:)` keeps one home.
        case .tmux: return row.kind == .tmuxPane || (row.kind == .agentSession && row.inLivePane)
        case .agents: return row.kind == .agentSession || isAIApp(row) || isAIService(row)
        case .apps: return row.kind == .app && !isAIApp(row)
        case .orphans: return row.kind == .orphan
        case .system: return row.kind == .system || (row.kind == .service && !isAIService(row))
        }
    }

    /// Sidebar number: for a kind, the footprint of the rows its list shows, added up
    /// like a row's number (R23, owner 2026-10-26: the sidebar and the list use one
    /// measure, so a kind is never smaller than one of its rows); "≥" with the hover
    /// when some processes could not be read. "All" can exceed physical memory, and its
    /// hover says why. Row count for filters. Process groups are an overlay on owners
    /// and never counted twice.
    public static func total(_ rows: [PanelRow], _ category: MainCategory, _ language: Language,
                             sort: SortKey = .memory) -> Format.Memory {
        let shown = rows.filter { matches($0, category) }
        guard !category.isFilter else { return Format.Memory(text: "\(shown.count)", help: nil) }
        let owners = shown.filter { $0.source == .owner }
        // Owner 2026-10-29: in CPU order the kinds add the rows' CPU (per core, like a row);
        // "≥" when some processes could not be read; "—" when no row has any readable CPU.
        if sort == .cpu {
            let parts = owners.compactMap { $0.cpuPct ?? $0.cpuReadable }
            let readable = parts.reduce(0, +)
            let unknown = owners.reduce(0) { $0 + ($1.cpuPct == nil ? max($1.unknownCPUCount ?? 1, 1) : 0) }
            var cpu = Format.cpu(unknown > 0 ? nil : readable, readable: parts.isEmpty ? nil : readable,
                                 unknown: unknown, language)
            cpu.help = ([L10n.text(.cpuKindHelp, language)] + (cpu.help.map { [$0] } ?? [])).joined(separator: "\n")
            return cpu
        }
        var total = Format.memory(owners.reduce(0) { $0 + $1.memBytes }, unknown: owners.reduce(0) { $0 + $1.unknownMemCount },
                                  language)
        // Owner 2026-10-28: the hover splits it like a row when every owner's split is known.
        let lines = (category == .all ? [L10n.text(.memAllHelp, language)] : [])
            + (MemoryWording.hover(owners, language).map { [$0] } ?? []) + (total.help.map { [$0] } ?? [])
        total.help = lines.isEmpty ? nil : lines.joined(separator: "\n")
        return total
    }

    /// WHOATE_UI_SELECT: an owner id, kind:orphan|agent|browser, or overview.
    /// An owner id opens the category of its kind (R9, owner 2026-10-24); a
    /// process group or an id not in `rows` falls back to "all".
    public static func select(_ value: String, rows: [PanelRow]) -> (MainCategory, String?) {
        switch value {
        case "overview": return (.all, nil)
        case "why": return (.why, nil)
        case "kind:orphan": return (.orphans, rows.first { $0.kind == .orphan }?.id)
        case "kind:agent": return (.agents, rows.first { $0.kind == .agentSession }?.id)
        case "kind:browser": return (.apps, rows.first(where: isBrowser)?.id)
        default: return (rows.first { $0.id == value }.flatMap { category(of: $0) } ?? .all, value)
        }
    }

    /// R14 (owner 2026-10-25): what a double-clicked panel row selects in the main
    /// window. The row itself when the list has it; for a process group that is gone,
    /// its member owner with the most memory in total (R14 ruling; since R19 a swarm's
    /// `owners` may also carry each owner's share, not used here); nil (window only)
    /// when neither is listed.
    public static func panelTarget(_ row: PanelRow, rows: [PanelRow]) -> String? {
        if rows.contains(where: { $0.id == row.id }) { return row.id }
        let members = Set(row.members)
        return rows.filter { $0.source == .owner && members.contains($0.id) }.max { $0.memBytes < $1.memBytes }?.id
    }

    /// Owner 2026-11-14: the tmux list. One group per open pane: `head` carries the pane's
    /// name with the numbers of the pane plus its sessions, `own` the pane alone, `children`
    /// the sessions (folded until expanded). A session whose pane has no row of its own is a
    /// group by itself. Ordered by the head's number, so the heads add up to the sidebar.
    public struct TmuxGroup: Equatable, Sendable {
        public var head: PanelRow
        public var own: PanelRow?
        public var children: [PanelRow]
    }

    public struct TmuxItem: Identifiable, Equatable, Sendable {
        public var row: PanelRow
        public var isChild = false
        public var childCount = 0
        public var expanded = false
        /// With sessions inside: the pane alone, shown small under the combined number.
        public var own: PanelRow? = nil
        public var id: String { row.id }
        public init(row: PanelRow, isChild: Bool = false, childCount: Int = 0, expanded: Bool = false, own: PanelRow? = nil) {
            self.row = row; self.isChild = isChild; self.childCount = childCount; self.expanded = expanded; self.own = own
        }
    }

    public static func tmuxGroups(_ rows: [PanelRow], sort: SortKey) -> [TmuxGroup] {
        let listed = rows.filter { $0.source == .owner && matches($0, .tmux) }
        let value: (PanelRow) -> Double = { sort == .memory ? Double($0.memBytes) : ($0.cpuPct ?? $0.cpuReadable ?? -1) }
        let sessions = Dictionary(grouping: listed.filter { $0.kind == .agentSession }) { $0.livePane ?? "" }
        var claimed = Set<String>()
        var groups = listed.filter { $0.kind == .tmuxPane }.map { pane -> TmuxGroup in
            let children = (pane.livePane.flatMap { sessions[$0] } ?? []).sorted { value($0) > value($1) }
            guard !children.isEmpty, let id = pane.livePane else { return TmuxGroup(head: pane, own: nil, children: []) }
            claimed.insert(id)
            return TmuxGroup(head: combined(pane, children), own: pane, children: children)
        }
        groups += sessions.filter { !claimed.contains($0.key) }.flatMap(\.value).map { TmuxGroup(head: $0, own: nil, children: []) }
        return groups.enumerated().sorted { a, b in
            value(a.element.head) != value(b.element.head) ? value(a.element.head) > value(b.element.head) : a.offset < b.offset
        }.map(\.element)
    }

    /// The pane's row with the numbers and the curve of the pane plus its sessions.
    static func combined(_ pane: PanelRow, _ children: [PanelRow]) -> PanelRow {
        var row = pane
        let all = [pane] + children
        row.memBytes = all.reduce(0) { $0 + $1.memBytes }
        row.unknownMemCount = all.reduce(0) { $0 + $1.unknownMemCount }
        row.physicalBytes = all.allSatisfy { $0.physicalBytes != nil } ? all.reduce(0) { $0 + ($1.physicalBytes ?? 0) } : nil
        let unknownCPU = all.reduce(0) { $0 + ($1.cpuPct == nil ? max($1.unknownCPUCount ?? 1, 1) : 0) }
        let parts = all.compactMap { $0.cpuPct ?? $0.cpuReadable }
        row.cpuPct = unknownCPU == 0 ? parts.reduce(0, +) : nil
        row.cpuReadable = unknownCPU == 0 || parts.isEmpty ? nil : parts.reduce(0, +)
        row.unknownCPUCount = unknownCPU == 0 ? nil : unknownCPU
        // The curve adds the sessions at the pane's own sample times; a session without
        // a sample there (not fetched yet) adds nothing.
        let extra = children.map { Dictionary($0.history.map { ($0.timestampS, $0) }, uniquingKeysWith: { a, _ in a }) }
        row.history = pane.history.map { point in
            var point = point
            for session in extra {
                guard let s = session[point.timestampS] else { continue }
                point.memBytes += s.memBytes
                if let cpu = point.cpuPct, let more = s.cpuPct { point.cpuPct = cpu + more }
            }
            return point
        }
        return row
    }

    public static func tmuxList(_ groups: [TmuxGroup], expanded: Set<String>) -> [TmuxItem] {
        groups.flatMap { group -> [TmuxItem] in
            let open = !group.children.isEmpty && expanded.contains(group.head.id)
            return [TmuxItem(row: group.head, childCount: group.children.count, expanded: open, own: group.own)]
                + (open ? group.children.map { TmuxItem(row: $0, isChild: true) } : [])
        }
    }

    /// The kind category that lists `row`; nil for process groups and unknown kinds.
    /// The row's one home (colour, pill, where a click lands): AI & Agent before tmux, so a
    /// session in a pane stays a session.
    public static func category(of row: PanelRow) -> MainCategory? {
        [MainCategory.agents, .tmux, .apps, .orphans, .system].first { matches(row, $0) }
    }
}

extension MachineState {
    /// Memory short or CPU busy: the orange dot, the panel block and the short panel list.
    /// "Still checking" is not a problem: the first sample after reopening is often that,
    /// and the panel would jump (plan D1).
    public var isProblem: Bool {
        switch self {
        case .memoryShort, .cpuBusy: true
        case .judging, .calm: false
        }
    }
}

/// One bar of the page: a sentence above it, sized segments, and a line under it if it needs one.
public struct WhyMeter: Equatable, Sendable {
    public struct Segment: Equatable, Sendable {
        public var label: String
        public var value: String
        /// Which kind's colour it takes; nil for "other" and "unattributed", which have none.
        public var category: MainCategory? = nil
        public var fraction: Double
        /// The first suggestion's own segment, when the machine's CPU is busy.
        public var focused = false
        /// Memory's two grays, the panel header's: nil for the quiet "other" of the CPU bar.
        public var gray: Gray? = nil
        public var text: String { label + " " + value }
    }
    public enum Gray: Equatable, Sendable { case used, compressed }
    public var head: String
    public var trailing: String?
    public var segments: [Segment]
    public var note: String? = nil
}

public struct WhyHeading: Equatable, Sendable {
    public var title: String
    public var note: String?
}

/// What a suggestion's card shows around its title (U-BEH-12). Read from what Diagnosis
/// and the report already say; nothing is judged here.
public struct WhySuggestionLook: Equatable, Sendable {
    public enum Tag: Equatable, Sendable { case release(String), recoverable(String) }
    public var category: MainCategory?
    /// The pill's right half; without one there is no pill.
    public var name: String?
    public var tags: [Tag] = []
    /// The small line under the number: what the number measures.
    public var amountNote: String?
}

/// A line in an expanded suggestion or the batch close card.
public struct WhyDetailRow: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var detail: String?
    public var value: String
    public var bytes: UInt64
    public var warn = false
}

/// The "why slow" page's logic, kept here because views cannot be tested (research F2).
/// Everything reads what Diagnosis and the rows already decided; nothing is judged again.
public enum WhyPage {
    /// A gap smaller than this is rounding between two samples, not unattributed CPU.
    private static let minimumUnattributedCores = 0.05
    /// Same value as Diagnosis' CPU-busy test, a literal there: `panelSentence` only uses
    /// it to add a clause, so a drift changes wording, never the conclusion.
    private static let cpuBusyPct = 80.0

    /// A segment before its share of the bar is known.
    private struct Piece {
        var label: String
        var amount: Double
        var value: String
        var focused = false
        var category: MainCategory? = nil
        var gray: WhyMeter.Gray? = nil
    }

    private static func biggestFirst(_ a: Piece, _ b: Piece) -> Bool {
        a.amount == b.amount ? a.label < b.label : a.amount > b.amount
    }

    private static func segments(_ pieces: [Piece], whole: Double) -> [WhyMeter.Segment] {
        pieces.map { piece in
            WhyMeter.Segment(label: piece.label, value: piece.value, category: piece.category,
                             fraction: whole > 0 ? piece.amount / whole : 0, focused: piece.focused, gray: piece.gray)
        }
    }

    /// Rows of the three named groups, then everything else (tmux, orphans, unknown kinds).
    private static func grouped(_ rows: [PanelRow]) -> (named: [(MainCategory, [PanelRow])], other: [PanelRow]) {
        let owners = rows.filter { $0.source == .owner }
        let named = [MainCategory.apps, .agents, .system].map { category in (category, owners.filter { MainWindowModel.matches($0, category) }) }
        let shown = Set(named.flatMap { $0.1.map(\.id) })
        return (named, owners.filter { !shown.contains($0.id) })
    }

    /// The rows' footprint added up, "≥" when some are unreadable and "—" when none could be.
    private static func footprint(_ rows: [PanelRow], _ language: Language) -> (bytes: UInt64, value: String) {
        let bytes = rows.reduce(UInt64(0)) { $0 + $1.memBytes }
        return (bytes, Diagnosis.memory(bytes, incomplete: rows.contains { $0.unknownMemCount > 0 }, language))
    }

    /// Memory's kinds, the sidebar's order: the two bars read side by side, and a kind keeps its
    /// place from one refresh to the next. No tmux (owner 2026-11-13): it shares its sessions with
    /// AI & Agent and the bars must add up, so panes go to "other", as on the CPU bar.
    private static let memoryKinds: [MainCategory] = [.agents, .apps, .orphans, .system]

    private static func ofKind(_ category: MainCategory, _ rows: [PanelRow]) -> [PanelRow] {
        rows.filter { $0.source == .owner && MainWindowModel.matches($0, category) }
    }

    /// Scales `sizes` down to add up to exactly `room`; the rounding goes to the largest.
    private static func shrink(_ sizes: [UInt64], to room: UInt64) -> [UInt64] {
        let sum = sizes.reduce(0, +)
        guard sum > 0 else { return sizes }
        var scaled = sizes.map { sum.dividingFullWidth($0.multipliedFullWidth(by: room)).quotient }
        if let largest = scaled.indices.max(by: { scaled[$0] < scaled[$1] }) {
            scaled[largest] += room - scaled.reduce(0, +)
        }
        return scaled
    }

    /// Physical memory, as a share of the machine: each kind's estimate, the compressor's part,
    /// and the rest of what is used. Estimates count shared pages, so they can add up past the
    /// room left beside the compressor: they then shrink in proportion and say "about".
    public static func physicalMeter(_ host: Host?, rows: [PanelRow], language: Language) -> WhyMeter {
        guard let host, host.memTotalBytes > 0 else {
            return WhyMeter(head: L10n.format(.whyMeterMemory, language, "—", "—", "—"), segments: [])
        }
        let head = L10n.format(.whyMeterMemory, language, Format.bytes(host.memUsedBytes), Format.bytes(host.memTotalBytes),
                               MemoryWording.percent(host.memUsedBytes, of: host.memTotalBytes))
        let compressed = min(host.compressedBytes, host.memUsedBytes)
        let room = host.memUsedBytes - compressed
        let kinds = memoryKinds.map { category -> (category: MainCategory, bytes: UInt64, unread: Bool) in
            let members = ofKind(category, rows)
            return (category, members.reduce(0) { $0 + (MemoryWording.physicalPart($1) ?? 0) }, members.contains { MemoryWording.physicalPart($0) == nil })
        }
        let estimated = kinds.reduce(UInt64(0)) { $0 + $1.bytes }
        let shrunk = estimated > room
        let sizes = shrunk ? shrink(kinds.map(\.bytes), to: room) : kinds.map(\.bytes)
        var pieces = zip(kinds, sizes).compactMap { kind, size -> Piece? in
            guard size > 0 || kind.unread else { return nil }
            let value = shrunk && size > 0 ? L10n.format(.whyMeterAbout, language, Format.bytes(size)) : Diagnosis.memory(size, incomplete: kind.unread, language)
            return Piece(label: kind.category.title(language), amount: Double(size), value: value, category: kind.category)
        }
        if compressed > 0 {
            pieces.append(Piece(label: L10n.text(.whyMeterCompressed, language), amount: Double(compressed), value: Format.bytes(compressed), gray: .compressed))
        }
        if room > estimated {
            pieces.append(Piece(label: L10n.text(.other, language), amount: Double(room - estimated), value: Format.bytes(room - estimated), gray: .used))
        }
        return WhyMeter(head: head, segments: segments(pieces, whole: Double(max(host.memTotalBytes, host.memUsedBytes))))
    }

    /// What lies outside physical memory, by program and before compression: footprint minus
    /// the physical estimate. The bar's whole is its own total, not a capacity. Swap per program
    /// cannot be read, so no part claims to be swap; the machine's swap sits beside the title.
    public static func pagedMeter(_ host: Host?, rows: [PanelRow], language: Language) -> WhyMeter {
        let owners = rows.filter { $0.source == .owner }
        func outside(_ row: PanelRow) -> UInt64 { MemoryWording.physicalPart(row).map { row.memBytes - $0 } ?? 0 }
        let kinds = memoryKinds.map { category in (category: category, bytes: ofKind(category, rows).reduce(UInt64(0)) { $0 + outside($1) }) }
        let total = owners.reduce(UInt64(0)) { $0 + (MemoryWording.physicalPart($1) == nil ? $1.memBytes : outside($1)) }
        let other = total - kinds.reduce(0) { $0 + $1.bytes }
        let incomplete = owners.contains { MemoryWording.physicalPart($0) == nil }
        var pieces = kinds.filter { $0.bytes > 0 }.map {
            Piece(label: $0.category.title(language), amount: Double($0.bytes), value: Format.bytes($0.bytes), category: $0.category)
        }
        if other > 0 || incomplete {
            pieces.append(Piece(label: L10n.text(.other, language), amount: Double(other), value: Diagnosis.memory(other, incomplete: incomplete, language), gray: .used))
        }
        let swapTotal = host?.swapTotalBytes
        let swap = L10n.format(.whyMeterSwap, language, host.map { Format.bytes($0.swapUsedBytes) } ?? "—", swapTotal.map(Format.bytes) ?? "—",
                               host.flatMap { host in swapTotal.map { MemoryWording.percent(host.swapUsedBytes, of: $0) } } ?? "—")
        return WhyMeter(head: L10n.format(.whyMeterPaged, language, Diagnosis.memory(total, incomplete: incomplete, language)), trailing: swap,
                        segments: segments(pieces, whole: Double(total)),
                        note: host.flatMap(Panel.swapFraction) == nil ? nil : L10n.text(.whyMeterSwapNote, language))
    }

    private static func cores(_ value: Double) -> String { String(format: "%.1f", value) }

    public static func cpuMeter(_ report: Report?, rows: [PanelRow], diagnosis: Diagnosis?, language: Language) -> WhyMeter? {
        guard let cpu = report?.host?.cpu, let usage = cpu.usagePct else { return nil }
        guard let count = cpu.logicalCores, count > 0 else {
            return WhyMeter(head: L10n.format(.whyMeterCPUUnknown, language, Format.cpu(usage)), segments: [])
        }
        func read(_ rows: [PanelRow]) -> (cores: Double, value: String) {
            let known = rows.compactMap { $0.cpuPct ?? $0.cpuReadable }
            let unknown = rows.contains { $0.cpuPct == nil }
            let amount = known.reduce(0, +) / 100
            let text = L10n.format(.whyCores, language, cores(amount))
            return (amount, known.isEmpty && unknown ? "—" : unknown ? "≥ " + text : text)
        }
        // The busy state's first suggestion gets its own segment, first.
        let focusID = diagnosis?.state == .cpuBusy ? diagnosis?.suggestions.first?.ownerIDs.first : nil
        let focus = focusID.flatMap { id in rows.first { $0.source == .owner && $0.id == id } }
        let groups = grouped(rows.filter { $0.id != focus?.id })
        var pieces = groups.named.filter { !$0.1.isEmpty }.map { category, rows -> Piece in
            let sum = read(rows)
            let inFocus = focus.flatMap { MainWindowModel.category(of: $0) } == category
            let label = category.title(language)
            return Piece(label: inFocus ? L10n.format(.whyMeterOtherOf, language, label) : label, amount: sum.cores, value: sum.value, category: category)
        }.sorted(by: biggestFirst)
        if !groups.other.isEmpty {
            let sum = read(groups.other)
            pieces.append(Piece(label: L10n.text(.other, language), amount: sum.cores, value: sum.value))
        }
        if let focus {
            let sum = read([focus])
            let name = report?.owners.first { $0.id == focus.id }.map { RowNames.spokenName($0, language) } ?? focus.title
            let label = focus.kind == .agentSession ? L10n.text(.whyMeterThisSession, language) : name
            pieces.insert(Piece(label: label, amount: sum.cores, value: sum.value, focused: true, category: MainWindowModel.category(of: focus)), at: 0)
        }
        let busy = usage / 100 * Double(count)
        let attributed = pieces.reduce(0) { $0 + $1.amount }
        // With unreadable owners the gap is not known to be unattributed: no such segment.
        if !rows.contains(where: { $0.source == .owner && $0.cpuPct == nil }), busy - attributed >= minimumUnattributedCores {
            let rest = busy - attributed
            pieces.append(Piece(label: L10n.text(.whyMeterUnattributed, language), amount: rest,
                                value: L10n.format(.whyCores, language, cores(rest))))
        }
        let whole = max(Double(count), pieces.reduce(0) { $0 + $1.amount })
        return WhyMeter(head: L10n.format(.whyMeterCPU, language, "\(count)", cores(busy)),
                        trailing: cpu.systemPct.map { L10n.format(.whyMeterKernel, language, cores($0 / 100 * Double(count))) },
                        segments: segments(pieces, whole: whole))
    }

    /// The page's bars, those that explain the conclusion first. None while judging.
    public static func meters(_ report: Report?, rows: [PanelRow], diagnosis: Diagnosis?, language: Language) -> [WhyMeter] {
        guard let diagnosis, diagnosis.state != .judging else { return [] }
        let memory = [physicalMeter(report?.host, rows: rows, language: language), pagedMeter(report?.host, rows: rows, language: language)]
        let cpu = cpuMeter(report, rows: rows, diagnosis: diagnosis, language: language).map { [$0] } ?? []
        return diagnosis.state == .cpuBusy ? cpu + memory : memory + cpu
    }

    public static func heading(count: Int, state: MachineState, language: Language) -> WhyHeading? {
        guard (1...3).contains(count) else { return nil }
        // One title for any count, and memory's sort note removed (owner 2026-11-07).
        let note: L10nKey? = state == .cpuBusy ? .whyHeadingCPUNote : nil
        return WhyHeading(title: L10n.text(.whyHeadingTry, language), note: note.map { L10n.text($0, language) })
    }

    public static func buttonTitle(_ kind: Suggestion.Kind, _ language: Language) -> String {
        switch kind {
        case .restart: L10n.text(.whyButtonCommand, language)
        case .browserTabs: L10n.text(.whyButtonParts, language)
        case .idleSessions: L10n.text(.whyButtonSessions, language)
        case .closeOwner: L10n.text(.close, language)
        case .cpu(let pane): L10n.text(pane == nil ? .whyButtonDetails : .whyButtonJump, language)
        }
    }

    /// `secondary` means something else per kind: CPU it may also free (restart), the browsers'
    /// names (tabs), how many sessions (idle), the share of the machine (CPU).
    public static func look(_ s: Suggestion, report: Report?, rows: [PanelRow], language: Language) -> WhySuggestionLook {
        // A kept diagnosis can name owners the latest report no longer has (DiagnosisTracker).
        let owners = s.ownerIDs.compactMap { id in report?.owners.first { $0.id == id } }
        let first = s.ownerIDs.first.flatMap { id in report?.owners.first { $0.id == id } }
        let category = s.ownerIDs.first.flatMap { id in rows.first { $0.id == id } }.flatMap { MainWindowModel.category(of: $0) }
        let upTo = L10n.text(.whyAmountCaption, language)
        var look: WhySuggestionLook
        switch s.kind {
        case .restart:
            look = WhySuggestionLook(category: .system, name: first?.label, tags: s.secondary.map { [.release($0)] } ?? [], amountNote: upTo)
        case .browserTabs:
            look = WhySuggestionLook(category: .apps, name: s.secondary, amountNote: upTo)
        case .idleSessions:
            // The same promise as the card's recovery line: every session, or none (U-BEH-7, U-SPK-6).
            let recoverable = owners.count == s.ownerIDs.count && BatchKillConfirmation.supportsRecovery(owners)
            look = WhySuggestionLook(category: .agents, name: s.secondary,
                                     tags: recoverable ? [.recoverable(L10n.text(.whyTagRecoverable, language))] : [], amountNote: upTo)
        case .closeOwner:
            look = WhySuggestionLook(category: category, name: first.map { RowNames.spokenName($0, language) }, amountNote: upTo)
        case .cpu:
            look = WhySuggestionLook(category: category, name: first.map { RowNames.spokenName($0, language) }, amountNote: s.secondary)
        }
        if report == nil { look.name = nil }
        return look
    }

    /// Diagnosis keeps these two lists as local constants and the judging layer is not
    /// this phase's to change (plan D7); the check compares the totals, so a drift fails.
    private static let browserNames = ["com.google.Chrome": "Chrome", "com.brave.Browser": "Brave"]
    private static let tabNames: Set<String> = ["标签页进程", "Tab processes"]

    public static func browserParts(_ suggestion: Suggestion, report: Report?, language: Language) -> [WhyDetailRow] {
        guard suggestion.kind == .browserTabs, let report else { return [] }
        return suggestion.ownerIDs.compactMap { id -> WhyDetailRow? in
            guard let owner = report.owners.first(where: { $0.id == id }), let browser = browserNames[owner.bundleID ?? ""] else { return nil }
            let tabs = owner.parts.filter { tabNames.contains($0.name) }
            let bytes = tabs.reduce(UInt64(0)) { $0 + $1.memBytes }
            let incomplete = owner.unknownMemCount > 0 || tabs.contains { $0.unknownMemCount > 0 }
            let processes: Int = tabs.reduce(0) { $0 + $1.processCount }
            let name = L10n.format(.whyTabParts, language, browser, "\(processes)")
            return WhyDetailRow(id: id, name: name, value: Diagnosis.memory(bytes, incomplete: incomplete, language), bytes: bytes)
        }.sorted { $0.bytes == $1.bytes ? $0.id < $1.id : $0.bytes > $1.bytes }
    }

    private static func sessionRow(_ owner: Owner, name: String, detail: String?, _ language: Language) -> WhyDetailRow {
        WhyDetailRow(id: owner.id, name: name, detail: detail,
                     value: Diagnosis.memory(owner.memBytes, incomplete: owner.unknownMemCount > 0, language), bytes: owner.memBytes)
    }

    public static func idleRows(_ candidates: [Owner], language: Language) -> [WhyDetailRow] {
        zip(candidates, RowNames.uniqueTitles(candidates, language)).map { owner, name in
            sessionRow(owner, name: name, detail: owner.agent?.idleSeconds.map { L10n.format(.idleFor, language, Format.duration($0, language)) }, language)
        }
    }

    public static func batchRows(_ confirmation: BatchKillConfirmation, language: Language) -> [WhyDetailRow] {
        zip(confirmation.owners, RowNames.uniqueTitles(confirmation.owners, language)).map {
            sessionRow($0, name: $1, detail: nil, language)
        }
    }

    /// One line per session: ended, or what each process that did not end answered.
    public static func batchResultRows(_ result: BatchKillOutcome, language: Language) -> [WhyDetailRow] {
        // `sessions` is built from `confirmation.owners`, one to one and in order.
        zip(batchRows(result.confirmation, language: language), result.sessions).map { row, session in
            let lines: [String] = session.failures.map { L10n.format(.processNumber, language, String($0.pid)) + " " + $0.text }
            let reason = lines.isEmpty ? L10n.text(.unknownStatus, language) : lines.joined(separator: " · ")
            var row = row
            row.value = session.succeeded ? L10n.text(.terminated, language) : reason
            row.warn = !session.succeeded
            return row
        }
    }

    /// The panel's and the toolbar's header: one conclusion with the page below it (U-BEH-14);
    /// without a diagnosis, or when it says "not slow", the same header as before. In CPU
    /// order the figure it replaces moves into the line under it, so it is not lost. The
    /// hover carries the conclusion whole, because the toolbar's pill can cut a long name.
    public static func header(_ host: Host?, sort: SortKey, diagnosis: Diagnosis?, _ language: Language) -> Header {
        var header = Panel.header(host, sort: sort, language)
        guard let diagnosis, headerLevel(diagnosis) != nil else { return header }
        if sort == .cpu { header.detail = [header.headline, header.detail].compactMap { $0 }.joined(separator: " · ") }
        header.headline = diagnosis.headline
        header.help = [diagnosis.headline, header.help].compactMap { $0 }.joined(separator: "\n")
        return header
    }

    /// The panel says a problem once, in its diagnosis block (U-BEH-14). So the header has no
    /// first line in memory order, only its numbers; in CPU order that line is a figure. While
    /// checking there is no block, and the header says so itself.
    public static func panelHeader(_ host: Host?, sort: SortKey, diagnosis: Diagnosis?, _ language: Language) -> Header? {
        guard diagnosis?.state.isProblem == true else { return header(host, sort: sort, diagnosis: diagnosis, language) }
        return sort == .cpu ? Panel.header(host, sort: .cpu, language) : nil
    }

    /// The toolbar pill's level for that conclusion; nil when it keeps today's. Still
    /// checking raises no flag (plan D1).
    public static func headerLevel(_ diagnosis: Diagnosis?) -> Level? {
        switch diagnosis?.state {
        case .memoryShort: .act
        case .cpuBusy: .watch
        case .judging: .ok
        case .calm, nil: nil
        }
    }

    /// One sentence for the panel (plan D8; Diagnosis.explanation runs to several).
    public static func panelSentence(_ diagnosis: Diagnosis, report: Report?, rows: [PanelRow], language: Language) -> String? {
        guard let host = report?.host else { return nil }
        let count = host.cpu?.logicalCores.flatMap { $0 > 0 ? $0 : nil }
        let usage = host.cpu?.usagePct
        let busy = count.flatMap { count in usage.map { cores($0 / 100 * Double(count)) } }
        switch diagnosis.state {
        case .memoryShort:
            let total = footprint(rows.filter { $0.source == .owner }, language).value
            let sentence = L10n.format(.whyPanelMemory, language, total, Format.bytes(host.memTotalBytes))
            guard (usage ?? 0) >= cpuBusyPct, let count, let busy else { return sentence }
            return sentence + (language == .en ? ". " : "。") + L10n.format(.whyPanelCPUAlso, language, busy, "\(count)")
        case .cpuBusy:
            guard let usage else { return nil }
            guard let count, let busy else { return L10n.format(.whyCPUUnknownCores, language, Format.cpu(usage)) }
            return L10n.format(.whyMeterCPU, language, "\(count)", busy)
        case .judging, .calm:
            return nil
        }
    }

    public static func panelCaption(_ diagnosis: Diagnosis, language: Language) -> String? {
        guard let title = heading(count: diagnosis.suggestions.count, state: diagnosis.state, language: language)?.title else { return nil }
        guard diagnosis.state == .memoryShort else { return title }
        let total = diagnosis.suggestions.reduce(UInt64(0)) { $0 + ($1.amountBytes ?? 0) }
        return L10n.format(.whyPanelCaption, language, title,
                           Diagnosis.memory(total, incomplete: diagnosis.suggestions.contains(where: \.readIncomplete), language))
    }

    /// A line with Activity Monitor's name made a link that opens it (the calm page's last
    /// line, owner 2026-11-07). Other lines come back as plain text.
    public static func linked(_ line: String, language: Language) -> AttributedString {
        var text = AttributedString(line)
        if let range = text.range(of: L10n.text(.whyActivityMonitor, language)) {
            text[range].link = URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
        }
        return text
    }

    /// The left column's entry for this page: "系统正常" while calm, tight included, so a
    /// calm machine is not filed under "slow" (owner 2026-11-07); the slow name otherwise.
    public static func name(_ state: MachineState?, language: Language) -> String {
        if case .calm? = state { return L10n.text(.whyCategoryCalm, language) }
        return L10n.text(.whyCategory, language)
    }

    /// "卡顿排查 · 22:38 判断，每 2 秒更新", "系统正常 · …" while calm; the name alone until
    /// there is a readable time.
    public static func eyebrow(_ report: Report?, state: MachineState?, interval: Double, language: Language) -> String {
        let name: String
        if case .calm? = state { name = L10n.text(.whyCategoryCalm, language) } else { name = L10n.text(.whyEyebrowName, language) }
        guard let taken = report.flatMap({ Panel.parseDate($0.takenAt) }) else { return name }
        return L10n.format(.whyEyebrow, language, name, String(Format.localTime(taken).suffix(5)), String(format: "%g", interval))
    }
}
