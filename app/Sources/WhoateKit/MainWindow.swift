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
    ]

    public static func isAIApp(_ row: PanelRow) -> Bool {
        row.kind == .app && aiApps.contains(String(row.id.dropFirst("app:".count)))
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
        case .tmux: return row.kind == .tmuxPane
        case .agents: return row.kind == .agentSession || isAIApp(row)
        case .apps: return row.kind == .app && !isAIApp(row)
        case .orphans: return row.kind == .orphan
        case .system: return row.kind == .system || row.kind == .service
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

    /// The kind category that lists `row`; nil for process groups and unknown kinds.
    public static func category(of row: PanelRow) -> MainCategory? {
        [MainCategory.tmux, .agents, .apps, .orphans, .system].first { matches(row, $0) }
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

/// One bar of the page: a sentence above it, sized segments, and for memory the line
/// where physical memory ends.
public struct WhyMeter: Equatable, Sendable {
    public struct Segment: Equatable, Sendable {
        public var label: String
        public var value: String
        /// Which kind's colour it takes; nil for "other" and "unattributed", which have none.
        public var category: MainCategory? = nil
        public var fraction: Double
        /// Wide enough to carry its words; a narrower one keeps them in its hover.
        public var showsLabel: Bool
        /// The first suggestion's own segment, when the machine's CPU is busy.
        public var focused = false
        public var text: String { label + " " + value }
    }
    public var head: String
    public var trailing: String?
    public var segments: [Segment]
    /// Physical memory as a fraction of the bar; nil when programs fit inside it.
    public var limitFraction: Double?
    public var overNote: String?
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
    /// Below this a segment is too narrow for its words.
    private static let labelFraction = 0.12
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
    }

    private static func biggestFirst(_ a: Piece, _ b: Piece) -> Bool {
        a.amount == b.amount ? a.label < b.label : a.amount > b.amount
    }

    private static func segments(_ pieces: [Piece], whole: Double) -> [WhyMeter.Segment] {
        pieces.map { piece in
            let fraction = whole > 0 ? piece.amount / whole : 0
            return WhyMeter.Segment(label: piece.label, value: piece.value, category: piece.category, fraction: fraction,
                                    showsLabel: fraction >= labelFraction, focused: piece.focused)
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

    public static func memoryMeter(_ report: Report?, rows: [PanelRow], language: Language) -> WhyMeter? {
        guard let host = report?.host else { return nil }
        let groups = grouped(rows)
        let owners = groups.named.flatMap(\.1) + groups.other
        let total = footprint(owners, language)
        var pieces = groups.named.filter { !$0.1.isEmpty }.map { category, rows -> Piece in
            let sum = footprint(rows, language)
            return Piece(label: category.title(language), amount: Double(sum.bytes), value: sum.value, category: category)
        }.sorted(by: biggestFirst)
        if !groups.other.isEmpty {
            let sum = footprint(groups.other, language)
            pieces.append(Piece(label: L10n.text(.other, language), amount: Double(sum.bytes), value: sum.value))
        }
        let physical = host.memTotalBytes
        var meter = WhyMeter(head: L10n.format(.whyMeterMemory, language, total.value),
                             trailing: L10n.format(.whyMeterPhysical, language, Format.bytes(physical)),
                             segments: segments(pieces, whole: Double(max(total.bytes, physical))))
        if total.bytes > physical && physical > 0 {
            let excess = Diagnosis.memory(total.bytes - physical, incomplete: owners.contains { $0.unknownMemCount > 0 }, language)
            meter.limitFraction = Double(physical) / Double(total.bytes)
            meter.overNote = L10n.format(.whyMeterOver, language, Format.bytes(physical), excess)
        }
        return meter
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
            let name = report?.owners.first { $0.id == focus.id }?.label ?? focus.title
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

    /// The page's bars, the one that explains the conclusion first. None while judging.
    public static func meters(_ report: Report?, rows: [PanelRow], diagnosis: Diagnosis?, language: Language) -> [WhyMeter] {
        guard let diagnosis, diagnosis.state != .judging else { return [] }
        let memory = memoryMeter(report, rows: rows, language: language)
        let cpu = cpuMeter(report, rows: rows, diagnosis: diagnosis, language: language)
        return (diagnosis.state == .cpuBusy ? [cpu, memory] : [memory, cpu]).compactMap { $0 }
    }

    public static func heading(count: Int, state: MachineState, language: Language) -> WhyHeading? {
        let title: L10nKey
        switch count {
        case 1: title = .whyHeadingOne
        case 2: title = .whyHeadingTwo
        case 3: title = .whyHeadingThree
        default: return nil
        }
        let note: L10nKey? = switch state {
        case .memoryShort: .whyHeadingMemoryNote
        case .cpuBusy: .whyHeadingCPUNote
        case .judging, .calm: nil
        }
        return WhyHeading(title: L10n.text(title, language), note: note.map { L10n.text($0, language) })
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
        let footprint = L10n.text(.memFootprint, language)
        var look: WhySuggestionLook
        switch s.kind {
        case .restart:
            look = WhySuggestionLook(category: .system, name: first?.label, tags: s.secondary.map { [.release($0)] } ?? [], amountNote: footprint)
        case .browserTabs:
            look = WhySuggestionLook(category: .apps, name: s.secondary, amountNote: footprint)
        case .idleSessions:
            // The same promise as the card's recovery line: every session, or none (U-BEH-7, U-SPK-6).
            let recoverable = owners.count == s.ownerIDs.count && BatchKillConfirmation.supportsRecovery(owners)
            look = WhySuggestionLook(category: .agents, name: s.secondary,
                                     tags: recoverable ? [.recoverable(L10n.text(.whyTagRecoverable, language))] : [], amountNote: footprint)
        case .closeOwner:
            look = WhySuggestionLook(category: category, name: first?.label, amountNote: footprint)
        case .cpu:
            look = WhySuggestionLook(category: category, name: first?.label, amountNote: s.secondary)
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

    /// A session's name in a list: its title, then the pane that tells two alike apart.
    private static func sessionName(_ owner: Owner, _ language: Language) -> String {
        let title = RowNames.title(owner, language)
        return owner.origin?.tmuxPane.map { title + " · " + $0 } ?? title
    }

    private static func sessionRow(_ owner: Owner, detail: String?, _ language: Language) -> WhyDetailRow {
        WhyDetailRow(id: owner.id, name: sessionName(owner, language), detail: detail,
                     value: Diagnosis.memory(owner.memBytes, incomplete: owner.unknownMemCount > 0, language), bytes: owner.memBytes)
    }

    public static func idleRows(_ candidates: [Owner], language: Language) -> [WhyDetailRow] {
        candidates.map { owner in
            sessionRow(owner, detail: owner.agent?.idleSeconds.map { L10n.format(.idleFor, language, Format.duration($0, language)) }, language)
        }
    }

    public static func batchRows(_ confirmation: BatchKillConfirmation, language: Language) -> [WhyDetailRow] {
        confirmation.owners.map { sessionRow($0, detail: nil, language) }
    }

    /// One line per session: ended, or what each process that did not end answered.
    public static func batchResultRows(_ result: BatchKillOutcome, language: Language) -> [WhyDetailRow] {
        // `sessions` is built from `confirmation.owners`, one to one and in order.
        zip(result.confirmation.owners, result.sessions).map { owner, session in
            let lines: [String] = session.failures.map { L10n.format(.processNumber, language, String($0.pid)) + " " + $0.text }
            let reason = lines.isEmpty ? L10n.text(.unknownStatus, language) : lines.joined(separator: " · ")
            let value = session.succeeded ? L10n.text(.terminated, language) : reason
            return WhyDetailRow(id: owner.id, name: sessionName(owner, language), value: value, bytes: owner.memBytes, warn: !session.succeeded)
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
            return sentence + L10n.format(.whyPanelCPUAlso, language, busy, "\(count)")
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

    /// "为什么卡 · 22:38 判断，每 2 秒更新"; the name alone until there is a readable time.
    public static func eyebrow(_ report: Report?, interval: Double, language: Language) -> String {
        let name = L10n.text(.whyCategory, language)
        guard let taken = report.flatMap({ Panel.parseDate($0.takenAt) }) else { return name }
        return L10n.format(.whyEyebrow, language, name, String(Format.localTime(taken).suffix(5)), String(format: "%g", interval))
    }
}
