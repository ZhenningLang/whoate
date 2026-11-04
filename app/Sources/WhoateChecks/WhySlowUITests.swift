// Phase 04: the "why slow" page, the panel's diagnosis block, the batch close card.
// Views cannot be imported here (WhoateChecks depends on WhoateKit only), so their
// logic is tested in WhySlowUITests' Kit calls and their wiring through source slices.
import Foundation
@testable import WhoateKit

enum WhySlowUITests {
    typealias R3 = Phase10Round3Tests
    typealias Why = WhySlowTests
    static let gib = WhySlowTests.gib, mib = WhySlowTests.mib

    // MARK: helpers

    /// Runs the real script; the demo data is generated, never checked in (plan D5).
    @discardableResult
    static func script(_ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["python3", "-B", repoRoot.appendingPathComponent("tests/gui/design_report.py").path] + arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    static func tempDirectory() throws -> URL {
        let base = ProcessInfo.processInfo.environment["WHOATE_CHECKS_TMP"] ?? NSTemporaryDirectory()
        let url = URL(fileURLWithPath: base).appendingPathComponent("whoate-why-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// One freshly generated scenario as bytes.
    static func scenarioData(_ name: String, _ language: Language = .zh) throws -> Data {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("\(name).json")
        let status = try script(["--scenario", name, "--lang", language == .zh ? "zh" : "en", path.path])
        expect(status == 0, "scenario \(name) exit \(status)")
        return try Data(contentsOf: path)
    }

    static func scenario(_ name: String, _ language: Language = .zh) throws -> Report {
        try JSONDecoder().decode(Report.self, from: scenarioData(name, language))
    }

    static func rows(_ report: Report, _ language: Language = .zh) -> [PanelRow] {
        RowNames.apply(Panel.rows(report, sort: .memory, language: language, limit: .max), report: report, language: language)
    }

    /// The source of one Swift file, comments removed, for "not present" scans.
    static func code(_ file: String) throws -> String {
        try R3.source(file).components(separatedBy: "\n")
            .map { $0.components(separatedBy: "//").first ?? "" }.joined(separator: "\n")
    }

    static func windowFlow() throws -> (main: String, app: String, panel: String, flow: String, page: String) {
        (try R3.source("MainWindowView.swift"), try R3.source("WhoateApp.swift"), try R3.source("PanelView.swift"),
         try R3.source("CloseFlowView.swift"), try R3.source("WhySlowView.swift"))
    }

    // MARK: QA1 sidebar item

    static func qa1_sidebarItem() throws {
        expect(MainCategory.why.title(.zh) == "为什么卡" && MainCategory.why.title(.en) == "Why slow")
        expect(MainCategory.why.symbol == "questionmark.circle")
        expect(!MainCategory.why.isFilter)
        for row in rows(try scenario("memory")) {
            expect(!MainWindowModel.matches(row, .why), row.id)
            expect(MainWindowModel.category(of: row) != .why, row.id)
        }
        expect(MachineState.memoryShort.isProblem && MachineState.cpuBusy.isProblem)
        expect(!MachineState.judging.isProblem && !MachineState.calm(tight: false).isProblem && !MachineState.calm(tight: true).isProblem)
        let main = try R3.source("MainWindowView.swift")
        let sidebar = try R3.slice(main, from: "struct SidebarView", to: "struct OwnerListView")
        let beforeSections = try require(sidebar.components(separatedBy: "Section(").first)
        expect(beforeSections.contains("whyItem"), "the item comes before the first section")
        let item = try R3.slice(sidebar, from: "private var whyItem", to: "private func item(")
        expect(item.contains("MainCategory.why") && item.contains(".tag(category)"))
        expect(!item.contains("MainWindowModel.total") && !item.contains(".badge"), "no total")
        expect(item.contains("model.diagnosis?.state.isProblem == true") && item.contains(".orange"))
        expect(item.contains(".accessibilityLabel(L10n.text(.whyDotLabel, language))"))
        expect(item.contains("category.symbol") && !item.contains("questionmark"))
        expect(sidebar.contains("model.selectCategory(c)") && !sidebar.contains("model.category = c"))
    }

    // MARK: QA2 default landing

    @MainActor static func qa2_defaultLanding() async throws {
        let judging = try Why.report(host: nil)
        let memory = try Why.memoryScenario()
        let cpu = try Why.report([Why.cpuOwner()], host: Why.host(usage: 96))
        let calm = try Why.report()
        // New window, first valid diagnosis arriving after it.
        let late: [(Report, MainCategory)] = [(memory, .why), (cpu, .why), (calm, .all), (judging, .agents)]
        for (next, want) in late {
            let (m, feed) = try await Why.model(judging)
            m.category = .agents
            m.noteMainOpen(isNewWindow: true)
            m.applyDefaultTarget()
            expect(m.category == .agents, "nothing to land on yet")
            feed.load(next); await m.refresh()
            m.applyDefaultTarget()
            expect(m.category == want, "late: \(want)")
            m.stop()
        }
        // The diagnosis is already there when the window opens.
        for (next, want) in late.prefix(3) {
            let (m, _) = try await Why.model(next)
            m.category = .agents
            m.noteMainOpen(isNewWindow: true)
            m.applyDefaultTarget()
            expect(m.category == want, "early: \(want)")
            m.stop()
        }
        let (m, feed) = try await Why.model(judging)
        defer { m.stop() }
        feed.load(memory); await m.refresh()
        // Raising a window and open(id) leave the selection alone.
        m.category = .apps
        m.noteMainOpen(isNewWindow: false)
        m.applyDefaultTarget()
        expect(m.category == .apps, "raising keeps the page")
        m.noteMainOpen(ownerID: "s1", isNewWindow: true)
        m.applyDefaultTarget()
        expect(m.category == .apps, "open(id) lands on its row")
        // Manual choices win, whichever way they were made.
        m.category = .apps
        m.noteMainOpen(isNewWindow: true)
        m.selectCategory(.tmux)
        expect(m.pendingDefaultTarget == nil, "a sidebar choice cancels the landing")
        m.category = .apps
        m.noteMainOpen(isNewWindow: true)
        m.selectedOwnerID = "s2"
        expect(m.pendingDefaultTarget == nil, "a row choice cancels the landing")
        m.applyDefaultTarget()
        expect(m.category == .apps, "a manual choice is not overridden")
        // One landing per window: neither the next report nor a second apply moves the page again.
        m.selectedOwnerID = nil
        m.noteMainOpen(isNewWindow: true)
        m.applyDefaultTarget()
        expect(m.category == .why, "the landing happens")
        m.category = .apps
        m.applyDefaultTarget()
        expect(m.category == .apps, "a consumed landing is not applied twice")
        feed.load(memory); await m.refresh()
        m.applyDefaultTarget()
        expect(m.category == .apps, "the next report does not land again")
        // selectCategory does nothing for the current page: it is not a choice.
        m.category = .apps
        m.noteMainOpen(isNewWindow: true)
        m.selectCategory(.apps)
        expect(m.pendingDefaultTarget == .why, "re-reporting the same row is not a manual choice")
        m.selectCategory(.all)
        expect(m.category == .all && m.pendingDefaultTarget == nil)
        // The panel block: open first, then the page and its row (research F11).
        m.category = .apps
        m.noteMainOpen(isNewWindow: true)
        m.focusSuggestion("idle-sessions")
        expect(m.category == .why, "the block's click goes to the page")
        expect(m.pendingDefaultTarget == nil, "and the landing cannot replace it")
        expect(m.whyExpanded.contains("idle-sessions"), "with its row open")
        m.applyDefaultTarget()
        expect(m.category == .why)

        let source = try windowFlow()
        let open = try R3.slice(source.app, from: "private func open(_ ownerID: String?)", to: "@MainActor\nfinal class AppDelegate")
        expect(open.contains("let action = WindowPolicy.open(mainWindowExists: delegate.mainWindows.exists)"))
        expect(open.contains("noteMainOpen(ownerID: ownerID, isNewWindow: action == .create)"), "isNewWindow is the real creation")
        expect(open.contains("if let ownerID { delegate.model.select(ownerID) }"))
        let body = try R3.slice(source.main, from: "struct MainWindowView: View", to: "enum TitlebarDim")
        expect(body.contains(".onAppear { model.applyDefaultTarget() }"), "target already there")
        expect(body.contains(".onChange(of: model.pendingDefaultTarget) { model.applyDefaultTarget() }"), "target arriving later")
    }

    /// A panel click opens a window while nothing else is visible: the visibility reset
    /// that follows must not close the row the click asked for. Plain hide/show still clears.
    @MainActor static func qa2_focusSurvivesTheVisibilityReset() async throws {
        let (m, _) = try await Why.model(try Why.memoryScenario())
        defer { m.stop() }
        m.focusSuggestion("idle-sessions")
        m.setIdleSession("s1", selected: false)
        m.setVisible(panel: false)
        expect(!m.fullRefresh)
        m.setVisible(main: true)
        expect(m.whyExpanded == ["idle-sessions"], "the panel's click survives the window arriving")
        expect(m.idleDeselected.isEmpty, "the rest of the page state still resets")
        m.setVisible(main: false)
        m.setVisible(main: true)
        expect(m.whyExpanded.isEmpty, "an ordinary reopen starts folded")
        // Main window already up: no reset is coming, so nothing lingers for a later one.
        m.focusSuggestion("browser-tabs")
        m.setVisible(main: false)
        m.setVisible(main: true)
        expect(m.whyExpanded.isEmpty, "a focus delivered to an open window does not outlive it")
    }

    // MARK: QA3 demo data

    #if WHOATE_FIXTURE
    static func replay(_ name: String, _ language: Language = .zh) throws -> Report {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("\(name).json")
        try scenarioData(name, language).write(to: path)
        let engine = try require(Engine.fixture(path: path.path))
        guard case .value(let report) = engine.tick() else { fail("replay failed: \(name)"); throw RequireFailed() }
        return report
    }

    static func qa3_demoDataThroughRealReplay() throws {
        let threshold = Diagnosis.pagingBytesPerSecondThreshold
        let memory = try replay("memory")
        let host = try require(memory.host)
        let rate = try require(host.swapInBytesPerS) + (try require(host.swapOutBytesPerS))
        expect(rate >= threshold, "the two paging rates survive the replay")
        expect(host.cpu?.systemPct != nil, "the kernel share survives the replay")
        let m = Diagnosis.make(memory, language: .zh)
        expect(m.state == .memoryShort)
        expect(m.suggestions.map(\.kind) == [.restart(command: "sudo killall fseventsd"), .browserTabs, .idleSessions])
        expect(m.suggestions.map(\.id).dropFirst() == ["browser-tabs", "idle-sessions"])
        let idle = IdleSessions.make(memory)
        expect(idle.candidates.count == 5, "\(idle.candidates.count) candidates")
        expect(idle.unknownCount > 0, "\(idle.unknownCount) sessions without a known state")
        expect(BatchKillConfirmation(owners: idle.candidates, language: .zh).estimateBytes != nil)
        expect(BatchKillConfirmation(owners: idle.candidates, language: .zh).canRecover)
        expect(m.notes.count == 2, "session total and kernel_task notes: \(m.notes)")
        let fseventsd = try require(memory.owners.first { $0.verdict.rule == "system.fseventsd" })
        expect(fseventsd.verdict.level == .ok && fseventsd.memBytes >= 500 * mib, "Phase 03 QA15 step 8")
        expect(memory.owners.contains { $0.bundleID == "com.brave.Browser" && !$0.insights.isEmpty })
        expect(memory.owners.contains { $0.verdict.rule == "system.mds_stores" })
        expect(memory.owners.contains { $0.label == "WindowServer" })
        expect(memory.swarms.contains { $0.label.contains("WebKit") })

        let spotlight = Diagnosis.make(try replay("memory-spotlight"), language: .zh)
        let spotlightCommands = spotlight.suggestions.compactMap { suggestion -> String? in
            if case .restart(let command) = suggestion.kind, command.contains("metadata.mds") { return command }
            return nil
        }
        expect(spotlightCommands.count == 2 && Set(spotlightCommands).count == 1, "\(spotlight.suggestions.map(\.id))")

        let cpuReport = try replay("cpu")
        let cpu = Diagnosis.make(cpuReport, language: .zh)
        expect(cpu.state == .cpuBusy)
        expect(cpu.suggestions.map(\.kind) == [.cpu(pane: "%1581")], "\(cpu.suggestions.map(\.kind))")
        let busy = try require(cpuReport.owners.first { $0.id == cpu.suggestions.first?.ownerIDs.first })
        expect(busy.cpuChildrenPct != nil, "children's CPU survives the replay")
        let actService = try require(cpuReport.owners.first { $0.verdict.rule == "system.fseventsd" })
        expect(actService.verdict.level == .act && actService.cpuPct != nil && actService.memBytes >= 3 * gib)
        expect(cpuReport.host?.swapInBytesPerS == 0 && cpuReport.host?.cpu?.systemPct != nil)

        let calm = try replay("calm")
        expect(Diagnosis.make(calm, language: .zh).state == .calm(tight: false))
        expect(calm.owners.count >= 5)
        for language in [Language.zh, .en] {
            for name in ["memory", "cpu", "calm"] {
                let d = Diagnosis.make(try replay(name, language), language: language)
                Why.assertCopy([d.headline, d.explanation] + d.notes + d.suggestions.map(\.title), language: language)
            }
        }
    }
    #endif

    static func qa3_demoDataArguments() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let out = directory.appendingPathComponent("default.json")
        try expect(try script([out.path]) == 0)
        try expect(try Data(contentsOf: out) == repoFile("tests/gui/design-report.json"), "the default output is byte-identical")
        for arguments in [["--scenario", "memory"], ["--scenario", "nope", out.path], ["--scenario", "memory", "--lang", "fr", out.path],
                          ["--lang", "en", out.path]] {
            try expect(try script(arguments) != 0, "\(arguments)")
        }
        for name in ["memory", "memory-spotlight", "cpu", "calm"] {
            let text = String(decoding: try scenarioData(name, .en), as: UTF8.self)
            expect(text.range(of: "\\p{Han}", options: .regularExpression) == nil, "\(name) --lang en has Chinese")
        }
        let zh = try scenario("memory")
        expect(zh.owners.contains { $0.parts.contains { $0.name == "标签页进程" } })
        let en = try scenario("memory", .en)
        expect(en.owners.contains { $0.parts.contains { $0.name == "Tab processes" } })
    }

    // MARK: QA4 meters

    static func owner(_ id: String, mem: UInt64, cpu: Double? = 10, kind: String, unknown: Int = 0, overrides: [String: Any] = [:]) -> [String: Any] {
        var json = ownerJSON(id, mem: mem, cpu: cpu, kind: kind, overrides: overrides)
        json["unknown_mem_count"] = unknown
        return json
    }

    static func qa4_meters() throws {
        // Over physical memory: 24G machine, 36G asked for.
        let over = try Why.report([owner("app:a", mem: 18 * gib, kind: "app"), owner("s", mem: 6 * gib, kind: "agent_session"),
                                   owner("system:w", mem: 9 * gib, kind: "system"), owner("pane:%1", mem: 3 * gib, kind: "tmux_pane")])
        let m = try require(WhyPage.memoryMeter(over, rows: rows(over), language: .zh))
        expect(m.head.contains("36.0G") && m.head.contains("占用"), m.head)
        expect(m.trailing == "物理内存 24.0G", "\(String(describing: m.trailing))")
        expect(m.limitFraction == Double(24) / 36)
        expect(m.overNote?.contains("12.0G") == true && m.overNote?.contains("24.0G") == true)
        expect(m.segments.map(\.label) == ["应用", "系统", "AI & Agent", "其他"], "by size, other last: \(m.segments.map(\.label))")
        expect(m.segments.last?.label == "其他", "tmux and orphans stay last whatever their size")
        expect(abs(m.segments.map(\.fraction).reduce(0, +) - 1) < 0.0001)
        expect(m.segments[0].value == "18.0G" && m.segments[0].showsLabel)
        // Under physical memory: fractions of the machine, no line.
        let under = try Why.report([owner("app:a", mem: 6 * gib, kind: "app")])
        let u = try require(WhyPage.memoryMeter(under, rows: rows(under), language: .zh))
        expect(u.limitFraction == nil && u.overNote == nil, "\(u)")
        expect(u.segments.first?.fraction == 0.25, "\(u.segments)")
        // Unreadable members: a lower bound, and a number nothing could read is a dash, never zero.
        let partial = try Why.report([owner("app:a", mem: 6 * gib, kind: "app", unknown: 2), owner("system:z", mem: 0, kind: "system", unknown: 1)])
        let p = try require(WhyPage.memoryMeter(partial, rows: rows(partial), language: .zh))
        expect(p.head.contains("≥ 6.0G"), p.head)
        expect(p.segments.first { $0.label == "应用" }?.value == "≥ 6.0G")
        expect(p.segments.first { $0.label == "系统" }?.value == "—", "\(p.segments)")
        try expect(WhyPage.memoryMeter(try Why.report(host: nil), rows: [], language: .zh) == nil)
        expect(WhyPage.memoryMeter(nil, rows: [], language: .zh) == nil)

        // CPU in cores.
        let cpu = try Why.report([owner("app:a", mem: gib, cpu: 90, kind: "app"), owner("s", mem: gib, cpu: 620, kind: "agent_session"),
                                  owner("t", mem: gib, cpu: 140, kind: "agent_session"), owner("system:w", mem: gib, cpu: 30, kind: "system"),
                                  owner("orphan:x", mem: gib, cpu: 20, kind: "orphan")],
                                 host: Why.host(system: 12, usage: 96))
        let diagnosis = Diagnosis.make(cpu, language: .zh)
        expect(diagnosis.state == .cpuBusy)
        let c = try require(WhyPage.cpuMeter(cpu, rows: rows(cpu), diagnosis: diagnosis, language: .zh))
        expect(c.head == "CPU：共 10 核，使用 9.6 核", c.head)
        expect(c.trailing == "其中系统内核 1.2 核", "\(String(describing: c.trailing))")
        expect(c.segments.map(\.label) == ["这个会话", "其他 AI & Agent", "应用", "系统", "其他", "未归属"], "\(c.segments.map(\.label))")
        expect(c.segments[0].value == "6.2 核" && c.segments[0].focused, "first is the first suggestion's owner")
        expect(c.segments[1].label == "其他 AI & Agent", c.segments[1].label)
        expect(c.segments[1].value == "1.4 核", c.segments[1].value)
        expect(c.segments.last?.value == "0.6 核", "\(String(describing: c.segments.last))")
        expect(c.segments.map(\.fraction).reduce(0, +) <= 1.000001)
        // No suggestion singled out: plain categories, biggest first.
        let plain = try require(WhyPage.cpuMeter(cpu, rows: rows(cpu), diagnosis: nil, language: .zh))
        expect(plain.segments.map(\.label) == ["AI & Agent", "应用", "系统", "其他", "未归属"], "\(plain.segments.map(\.label))")
        // A non-session culprit is named by its label.
        let app = try Why.report([owner("app:busy", mem: gib, cpu: 620, kind: "app")], host: Why.host(usage: 96))
        let named = try require(WhyPage.cpuMeter(app, rows: rows(app), diagnosis: Diagnosis.make(app, language: .zh), language: .zh))
        expect(named.segments.first?.label == "app:busy", "\(named.segments)")
        // Owners summing past the machine: fractions still add up to at most one.
        let past = try Why.report([owner("app:a", mem: gib, cpu: 800, kind: "app"), owner("app:b", mem: gib, cpu: 700, kind: "app")], host: Why.host(usage: 96))
        let overCores = try require(WhyPage.cpuMeter(past, rows: rows(past), diagnosis: nil, language: .zh))
        expect(overCores.segments.map(\.fraction).reduce(0, +) <= 1.000001 && !overCores.segments.contains { $0.label == "未归属" })
        // Unreadable CPU: lower bound, a dash when nothing reads, and no made-up "unattributed".
        var lower = owner("app:a", mem: gib, cpu: nil, kind: "app", overrides: ["cpu_pct_readable": 80, "unknown_cpu_count": 2])
        lower["unknown_mem_count"] = 0
        let dark = owner("system:w", mem: gib, cpu: nil, kind: "system", overrides: ["unknown_cpu_count": 1])
        let unread = try Why.report([lower, dark], host: Why.host(usage: 96))
        let r = try require(WhyPage.cpuMeter(unread, rows: rows(unread), diagnosis: nil, language: .zh))
        expect(r.segments.first { $0.label == "应用" }?.value == "≥ 0.8 核", "\(r.segments)")
        expect(r.segments.first { $0.label == "系统" }?.value == "—", "\(r.segments)")
        expect(!r.segments.contains { $0.label == "未归属" }, "unreadable CPU is not unattributed CPU")
        // Missing fields: no zero anywhere.
        var noCores = Why.host(usage: 96)
        noCores["cpu"] = ["status": "fresh", "usage_pct": 96]
        let missing = try Why.report([owner("app:a", mem: gib, cpu: 200, kind: "app")], host: noCores)
        let g = try require(WhyPage.cpuMeter(missing, rows: rows(missing), diagnosis: nil, language: .zh))
        expect(g.head.contains("96%") && g.segments.isEmpty && g.trailing == nil, g.head)
        try expect(WhyPage.cpuMeter(try Why.report(host: Why.host(usage: nil)), rows: [], diagnosis: nil, language: .zh) == nil)
        try expect(WhyPage.cpuMeter(try Why.report(host: nil), rows: [], diagnosis: nil, language: .zh) == nil)
        let unknownSystem = try Why.report(host: Why.host(system: nil, usage: 50))
        try expect(try require(WhyPage.cpuMeter(unknownSystem, rows: [], diagnosis: nil, language: .zh)).trailing == nil)
        // Page order follows the diagnosis; judging and nil draw nothing.
        let cpuFirst = WhyPage.meters(cpu, rows: rows(cpu), diagnosis: diagnosis, language: .zh)
        expect(cpuFirst.count == 2 && cpuFirst[0].head.hasPrefix("CPU"), "\(cpuFirst.map(\.head))")
        let memoryReport = try Why.memoryScenario()
        let memoryFirst = WhyPage.meters(memoryReport, rows: rows(memoryReport), diagnosis: Diagnosis.make(memoryReport, language: .zh), language: .zh)
        expect(memoryFirst.count == 2 && memoryFirst[1].head.hasPrefix("CPU"))
        expect(WhyPage.meters(memoryReport, rows: rows(memoryReport), diagnosis: nil, language: .zh).isEmpty)
        let judging = Diagnosis.make(try Why.report(host: nil), language: .zh)
        expect(WhyPage.meters(memoryReport, rows: [], diagnosis: judging, language: .zh).isEmpty)
        // Hand-written host fields stay out of the views.
        for file in ["WhySlowView.swift", "PanelView.swift"] {
            for raw in ["host.memUsedBytes", "host.memTotalBytes", "host.swapUsedBytes", "host.compressedBytes"] {
                try expect(!(try R3.source(file)).contains(raw), "\(file): \(raw)")
            }
        }
    }

    // MARK: QA5 page structure

    static func qa5_pageStructure() throws {
        let zh = [1: "先做这件", 2: "先做这两件", 3: "先做这三件"], en = [1: "Do this first", 2: "Do these two first", 3: "Do these three first"]
        for count in 1...3 {
            expect(WhyPage.heading(count: count, state: .memoryShort, language: .zh)?.title == zh[count])
            expect(WhyPage.heading(count: count, state: .cpuBusy, language: .en)?.title == en[count])
        }
        expect(WhyPage.heading(count: 0, state: .memoryShort, language: .zh) == nil)
        expect(WhyPage.heading(count: 3, state: .memoryShort, language: .zh)?.note?.contains("数字是上限，实际通常更少") == true)
        expect(WhyPage.heading(count: 3, state: .memoryShort, language: .en)?.note?.contains("upper limits; actual savings are usually lower") == true)
        expect(WhyPage.heading(count: 1, state: .cpuBusy, language: .zh)?.note == "按 CPU 占用排序")
        let buttons: [(Suggestion.Kind, String, String)] = [
            (.restart(command: "x"), "看命令", "Show command"), (.browserTabs, "看明细", "Show breakdown"),
            (.idleSessions, "逐个看", "Review each"), (.closeOwner, "关闭", "Close"),
            (.cpu(pane: "%1"), "跳到窗格", "Jump to pane"), (.cpu(pane: nil), "看详情", "View details"),
        ]
        for (kind, chinese, english) in buttons {
            expect(WhyPage.buttonTitle(kind, .zh) == chinese && WhyPage.buttonTitle(kind, .en) == english, "\(kind)")
        }
        let report = try Why.memoryScenario()
        let eyebrow = WhyPage.eyebrow(report, interval: 4, language: .zh)
        expect(eyebrow.hasPrefix("为什么卡 · ") && eyebrow.contains("判断，每 4 秒更新"), eyebrow)
        expect(WhyPage.eyebrow(report, interval: 2, language: .en).contains("updates every 2 s"))
        expect(WhyPage.eyebrow(nil, interval: 2, language: .zh) == "为什么卡")
        var badTime = report; badTime.takenAt = "not a date"
        expect(WhyPage.eyebrow(badTime, interval: 2, language: .zh) == "为什么卡")

        let page = try R3.source("WhySlowView.swift")
        expect(page.contains(".font(.largeTitle.weight(.bold))"), "the conclusion uses the large title style")
        expect(page.contains("model.profile.visible"), "the eyebrow follows the refresh setting")
        for field in ["diagnosis.headline", "diagnosis.explanation", "diagnosis.suggestions", "diagnosis.tail", "diagnosis.notes",
                      "s.title", "s.cost", "s.amount", "WhyPage.meters(", "WhyPage.heading(", "WhyPage.buttonTitle("] {
            expect(page.contains(field), "\(field) reaches the page")
        }
        expect(page.contains("if let note = look.amountNote"), "the line under the number is optional")
        expect(!page.contains("s.secondary!"))
        expect(page.contains("L10n.text(.whyStillSlow, language)"))
        expect(page.contains("model.engineFailed && model.report == nil") && page.contains(".engineFailed") && page.contains(".engineRetrying"))
        expect(page.contains(".whyJudging") && page.contains(".whyJudgingDetail"), "nil diagnosis still says something")
        expect(page.contains(".monospacedDigit()"))
    }

    // MARK: QA6 restart command

    static func qa6_restartCommand() throws {
        let page = try R3.source("WhySlowView.swift")
        let branch = try R3.slice(page, from: "case .restart(let command):", to: "case .browserTabs:")
        expect(branch.contains("Text(command)"), "the command comes from the suggestion")
        expect(branch.contains(".textSelection(.enabled)"), "and can be selected")
        expect(!branch.contains("Button") && !branch.contains("onTapGesture"), "no execution or copy entry")
        for banned in ["NSPasteboard", "Process(", "sudo", "killall", "kickstart"] {
            expect(!page.contains(banned), banned)
        }
        for key in L10nKey.allCases where !key.rawValue.hasPrefix("detail") {
            for language in [Language.zh, .en] {
                let text = L10n.text(key, language)
                for banned in ["sudo", "killall", "kickstart"] where key.rawValue.hasPrefix("why") {
                    expect(!text.contains(banned), "\(key): \(text)")
                }
            }
        }
    }

    // MARK: QA7 second and third item

    @MainActor static func qa7_browserAndSessions() async throws {
        for language in [Language.zh, .en] {
            let report = try scenario("memory", language)
            let diagnosis = Diagnosis.make(report, language: language)
            let tabs = try require(diagnosis.suggestions.first { $0.kind == .browserTabs })
            let rows = WhyPage.browserParts(tabs, report: report, language: language)
            expect(rows.count == 2, "\(rows)")
            guard rows.count == 2 else { continue }
            expect(rows.reduce(0) { $0 + $1.bytes } == tabs.amountBytes, "the list here and the one in Diagnosis must agree")
            expect(rows[0].name.hasPrefix("Brave") && rows[1].name.hasPrefix("Chrome"), "\(rows.map(\.name))")
            expect(rows[0].name.contains("17"), rows[0].name)
            let idle = WhyPage.idleRows(IdleSessions.make(report).candidates, language: language)
            expect(idle.count == 5)
            let longest = try require(idle.first { $0.detail?.contains(language == .zh ? "5 天" : "5d") == true })
            expect(longest.detail?.hasPrefix(language == .zh ? "空闲 " : "Idle ") == true, "\(longest)")
        }
        var unreadable = Why.session("u", mem: 400 * mib)
        unreadable["unknown_mem_count"] = 1
        let partial = try Why.report([unreadable])
        expect(WhyPage.idleRows(IdleSessions.make(partial).candidates, language: .zh).first?.value == "≥ 400M")

        let report = try scenario("memory")
        let (m, feed) = try await Why.model(report)
        defer { m.stop() }
        let all = try require(m.idleSessions).candidates.map(\.id)
        expect(m.selectedIdleIDs == all, "everything is selected by default")
        let removed = all[1]
        m.setIdleSession(removed, selected: false)
        expect(m.selectedIdleIDs == all.filter { $0 != removed })
        feed.load(report); await m.refresh()
        expect(!m.selectedIdleIDs.contains(removed), "a refresh keeps the choice")
        m.requestSelectedBatchClose()
        guard case .confirm(let card) = m.batchClose else { return fail("no card: \(m.batchClose)") }
        expect(card.owners.map(\.id) == all.filter { $0 != removed }, "the card has only what stayed selected")
        expect(m.closeOrigin == .main)
        m.dismissClose()
        expect(m.batchClose == .idle)
        for id in all { m.setIdleSession(id, selected: false) }
        expect(m.selectedIdleIDs.isEmpty)
        m.requestSelectedBatchClose()
        expect(m.batchClose == .idle, "nothing selected opens nothing")
        m.setIdleSession(all[0], selected: true)
        expect(m.selectedIdleIDs == [all[0]])
        m.setVisible(panel: false); m.setVisible(panel: true)
        expect(m.selectedIdleIDs == all, "hide and show starts from everything selected again")

        let page = try R3.source("WhySlowView.swift")
        let idleBranch = try R3.slice(page, from: "private func idleList", to: "private func detailRows")
        expect(idleBranch.contains(".toggleStyle(.checkbox)") && idleBranch.contains("model.setIdleSession("))
        expect(idleBranch.contains("model.unknownIdleNotice") && idleBranch.contains("model.requestSelectedBatchClose()"))
        expect(idleBranch.contains(".disabled(model.selectedIdleIDs.isEmpty)"))
        expect(idleBranch.contains("L10n.text(.whyCloseSelected, language)"))
        expect(page.contains("WhyPage.browserParts(") && page.contains("L10n.text(.whyTabsNote, language)"))
    }

    // MARK: QA8 CPU buttons

    @MainActor static func qa8_cpuButtons() async throws {
        let (m, _) = try await Why.model(try Why.report())
        defer { m.stop() }
        m.finishWhyJump("no terminal", for: "cpu:a")
        expect(m.whyJumpNotice?.id == "cpu:a" && m.whyJumpNotice?.text == "no terminal", "the page has its own message")
        expect(m.selectedOwnerID == nil, "it does not depend on a selected row")
        m.finishWhyJump(nil, for: "cpu:b")
        expect(m.whyJumpNotice?.id == "cpu:a", "another row's success leaves this message")
        m.finishWhyJump("other", for: "cpu:b")
        expect(m.whyJumpNotice?.id == "cpu:b", "a newer failure replaces it")
        m.finishWhyJump(nil, for: "cpu:b")
        expect(m.whyJumpNotice == nil, "success clears its own message")

        let page = try R3.source("WhySlowView.swift")
        let jump = try R3.slice(page, from: "case .cpu(let pane?):", to: "case .cpu(nil):")
        expect(jump.contains("Task {") && jump.contains("TmuxJump.perform(pane: pane, language: language)") && jump.contains("model.finishWhyJump("))
        let details = try R3.slice(page, from: "case .cpu(nil):", to: "case .restart, .browserTabs, .idleSessions:")
        expect(details.contains("model.select(") && !details.contains("TmuxJump"))
        expect(page.contains("model.whyJumpNotice") && !page.contains("finishJump("))
    }

    // MARK: QA9 panel

    @MainActor static func qa9_panel() async throws {
        let owners = (1...7).map { ownerJSON("app:o\($0)", mem: UInt64($0) * gib, pids: [Int32($0)]) }
        let cases: [([String: Any]?, Int)] = [
            (Why.host(pressure: "critical"), 2), (Why.host(usage: 96), 2), (Why.host(), 5), (nil, 5),
        ]
        for (host, want) in cases {
            let (m, _) = try await Why.model(try Why.report(owners, host: host))
            expect(m.panelRows.count == want, "\(String(describing: host)): \(m.panelRows.count)")
            expect(m.rows.count == 5, "the shared rows do not change")
            expect(m.panelRows.map(\.id) == Array(m.rows.prefix(want)).map(\.id))
            m.stop()
        }
        let (fresh, _) = try await Why.model(try Why.report(owners), visible: false)
        expect(fresh.diagnosis == nil && fresh.panelRows.count == 5, "no diagnosis: as today")
        fresh.stop()

        let memory = try scenario("memory")
        let d = Diagnosis.make(memory, language: .zh)
        let sentence = try require(WhyPage.panelSentence(d, report: memory, rows: rows(memory), language: .zh))
        expect(sentence.contains("51.7G") && sentence.contains("24.0G"), sentence)
        expect(sentence.contains("CPU 也已满（9.2 / 10 核）"), sentence)
        expect(WhyPage.panelCaption(d, language: .zh)?.hasPrefix("先做这三件，占用最多减少 12.5G") == true, "\(String(describing: WhyPage.panelCaption(d, language: .zh)))")
        let en = Diagnosis.make(try scenario("memory", .en), language: .en)
        let enSentence = try require(WhyPage.panelSentence(en, report: try scenario("memory", .en), rows: rows(try scenario("memory", .en), .en), language: .en))
        expect(enSentence.contains("physical memory") && enSentence.contains("9.2 of 10 cores") && !enSentence.contains("  "), enSentence)
        let cpu = try scenario("cpu")
        let cd = Diagnosis.make(cpu, language: .zh)
        expect(WhyPage.panelSentence(cd, report: cpu, rows: rows(cpu), language: .zh)?.contains("9.6 核") == true)
        expect(WhyPage.panelCaption(cd, language: .zh) == "先做这件")
        let calm = try scenario("calm")
        expect(WhyPage.panelSentence(Diagnosis.make(calm, language: .zh), report: calm, rows: rows(calm), language: .zh) == nil)
        var incomplete = d
        incomplete.suggestions[0].readIncomplete = true
        expect(WhyPage.panelCaption(incomplete, language: .zh)?.contains("≥ ") == true, "unreadable savings are a lower bound")
        var noCores = memory
        noCores.host?.cpu?.logicalCores = nil
        expect(WhyPage.panelSentence(d, report: noCores, rows: rows(memory), language: .zh)?.contains("也已满") == false)
        expect(WhyPage.panelSentence(d, report: nil, rows: [], language: .zh) == nil)

        let panel = try R3.source("PanelView.swift")
        // U-BEH-8: the header's words and hover stay. verify_checks.py compares its bytes with the base.
        let header = try R3.slice(panel, from: "private var header: some View", to: "private func legend(")
        expect(header.contains("Text(header.headline).font(.title3.weight(.semibold))"), "the header's first line stays")
        expect(header.contains(".help(header.help ?? \"\")"), "and so does its hover")
        let body = try R3.slice(panel, from: "VStack(spacing: 0) {\n            header", to: ".frame(width: 420)")
        let order = ["Divider()", "diagnosisBlock", "content", "Divider()", "footer"]
        var cursor = body.startIndex
        for word in order {
            guard let range = body.range(of: word, range: cursor..<body.endIndex) else { fail("\(word) out of order: \(body)"); continue }
            cursor = range.upperBound
        }
        let block = try R3.slice(panel, from: "private var diagnosisBlock", to: "@ViewBuilder private var content")
        expect(block.contains("diagnosis.state.isProblem"), "only with a problem")
        let open = try require(block.range(of: "openMain(nil)")), focus = try require(block.range(of: "model.focusSuggestion(s.id)"))
        expect(open.lowerBound < focus.lowerBound, "open first, or the landing overrides the click (research F11)")
        for banned in ["requestBatchClose", "requestClose", "TmuxJump", "textSelection"] { expect(!block.contains(banned), banned) }
        expect(block.components(separatedBy: "Button").count - 1 == 1, "the row is the only action")
        expect(block.contains(".lineLimit(1)") && block.contains(".help(s.cost)"))
        expect(block.contains("WhyPage.memoryMeter(") && block.contains("WhyPage.panelSentence(") && block.contains("WhyPage.panelCaption("))
        let content = try R3.slice(panel, from: "@ViewBuilder private var content", to: "private func message(")
        expect(content.contains("let rows = model.panelRows"))
    }

    // MARK: QA10 batch close card

    @MainActor static func qa10_closeCard() async throws {
        let source = try windowFlow()
        let flow = source.flow, main = source.main
        // One card, one width, one dim.
        expect(main.contains("CloseCard(model: model).frame(width: 440)") && !flow.contains("struct BatchCard"))
        let window = try R3.slice(main, from: "struct MainWindowView: View", to: "var body")
        let closing = try R3.slice(window, from: "private var closing", to: "///")
        expect(closing.contains("model.batchClose != .idle") && closing.contains("model.close != .idle") && closing.contains("model.closeOrigin == .main"))
        let busy = try R3.slice(window, from: "private var busy", to: "private var closeSheet")
        for step in [".validating", ".running", ".forcing"] { expect(busy.contains(step), step) }
        expect(window.contains("model.dismissClose()"), "the sheet cancels the flow that is open")
        // Card content comes only from the confirmation.
        let card = try R3.slice(flow, from: "struct CloseCard: View", to: "private struct Line")
        expect(card.contains("switch model.batchClose") && card.contains("case .idle: single"), "single close still works")
        let confirm = try R3.slice(flow, from: "private func batchConfirm", to: "private func batchResult")
        expect(confirm.contains("Text(c.title)"), "the card's title")
        expect(confirm.contains("Text(c.footprint)"), "the footprint it can reduce")
        expect(confirm.contains("Text(c.estimate)"), "and the physical memory it may free, both on the card")
        expect(confirm.contains("Text(c.warning)"), "the warning")
        expect(confirm.contains("if let recovery = c.recovery"), "recovery only when it is true")
        expect(confirm.contains(".disabled(!c.canSend)"), "no send without a target")
        expect(confirm.contains("L10n.format(.whyEndSessions"), "the button names the count")
        expect(confirm.contains("WhyPage.batchRows("), "every session is listed")
        expect(!confirm.contains("memBytes"), "only the card's own numbers")
        let result = try R3.slice(flow, from: "private func batchResult", to: "@ViewBuilder private func waiting")
        expect(result.contains("!r.forceAttempted && !r.outcome.stillAlive.isEmpty"))
        expect(result.contains("result.summary(language)") || result.contains("r.summary(language)"))
        expect(result.contains("WhyPage.batchResultRows(") && result.contains("removalNotice"))
        expect(flow.contains("if let notice = model.batchRemovalNotice"))
        expect(result.contains("confirmBatchClose(force: true)"))
        let steps = try R3.slice(flow, from: "switch model.batchClose", to: "private var single")
        expect(steps.contains("case .running(let c): waiting(c.title, L10n.text(.terminating, language)); removalNotice"))
        for step in ["case .validating(let c):", "case .running(let c):", "case .forcing:"] {
            let line = try require(steps.components(separatedBy: "\n").first { $0.contains(step) })
            expect(line.contains("waiting(") && !line.contains("Button"), line)
        }
        // Esc stays on exactly the three buttons and Return is on none.
        expect(flow.components(separatedBy: ".keyboardShortcut(.cancelAction)").count - 1 == 3)
        expect(!flow.contains(".defaultAction") && !flow.contains(".keyboardShortcut(.return"))

        // Numbers and rows, in Kit.
        let report = try scenario("memory")
        let candidates = IdleSessions.make(report).candidates
        let c = BatchKillConfirmation(owners: candidates, language: .zh)
        let rows = WhyPage.batchRows(c, language: .zh)
        expect(rows.map(\.id) == candidates.map(\.id) && rows.allSatisfy { !$0.value.isEmpty })
        expect(rows.reduce(0) { $0 + $1.bytes } == c.footprintBytes)
        expect(Set(rows.map(\.name)).count == rows.count, "each session can be told apart: \(rows.map(\.name))")
        expect(c.footprint.contains("最多减少占用"), c.footprint)
        expect(c.estimate.contains("预计腾出约"), c.estimate)
        var twinA = Why.session("twin-a"), twinB = Why.session("twin-b", pids: [102])
        for (index, pane) in ["%1", "%2"].enumerated() {
            var twin = index == 0 ? twinA : twinB
            twin["label"] = "same title"
            twin["origin"] = ["tmux_pane": pane, "pane_alive": true]
            if index == 0 { twinA = twin } else { twinB = twin }
        }
        let twins = BatchKillConfirmation(owners: try Why.report([twinA, twinB]).owners, language: .zh)
        expect(Set(WhyPage.batchRows(twins, language: .zh).map(\.name)).count == 2, "the pane tells two sessions of one title apart")
        let withoutRecovery = try Why.report([ownerJSON("x", mem: gib, kind: "agent_session", overrides: [
            "agent": ["tool": "codex", "session_id": "s", "status": "idle", "last_activity_at": "2026-10-14T17:40:00+08:00",
                      "idle_seconds": 7200, "stale": false, "confidence": "certain"]])])
        expect(BatchKillConfirmation(owners: withoutRecovery.owners, language: .zh).recovery == nil)

        // Per-session result rows.
        let (m, _) = try await Why.model(report)
        defer { m.stop() }
        m.kill = AppModel.automationBatchKill(step: "partial")
        m.requestBatchClose()
        await m.confirmBatchClose()
        guard case .result(let partial) = m.batchClose else { return fail("\(m.batchClose)") }
        let lines = WhyPage.batchResultRows(partial, language: .zh)
        expect(lines.map(\.id) == partial.confirmation.owners.map(\.id) && lines.count == 5)
        expect(lines.filter(\.warn).count == partial.sessions.filter { !$0.succeeded }.count)
        expect(lines.filter { !$0.warn }.allSatisfy { $0.value == L10n.text(.terminated, .zh) })
        expect(lines.filter(\.warn).allSatisfy { $0.value.contains(L10n.text(.stillAlive, .zh)) || $0.value.contains(L10n.text(.refused, .zh)) }, "\(lines)")
        m.dismissClose()
        expect(m.batchClose == .idle)
        m.requestClose(candidates[0].id, from: .main)
        expect(m.close != .idle)
        m.dismissClose()
        expect(m.close == .idle, "the same dismissal ends a single close")
    }

    // MARK: QA11 batch stand-in

    final class Calls: @unchecked Sendable {
        private let lock = NSLock()
        private var calls: [([Int32], Bool)] = []
        func add(_ pids: [Int32], _ force: Bool) { lock.withLock { calls.append((pids, force)) } }
        var all: [([Int32], Bool)] { lock.withLock { calls } }
    }

    @MainActor static func qa11_batchStandIn() async throws {
        let report = try scenario("memory")
        func run(_ step: String?) async throws -> (AppModel, Calls) {
            let (m, _) = try await Why.model(report)
            let calls = Calls(), standIn = AppModel.automationBatchKill(step: step)
            m.kill = { calls.add($0, $1); return standIn($0, $1) }
            m.requestBatchClose()
            await m.confirmBatchClose()
            return (m, calls)
        }
        for step in ["ok", nil] {
            let (m, calls) = try await run(step)
            guard case .result(let result) = m.batchClose else { return fail("\(String(describing: step)): \(m.batchClose)") }
            expect(calls.all.count == 1, "all pids in one call")
            expect(calls.all[0].0 == result.confirmation.pids && !calls.all[0].1)
            expect(result.sessions.allSatisfy(\.succeeded) && result.outcome.stillAlive.isEmpty)
            expect(result.outcome.changeBytes != nil, "the result page has a change to show")
            m.stop()
        }
        let (partial, calls) = try await run("partial")
        defer { partial.stop() }
        guard case .result(let first) = partial.batchClose else { return fail("\(partial.batchClose)") }
        expect(first.outcome.stillAlive.count == 1 && !first.forceAttempted)
        let statuses = first.outcome.lines.map(\.status)
        expect(statuses.filter { $0 == .refused }.count == 1 && statuses.filter { $0 == .terminated }.count == statuses.count - 2)
        expect(first.sessions.contains(where: \.succeeded) && first.sessions.contains { !$0.succeeded })
        expect(first.outcome.lines.contains { $0.status == .refused && $0.text.contains(L10n.text(.reasonProtectedOrUnknown, .zh)) })
        // The owner's QA17 reads these: the two failures sit on two sessions.
        let survivor = try require(first.sessions.first { $0.failures.contains { $0.status == .stillAlive } })
        let refusedSession = try require(first.sessions.first { $0.failures.contains { $0.status == .refused } })
        expect(survivor.ownerID != refusedSession.ownerID, "\(first.sessions)")
        expect(first.summary(.zh) == "成功 3 个，失败 2 个", first.summary(.zh))
        await partial.confirmBatchClose(force: true)
        guard case .result(let forced) = partial.batchClose else { return fail("\(partial.batchClose)") }
        expect(calls.all.count == 2 && calls.all[1].1 && calls.all[1].0 == first.outcome.stillAlive)
        expect(forced.forceAttempted && forced.outcome.stillAlive.isEmpty, "the survivor is gone; no second force")
        expect(forced.sessions.first { $0.ownerID == survivor.ownerID }?.succeeded == true, "the forced session became a success")
        expect(forced.sessions.first { $0.ownerID == refusedSession.ownerID }?.succeeded == false, "the refused one stays a failure")
        expect(forced.summary(.zh) == "成功 4 个，失败 1 个", forced.summary(.zh))
        let (other, _) = try await run("anything else")
        defer { other.stop() }
        guard case .result(let refused) = other.batchClose else { return fail("\(other.batchClose)") }
        expect(refused.outcome.lines.allSatisfy { $0.status == .refused } && !refused.sessions.contains(where: \.succeeded))

        let app = try R3.source("WhoateApp.swift")
        expect(app.contains("if automation.mainWindow, let confirm = automation.confirm {"), "the card needs main-window mode")
        let automation = try R3.slice(app, from: "if automation.mainWindow, let confirm = automation.confirm {", to: "if let after = automation.escAfter")
        let branch = try R3.slice(automation, from: #"if confirm == "batch" {"#, to: "} else {")
        let install = try require(branch.range(of: "model.kill = AppModel.automationBatchKill(step: automation.closeStep)"))
        let open = try require(branch.range(of: "model.requestBatchClose(from: .main)"))
        expect(install.lowerBound < open.lowerBound, "the stand-in is in place before the card can be confirmed")
        expect(!branch.contains("killAttempts"))
        // A normal launch never reaches the stand-in or opens the card by itself.
        let timeline = try R3.slice(app, from: "func runAutomation(open:", to: "if automation.mainWindow { at(0.5)")
        expect(timeline.contains("guard automation.isActive, !automationStarted else { return }"))
        expect(app.components(separatedBy: "automationBatchKill(").count - 1 == 1, "one install point")
        expect(app.components(separatedBy: "requestBatchClose(").count - 1 == 1, "one automatic opener")
        for environment in [["WHOATE_UI_CONFIRM": "batch", "WHOATE_UI_CLOSE_STEP": "ok"],
                            ["WHOATE_UI_AUTOMATION": "", "WHOATE_UI_CONFIRM": "batch"]] {
            let off = Automation(environment: environment)
            expect(!off.isActive && off.confirm == nil && !off.mainWindow, "\(environment)")
        }
        let panelOnly = Automation(environment: ["WHOATE_UI_AUTOMATION": "panel-window", "WHOATE_UI_CONFIRM": "batch"])
        expect(panelOnly.isActive && !panelOnly.mainWindow, "the batch branch needs main-window")
        expect(app.contains("model.kill = { pids, _ in") && app.contains("killAttempts.add(pids.count)"), "the single-close stand-in stays")
        let kit = String(decoding: try repoFile("app/Sources/WhoateKit/AppModel.swift"), as: UTF8.self)
        let standIn = try R3.slice(kit, from: "static func automationBatchKill", to: "\n    }\n")
        expect(!standIn.contains("Engine"), "the stand-in cannot reach a real send")
    }

    /// The product's own send is the real one: a demo that replaced it would look just like success.
    static func qa11_realSendIsTheDefault() throws {
        func kit(_ file: String) throws -> String { String(decoding: try repoFile("app/Sources/WhoateKit/" + file), as: UTF8.self) }
        let sender = try R3.slice(try kit("AppModel.swift"), from: "public var kill:", to: "public private(set) var closing")
        expect(sender.contains("Engine.kill(pids: $0, force: $1)"), "the model's default sender is the engine")
        let engine = try kit("Engine.swift")
        let call = try R3.slice(engine, from: "public static func kill(", to: "\n    }\n")
        expect(call.contains("whoate_kill("), "and the engine calls the library")
        let confirm = try R3.slice(try kit("AppModel.swift"), from: "public func confirmBatchClose", to: "/// The interface language")
        expect(confirm.contains("await Task.detached { kill(pids, force) }.value"), "a batch goes through the injected sender once")
        expect(confirm.contains("engine.tick()"), "after asking for a fresh report")
        let source = try windowFlow()
        expect(source.page.contains("model.requestSelectedBatchClose()"), "the page opens the card")
        expect(!source.page.contains("confirmBatchClose"), "and cannot send by itself")
        expect(source.flow.contains("await model.confirmBatchClose() }"), "only the card's red button sends")
        // Only the automation branch replaces the sender.
        let automation = try R3.slice(source.app, from: "if automation.mainWindow, let confirm = automation.confirm {", to: "if let after = automation.escAfter")
        expect(source.app.components(separatedBy: "model.kill =").count - 1 == 2, "two replacements in the app")
        expect(automation.components(separatedBy: "model.kill =").count - 1 == 2, "both inside the automation branch")
        for (file, text) in try R3.viewSources() where file != "WhoateApp.swift" {
            expect(!text.contains(".kill ="), "\(file) replaces the sender")
        }
    }

    // MARK: QA12 copy

    static func qa12_copy() throws {
        let internalWords = ["launchd", "launchctl", "swarm", "orphan", "bytes", "gib", "mib", "app_bundle", "certain", "inferred"]
        for language in [Language.zh, .en] {
            var shown = [L10n.text(.whyStillSlow, language), L10n.text(.whyRestartNote, language), L10n.text(.whyTabsNote, language),
                         L10n.text(.whyCloseSelected, language), L10n.text(.whyRechecking, language), L10n.text(.whyCategory, language),
                         L10n.text(.whyDotLabel, language), L10n.format(.whyEndSessions, language, "5")]
            for name in ["memory", "cpu", "calm"] {
                let report = try scenario(name, language)
                let list = rows(report, language)
                let d = Diagnosis.make(report, language: language)
                shown += [d.headline, d.explanation] + d.notes + [d.tail].compactMap { $0 }
                shown += d.suggestions.flatMap { [$0.title, $0.cost, $0.amount, WhyPage.buttonTitle($0.kind, language)] + [$0.secondary].compactMap { $0 } }
                shown += d.suggestions.flatMap { WhyPage.browserParts($0, report: report, language: language).map(\.name) }
                shown.append(WhyPage.eyebrow(report, interval: 2, language: language))
                if let heading = WhyPage.heading(count: d.suggestions.count, state: d.state, language: language) {
                    shown += [heading.title] + [heading.note].compactMap { $0 }
                }
                var labelled: [(block: String, text: String)] = []
                for meter in WhyPage.meters(report, rows: list, diagnosis: d, language: language) {
                    shown += [meter.head] + [meter.trailing, meter.overNote].compactMap { $0 }
                    shown += meter.segments.flatMap { [$0.label, $0.value] }
                    if !meter.head.hasPrefix("CPU") {
                        labelled += [("", meter.head)] + [meter.trailing, meter.overNote].compactMap { $0 }.map { ("", $0) }
                        labelled += meter.segments.map { (meter.head, $0.label + " " + $0.value) }
                    }
                }
                if let sentence = WhyPage.panelSentence(d, report: report, rows: list, language: language) {
                    shown.append(sentence)
                    labelled.append(("", sentence))
                }
                if let caption = WhyPage.panelCaption(d, language: language) {
                    shown.append(caption)
                    labelled.append(("", caption))
                }
                let candidates = IdleSessions.make(report).candidates
                labelled += WhyPage.idleRows(candidates, language: language).map { (L10n.text(.whyListCaption, language), $0.value) }
                expect(Phase10Round7Tests.unlabelled(labelled, language).isEmpty, "\(Phase10Round7Tests.unlabelled(labelled, language))")
            }
            Why.assertCopy(shown, language: language)
            for text in shown {
                for word in internalWords { expect(!text.lowercased().contains(word), "\(word) in \(text)") }
                expect(!text.contains("  "), "double space: \(text)")
            }
        }
    }

    // MARK: QA13 one switch for the column layout

    /// The page has no list: it fetches no list histories, and the close card keeps its selected owner's.
    @MainActor static func qa13_whyPageSkipsListHistories() async throws {
        let owners = (1...8).map { (i: Int) -> [String: Any] in ownerJSON("o\(i)", mem: UInt64(100 - i), cpu: Double(100 - i), pids: [Int32(i)]) }
        let report = try decodeValue(Report.self, reportJSON(owners: owners))
        let spy = Phase08Tests.HistorySpy(report, raw: [])
        let model = AppModel(language: .en, makeEngine: { spy }, sampleHost: { .failure(FFIError(code: 1, message: "x")) },
                             sleep: { _ in try await Task.sleep(for: .milliseconds(5)) })
        model.category = .why
        model.selectedOwnerID = "o8"
        model.setMainRow("o7", visible: true)
        model.setVisible(main: true)
        model.start()
        for _ in 0..<200 where model.report == nil { try? await Task.sleep(for: .milliseconds(5)) }
        model.stop()
        let asked = Set(spy.requested)
        expect(asked.isSuperset(of: ["o1", "o2", "o3", "o4", "o5"]), "the panel's rows still get theirs: \(asked.sorted())")
        expect(asked.contains("o8"), "the close card's selected owner keeps its processes: \(asked.sorted())")
        expect(!asked.contains("o6") && !asked.contains("o7"), "no list histories for a page without a list: \(asked.sorted())")
    }

    // MARK: QA14 static rules

    static func qa14_viewsUseBuiltInStyles() throws {
        for file in ["WhySlowView.swift", "PanelView.swift", "CloseFlowView.swift", "MainWindowView.swift", "Style.swift", "DetailView.swift"] {
            let text = try code(file)
            for banned in [".font(.system(size:", "hex(0x", "NSColor(srgbRed", "Color(red:"] {
                expect(!text.contains(banned), "\(file): \(banned)")
            }
            expect(!text.contains("@State"), "\(file): no @State under Command Line Tools")
        }
    }

    /// U-CTR-2, U-CTR-3: frozen against the release baseline, whichever phase HEAD is at.
    static func qa14_frozenFilesUnchanged() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.currentDirectoryURL = repoRoot
        process.arguments = ["git", "diff", "--quiet", "ac69578", "--", "tests/fixtures", "crates/whoate-core/src/lib.rs",
                             "crates/whoate-core/src/verdict", "Cargo.lock", ":(glob)**/Cargo.toml", ":(glob)**/build.rs"]
        try process.run()
        process.waitUntilExit()
        expect(process.terminationStatus == 0, "a frozen file differs from ac69578")
    }

    // MARK: Phase 06, direction A

    /// U-BEH-13, U-ACC-9: every key of the approved copy, both languages, character for character.
    static func styleA_copyMatchesJSON() throws {
        let data = try repoFile("docs/specs/v0.1.2-why-slow/style-samples/copy.json")
        let copy = try require(try JSONSerialization.jsonObject(with: data) as? [String: [String: String]])
        expect(copy.count == 121, "\(copy.count) keys")
        for (name, texts) in copy {
            guard let key = L10nKey(rawValue: name), let entry = L10n.table[key] else { fail("\(name) is not in L10n"); continue }
            expect(entry.zh == texts["zh"], "\(name) zh: \(entry.zh)")
            expect(entry.en == texts["en"], "\(name) en: \(entry.en)")
        }
        expect(L10n.text(.whyTagRecoverable, .zh) == "可恢复" && L10n.text(.whyTagRecoverable, .en) == "Resumable", "the one new word")
    }

    static func styleA_exactNewCopy() throws {
        let zh = try scenario("memory")
        let d = Diagnosis.make(zh, language: .zh)
        expect(d.headline == "内存不够（含物理内存和磁盘 SWAP 区）", d.headline)
        expect(d.tail == "全部做完，占用最多减少 12.5G，剩 39.2G，仍超出物理内存 15.2G。", "\(String(describing: d.tail))")
        let sentence = WhyPage.panelSentence(d, report: zh, rows: rows(zh), language: .zh)
        expect(sentence == "程序共需 51.7G（占用），物理内存 24.0G。CPU 也已满（9.2 / 10 核）。", "\(String(describing: sentence))")
        let en = try scenario("memory", .en)
        let e = Diagnosis.make(en, language: .en)
        expect(e.headline == "Not enough memory (physical memory and disk swap)", e.headline)
        expect(e.tail == "After all of these, footprint falls by up to 12.5G to 39.2G, still 15.2G above physical memory.", "\(String(describing: e.tail))")
        let enSentence = WhyPage.panelSentence(e, report: en, rows: rows(en, .en), language: .en)
        expect(enSentence == "Programs need 51.7G (footprint); physical memory is 24.0G. CPU is also full (9.2 of 10 cores).", "\(String(describing: enSentence))")
    }

    static func styleA_meterCategories() throws {
        let over = try Why.report([owner("app:a", mem: 18 * gib, kind: "app"), owner("s", mem: 6 * gib, kind: "agent_session"),
                                   owner("system:w", mem: 9 * gib, kind: "system"), owner("pane:%1", mem: 3 * gib, kind: "tmux_pane")])
        let memory = try require(WhyPage.memoryMeter(over, rows: rows(over), language: .zh))
        expect(memory.segments.map(\.category) == [.apps, .system, .agents, nil], "\(memory.segments)")
        expect(memory.segments.map(\.label) == ["应用", "系统", "AI & Agent", "其他"], "the order and words stay")
        expect(memory.segments.map(\.value) == ["18.0G", "9.0G", "6.0G", "3.0G"], "\(memory.segments.map(\.value))")
        expect(memory.limitFraction == Double(24) / 36, "the limit stays on the meter")

        let cpu = try Why.report([owner("app:a", mem: gib, cpu: 90, kind: "app"), owner("s", mem: gib, cpu: 620, kind: "agent_session"),
                                  owner("t", mem: gib, cpu: 140, kind: "agent_session"), owner("system:w", mem: gib, cpu: 30, kind: "system"),
                                  owner("orphan:x", mem: gib, cpu: 20, kind: "orphan")],
                                 host: Why.host(system: 12, usage: 96))
        let busy = try require(WhyPage.cpuMeter(cpu, rows: rows(cpu), diagnosis: Diagnosis.make(cpu, language: .zh), language: .zh))
        expect(busy.segments.map(\.label) == ["这个会话", "其他 AI & Agent", "应用", "系统", "其他", "未归属"], "\(busy.segments.map(\.label))")
        expect(busy.segments.map(\.category) == [.agents, .agents, .apps, .system, nil, nil], "\(busy.segments.map(\.category))")
        expect(busy.segments[0].focused && !busy.segments[1].focused)
        // The focused segment takes its own kind, whatever it is.
        let app = try Why.report([owner("app:busy", mem: gib, cpu: 620, kind: "app")], host: Why.host(usage: 96))
        let named = try require(WhyPage.cpuMeter(app, rows: rows(app), diagnosis: Diagnosis.make(app, language: .zh), language: .zh))
        expect(named.segments.first?.category == .apps && named.segments.first?.focused == true, "\(named.segments)")
        // Lower bounds and dashes are still there (U-CTR-5), with their colours.
        let partial = try Why.report([owner("app:a", mem: 6 * gib, kind: "app", unknown: 2), owner("system:z", mem: 0, kind: "system", unknown: 1)])
        let p = try require(WhyPage.memoryMeter(partial, rows: rows(partial), language: .zh))
        expect(p.segments.first { $0.category == .apps }?.value == "≥ 6.0G", "\(p.segments)")
        expect(p.segments.first { $0.category == .system }?.value == "—", "\(p.segments)")
    }

    static func styleA_suggestionLook() throws {
        for language in [Language.zh, .en] {
            let note = L10n.text(.memFootprint, language), resumable = L10n.text(.whyTagRecoverable, language)
            let report = try scenario("memory", language)
            let list = rows(report, language)
            let d = Diagnosis.make(report, language: language)
            func look(_ s: Suggestion, _ from: Report? = nil) -> WhySuggestionLook {
                WhyPage.look(s, report: from ?? report, rows: list, language: language)
            }
            let restart = try require(d.suggestions.first { if case .restart = $0.kind { true } else { false } })
            let release = try require(restart.secondary)
            expect(look(restart) == WhySuggestionLook(category: .system, name: "fseventsd", tags: [.release(release)], amountNote: note), "\(look(restart))")
            var quiet = restart; quiet.secondary = nil
            expect(look(quiet).tags.isEmpty, "no CPU figure, no tag")
            let tabs = try require(d.suggestions.first { $0.kind == .browserTabs })
            expect(look(tabs) == WhySuggestionLook(category: .apps, name: "Brave + Chrome", tags: [], amountNote: note), "\(look(tabs))")
            let idle = try require(d.suggestions.first { $0.kind == .idleSessions })
            expect(look(idle) == WhySuggestionLook(category: .agents, name: idle.secondary, tags: [.recoverable(resumable)], amountNote: note), "\(look(idle))")

            let orphan = try Why.report([ownerJSON("orphan:x", mem: gib, level: "act", kind: "orphan", overrides: ["label": "wrangler"])], host: Why.host(pressure: "critical"))
            let close = try require(Diagnosis.make(orphan, language: language).suggestions.first { $0.kind == .closeOwner })
            let closeLook = WhyPage.look(close, report: orphan, rows: rows(orphan, language), language: language)
            expect(closeLook == WhySuggestionLook(category: .orphans, name: "wrangler", tags: [], amountNote: note), "\(closeLook)")

            let cpu = try Why.report([Why.cpuOwner(overrides: ["label": "busy session"])], host: Why.host(usage: 96))
            let inspect = try require(Diagnosis.make(cpu, language: language).suggestions.first)
            let inspectLook = WhyPage.look(inspect, report: cpu, rows: rows(cpu, language), language: language)
            expect(inspect.secondary != nil && inspectLook == WhySuggestionLook(category: .agents, name: "busy session", tags: [], amountNote: inspect.secondary), "\(inspectLook)")

            // The tag is the card's promise: every session recoverable, or none says so (U-SPK-6).
            func sessions(_ owners: [[String: Any]], extraID: String? = nil) throws -> (Suggestion, Report) {
                let from = try Why.report(owners)
                var s = idle
                s.ownerIDs = from.owners.map(\.id) + (extraID.map { [$0] } ?? [])
                return (s, from)
            }
            func agent(_ id: String, tool: String = "claude", session: String? = "x") -> [String: Any] {
                var json = Why.session(id)
                var fields = json["agent"] as! [String: Any]
                fields["tool"] = tool
                fields["session_id"] = session
                json["agent"] = fields
                return json
            }
            for tool in ["claude", "kilo", "opencode"] {
                let (s, from) = try sessions([agent("a", tool: tool), agent("b", tool: tool)])
                expect(WhyPage.look(s, report: from, rows: [], language: language).tags == [.recoverable(resumable)], tool)
            }
            let never: [(String, (Suggestion, Report))] = [
                ("one codex", try sessions([agent("a"), agent("b", tool: "codex")])),
                ("one without an id", try sessions([agent("a"), agent("b", session: nil)])),
                ("blank ids", try sessions([agent("a", session: " "), agent("b", session: "\n")])),
                ("one gone from the report", try sessions([agent("a")], extraID: "gone")),
            ]
            for (why, (s, from)) in never {
                expect(WhyPage.look(s, report: from, rows: [], language: language).tags.isEmpty, why)
            }
            let noReport = WhyPage.look(idle, report: nil, rows: [], language: language)
            expect(noReport.tags.isEmpty && noReport.name == nil, "no report: \(noReport)")
            expect(WhyPage.look(restart, report: nil, rows: [], language: language).name == nil, "no pill without a report")
        }
    }

    static func styleA_styleFile() throws {
        let style = try code("Style.swift")
        let tint = try R3.slice(style, from: "static func tint", to: "static let cardRadius")
        for line in ["case .system: .purple", "case .apps: .blue", "case .agents, .tmux: .teal", "case .orphans: .orange", "default: .secondary"] {
            expect(tint.contains(line), line)
        }
        let rank = try R3.slice(style, from: "struct RankCircle", to: "struct SmallTag")
        for line in ["case 1: AnyShapeStyle(.white)", "case 2: AnyShapeStyle(.orange)", "default: AnyShapeStyle(.secondary)",
                     "case 1: AnyShapeStyle(.red)", "case 2: AnyShapeStyle(Color.orange.opacity(0.15))", "default: AnyShapeStyle(.quaternary)"] {
            expect(rank.contains(line), line)
        }
        expect(rank.contains("Circle()"))
        expect(style.contains("static let cardRadius: CGFloat = 12") && style.contains("Color(nsColor: .controlBackgroundColor)"))
        let card = try R3.slice(style, from: "func styleCard", to: "func stylePrimaryButton")
        expect(card.contains("Style.cardBackground") && card.contains("Style.cardRadius") && card.contains(".stroke(.separator)"))
        let pill = try R3.slice(style, from: "struct CategoryPill", to: "struct RowName")
        expect(pill.contains(".background(tint)") && pill.contains(".background(tint.opacity(0.15))"), "solid, then 15% of it")
        expect(pill.contains(".foregroundStyle(.white)") && pill.contains(".lineLimit(1).truncationMode(.middle)"))
        let name = try R3.slice(style, from: "struct RowName", to: "struct RankCircle")
        expect(name.contains("if let category") && name.contains("Text(title).font(.headline).lineLimit(1).truncationMode(.middle)"), "a process group keeps plain text")
        let tag = try R3.slice(style, from: "struct SmallTag", to: "struct StyleBox")
        expect(tag.contains("(text, .orange)") && tag.contains("(text, .green)") && tag.contains(".background(tint.opacity(0.15)"))
        expect(style.contains("buttonStyle(.borderedProminent).tint(.blue)"))
        for file in ["WhySlowView.swift", "MainWindowView.swift", "DetailView.swift", "PanelView.swift", "CloseFlowView.swift"] {
            let text = try code(file)
            for banned in [".purple", ".teal", ".blue", "controlBackgroundColor"] { expect(!text.contains(banned), "\(file): \(banned)") }
        }
    }

    static func styleA_pageWiring() throws {
        let page = try code("WhySlowView.swift")
        expect(page.contains("Text(headline).font(.largeTitle.weight(.bold))"), "the conclusion")
        expect(page.contains("Text(s.title).font(.title2.weight(.semibold))"), "a suggestion's title")
        expect(page.contains("Text(s.amount).font(.title.weight(.semibold)).monospacedDigit()"), "its number")
        expect(page.contains("Style.pageBackground"))
        let card = try R3.slice(page, from: "private func suggestion(", to: "private func expands(")
        for element in ["RankCircle(number: number, size: 40", "CategoryPill(category: category, name: name", "SmallTag(tag: tag)", ".styleCard()",
                        "WhyPage.look(s, report: model.report, rows: rows, language: language)", "if let category = look.category, let name = look.name"] {
            expect(card.contains(element), element)
        }
        expect(card.contains("model.toggleSuggestion(s.id)") && card.contains("model.whyJumpNotice"), "the row's click and message stay")
        let meters = try R3.slice(page, from: "let meters = WhyPage.meters(", to: "if let heading = WhyPage.heading(")
        expect(meters.contains("WhyMeterView(meter: meter)") && meters.contains(".styleCard()"), "both bars in one card")
        let actions = try R3.slice(page, from: "@ViewBuilder private func action", to: "@ViewBuilder private func expansion")
        expect(actions.components(separatedBy: ".stylePrimaryButton()").count - 1 == 3, "every non-destructive button")
        let close = try R3.slice(actions, from: "case .closeOwner:", to: "case .cpu(let pane?):")
        expect(close.contains("role: .destructive") && close.contains(".buttonStyle(.borderedProminent).tint(.red)") && !close.contains(".foregroundStyle(.red)"), "red and filled, the title readable")
        expect(!actions.contains(".keyboardShortcut"), "no default button")

        let meter = try R3.slice(page, from: "struct WhyMeterView", to: "struct WhyBar")
        expect(meter.contains("WhyBar(meter: meter, height: 26, showsLabels: true)"))
        let bar = try R3.slice(page, from: "struct WhyBar", to: "struct WhyHatch")
        expect(bar.contains("if let limit = meter.limitFraction"), "the band only past physical memory")
        expect(bar.contains("meter.limitFraction == nil ? 0 : (height / 4)"), "a quarter of the bar")
        expect(bar.contains(".padding(.bottom, hatchHeight)"), "the words stay above the band")
        expect(bar.contains("Style.tint(segment.category)") && bar.contains(".quaternary"), "a kind's colour, or neutral")
        expect(bar.contains("Color.red.frame(width: 2)") && bar.contains(".help(segment.text)"))
        expect(!bar.contains("Color.yellow") && !bar.contains("ranks"), "the old overlay and grays are gone")
        let hatch = try R3.slice(page, from: "struct WhyHatch", to: "\n}\n")
        expect(hatch.contains("Path {") && hatch.contains(".stroke(Color.primary"), "stripes, no fixed colour")
    }

    static func styleA_listAndPanelWiring() throws {
        let main = try code("MainWindowView.swift")
        let row = try R3.slice(main, from: "struct MainRowView", to: "@MainActor func automationMainWindow")
        expect(row.contains("RowName(category: MainWindowModel.category(of: row), title: row.title, language: language)"))
        for kept in ["ValueText(row: row, sort: sort", "MemoryWording.parts(row)", "Pill(row: row)", "Sparkline(", "row.subtitle"] {
            expect(row.contains(kept), kept)
        }
        let panel = try code("PanelView.swift")
        let panelRow = try R3.slice(panel, from: "struct PanelRowView", to: "struct AdvicePill")
        expect(panelRow.contains("RowName(category: MainWindowModel.category(of: row), title: row.title, language: language)"))
        for kept in ["row.subtitle", "Sparkline(", "ValueText(row: row, sort: sort", "AdvicePill(", "onTapGesture(count: 2"] { expect(panelRow.contains(kept), kept) }
        let block = try R3.slice(panel, from: "private var diagnosisBlock", to: "@ViewBuilder private var content")
        expect(block.contains("RankCircle(number: index + 1, size: 24"), "the block has rank circles")
        expect(block.contains("WhyBar(meter: meter, height: 10, showsLabels: false)"))
        expect(block.components(separatedBy: "Button").count - 1 == 1, "still one action per row")
        let open = try require(block.range(of: "openMain(nil)")), focus = try require(block.range(of: "model.focusSuggestion(s.id)"))
        expect(open.lowerBound < focus.lowerBound, "open first")
        // A process group has no kind, so its row keeps plain text.
        let group = try Why.report(swarms: [swarmJSON("python", mem: 1 << 30, count: 4)])
        let groups = rows(group).filter { $0.source == .swarm }
        expect(!groups.isEmpty, "the check saw a process group")
        for row in groups { expect(MainWindowModel.category(of: row) == nil, row.id) }
    }

    static func styleA_detailWiring() throws {
        let detail = try R3.source("DetailView.swift")
        expect(!detail.contains("GroupBox"), "no system group boxes left, comments included")
        expect(detail.components(separatedBy: "L10n.text(.memCardSuffix, language)").count - 1 == 5)
        expect(detail.contains("StyleBox(title, content: content)"), "every card goes through one box")
        let fixed = try R3.slice(detail, from: "struct FixedCopyView", to: "struct AdviceItems")
        let section = try R3.slice(fixed, from: "ForEach(Array(copy.sections.enumerated())", to: "DisclosureGroup(")
        expect(section.contains(".styleCard(padding: 12)"), "a card for each part")
        expect(section.contains(".font(.subheadline).foregroundStyle(.secondary)"), "with a quiet title")
        expect(section.contains("Text(command)") && section.contains(".textSelection(.enabled)") && section.contains(".styleCommand()"))
        expect(!fixed.contains("Button"), "the command is text, nothing runs it")
        expect(fixed.contains("DisclosureGroup(copy.evidenceTitle)") && !fixed.contains("isExpanded"), "the evidence stays folded and outside the cards")
        let header = try R3.slice(detail, from: "struct DetailHeaderView", to: "extension DetailHeaderView")
        expect(header.contains("CategoryPill(category: category, name: header.kindLine, language: language)"))
        expect(header.contains("Text(header.kindLine).font(.callout)"), "no kind: the old line")
        expect(detail.contains(".background(Style.pageBackground)"))
        let style = try R3.source("Style.swift")
        let box = try R3.slice(style, from: "struct StyleBox", to: "extension View")
        expect(box.contains(".styleCard(") && box.contains("Text(title).font(.headline)"))
    }

    static func styleA_closeCardWiring() throws {
        let flow = try code("CloseFlowView.swift"), main = try code("MainWindowView.swift")
        let confirm = try R3.slice(flow, from: "private func batchConfirm", to: "/// One of the two gray blocks")
        let blocks = try R3.slice(confirm, from: "HStack(alignment: .top, spacing: 8)", to: "if let recovery = c.recovery")
        expect(blocks.contains("numberBlock(Text(c.footprint)") && blocks.contains("numberBlock(Text(c.estimate)"), "side by side, both from the confirmation")
        let block = try R3.slice(flow, from: "private func numberBlock", to: "private func sessionList")
        expect(block.contains(".frame(maxWidth: .infinity") && block.contains(".background(.quaternary"), "equal width, gray")
        expect(block.contains(".fixedSize(horizontal: false, vertical: true)"), "the words wrap")
        let box = try R3.slice(flow, from: "private func listBox", to: "private func buttons")
        expect(box.contains("Divider()") && !box.contains(".quinary"), "a line, no box")
        expect(box.contains("count > Self.visibleRows"), "it still scrolls")
        let panel = try R3.slice(flow, from: "struct CloseFlowView", to: "struct CloseDim")
        expect(panel.contains(".styleCard(padding: 0)") && !panel.contains(".regularMaterial") && panel.contains(".shadow("), "the shared card, keeping its shadow")
        expect(panel.contains("CloseDim()"), "the 40% veil stays")
        expect(main.contains("CloseCard(model: model).frame(width: 440)"))
        expect(flow.components(separatedBy: ".keyboardShortcut(.cancelAction)").count - 1 == 3)
        expect(!flow.contains(".defaultAction") && !flow.contains(".keyboardShortcut(.return"))
    }

    static func qa13_singleLayoutSwitch() throws {
        let main = try R3.source("MainWindowView.swift")
        let columns = try R3.slice(main, from: "@ViewBuilder private var columns", to: "enum TitlebarDim")
        let property = try require(columns.components(separatedBy: "\n    }\n").first)
        expect(property.contains("if model.category == .why"))
        expect(property.components(separatedBy: "NavigationSplitView").count - 1 == 2, "the two layouts")
        expect(property.contains("WhySlowView(model: model)") && property.contains("OwnerListView(model: model)") && property.contains("DetailView(model: model)"))
        for modifier in [".sheet(", ".overlay", ".toolbar", ".safeAreaInset", ".frame(minWidth"] {
            expect(!property.contains(modifier), "\(modifier) stays outside the switch")
        }
        let outside = main.replacingOccurrences(of: property, with: "")
        expect(!outside.contains("category == .why") && !outside.contains("NavigationSplitView"), "one place decides the columns")
        let body = try R3.slice(outside, from: "var body: some View {", to: "enum TitlebarDim")
        for modifier in [".sheet(isPresented: closeSheet)", ".overlay { if closing", ".toolbar {"] { expect(body.contains(modifier), modifier) }
        expect(body.hasPrefix("\n        columns\n"), "the body shows the one switch")
    }
}
