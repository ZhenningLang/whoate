// Close confirmation and result models (U-BEH-1). The estimate only ever comes
// from reclaimable_physical.bytes; mem_bytes (footprint) is never shown as it.
import Foundation

public struct BatchKillConfirmation: Equatable, Sendable {
    public var owners: [Owner]
    public var pids: [Int32]
    public var footprintBytes: UInt64
    public var estimateBytes: UInt64?
    public var readIncomplete: Bool
    public var title: String
    public var footprint: String
    public var estimate: String
    public var warning: String
    public var canRecover: Bool
    public var recovery: String?
    public var canSend: Bool { !owners.isEmpty && !pids.isEmpty && !owners.contains(where: Panel.isProtected) }

    public init(owners: [Owner], language: Language) {
        self.owners = owners
        pids = Array(Set(owners.flatMap(\.pids))).sorted()
        footprintBytes = owners.reduce(0) { $0 + $1.memBytes }
        readIncomplete = owners.contains { $0.unknownMemCount > 0 }
        footprint = L10n.format(.batchFootprint, language, Diagnosis.memory(footprintBytes, incomplete: readIncomplete, language))
        let estimates = owners.compactMap(\.reclaimablePhysical)
        let complete = estimates.count == owners.count && estimates.allSatisfy { $0.bytes != nil && $0.unknownCount == 0 }
        estimateBytes = complete && !owners.isEmpty ? estimates.reduce(0) { $0 + ($1.bytes ?? 0) } : nil
        let unmeasured = owners.reduce(0) { count, owner in
            guard let estimate = owner.reclaimablePhysical else { return count + owner.pids.count }
            return count + (estimate.bytes == nil && estimate.unknownCount == 0 ? owner.pids.count : estimate.unknownCount)
        }
        estimate = owners.isEmpty ? "" : estimateBytes.map { L10n.format(.batchEstimate, language, Format.bytes($0)) }
            ?? L10n.format(.estimateUnknown, language, "\(unmeasured)")
        canRecover = Self.supportsRecovery(owners)
        recovery = canRecover ? L10n.text(.batchRecovery, language) : nil
        title = L10n.format(.batchTitle, language, "\(owners.count)")
        warning = L10n.text(.batchUnsaved, language)
    }

    public func removing(_ ownerID: String, language: Language) -> Self {
        Self(owners: owners.filter { $0.id != ownerID }, language: language)
    }

    static func supportsRecovery(_ owners: [Owner]) -> Bool {
        !owners.isEmpty && owners.allSatisfy { owner in
            guard let agent = owner.agent, ["claude", "kilo", "opencode"].contains(agent.tool),
                  let id = agent.sessionId else { return false }
            return !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}

public struct BatchKillOutcome: Equatable, Sendable {
    public struct Session: Equatable, Sendable {
        public var ownerID: String
        public var succeeded: Bool
        public var failures: [KillOutcome.Line]
    }
    public var confirmation: BatchKillConfirmation
    public var outcome: KillOutcome
    public var forceAttempted: Bool
    public var sessions: [Session] {
        let byPID = Dictionary(uniqueKeysWithValues: outcome.lines.map { ($0.pid, $0) })
        return confirmation.owners.map { owner in
            let lines = owner.pids.compactMap { byPID[$0] }
            let failures = lines.filter { !$0.ended }
            return Session(ownerID: owner.id, succeeded: !owner.pids.isEmpty && failures.isEmpty, failures: failures)
        }
    }
    public func summary(_ language: Language) -> String {
        let sessions = sessions
        let success = sessions.filter(\.succeeded).count
        return L10n.format(.batchResult, language, "\(success)", "\(sessions.count - success)")
    }

    public init(confirmation: BatchKillConfirmation, outcome: KillOutcome, language: Language, forceAttempted: Bool = false) {
        self.confirmation = confirmation
        self.outcome = Self.normalized(outcome, pids: confirmation.pids, language: language)
        self.forceAttempted = forceAttempted
    }

    public func merging(code: Int32, force: KillResult, language: Language) -> Self {
        let second = Self.normalized(KillOutcome(code: code, result: force, language: language), pids: outcome.stillAlive, language: language)
        // Use the single-close merger, but only with this batch's expected force
        // targets. Missing returned lines remain explicitly unknown.
        var normalized = force
        normalized.results = second.lines.map { .init(pid: $0.pid, status: $0.status, reason: nil) }
        var merged = outcome.merging(code: code, force: normalized, language: language)
        for line in second.lines {
            if let index = merged.lines.firstIndex(where: { $0.pid == line.pid }) { merged.lines[index] = line }
        }
        return Self(confirmation: confirmation, outcome: merged, language: language, forceAttempted: true)
    }

    private static func normalized(_ outcome: KillOutcome, pids: [Int32], language: Language) -> KillOutcome {
        var result = outcome
        let byPID = Dictionary(grouping: outcome.lines, by: \.pid)
        result.lines = pids.map { pid in
            let matches = byPID[pid] ?? []
            guard matches.count == 1, let line = matches.first else {
                return KillOutcome.Line(pid: pid, status: .unknown, text: L10n.text(.batchNoResult, language))
            }
            return line
        }
        result.stillAlive = result.lines.filter { $0.status == .stillAlive }.map(\.pid)
        return result
    }
}

public struct KillConfirmation: Equatable, Sendable {
    /// One line of the confirmation's list (R16): program name, memory, pid.
    public struct Process: Equatable, Sendable {
        public var pid: Int32
        public var name: String
        public var memBytes: UInt64?
        public var memory: String
    }
    public var ownerID: String
    public var title: String
    public var pids: [Int32]
    /// Every pid, biggest first; names and memory from the owner's whoate_why when it
    /// has arrived, else from the owner's parts (memory only for a one-process part).
    public var processes: [Process]
    public var estimateBytes: UInt64?
    public var estimate: String
    /// "将结束 3 个进程，预计腾出 1.2G" (R2): the count and the estimate in one line.
    public var summary: String
    public var isProtected: Bool
    private var ownerKind: OwnerKind
    private var ownerLabel: String

    /// The card's pids this owner still holds in the current report, in the card's order; empty
    /// voids the card. A pid that joined since is never added: nobody confirmed it. Kind and label count
    /// too: `orphan:<pid>` and `service:<pid>` keep their id and pids when a new process takes the pid.
    /// ceiling: a report-level check. Reports carry no start time and can lag the core's snapshot with no
    /// guaranteed bound, so the same program taking the same pid under the same owner, or a takeover no
    /// report has shown yet, can still get the signal. Closing both means passing the card's identities
    /// through whoate_kill.
    public func pidsToSend(_ owner: Owner?) -> [Int32] {
        guard let owner, owner.id == ownerID, owner.kind == ownerKind, owner.label == ownerLabel else { return [] }
        let held = Set(owner.pids)
        return pids.filter(held.contains)
    }

    public init(owner: Owner, language: Language, procs: [ProcBrief] = []) {
        ownerID = owner.id
        ownerKind = owner.kind
        ownerLabel = owner.label
        let name = RowNames.spokenName(owner, language)
        title = L10n.format(.confirmTitle, language, name)
        pids = owner.pids
        processes = owner.pids.map { pid in
            let processName: String, bytes: UInt64?
            if let p = procs.first(where: { $0.pid == pid }) {
                (processName, bytes) = (p.name ?? p.comm, p.memBytes)
            } else if let part = owner.parts.first(where: { $0.pids.contains(pid) }) {
                (processName, bytes) = (part.name, part.pids.count == 1 ? part.memBytes : nil)
            } else {
                (processName, bytes) = (name, owner.pids.count == 1 ? owner.memBytes : nil)
            }
            return Process(pid: pid, name: processName, memBytes: bytes,
                           memory: bytes.map(Format.bytes) ?? L10n.text(.notMeasured, language))
        }.sorted { ($0.memBytes ?? 0, $1.pid) > ($1.memBytes ?? 0, $0.pid) }
        estimateBytes = owner.reclaimablePhysical?.bytes
        if let bytes = estimateBytes {
            estimate = Format.bytes(bytes)
        } else {
            let unknown = owner.reclaimablePhysical?.unknownCount ?? owner.pids.count
            estimate = L10n.format(.estimateUnknown, language, "\(unknown)")
        }
        summary = estimateBytes.map { L10n.format(.confirmSummary, language, "\(owner.pids.count)", Format.bytes($0)) }
            ?? L10n.format(.confirmSummaryUnknown, language, "\(owner.pids.count)")
        isProtected = Panel.isProtected(owner)
    }
}

public struct KillOutcome: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        public var pid: Int32
        public var status: KillStatus
        public var text: String
        /// The core found no such pid when this process's turn came. `.missing` alone does
        /// not say that: a pid the snapshot never had is `.missing` too, and may be running.
        public var gone = false
        public var ended: Bool { status == .terminated || gone }
    }
    public var exitCode: Int32
    public var lines: [Line]
    public var stillAlive: [Int32]
    /// Observed host change in bytes (before − after); may be negative.
    public var changeBytes: Int64?
    public var change: String

    public init(code: Int32, result: KillResult, language: Language) {
        exitCode = code
        lines = result.results.map {
            Line(pid: $0.pid, status: $0.status, text: KillOutcome.label($0, language),
                 gone: $0.status == .missing && $0.reason == "process_missing")
        }
        stillAlive = result.results.filter { $0.status == .stillAlive }.map(\.pid)
        changeBytes = result.memory.physicalMemoryChangeBytes
        change = KillOutcome.describe(changeBytes, language)
    }

    /// Applies the force step: its lines replace the same pids, and the two
    /// observed changes add up (each is that step's own before − after).
    public func merging(code: Int32, force: KillResult, language: Language) -> KillOutcome {
        var merged = self
        let second = KillOutcome(code: code, result: force, language: language)
        for line in second.lines {
            if let i = merged.lines.firstIndex(where: { $0.pid == line.pid }) { merged.lines[i] = line }
        }
        merged.stillAlive = merged.lines.filter { $0.status == .stillAlive }.map(\.pid)
        merged.exitCode = max(code, exitCode)
        merged.changeBytes = changeBytes.flatMap { a in second.changeBytes.map { a + $0 } }
        merged.change = KillOutcome.describe(merged.changeBytes, language)
        return merged
    }

    static func describe(_ bytes: Int64?, _ language: Language) -> String {
        bytes.map(Format.signedBytes) ?? L10n.text(.notMeasured, language)
    }

    static func label(_ item: KillResult.Item, _ language: Language) -> String {
        let status: L10nKey = switch item.status {
        case .terminated: .terminated
        case .stillAlive: .stillAlive
        case .refused: .refused
        case .missing: .missing
        case .unknown: .unknownStatus
        }
        let text = L10n.text(status, language)
        // Known core/FFI reason codes are translated; an unknown one stays as sent.
        let reason = item.reason.map { code in reasons[code].map { L10n.text($0, language) } ?? code }
        return reason.map { "\(text) (\($0))" } ?? text
    }

    static let reasons: [String: L10nKey] = [
        "protected_pid": .reasonProtectedPid, "not_in_snapshot": .reasonNotInSnapshot,
        "protected_or_unknown_identity": .reasonProtectedOrUnknown, "process_missing": .reasonProcessMissing,
        "identity_changed": .reasonIdentityChanged, "apple_platform_binary": .reasonPlatformBinary,
        "platform_probe_failed": .reasonPlatformProbeFailed, "no_confirmed_plan": .reasonNoConfirmedPlan,
    ]
}
