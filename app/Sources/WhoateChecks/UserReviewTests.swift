// Owner 2026-11-25 ("都修"), from the user-perspective review of the same day.
// H2: a real slowdown (Chrome restored 234 tabs) flipped between "memory is short" and
// "CPU is full" as the paging rate crossed 20 MB/s, and the CPU page dropped the only
// useful advice. Kernel CPU with a large swap now counts as memory evidence even when the
// paging rate is known, and either page keeps the other side's conclusion.
import Foundation
@testable import WhoateKit

enum UserReviewTests {
    typealias W = WhySlowTests
    static let gib = W.gib

    /// The review's 13:04 machine: 10 of 10 cores busy, 4.9 in the kernel, swap 13.4G of a
    /// 24G machine, paging under 20 MB/s, Chrome tabs 4.3G, no single CPU owner.
    static func reviewHost(pressure: String = "warn", system: Double = 49, swapIO: Double = 5_000_000) -> [String: Any] {
        var h = W.host(pressure: pressure, swapIn: swapIO, swapOut: 0, system: system, usage: 100)
        h["swap_used_bytes"] = UInt64(13.4 * Double(gib))
        return h
    }

    static func chrome() -> [String: Any] {
        ownerJSON("app:com.google.Chrome", mem: 26 * gib, cpu: 290, overrides: [
            "parts": [W.part("标签页进程", mem: UInt64(4.3 * Double(gib)))]])
    }

    static func kernelAndSwapMeanMemoryEvenWithKnownPaging() throws {
        let d = Diagnosis.make(try W.report([chrome()], host: reviewHost()), language: .zh)
        expect(d.state == .memoryShort, "\(d.state)")
        expect(d.suggestions.contains { $0.kind == .browserTabs }, "\(d.suggestions.map(\.id))")
        // The CPU side is still said, with its cause.
        expect(d.explanation.contains("CPU 也满了") && d.explanation.contains("内核 4.9 核"), d.explanation)
        let en = Diagnosis.make(try W.report([chrome()], host: reviewHost()), language: .en)
        expect(en.explanation.contains("CPU is full too") && en.explanation.contains("4.9 cores in the kernel"), en.explanation)
        // Below either bar the old rule stands: little kernel CPU, or a small swap.
        let light = Diagnosis.make(try W.report([chrome()], host: reviewHost(system: 29.9)), language: .zh)
        expect(light.state == .cpuBusy, "\(light.state)")
        var small = reviewHost(); small["swap_used_bytes"] = 6 * gib - 1
        try expect(Diagnosis.make(W.report([chrome()], host: small), language: .zh).state == .cpuBusy)
        // Normal pressure is never memory, however busy the kernel is.
        try expect(Diagnosis.make(W.report([chrome()], host: reviewHost(pressure: "normal")), language: .zh).state == .cpuBusy)
    }

    static func cpuPageKeepsMemoryAdviceWhenMemoryIsTight() throws {
        let d = Diagnosis.make(try W.report([chrome()], host: reviewHost(system: 10)), language: .zh)
        expect(d.state == .cpuBusy, "\(d.state)")
        expect(d.suggestions.contains { $0.kind == .browserTabs }, "\(d.suggestions.map(\.id))")
        expect(d.explanation.contains("内存也偏紧"), d.explanation)
        expect(d.tail?.contains("无明显 CPU 占用异常程序") == true, d.tail ?? "nil")
        // A CPU owner comes first; memory advice fills the rest, three at most.
        let busy = W.cpuOwner("worker", cpu: 620)
        let mixed = Diagnosis.make(try W.report([busy, chrome()], host: reviewHost(system: 10)), language: .en)
        expect(mixed.suggestions.map(\.id) == ["cpu:worker", "browser-tabs"], "\(mixed.suggestions.map(\.id))")
        expect(mixed.headline == "CPU is full, mainly from worker", mixed.headline)
        // No memory pressure: no memory advice, and the page says memory is fine.
        let calm = Diagnosis.make(try W.report([chrome()], host: reviewHost(pressure: "normal", system: 10)), language: .zh)
        expect(!calm.suggestions.contains { $0.kind == .browserTabs } && calm.explanation.contains("内存无压力"), calm.explanation)
    }

    /// L4: the review switched to "needs action" with Chrome selected; the list showed four
    /// orphans and the detail still showed Chrome. A filter that hides the selection now
    /// selects its first row; a filter that keeps it leaves it alone.
    @MainActor static func filterThatHidesTheSelectionMovesIt() async throws {
        let report = try W.report([
            ownerJSON("app:com.google.Chrome", mem: 26 * gib),
            ownerJSON("orphan:big", mem: 23 << 20, level: "act", kind: "orphan"),
            ownerJSON("orphan:small", mem: 12 << 20, level: "act", kind: "orphan"),
        ], host: W.host())
        let (model, _) = try await W.model(report)
        model.selectCategory(.all)
        model.selectedOwnerID = "app:com.google.Chrome"
        model.selectCategory(.needsAction)
        expect(model.selectedOwnerID == "orphan:big", model.selectedOwnerID ?? "nil")
        model.selectedOwnerID = "orphan:small"
        model.selectCategory(.orphans)
        expect(model.selectedOwnerID == "orphan:small", model.selectedOwnerID ?? "nil")
        model.selectCategory(.growing)
        expect(model.selectedOwnerID == nil, model.selectedOwnerID ?? "nil")
        // The slowdown page has no list; it keeps the selection for the way back.
        model.selectedOwnerID = "app:com.google.Chrome"
        model.selectCategory(.why)
        expect(model.selectedOwnerID == "app:com.google.Chrome")
        model.stop()
    }

    /// H1 (owner chose the GUI-layer fix; the frozen verdict table stays): a row says how big
    /// it is next to the machine, so a 12M orphan marked "close" and a 26G browser marked
    /// normal are no longer read on one scale.
    static func shareOfPhysicalMemory() throws {
        let report = try W.report([
            ownerJSON("orphan:mock", mem: 23 << 20, level: "act", kind: "orphan"),
            ownerJSON("app:com.google.Chrome", mem: 26 * gib),
            ownerJSON("app:mid", mem: UInt64(2.3 * Double(gib))),
            ownerJSON("app:partial", mem: UInt64(2.3 * Double(gib)), overrides: ["unknown_mem_count": 2]),
            ownerJSON("app:unread", mem: 0, overrides: ["unknown_mem_count": 3]),
        ], host: W.host())
        let rows = Phase10Tests.rows(report)
        func share(_ id: String, _ language: Language, total: UInt64? = 24 * gib) throws -> String? {
            MemoryWording.share(try require(rows.first { $0.id == id }), physicalTotal: total, language)
        }
        for (id, zh, en) in [
            ("orphan:mock", "不到物理内存的 1%", "under 1% of physical memory"),
            ("app:com.google.Chrome", "相当于物理内存的 108%", "108% of physical memory"),
            ("app:mid", "相当于物理内存的 10%", "10% of physical memory"),
            ("app:partial", "至少相当于物理内存的 10%", "at least 10% of physical memory"),
        ] {
            let gotZh = try share(id, .zh), gotEn = try share(id, .en)
            expect(gotZh == zh, "\(id): \(gotZh ?? "nil")")
            expect(gotEn == en, "\(id): \(gotEn ?? "nil")")
        }
        try expect(share("app:unread", .zh) == nil, "nothing read: no share")
        try expect(share("app:mid", .zh, total: nil) == nil && share("app:mid", .zh, total: 0) == nil, "no machine size: no share")
    }

    /// H3 (owner chose reading the session file, count only): the browser says how many
    /// tabs are open, next to its tab processes, in the row, the slowdown advice and the
    /// "still growing" card.
    static func browserSaysHowManyTabsAreOpen() throws {
        func browser(_ id: String, tabs: UInt64?, rule: String = "default", level: String = "ok") -> [String: Any] {
            let key = id.contains("brave") ? "brave.open_tabs" : "chrome.open_tabs"
            return ownerJSON(id, mem: 10 * gib, level: level, rule: rule, pids: [1, 2, 3], overrides: [
                "parts": [W.part("标签页进程", mem: 4 * gib), W.part("GPU", mem: gib)],
                "facts": tabs.map { [["key": key, "label": "开着的标签", "value": $0]] } ?? []])
        }
        let chrome = try decodeValue(Owner.self, browser("app:com.google.Chrome", tabs: 234))
        expect(chrome.openTabs == 234)
        let sub = Panel.subtitle(chrome, .zh)
        expect(sub.hasPrefix("开着 234 个标签 · "), sub)
        expect(Panel.subtitle(chrome, .en).hasPrefix("234 tabs open · "), Panel.subtitle(chrome, .en))
        let one = try decodeValue(Owner.self, browser("app:com.google.Chrome", tabs: 1))
        expect(Panel.subtitle(one, .en).hasPrefix("1 tab open · "), Panel.subtitle(one, .en))
        let unknown = try decodeValue(Owner.self, browser("app:com.google.Chrome", tabs: nil))
        expect(unknown.openTabs == nil && !Panel.subtitle(unknown, .zh).contains("个标签"))
        // 2026-12-07 screenshots: the rows on screen go through RowNames.apply, which
        // rewrites an app's subtitle; the count must survive that, right after the kind word.
        let listed = try W.report([browser("app:com.google.Chrome", tabs: 234), browser("app:com.brave.Browser", tabs: nil)])
        for (language, want) in [(Language.zh, "桌面应用 · 开着 234 个标签 · 标签页进程"), (.en, "App · 234 tabs open · 标签页进程")] {
            let rows = RowNames.apply(Panel.rows(listed, sort: .memory, language: language, limit: .max), report: listed, language: language)
            let row = try require(rows.first { $0.id == "app:com.google.Chrome" })
            expect(row.subtitle == want, row.subtitle)
            let other = try require(rows.first { $0.id == "app:com.brave.Browser" })
            expect(!other.subtitle.contains("234") && !other.subtitle.contains("tabs open") && !other.subtitle.contains("个标签"), other.subtitle)
        }
        // The slowdown advice names the count.
        let d = Diagnosis.make(try W.report([browser("app:com.google.Chrome", tabs: 234), browser("app:com.brave.Browser", tabs: 33)],
                                            host: W.host(pressure: "critical")), language: .zh)
        let tabs = try require(d.suggestions.first { $0.kind == .browserTabs })
        expect(tabs.secondary == "Brave 33 个标签 + Chrome 234 个标签", tabs.secondary ?? "nil")
        // "Still growing" on a browser points at the tabs, not at "a large task".
        let growing = try decodeValue(Owner.self, browser("app:com.google.Chrome", tabs: 234, rule: "fast-growth", level: "watch"))
        let copy = try require(DetailCopy.make(growing, catalog: [:], language: .zh))
        let impact = copy.sections[1].text, action = copy.sections[2].text
        expect(impact.contains("234 个标签") && !impact.contains("大任务"), impact)
        expect(action.contains("书签"), action)
        let other = try decodeValue(Owner.self, ownerJSON("app:other", mem: gib, level: "watch", rule: "fast-growth"))
        try expect(require(DetailCopy.make(other, catalog: [:], language: .zh)).sections[1].text.contains("大任务"))
    }

    /// M7: "Copy details" was 23KB: 30 processes with long command lines, and none of the
    /// numbers that decide it. Now: the conclusion first, the key numbers (share of the
    /// machine, open tabs, the last 30 minutes, the slowdown advice that names it), the top
    /// ten process names; command lines only where they say what a process is.
    static func copyDetailsLeadsWithTheConclusionAndKeyNumbers() throws {
        typealias R3 = Phase10Round3Tests
        let chromeJSON = ownerJSON("app:com.google.Chrome", mem: 26 * gib, cpu: 293, pids: Array(1...30).map { Int32(5000 + $0) }, overrides: [
            "label": "Google Chrome",
            "parts": [W.part("标签页进程", mem: UInt64(4.3 * Double(gib)))],
            "facts": [["key": "chrome.open_tabs", "label": "开着的标签", "value": 234]]])
        let report = try W.report([chromeJSON], host: W.host(pressure: "critical"))
        let chrome = try require(report.owners.first)
        let procs = (1...30).map { i in
            R3.proc(Int32(5000 + i), 5000, "Google Chrome Helper (Renderer)", member: true, mem: UInt64(200 + i) << 20,
                    argv: ["Google Chrome Helper (Renderer)", "--type=renderer", "--lang=zh-CN", String(repeating: "--flag ", count: 20)])
        }
        let history = [HistoryPoint](arrayLiteral:
            try decodeValue(HistoryPoint.self, ["timestamp_s": 1000, "mem_bytes": UInt64(954) << 20]),
            try decodeValue(HistoryPoint.self, ["timestamp_s": 2800, "mem_bytes": UInt64(2.8 * Double(gib))]))
        let text = CopyInfo.text(owner: chrome, procs: procs, report: report, language: .zh, history: history)
        let lines = text.split(separator: "\n").map(String.init)
        expect(lines.count > 2 && lines[1].hasPrefix("建议："), "conclusion first:\n\(text)")
        for want in ["相当于物理内存的 108%", "开着的标签：234", "最近 30 分钟：从 954M 涨到 2.8G",
                     "卡顿 Tips：内存不够", "关闭不用的浏览器标签页", "进程（30 个），按内存前 10 个", "另有 20 个未列出"] {
            expect(text.contains(want), "missing: \(want)\n\(text)")
        }
        expect(!text.contains("--type=renderer") && !text.contains("--flag"), "an app's command lines are noise:\n\(text)")
        expect(lines.filter { $0.hasPrefix("  50") }.count == 10, "ten processes")
        expect(text.utf8.count < 3000, "\(text.utf8.count) bytes")
        // An orphan's command line is what says what it is: kept, top ten only.
        let orphan = try decodeValue(Owner.self, ownerJSON("orphan:mock", mem: 23 << 20, level: "act", rule: "orphan-dev-server",
                                                            kind: "orphan", pids: [70947]))
        let node = [R3.proc(70947, 1, "node", member: true, mem: 23 << 20, argv: ["node", "~/scratchpad/mock/server.js", "--port", "4000"])]
        let copied = CopyInfo.text(owner: orphan, procs: node, report: report, language: .en)
        expect(copied.contains("70947  node  23M  node ~/scratchpad/mock/server.js --port 4000"), copied)
        expect(copied.contains("under 1% of physical memory"), copied)
    }

    /// Review of the 11-25 batch: the trend compared the first and last points without
    /// their times. It now covers at most the last 30 minutes, says how long it covers,
    /// skips a span under a minute, and never compares points read differently.
    static func copyTrendUsesTimeAndLikeForLikePoints() throws {
        func point(_ t: Int64, _ mem: UInt64, unknown: Int = 0) throws -> HistoryPoint {
            try decodeValue(HistoryPoint.self, ["timestamp_s": t, "mem_bytes": mem, "unknown_mem_count": unknown])
        }
        let owner = try decodeValue(Owner.self, ownerJSON("app:x", mem: 2 * gib))
        func trend(_ points: [HistoryPoint]) -> String? {
            CopyInfo.text(owner: owner, procs: [], report: nil, language: .zh, history: points)
                .split(separator: "\n").first { $0.hasPrefix("最近") }.map(String.init)
        }
        // Two hours of history: only the last 30 minutes count.
        let long = try [point(0, 100 << 20), point(5400, gib), point(7200, 2 * gib)]
        expect(trend(long) == "最近 30 分钟：从 1.0G 涨到 2.0G", trend(long) ?? "nil")
        // Ten minutes so far: it says ten.
        let short = try [point(0, gib), point(600, 2 * gib)]
        expect(trend(short) == "最近 10 分钟：从 1.0G 涨到 2.0G", trend(short) ?? "nil")
        // Just opened: no trend.
        let opened = try [point(0, gib), point(4, 2 * gib)]
        expect(trend(opened) == nil)
        // A point with processes unread is not compared with fully read ones.
        let mixed = try [point(0, 100 << 20, unknown: 2), point(300, gib), point(900, gib)]
        expect(trend(mixed) == "最近 10 分钟：基本持平，约 1.0G", trend(mixed) ?? "nil")
    }
}
