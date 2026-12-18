// App state: periodic ticks off the main thread and the two-step close flow.
import Foundation
import Observation

@MainActor @Observable
public final class AppModel {
    /// Visible views retain the approved 2 s cadence. Hidden menus sample host
    /// every 5 s and make one full tick, engine still paused, every 30 s. These are
    /// the standard profile's; the running cadence follows `profile` (Phase 11).
    public static let refreshInterval: Double = RefreshProfile.standard.visible
    public static let hiddenInterval: Double = RefreshProfile.standard.hidden
    public static let hiddenFullInterval: Double = RefreshProfile.standard.hiddenFull

    public enum CloseFlow: Equatable {
        case idle
        case confirm(KillConfirmation)
        case running(KillConfirmation)
        case result(KillOutcome)
        case forcing(KillOutcome)
        case failed(String)
    }

    public enum BatchCloseFlow: Equatable {
        case idle, confirm(BatchKillConfirmation), validating(BatchKillConfirmation), running(BatchKillConfirmation)
        case result(BatchKillOutcome), forcing(BatchKillOutcome), failed(String)
    }
    public private(set) var batchClose: BatchCloseFlow = .idle
    public private(set) var batchRemovedCount = 0
    public var batchRemovalNotice: String? {
        batchRemovedCount > 0 ? L10n.format(.batchRemoved, language, "\(batchRemovedCount)") : nil
    }
    public var idleSessions: IdleSessions? { report.map(IdleSessions.make) }
    public var unknownIdleNotice: String? {
        guard let count = idleSessions?.unknownCount, count > 0 else { return nil }
        return L10n.format(.batchUnknown, language, "\(count)")
    }
    public private(set) var closeSending = false
    @ObservationIgnored private var closeGeneration: UInt64 = 0

    public func requestBatchClose(ownerIDs: [String]? = nil, from origin: CloseOrigin = .main) {
        guard !closeSending, let candidates = idleSessions?.candidates else { return }
        closeGeneration &+= 1
        let selected = ownerIDs.map(Set.init)
        let confirmation = BatchKillConfirmation(owners: candidates.filter { selected?.contains($0.id) ?? true }, language: language)
        closeOrigin = origin
        close = .idle; closing = nil
        batchRemovedCount = 0
        batchClose = .confirm(confirmation)
    }
    public func removeBatchSession(_ ownerID: String) {
        guard !closeSending, case .confirm(let confirmation) = batchClose else { return }
        batchClose = .confirm(confirmation.removing(ownerID, language: language))
    }
    public func cancelBatchClose() {
        guard batchClose != .idle else { return }
        closeGeneration &+= 1; batchClose = .idle; batchRemovedCount = 0
    }

    public func confirmBatchClose(force: Bool = false) async {
        guard !closeSending else { return }
        let confirmation: BatchKillConfirmation
        let previous: BatchKillOutcome?
        switch batchClose {
        case .confirm(let selected) where !force && selected.canSend:
            confirmation = selected; previous = nil
            batchClose = .validating(selected)
        case .result(let result) where force && !result.forceAttempted && !result.outcome.stillAlive.isEmpty:
            confirmation = result.confirmation; previous = result
            batchClose = .forcing(result)
        default: return
        }
        // The same lease spans revalidation and signal delivery. Cancelling a
        // card invalidates its answer, not the in-flight FFI pending-slot lease.
        closeSending = true
        defer { closeSending = false }
        let token = closeGeneration
        var validated = confirmation
        if !force {
            trace("batch-recheck selected=\(confirmation.owners.count)")
            guard let engine else {
                batchClose = .failed(L10n.format(.batchRefreshFailed, language, L10n.text(.engineFailed, language)))
                return
            }
            let fresh = await Task.detached(priority: .utility) { engine.tick() }.value
            guard token == closeGeneration else { return }
            switch fresh {
            case .failure(let error):
                trace("batch-recheck failed code=\(error.code)")
                batchClose = .failed(L10n.format(.batchRefreshFailed, language, error.message))
                return
            case .value(let report):
                let ids = Set(confirmation.owners.map(\.id))
                let eligible = IdleSessions.make(report).candidates.filter { ids.contains($0.id) }
                validated = BatchKillConfirmation(owners: eligible, language: language)
                batchRemovedCount = confirmation.owners.count - eligible.count
                trace("batch-recheck removed=\(batchRemovedCount) remaining=\(eligible.count)")
                guard validated.canSend else { batchClose = .failed(L10n.text(.batchNoneLeft, language)); return }
                batchClose = .running(validated)
            }
        }
        let pids = previous?.outcome.stillAlive ?? validated.pids
        let kill = kill
        trace("close-send batch=true force=\(force) targets=\(pids.count)")
        let (code, decoded) = await Task.detached { kill(pids, force) }.value
        guard token == closeGeneration else { return }
        switch decoded {
        case .value(let result):
            let outcome = previous?.merging(code: code, force: result, language: language)
                ?? BatchKillOutcome(confirmation: validated, outcome: KillOutcome(code: code, result: result, language: language), language: language)
            batchClose = .result(outcome)
            trace("close-result batch=true code=\(code) failed=\(outcome.sessions.filter { !$0.succeeded }.count)")
        case .failure(let error):
            trace("close-result batch=true error=\(error.code)")
            batchClose = .failed(L10n.format(.killFailed, language, error.message))
        }
    }

    // MARK: The "why slow" page. Its view state lives here: no @State under CLT (research F1).

    /// A failed pane jump, shown on the suggestion it was for: the detail column's message
    /// follows the selected row, and this page has none (research F10).
    public struct WhyNotice: Equatable, Sendable {
        public var id: String
        public var text: String
    }
    public private(set) var whyExpanded = Set<String>()
    public private(set) var idleDeselected = Set<String>()
    public private(set) var whyJumpNotice: WhyNotice?
    /// A panel click is opening the main window: the visibility reset that the window's
    /// arrival causes must not fold the row the click asked for.
    @ObservationIgnored private var whyFocusArriving = false

    /// The panel's list under the diagnosis block, so the panel does not grow much (U-BEH-8).
    /// Owner 2026-11-06: the same rows with or without a diagnosis; the panel keeps one
    /// height and they scroll under the diagnosis block (was: two rows, U-BEH-8).
    public var panelRows: [PanelRow] { rows }
    public var selectedIdleIDs: [String] {
        (idleSessions?.candidates ?? []).map(\.id).filter { !idleDeselected.contains($0) }
    }
    /// The sidebar's selection. SwiftUI reports the current row again; that is no choice.
    public func selectCategory(_ next: MainCategory) {
        guard next != category else { return }
        markMainSelection()
        category = next
        keepSelectionInList()
    }
    /// Owner 2026-11-25 (review L4): the detail follows the list. A list that does not hold
    /// the selected row selects its first row instead, or nothing when it is empty. The
    /// slowdown page has no list and keeps the selection for the way back.
    func keepSelectionInList() {
        guard category != .why, report != nil else { return }
        let listed = rows(limit: .max).filter { MainWindowModel.matches($0, category) }
        if let id = selectedOwnerID, listed.contains(where: { $0.id == id }) { return }
        let shown = category == .tmux
            ? MainWindowModel.tmuxList(MainWindowModel.tmuxGroups(listed, sort: sort), expanded: expandedPanes).map(\.id)
            : listed.map(\.id)
        selectedOwnerID = shown.first
    }
    /// Carries out a landing the rules in `decideDefaultTarget` chose, once.
    public func applyDefaultTarget() {
        switch consumeDefaultTarget() {
        case .why: category = .why
        case .all: category = .all
        case nil: break
        }
    }
    public func toggleSuggestion(_ id: String) {
        if whyExpanded.remove(id) == nil { whyExpanded.insert(id) }
    }
    /// A click in the panel's block; call after opening the window (research F11).
    public func focusSuggestion(_ id: String) {
        markMainSelection()
        category = .why
        whyExpanded.insert(id)
        whyFocusArriving = !mainVisible
    }
    public func setIdleSession(_ id: String, selected: Bool) {
        if selected { idleDeselected.remove(id) } else { idleDeselected.insert(id) }
    }
    public func requestSelectedBatchClose() {
        let selected = selectedIdleIDs
        guard !selected.isEmpty else { return }
        requestBatchClose(ownerIDs: selected, from: .main)
    }
    public func finishWhyJump(_ message: String?, for id: String) {
        if let message {
            whyJumpNotice = WhyNotice(id: id, text: message)
        } else if whyJumpNotice?.id == id {
            whyJumpNotice = nil
        }
    }
    /// Ends whichever close flow is showing, batch or single.
    public func dismissClose() {
        if batchClose != .idle { cancelBatchClose() } else { cancelClose() }
    }

    /// Automation and replays only (WHOATE_UI_CONFIRM=batch, WHOATE_UI_FIXTURE): answers like
    /// the core and sends nothing.
    /// `partial`: first pid still alive, third refused, the rest ended; force ends the survivor.
    /// The demo sessions have two pids each, so these land on two sessions: one turns
    /// into a success after the force, the other stays a failure.
    /// `ok` or no step: all ended. Any other step: all refused.
    public nonisolated static func automationBatchKill(step: String?) -> @Sendable ([Int32], Bool) -> (code: Int32, result: Decoded<KillResult>) {
        { pids, force in
            let results = pids.enumerated().map { index, pid -> [String: Any] in
                var (status, reason): (String, String?) = ("terminated", nil)
                if !force {
                    switch (step ?? "ok", index) {
                    case ("ok", _): break
                    case ("partial", 0): status = "still_alive"
                    case ("partial", 2): (status, reason) = ("refused", "protected_or_unknown_identity")
                    case ("partial", _): break
                    default: (status, reason) = ("refused", "protected_or_unknown_identity")
                    }
                }
                return ["pid": pid, "status": status, "reason": reason as Any? ?? NSNull()]
            }
            let json: [String: Any] = [
                "executed": true, "missing_targets": [String](), "results": results,
                "memory": ["before": ["unknown_count": 0], "basis": "automation", "physical_memory_change_bytes": 412 << 20],
            ]
            guard let data = try? JSONSerialization.data(withJSONObject: json),
                  let result = try? JSONDecoder().decode(KillResult.self, from: data) else {
                return (1, .failure(FFIError(code: 1, message: "automation: no signal sent")))
            }
            return (result.results.allSatisfy { $0.status == .terminated } ? 0 : 1, .value(result))
        }
    }

    /// Replayed data names whatever pids the fixture has, and a real process can hold one of
    /// them, so a replay never sends a signal: a close by hand gets the same result pages
    /// from the stand-in. Called as the model is made, before any window or click exists.
    public func useStandInWhenReplaying(_ automation: Automation) {
        if automation.replaysFixture { kill = Self.automationBatchKill(step: automation.closeStep) }
    }

    /// The interface language; the engine is told on its next tick (Phase 11: 立即生效).
    /// Hidden (only the settings window open), the next sample is the paused full tick,
    /// so the engine hears it now rather than at the next 30/60 s full sample (review C:B1).
    public var language: Language {
        didSet {
            guard language != oldValue else { return }
            if fullRefresh, let diagnosisReport {
                let localized = Diagnosis.make(diagnosisReport, language: language)
                diagnosisTracker.replacePresentation(localized)
                diagnosis = localized
            }
            if !fullRefresh { lastFullAt = nil }
            refreshNow()
            languageRefreshRevision = revision
        }
    }
    /// Background refresh cadence; a change takes effect from the next sleep.
    public var profile: RefreshProfile = .standard {
        didSet { if profile != oldValue { refreshNow() } }
    }
    /// Notification feeds (Phase 11): every host value, every published report.
    @ObservationIgnored public var onHost: (@MainActor (Host) -> Void)?
    @ObservationIgnored public var onReport: (@MainActor (Report) -> Void)?
    public var sort: SortKey = .memory
    public private(set) var report: Report?
    public private(set) var diagnosis: Diagnosis?
    public enum DefaultTarget: Equatable, Sendable { case why, all }
    public private(set) var pendingDefaultTarget: DefaultTarget?
    @ObservationIgnored private var waitingForDefault = false
    @ObservationIgnored private var diagnosisTracker = DiagnosisTracker()
    /// Only the displayed report, for translation without advancing debounce.
    @ObservationIgnored private var diagnosisReport: Report?

    /// Phase 04 calls this from open(nil)/open(id), using actual window creation.
    public func noteMainOpen(ownerID: String? = nil, isNewWindow: Bool) {
        if ownerID != nil { markMainSelection(); return }
        guard isNewWindow else { return }
        waitingForDefault = true
        pendingDefaultTarget = nil
        decideDefaultTarget()
    }
    /// Phase 04 calls this before applying a user sidebar/row selection.
    public func markMainSelection() { waitingForDefault = false; pendingDefaultTarget = nil }
    public func consumeDefaultTarget() -> DefaultTarget? {
        defer { pendingDefaultTarget = nil }
        return pendingDefaultTarget
    }
    private func decideDefaultTarget() {
        guard fullRefresh, waitingForDefault, let state = diagnosis?.state, state != .judging else { return }
        pendingDefaultTarget = state.category == MachineState.calm(tight: false).category ? .all : .why
        waitingForDefault = false
    }
    public private(set) var engineFailed = false
    public private(set) var lastError: String?
    public private(set) var host: Host?
    public private(set) var hostError: String?
    public private(set) var hostTakenAt: String?
    public var refreshError: String? {
        let errors = [lastError, hostError].compactMap { $0 }
        return errors.isEmpty ? nil : errors.joined(separator: "; ")
    }
    public var close: CloseFlow = .idle
    /// A jump message belongs to the owner it was for: a new selection clears it.
    public var selectedOwnerID: String? {
        didSet {
            guard selectedOwnerID != oldValue else { return }
            notice = nil
            markMainSelection()
        }
    }
    /// Main window sidebar selection.
    public var category: MainCategory = .all
    /// A selection made by whoate rather than by a click in the list (a pane's
    /// session, a panel row, automation): the list scrolls it to the centre (R9).
    /// `serial` changes on every request, so the same row can be asked twice.
    public struct ScrollRequest: Equatable, Sendable {
        public var id: String
        public var serial: Int
    }
    public private(set) var scrollRequest: ScrollRequest?
    /// The last request the list carried out (view state lives here: no @State under CLT).
    @ObservationIgnored public var scrolledSerial = 0
    /// The action bar's message for the selected owner: a tmux jump result (no client,
    /// no terminal, failure; nil after success) or "copied".
    public private(set) var notice: String?
    /// Main window list rows on screen now (onAppear/onDisappear); they get full histories.
    @ObservationIgnored private var visibleMainRows = Set<String>()
    /// ceiling: one whoate_why per visible row per visible tick; a tall window shows
    /// about 30 rows, so at most this many are fetched beyond the first rows.
    public static let visibleHistoryRows = 40
    /// Main window rows that get a full history while it is open (design round 1, finding 2).
    /// ceiling: one whoate_why per row per visible tick (P08-PANEL-WHY-COST); with the
    /// visible rows below, at most 60 per tick. Batch the FFI call if QA26 (recorded) grows.
    public static let mainHistoryRows = 20
    /// Panel row whose advice text is expanded.
    public var expandedAdvice: String?
    /// tmux list (owner 2026-11-14): panes whose sessions are shown; folded by default.
    public var expandedPanes: Set<String> = []
    public func togglePane(_ id: String) {
        if expandedPanes.contains(id) { expandedPanes.remove(id) } else { expandedPanes.insert(id) }
    }
    /// First launch when the menu bar item cannot be pointed at (Phase 11, research F11):
    /// the main window says where whoate lives instead.
    public var firstLaunchBanner = false
    /// Raw (not downsampled) history of the owners the panel can show, by owner id.
    /// A tick's own history is capped at 60 evenly spaced points, which hides gaps.
    public private(set) var histories: [String: [HistoryPoint]] = [:]
    /// The selected owner's processes from its whoate_why (R4, R8); empty until it arrives.
    public private(set) var selectedProcs: (owner: String, procs: [ProcBrief])?
    public func procs(_ ownerID: String) -> [ProcBrief] {
        selectedProcs?.owner == ownerID ? selectedProcs?.procs ?? [] : []
    }
    /// CPU-mode order shared by the panel and the main window (10 s average, hover freeze).
    public private(set) var cpuOrder = CPUOrder()

    @ObservationIgnored private var engine: (any RefreshEngine)?
    @ObservationIgnored private let makeEngine: @Sendable () -> (any RefreshEngine)?
    @ObservationIgnored private let sampleHost: @Sendable () -> Decoded<HostSample>
    @ObservationIgnored private let sleep: @Sendable (Double) async throws -> Void
    @ObservationIgnored private let trace: @Sendable (String) -> Void
    @ObservationIgnored private let now: @Sendable () -> Double
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var sleeper: Task<Void, Error>?
    @ObservationIgnored private var running = false
    @ObservationIgnored private var refreshing = false
    @ObservationIgnored private var revision: UInt64 = 0
    @ObservationIgnored private var languageRefreshRevision: UInt64?
    @ObservationIgnored private var panelVisible = false
    @ObservationIgnored private var mainVisible = false
    @ObservationIgnored private var engineIsActive = false
    /// The language the engine was last told; nil until the first call.
    @ObservationIgnored private var engineLanguage: Language?
    /// Start of the latest full tick, visible or hidden, on the `now` clock.
    @ObservationIgnored private var lastFullAt: Double?

    public init(language: Language, makeEngine: @escaping @Sendable () -> (any RefreshEngine)?,
                sampleHost: @escaping @Sendable () -> Decoded<HostSample> = { Engine.host() },
                trace: @escaping @Sendable (String) -> Void = { _ in },
                now: @escaping @Sendable () -> Double = { ProcessInfo.processInfo.systemUptime },
                sleep: @escaping @Sendable (Double) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }) {
        self.language = language
        self.makeEngine = makeEngine
        self.sampleHost = sampleHost
        self.sleep = sleep
        self.trace = trace
        self.now = now
    }
    public var fullRefresh: Bool { panelVisible || mainVisible }
    public func setVisible(panel: Bool? = nil, main: Bool? = nil) {
        // A closing panel may never report the pointer leaving its list, and a
        // late hover-in can arrive after it closed: any panel change unfreezes.
        if panel != nil { cpuOrder.freeze(false) }
        let previous = fullRefresh
        if let panel { panelVisible = panel }
        if let main { mainVisible = main }
        let focusArriving = main == true && whyFocusArriving
        if main == true { whyFocusArriving = false }
        guard fullRefresh != previous else { return }
        if fullRefresh {
            diagnosisTracker = DiagnosisTracker()
            diagnosisReport = nil
            diagnosis = nil
            if !focusArriving { whyExpanded = [] }
            idleDeselected = []
            whyJumpNotice = nil
        }
        refreshNow()
    }

    /// Drops the current sleep (and any in-flight result) so the loop samples again now.
    private func refreshNow() {
        revision &+= 1
        sleeper?.cancel()
    }

    public var rows: [PanelRow] { rows(limit: Panel.rowLimit) }

    public func setMainRow(_ id: String, visible: Bool) {
        if visible { visibleMainRows.insert(id) } else { visibleMainRows.remove(id) }
    }

    /// A tmux jump finished: its message shows only if its owner is still the selected one.
    public func finishJump(_ message: String?, for ownerID: String) {
        if selectedOwnerID == ownerID { notice = message }
    }

    /// Panel and main window rows. Memory order is Panel.rows' own; CPU order is `cpuOrder`.
    /// Names are made unique over the whole list, then cut to `limit`.
    public func rows(limit: Int) -> [PanelRow] {
        guard let report else { return [] }
        let all = Panel.rows(report, sort: sort, language: language, limit: .max, histories: histories)
        let ordered = sort == .cpu ? cpuOrder.arrange(all) : all
        return Array(RowNames.apply(ordered, report: report, language: language).prefix(limit))
    }

    /// The pointer is over the panel list: CPU order holds still, values keep updating.
    public func setListHovered(_ hovered: Bool) { cpuOrder.freeze(hovered) }

    public func owner(_ id: String) -> Owner? { report?.owners.first { $0.id == id } }

    /// WHOATE_UI_SELECT, a pane's session list (R3) and a panel row opening the main
    /// window share this one selection path: the row's category, then a scroll to it (R9).
    /// A click in the list sets `selectedOwnerID` directly and never scrolls.
    public func select(_ value: String) {
        let (category, id) = MainWindowModel.select(value, rows: rows(limit: .max))
        show(category, id)
    }

    /// A line of an expanded suggestion (U-BEH-14): the owner's details under "all",
    /// whatever its kind. Stays inside whoate, and leaves the checkboxes and the open card alone.
    public func showOwner(_ id: String) { show(.all, id) }

    private func show(_ category: MainCategory, _ id: String?) {
        markMainSelection()
        self.category = category
        selectedOwnerID = id
        if let id { scrollRequest = ScrollRequest(id: id, serial: (scrollRequest?.serial ?? 0) + 1) }
    }

    /// The main window selection for a double-clicked panel row (R14), from the rows now.
    public func panelTarget(_ row: PanelRow) -> String? {
        MainWindowModel.panelTarget(row, rows: rows(limit: .max))
    }

    /// "已复制" in the action bar's message for two seconds (R4).
    public func markCopied(_ ownerID: String) {
        guard selectedOwnerID == ownerID else { return }
        let text = L10n.text(.copied, language)
        notice = text
        let sleep = sleep
        Task { [weak self] in
            try? await sleep(2)
            if self?.notice == text { self?.notice = nil }
        }
    }

    public func start() {
        guard !running else { return }
        running = true
        revision &+= 1
        guard loop == nil else { return }
        loop = Task { [weak self] in
            await self?.runLoop()
        }
    }

    public func stop() {
        running = false
        revision &+= 1
        sleeper?.cancel()
    }

    private func runLoop() async {
        while running {
            let current = revision
            let began = now()
            await refresh()
            guard running else { break }
            if current != revision { continue }
            let interval = fullRefresh ? profile.visible : profile.hidden
            // Start-to-start cadence. A slow tick never creates a catch-up queue.
            let delay = max(0, interval - max(0, now() - began))
            let sleep = sleep
            let task = Task { try await sleep(delay) }
            sleeper = task
            try? await task.value
            sleeper = nil
        }
        // One loop owns both in-flight work and suspension. stop/start never
        // creates a second engine or lets a cancelled detached tick write back.
        if let engine, engineIsActive {
            let result = await Task.detached { engine.setActive(false) }.value
            if case .failure(let error) = result { hostError = error.message }
            engineIsActive = false
            trace("pause")
        }
        loop = nil
        if running { running = false; start() }
    }

    /// One scheduled sample: host when hidden, full tick when visible. Failed
    /// engine starts retry once per cadence, never in a catch-up burst.
    public func refresh() async {
        guard running, !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        let current = revision
        // Translation wakes the existing refresh loop for engine/UI text, not
        // another diagnosis observation. Consume only that revision's wakeup.
        let advanceDiagnosis = languageRefreshRevision != current
        if !advanceDiagnosis { languageRefreshRevision = nil }
        if !fullRefresh {
            if let engine, engineIsActive {
                let result = await Task.detached { engine.setActive(false) }.value
                if case .failure(let error) = result { hostError = error.message; return }
                engineIsActive = false
                trace("pause")
            }
            guard running, revision == current else { return }
            if lastFullAt.map({ now() - $0 >= profile.hiddenFull - 0.5 }) ?? true {
                if await hiddenFull(current) { return }
                guard running, revision == current else { return }
            }
            let sample = sampleHost
            trace("host")
            let value = await Task.detached(priority: .utility) { sample() }.value
            guard running, revision == current else { return }
            switch value {
            case .value(let sample): host = sample.host; hostTakenAt = sample.takenAt; hostError = nil; onHost?(sample.host)
            case .failure(let error): hostError = error.message
            }
            return
        }
        if engine == nil {
            let make = makeEngine
            engine = await Task.detached(priority: .utility) { make() }.value
            engineIsActive = engine != nil
            engineFailed = engine == nil
            if engine == nil { return }
        }
        guard let engine else { return }
        guard running, revision == current else { return }
        if !engineIsActive {
            let result = await Task.detached { engine.setActive(true) }.value
            if case .failure(let error) = result { lastError = error.message; return }
            engineIsActive = true
            trace("resume")
        }
        guard running, revision == current else { return }
        await syncLanguage(engine)
        guard running, revision == current else { return }
        trace("full")
        lastFullAt = now()
        let decoded = await Task.detached(priority: .utility) { engine.tick() }.value
        guard running, revision == current else { return }
        switch decoded {
        case .value(let report):
            let at = now()
            // A copy only to know the CPU top rows for histories; the shown
            // order changes once, in publish, after the histories arrive.
            var order = cpuOrder
            order.record(Self.cpuValues(report), at: at)
            // Either sort can be shown next; fetch both top lists (at most 2 × rowLimit owners).
            // Plus, with the main window open, its selected owner and its first rows
            // in the current category, so their curves are drawn there too.
            var wanted = Set(Panel.rows(report, sort: .memory, language: language).map(\.id) + order.order.prefix(Panel.rowLimit))
            if mainVisible {
                // The selected owner's processes feed the close card on every page.
                wanted.formUnion([selectedOwnerID].compactMap { $0 })
                // The "why slow" page has no list, so it fetches no list histories (research F14).
                if category != .why {
                    let all = Panel.rows(report, sort: sort, language: language, limit: .max)
                    let listed = (sort == .cpu ? order.arrange(all) : all).filter { MainWindowModel.matches($0, category) }
                    wanted.formUnion(listed.prefix(Self.mainHistoryRows).map(\.id))
                    wanted.formUnion(visibleMainRows.sorted().prefix(Self.visibleHistoryRows))
                }
            }
            let targets = report.owners.filter { wanted.contains($0.id) }.compactMap { o in o.pids.first.map { (o.id, $0) } }
            let selected = mainVisible ? selectedOwnerID : nil
            let full = await Task.detached(priority: .utility) {
                Dictionary(uniqueKeysWithValues: targets.compactMap { id, pid in engine.detail(pid: pid, owner: id).map { (id, $0) } })
            }.value
            guard running, revision == current else { return }
            histories = full.mapValues(\.history)
            let procs = selected.flatMap { id in full[id].map { (owner: id, procs: $0.procs) } }
            if procs?.owner != selectedProcs?.owner || procs?.procs != selectedProcs?.procs { selectedProcs = procs }
            publish(report, at: at, advanceDiagnosis: advanceDiagnosis)
        case .failure(let error):
            lastError = error.message
        }
    }

    /// Hidden: one full tick per hiddenFullInterval with the engine left paused
    /// (resuming restarts the slow worker and its `top`). No histories: nothing
    /// draws them until a view is visible. False when the caller should sample host instead.
    private func hiddenFull(_ current: UInt64) async -> Bool {
        lastFullAt = now()
        if engine == nil {
            let make = makeEngine
            let made = await Task.detached(priority: .utility) { make() }.value
            engineFailed = made == nil
            guard let made else { return false }
            engine = made
            engineIsActive = true
            // A new engine starts active; pause it before its first tick.
            let result = await Task.detached { made.setActive(false) }.value
            if case .failure(let error) = result { hostError = error.message; return false }
            engineIsActive = false
        }
        guard running, revision == current, let engine, !engineIsActive else { return false }
        await syncLanguage(engine)
        guard running, revision == current else { return true }
        trace("hidden-full")
        let decoded = await Task.detached(priority: .utility) { engine.tick() }.value
        guard running, revision == current else { return true }
        switch decoded {
        case .value(let report):
            publish(report, at: now())
            return true
        case .failure(let error):
            lastError = error.message
            return false
        }
    }

    /// The engine's diagnosis text follows the interface language, off the main thread.
    private func syncLanguage(_ engine: any RefreshEngine) async {
        let language = language
        guard engineLanguage != language else { return }
        let result = await Task.detached { engine.setLanguage(language) }.value
        if case .failure(let error) = result { lastError = error.message; return }
        engineLanguage = language
    }

    static func cpuValues(_ report: Report) -> [(id: String, pct: Double?)] {
        report.owners.map { ($0.id, $0.cpuPct ?? $0.cpuPctReadable) } + report.swarms.map { ($0.id, $0.cpuPct ?? $0.cpuPctReadable) }
    }

    /// `at` is the tick's time on the `now` clock (the CPU average window).
    private func publish(_ report: Report, at: Double, advanceDiagnosis: Bool = true) {
        self.report = report
        if fullRefresh && advanceDiagnosis {
            let next = Diagnosis.make(report, language: language)
            let shown = diagnosisTracker.update(next)
            if shown == next { diagnosisReport = report }
            diagnosis = shown
            decideDefaultTarget()
        }
        cpuOrder.record(Self.cpuValues(report), at: at)
        host = report.host
        if report.host != nil { hostTakenAt = report.takenAt }
        lastError = nil
        if let host = report.host { onHost?(host) }
        onReport?(report)
    }

    /// Where a close was asked for: the main window shows it as a sheet over the
    /// whole window (R16), the panel as a card inside the panel.
    public enum CloseOrigin: Sendable { case main, panel }
    public private(set) var closeOrigin: CloseOrigin = .main
    /// The signal sender; automation that presses keys in a confirmation swaps in one
    /// that sends nothing (R16 check), so a wrong key can never end a process.
    @ObservationIgnored public var kill: @Sendable ([Int32], Bool) -> (code: Int32, result: Decoded<KillResult>) = {
        Engine.kill(pids: $0, force: $1)
    }
    /// The confirmation of the close in progress; the result step names its pids from it.
    public private(set) var closing: KillConfirmation?

    public func requestClose(_ ownerID: String, from origin: CloseOrigin = .main) {
        guard !closeSending, let owner = owner(ownerID) else { return }
        closeGeneration &+= 1
        batchClose = .idle; batchRemovedCount = 0
        let confirmation = KillConfirmation(owner: owner, language: language, procs: procs(ownerID))
        (closeOrigin, closing, close) = (origin, confirmation, .confirm(confirmation))
    }

    public func cancelClose() {
        guard close != .idle else { return }
        closeGeneration &+= 1; (close, closing) = (.idle, nil)
    }

    /// Step one: SIGTERM, wait five seconds. Step two (force) only for pids the
    /// library reported still alive after step one.
    public func confirmClose(force: Bool = false) async {
        guard !closeSending, let step = begin(force: force) else { return }
        closeSending = true
        defer { closeSending = false }
        let token = closeGeneration
        let (language, pids) = (language, step.pids)
        let kill = kill
        let (code, result) = await Task.detached { kill(pids, force) }.value
        // The flow moved on while waiting (closed or replaced): drop the late answer.
        guard token == closeGeneration, close == step.state else { return }
        switch (result, step.state) {
        case (.value(let value), .forcing(let outcome)):
            close = .result(outcome.merging(code: code, force: value, language: language))
        case (.value(let value), _):
            close = .result(KillOutcome(code: code, result: value, language: language))
        case (.failure(let error), _):
            close = .failed(L10n.format(.killFailed, language, error.message))
        }
    }

    /// The synchronous half of a step: leaves .confirm/.result before any await,
    /// so a second tap during the wait finds nothing to send.
    func begin(force: Bool) -> (state: CloseFlow, pids: [Int32])? {
        guard !closeSending else { return nil }
        switch close {
        case .confirm(let confirmation) where !force && !confirmation.isProtected:
            // The card holds pids and the core takes identities from its newest snapshot:
            // a pid taken over while the card sat open would pass there, so it is dropped here.
            let pids = confirmation.pidsToSend(owner(confirmation.ownerID))
            guard !pids.isEmpty else {
                trace("close-stale targets=\(confirmation.pids.count)")
                close = .failed(L10n.text(.closeStale, language))
                return nil
            }
            if pids.count != confirmation.pids.count { trace("close-narrowed card=\(confirmation.pids.count) sending=\(pids.count)") }
            close = .running(confirmation)
            return (close, pids)
        case .result(let outcome) where force && !outcome.stillAlive.isEmpty:
            close = .forcing(outcome)
            return (close, outcome.stillAlive)
        default:
            return nil
        }
    }
}
