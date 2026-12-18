// "Copy details" (R4): plain text about one owner for the user's own AI to
// judge keep-or-close. Never conversation text: no first prompt or reply.
// Command lines come only from the core (whoate_why procs, already redacted).
import Foundation

public enum CopyInfo {
    // ceiling: 10 processes listed, the rest counted (owner 2026-11-25, review M7: 30 with
    // full command lines made a 23KB paste that buried the numbers that decide).
    public static let processLimit = 10

    /// Review M7: the conclusion first, then the numbers that decide keep-or-close (share of
    /// the machine, open tabs, the last 30 minutes, the slowdown advice that names this
    /// owner), then the grouping and the top processes. Command lines only where they say
    /// what a process is: not for apps or agent sessions.
    public static func text(owner: Owner, procs: [ProcBrief], report: Report?, language: Language,
                            home: String = NSHomeDirectory(), history: [HistoryPoint] = []) -> String {
        let zh = language == .zh
        let colon = zh ? "：" : ": "
        let sep = zh ? "；" : "; "
        var lines: [String] = []
        func add(_ key: L10nKey, _ value: String?) {
            if let value, !value.isEmpty { lines.append(L10n.text(key, language) + colon + value) }
        }
        let taken = report.flatMap { Panel.parseDate($0.takenAt) }.map(Format.localTime) ?? ""
        lines.append(L10n.format(.copyHeader, language, taken))
        add(.copySuggestion, owner.verdict.level == .ok ? L10n.text(.normal, language) : owner.verdict.text)

        let title = RowNames.title(owner, language)
        if let agent = owner.agent {
            add(.copyOwner, L10n.format(.copySession, language, RowNames.tool(agent.tool), title))
            add(.copyKind, L10n.format(.copyKindAgent, language, agent.tool))
        } else {
            add(.copyOwner, title)
            add(.copyKind, RowNames.kindLabel(owner.kind, language))
        }
        let memory = Format.memory(owner.memBytes, unknown: owner.unknownMemCount, language).text
        let share = MemoryWording.share(owner.memBytes, unknown: owner.unknownMemCount,
                                        physicalTotal: report?.host?.memTotalBytes, language)
        add(.copyMemory, memory + (owner.unknownMemCount > 0
            ? L10n.format(.copyUnknown, language, "\(owner.unknownMemCount)") : "") + (share.map { " · " + $0 } ?? ""))
        let cpu = Format.cpu(owner.cpuPct, readable: owner.cpuPctReadable, unknown: owner.unknownCPUCount, language)
        // "counted the rest" only when there is a rest: nothing readable is "—" with the count.
        let rest = owner.cpuPctReadable != nil
        add(.sortCPU, cpu.text + (cpu.help.map {
            zh ? "（\($0)\(rest ? "，只计读得到的" : "")）" : " (\($0)\(rest ? "; counted the rest" : ""))"
        } ?? ""))
        add(.copyTabs, owner.openTabs.map { "\($0)" })
        // The last 30 minutes at most, by timestamp, between points read alike (a point with
        // unread processes is a lower bound); under a minute says nothing.
        let points = history.isEmpty ? owner.history : history
        if let last = points.last {
            let alike = points.filter {
                $0.timestampS >= last.timestampS - 1800 && ($0.unknownMemCount ?? 0) == (last.unknownMemCount ?? 0)
            }
            if let first = alike.first, last.timestampS - first.timestampS >= 60 {
                let minutes = Int((last.timestampS - first.timestampS + 30) / 60)
                let (a, b) = (Double(first.memBytes), Double(last.memBytes))
                let change = b > a * 1.05 ? L10n.format(.copyTrendUp, language, Format.bytes(first.memBytes), Format.bytes(last.memBytes))
                    : b < a * 0.95 ? L10n.format(.copyTrendDown, language, Format.bytes(first.memBytes), Format.bytes(last.memBytes))
                    : L10n.format(.copyTrendFlat, language, Format.bytes(last.memBytes))
                lines.append((minutes >= 30 ? L10n.text(.copyTrend, language)
                              : L10n.format(.copyTrendMinutes, language, "\(minutes)")) + colon + change)
            }
        }
        if let report {
            let diagnosis = Diagnosis.make(report, language: language)
            if diagnosis.state == .memoryShort || diagnosis.state == .cpuBusy {
                let mine = diagnosis.suggestions.filter { $0.ownerIDs.contains(owner.id) }
                    .map { $0.title + (zh ? "（" : " (") + $0.amount + (zh ? "）" : ")") }
                add(.copySlowdown, ([diagnosis.headline] + mine).joined(separator: sep))
            }
        }
        add(.copyCwd, Detail.folder(owner).map { Panel.abbreviate($0, home: home) })
        if let origin = owner.origin, let pane = origin.tmuxPane {
            var place = "pane \(pane)"
            if let window = origin.windowName { place += zh ? "，" : ", "; place += L10n.format(.copyWindow, language, window) }
            if origin.paneAlive == false { place += zh ? "，" : ", "; place += L10n.text(.paneClosed, language) }
            add(.copyTmux, place)
        }
        // The relation card's tree and sentence, then the raw evidence the card leaves out (R10).
        let relation = Detail.relation(owner, procs: procs, report: report, language: language)
        add(.copyReason, relation.how + (relation.guess ? (zh ? "" : " ") + L10n.text(.relationGuess, language) : ""))
        for line in relation.lines + relation.rest {
            let parts = [line.name, line.role, line.exited ? L10n.text(.relationExited, language) : nil, line.memory?.text]
            lines.append("  " + String(repeating: "  ", count: line.depth) + parts.compactMap { $0 }.joined(separator: "  "))
        }
        lines.append(L10n.text(.copyEvidence, language) + colon)
        for e in owner.evidence { lines.append("  \(e.kind)  \(e.detail)  (\(e.confidence.rawValue))") }

        let members = procs.filter(\.inOwner).sorted { ($0.memBytes ?? 0, $1.pid) > ($1.memBytes ?? 0, $0.pid) }
        let count = "\(owner.pids.count)"
        lines.append((members.count > processLimit
            ? L10n.format(.copyProcessesTop, language, count, "\(processLimit)")
            : L10n.format(.copyProcesses, language, count)) + colon)
        if members.isEmpty {
            lines.append("  " + L10n.text(.copyNoArgv, language))
            lines.append("  " + owner.pids.map(String.init).joined(separator: " "))
        } else {
            let commandLines = owner.agent == nil && owner.kind != .app
            let width = members.prefix(processLimit).map(\.comm.count).max() ?? 0
            for p in members.prefix(processLimit) {
                var line = "  \(p.pid)  \(p.comm.padding(toLength: width, withPad: " ", startingAt: 0))  "
                    + (p.memBytes.map(Format.bytes) ?? "—")
                if commandLines, let argv = p.argv, !argv.isEmpty { line += "  " + argv.joined(separator: " ") }
                lines.append(line)
            }
            if members.count > processLimit {
                lines.append("  " + L10n.format(.copyMore, language, "\(members.count - processLimit)"))
            }
        }
        return lines.joined(separator: "\n")
    }
}
