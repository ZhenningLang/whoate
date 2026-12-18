import Foundation

public enum MachineState: Equatable, Sendable {
    case judging, calm(tight: Bool), memoryShort, cpuBusy

    var category: MachineState {
        if case .calm = self { return .calm(tight: false) }
        return self
    }
}

public struct Suggestion: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case restart(command: String), browserTabs, idleSessions, closeOwner, cpu(pane: String?)
    }
    public var id: String
    public var kind: Kind
    public var title: String
    public var cost: String
    public var amountBytes: UInt64?
    public var amount: String
    public var secondary: String?
    public var ownerIDs: [String]
    public var readIncomplete: Bool
}

public struct Diagnosis: Equatable, Sendable {
    public static let pagingBytesPerSecondThreshold: Double = 20_000_000
    static let minimumSuggestionBytes: UInt64 = 500 * 1024 * 1024
    public var state: MachineState
    public var headline: String
    public var explanation: String
    public var suggestions: [Suggestion]
    public var tail: String?
    public var notes: [String]

    public static func make(_ report: Report, language: Language) -> Diagnosis {
        func text(_ key: L10nKey) -> String { L10n.text(key, language) }
        func fmt(_ key: L10nKey, _ args: String...) -> String {
            L10n.format(key, language, args)
        }
        // Lines carry no final full stop (owner 2026-11-07); sentences joined here get one between them.
        let stop = language == .en ? ". " : "。"
        guard let host = report.host, host.pressure != .unknown else {
            return Diagnosis(state: .judging, headline: text(.whyJudging), explanation: text(.whyJudgingDetail), suggestions: [], notes: [])
        }
        let io = host.swapInBytesPerS.flatMap { input in host.swapOutBytesPerS.map { input + $0 } }
        if host.pressure != .normal && io == nil && host.cpu?.systemPct == nil {
            return Diagnosis(state: .judging, headline: text(.whyJudging), explanation: text(.whyJudgingDetail), suggestions: [], notes: [])
        }
        // Owner 2026-11-25: kernel CPU with a large swap is memory evidence on its own. Before, a
        // known paging rate under 20 MB/s overrode it, and a real slowdown flipped to "CPU is full".
        let kernelSwap = host.cpu?.systemPct.map { $0 >= 30 } == true && Double(host.swapUsedBytes) >= Double(host.memTotalBytes) * 0.25
        let memoryShort = host.pressure == .critical
            || (host.pressure == .warn && (io.map { $0 >= pagingBytesPerSecondThreshold } ?? false || kernelSwap))
        func memoryAdvice() -> [Suggestion] {
            var suggestions: [Suggestion] = []
            func add(_ id: String, _ kind: Suggestion.Kind, _ owners: [Owner], _ bytes: UInt64,
                     _ incomplete: Bool, _ title: String, _ cost: String, _ secondary: String? = nil) {
                suggestions.append(Suggestion(id: id, kind: kind, title: title, cost: cost, amountBytes: bytes,
                                              amount: memory(bytes, incomplete: incomplete, language),
                                              secondary: secondary,
                                              ownerIDs: owners.map(\.id).sorted(), readIncomplete: incomplete))
            }
            var grouped = Set<String>()
            for owner in report.owners where Panel.isProtected(owner) {
                guard let system = Advice.catalog[owner.verdict.rule]?.system, let command = system.command else { continue }
                let cpuSaving = owner.cpuPct.flatMap { pct -> String? in
                    let cores = String(format: "%.1f", pct / 100)
                    return cores == "0.0" || cores == "-0.0" ? nil : fmt(.whyAlsoCPU, cores)
                }
                add("restart:\(owner.id)", .restart(command: command), [owner], owner.memBytes, owner.unknownMemCount > 0,
                    fmt(.whyRestart, owner.label), text(system.restart == "spotlight" ? .whySpotlightRestartCost : .whyRestartCost), cpuSaving)
                grouped.insert(owner.id)
            }
            let browserNames = ["com.google.Chrome": "Chrome", "com.brave.Browser": "Brave"]
            let tabNames = ["标签页进程", "Tab processes"]
            let browsers = report.owners.filter { browserNames[$0.bundleID ?? ""] != nil }
            let tabs = browsers.flatMap(\.parts).filter { tabNames.contains($0.name) }
            if !tabs.isEmpty {
                let members = browsers.filter { $0.parts.contains { tabNames.contains($0.name) } }
                // Review H3: each browser with its open tabs, when its session file was read.
                let names = members.compactMap { member -> (String, UInt64?)? in
                    browserNames[member.bundleID ?? ""].map { ($0, member.openTabs) }
                }.sorted { $0.0 < $1.0 }.map { name, tabs in
                    tabs.map { fmt(.whyTabsBrowser, name, "\($0)") } ?? name
                }.joined(separator: " + ")
                add("browser-tabs", .browserTabs, members, tabs.reduce(0) { $0 + $1.memBytes },
                    members.contains { $0.unknownMemCount > 0 } || tabs.contains { $0.unknownMemCount > 0 }, text(.whyTabs), text(.whyTabsCost), names)
                grouped.formUnion(members.map(\.id))
            }
            let idle = IdleSessions.make(report).candidates
            if !idle.isEmpty {
                add("idle-sessions", .idleSessions, idle, idle.reduce(0) { $0 + $1.memBytes },
                    idle.contains { $0.unknownMemCount > 0 }, idle.count == 1 ? text(.whySessionOne) : fmt(.whySessions, "\(idle.count)"),
                    text(BatchKillConfirmation.supportsRecovery(idle) ? .whySaveAndRecover : .whySaveWork),
                    idle.count == 1 ? text(.whySessionCountOne) : fmt(.whySessionCount, "\(idle.count)"))
                grouped.formUnion(idle.map(\.id))
            }
            for owner in report.owners where !Panel.isProtected(owner) && owner.kind != .app
                && owner.verdict.level == .act && !grouped.contains(owner.id) {
                add("close:\(owner.id)", .closeOwner, [owner], owner.memBytes, owner.unknownMemCount > 0,
                    fmt(.whyCloseOwner, RowNames.spokenName(owner, language)), text(.whyCloseCost))
            }
            return Array(suggestions.filter { ($0.amountBytes ?? 0) >= minimumSuggestionBytes }.sorted {
                $0.amountBytes == $1.amountBytes ? $0.id < $1.id : ($0.amountBytes ?? 0) > ($1.amountBytes ?? 0)
            }.prefix(3))
        }
        guard memoryShort else {
            if let usage = host.cpu?.usagePct, usage >= 80 {
                let cores = host.cpu?.logicalCores.flatMap { $0 > 0 ? $0 : nil }
                let busy = cores.map { usage / 100 * Double($0) }
                let candidates = report.owners.filter { owner in
                    guard owner.kind != .system, owner.verdict.rule != "system", !owner.verdict.rule.hasPrefix("system."),
                          let pct = owner.cpuPct ?? owner.cpuPctReadable,
                          let busy else { return false }
                    return pct >= 100 && pct >= busy * 100 * 0.3
                }.sorted {
                    let a = $0.cpuPct ?? $0.cpuPctReadable ?? 0, b = $1.cpuPct ?? $1.cpuPctReadable ?? 0
                    return a == b ? $0.id < $1.id : a > b
                }.prefix(3)
                let cpuSuggestions = candidates.map { owner -> Suggestion in
                    let pct = owner.cpuPct ?? owner.cpuPctReadable ?? 0
                    let lower = owner.cpuPct == nil
                    let prefix = lower ? "≥ " : ""
                    let pane = owner.origin.flatMap { origin in
                        origin.paneAlive == true ? origin.tmuxPane.flatMap(TmuxJump.validPane) : nil
                    }
                    return Suggestion(id: "cpu:\(owner.id)", kind: .cpu(pane: pane),
                                      title: fmt(.whyInspectOwner, RowNames.spokenName(owner, language)),
                                      cost: text(.whyCPUCost), amountBytes: nil,
                                      amount: prefix + fmt(.whyCores, String(format: "%.1f", pct / 100)),
                                      secondary: cores.map { fmt(.whyMachineShare, prefix + Format.cpu(pct / Double($0))) },
                                      ownerIDs: [owner.id], readIncomplete: lower)
                }
                let headline = host.cpu?.systemPct.map { $0 / usage >= 0.5 } == true ? text(.whyCPUKernel)
                    : candidates.first.map { fmt(.whyCPUOwner, RowNames.spokenName($0, language)) } ?? text(.whyCPU)
                var explanation = [cores.flatMap { count in busy.map { fmt(.whyCPUDetail, "\(count)", String(format: "%.1f", $0)) } }
                    ?? fmt(.whyCPUUnknownCores, Format.cpu(usage))]
                if host.pressure == .normal { explanation.append(text(.whyMemoryOK)) }
                if case .cpu(_?)? = cpuSuggestions.first?.kind, let first = candidates.first { explanation.append(fmt(.whyCPUPane, RowNames.spokenName(first, language))) }
                // Owner 2026-11-25: memory that is tight but not short keeps its advice on the CPU page.
                var suggestions = cpuSuggestions
                if host.pressure == .warn {
                    let advice = memoryAdvice()
                    if !advice.isEmpty {
                        explanation.append(fmt(.whyCPUMemoryTight, Format.bytes(host.swapUsedBytes)))
                        suggestions = Array((Array(cpuSuggestions.prefix(2)) + advice).prefix(3))
                    }
                }
                var notes = candidates.compactMap { owner in owner.cpuChildrenPct.map { fmt(.whyChildren, String(format: "%.1f", $0 / 100)) } }
                if suggestions.count == 1 { notes.append(text(.whyOnlyOne)) }
                return Diagnosis(state: .cpuBusy, headline: headline, explanation: explanation.joined(separator: stop), suggestions: suggestions,
                                 tail: cores == nil ? text(.whyCulpritUnknown) : candidates.isEmpty ? text(.whyNoCulprit) : nil, notes: notes)
            }
            let detail = host.pressure == .warn ? text(io == nil ? .whyTightUnknownPaging : .whyTight)
                : fmt(.whyCalmDetail, Format.cpu(host.cpu?.usagePct)) + (io == 0 ? text(.whyNoPaging) : "")
            return Diagnosis(state: .calm(tight: host.pressure == .warn), headline: text(host.pressure == .warn ? .whyCalmTight : .whyCalm),
                             explanation: detail,
                             suggestions: [], notes: [text(.whyScope)])
        }
        let suggestions = memoryAdvice()
        let total = report.owners.reduce(UInt64(0)) { $0 + $1.memBytes }
        let saved = suggestions.reduce(UInt64(0)) { $0 + ($1.amountBytes ?? 0) }
        let remaining = total > saved ? total - saved : 0
        let savingsIncomplete = suggestions.contains(where: \.readIncomplete)
        let incomplete = report.owners.contains { $0.unknownMemCount > 0 } || savingsIncomplete
        let totalText = memory(total, incomplete: incomplete, language)
        let savedText = memory(saved, incomplete: savingsIncomplete, language)
        let tail: String
        if suggestions.isEmpty {
            tail = text(.whyNoAction)
        } else if incomplete && !savingsIncomplete && remaining > host.memTotalBytes {
            // Known savings subtracted from a lower-bound total still prove a
            // lower-bound shortfall. Unknown savings cannot prove the same.
            tail = fmt(.whyRemaining, savedText, memory(remaining, incomplete: true, language),
                       memory(remaining - host.memTotalBytes, incomplete: true, language))
        } else if incomplete {
            tail = fmt(.whyIncompleteTail, totalText, savedText)
        } else if remaining > host.memTotalBytes {
            tail = fmt(.whyRemaining, savedText, Format.bytes(remaining), Format.bytes(remaining - host.memTotalBytes))
        } else {
            tail = fmt(.whyEnough, savedText, Format.bytes(remaining))
        }
        var notes: [String] = []
        let sessions = report.owners.filter { $0.kind == .agentSession }
        let sessionBytes = sessions.reduce(UInt64(0)) { $0 + $1.memBytes }
        if sessionBytes >= 6 * 1024 * 1024 * 1024 || sessions.count >= 10 {
            notes.append(fmt(.whySessionTotal, "\(sessions.count)", memory(sessionBytes, incomplete: sessions.contains { $0.unknownMemCount > 0 }, language)))
        }
        if let kernel = report.owners.first(where: { $0.verdict.rule == "system.kernel_task" && ($0.cpuPct ?? $0.cpuPctReadable ?? 0) >= 100 }) {
            let amount = (kernel.cpuPct == nil ? "≥ " : "") + String(format: "%.1f", (kernel.cpuPct ?? kernel.cpuPctReadable ?? 0) / 100)
            notes.append(fmt(.whyKernel, amount))
        }
        // Owner 2026-11-25: a full CPU is said here too, with the kernel's share when it is large.
        let cpuAlso: String? = host.cpu.flatMap { cpu in
            guard let usage = cpu.usagePct, usage >= 80, let cores = cpu.logicalCores, cores > 0 else { return nil }
            let used = String(format: "%.1f", usage / 100 * Double(cores))
            if let system = cpu.systemPct, system >= 30 {
                return fmt(.whyMemoryCPUAlsoKernel, used, "\(cores)", String(format: "%.1f", system / 100 * Double(cores)))
            }
            return fmt(.whyMemoryCPUAlso, used, "\(cores)")
        }
        // Fast paging already says "high CPU may be related"; the CPU sentence fills the other cases.
        let explainsCPU = (host.cpu?.usagePct ?? 0) >= 80 && io.map { $0 >= pagingBytesPerSecondThreshold } == true
        let rate = io.flatMap { UInt64(exactly: $0.rounded(.towardZero)) }.map { bytes in
            fmt(.whyPaging, Format.bytes(bytes)) + (explainsCPU ? stop + text(.whyPagingCPU) : "")
        } ?? text(.whyPagingMissing)
        return Diagnosis(state: .memoryShort, headline: text(.whyMemory),
                         explanation: fmt(.whyMemoryDetail, totalText, Format.bytes(host.memTotalBytes), Format.bytes(host.swapUsedBytes), Format.bytes(host.compressedBytes)) + stop + rate
                            + (explainsCPU ? "" : cpuAlso.map { stop + $0 } ?? ""),
                         suggestions: suggestions, tail: tail, notes: notes)
    }

    static func memory(_ bytes: UInt64, incomplete: Bool, _ language: Language) -> String {
        if incomplete && bytes == 0 { return "—" }
        return Format.memory(bytes, unknown: incomplete ? 1 : 0, language).text
    }
}

public struct IdleSessions: Equatable, Sendable {
    static let minimumIdleSeconds: UInt64 = 7200
    static let minimumFootprintBytes: UInt64 = 100 * 1024 * 1024
    public var candidates: [Owner]
    public var unknownCount: Int

    public static func make(_ report: Report) -> IdleSessions {
        let sessions = report.owners.filter { $0.kind == .agentSession }
        let candidates = sessions.filter { owner in
            guard !Panel.isProtected(owner), let agent = owner.agent, agent.status == "idle", !agent.stale,
                  let seconds = agent.idleSeconds, seconds >= minimumIdleSeconds, let cpu = owner.cpuPct, cpu <= 5,
                  (owner.unknownCPUCount ?? 0) == 0, owner.memBytes >= minimumFootprintBytes,
                  let raw = agent.lastActivityAt, let activity = Panel.parseDate(raw),
                  let taken = Panel.parseDate(report.takenAt), activity <= taken else { return false }
            return true
        }
        let unknown = sessions.filter { owner in
            guard owner.agent?.status != "busy" else { return false }
            return owner.agent?.status?.isEmpty != false || owner.agent?.idleSeconds == nil || owner.agent?.stale == true
        }.count
        return IdleSessions(candidates: candidates, unknownCount: unknown)
    }
}

public struct DiagnosisTracker: Sendable {
    // ceiling: one displayed diagnosis and one candidate count, never a timeline.
    // A history feature would need its own bounded storage contract.
    private var current: Diagnosis?
    private var candidate: MachineState?
    private var count = 0
    public init() {}
    public mutating func update(_ next: Diagnosis) -> Diagnosis {
        if next.state == .judging {
            candidate = nil; count = 0
            return current ?? next
        }
        guard let current else {
            self.current = next
            return next
        }
        let target = next.state.category
        if target == current.state.category {
            self.current = next
            candidate = nil; count = 0
            return next
        }
        count = candidate == target ? count + 1 : 1
        candidate = target
        let threshold = target == MachineState.calm(tight: false).category ? 5 : 3
        guard count >= threshold else { return current }
        self.current = next
        candidate = nil; count = 0
        return next
    }

    /// Translation is presentation, not another observation or a reset.
    mutating func replacePresentation(_ next: Diagnosis) {
        if current?.state.category == next.state.category { current = next }
    }
}
