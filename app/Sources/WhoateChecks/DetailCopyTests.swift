// U-ACC-4 (spec v0.1.2, U-BEH-9): the fixed four-part details for 7 system services
// and 7 non-ok verdict rules. The evidence folds the original verdict; everything
// without copy, the copied text, and the CLI and JSON verdicts stay as they were.
import Foundation
@testable import WhoateKit

enum DetailCopyTests {
    typealias R3 = Phase10Round3Tests
    static let languages: [Language] = [.zh, .en]
    static let titles: [Language: [String]] = [.zh: ["它是什么", "现在的影响", "怎么做", "代价"],
                                               .en: ["What it is", "Impact now", "What to do", "Cost"]]
    static let ownerRules = ["orphan-dev-server", "orphan-heavy", "leak-suspect", "fast-growth", "idle-agent",
                             "system.fseventsd", "system.mds", "system.mds_stores", "system.mdworker",
                             "system.mdworker_shared", "system.WindowServer", "system.kernel_task"]

    static func json(_ rule: String, level: String = "act", text: String = "判语原文", kind: String = "app", cpu: Double? = 1,
                     overrides: [String: Any] = [:]) -> [String: Any] {
        var extra = overrides
        extra["verdict"] = ["level": level, "rule": rule, "text": text]
        return ownerJSON("owner:\(rule)", mem: 1 << 30, cpu: cpu, level: level, rule: rule, kind: kind, overrides: extra)
    }
    static func owner(_ rule: String, level: String = "act", text: String = "判语原文", kind: String = "app", cpu: Double? = 1,
                      overrides: [String: Any] = [:]) throws -> Owner {
        try decodeValue(Owner.self, json(rule, level: level, text: text, kind: kind, cpu: cpu, overrides: overrides))
    }
    static func header(_ json: [String: Any], _ language: Language) throws -> DetailHeader {
        let report = try decodeValue(Report.self, reportJSON(owners: [json]))
        let row = try require(Phase10Tests.rows(report, language).first)
        return Detail.header(report.owners[0], row: row, language: language)
    }
    static func cards(_ owner: Owner, _ language: Language = .zh, catalog: [String: Insight] = Advice.catalog) -> [Card] {
        Detail.cards(owner, history: [], catalog: catalog, language: language)
    }
    static func fixed(_ cards: [Card]) -> DetailCopy? {
        for case .fixed(let copy) in cards { return copy }
        return nil
    }
    static func copy(_ owner: Owner, _ language: Language = .zh) throws -> DetailCopy {
        try require(DetailCopy.make(owner, catalog: Advice.catalog, language: language))
    }
    /// A rule's own text for one of the four parts (0 what, 1 impact, 2 action, 3 cost).
    static func part(_ rule: String, _ index: Int, _ language: Language) throws -> String {
        let keys = try require(DetailCopy.keys(rule))
        guard keys.count == 4 else { fail("\(rule): \(keys.count) keys"); throw RequireFailed() }
        return L10n.text(keys[index], language)
    }
    static func captures(_ pattern: String, _ text: String) throws -> [[String]] {
        let regex = try NSRegularExpression(pattern: pattern)
        let source = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: source.length)).map { match in
            (1..<match.numberOfRanges).map { source.substring(with: match.range(at: $0)) }
        }
    }
    static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    static func view() throws -> String { try R3.source("DetailView.swift") }
    static func fixedView() throws -> String { try R3.slice(try view(), from: "struct FixedCopyView", to: "struct OverviewDetail") }

    // MARK: QA1

    static func qa1_fourteenGroupsMatchTheCore() throws {
        let policy = String(decoding: try repoFile("crates/whoate-core/src/insights/system_policy.rs"), as: UTF8.self)
        let members = try R3.slice(policy, from: "pub const MEMBERS: &[&str] = &[", to: "];")
        let services = try captures(#""([^"]+)""#, members).map { "system.\($0[0])" }
        let rules = String(decoding: try repoFile("crates/whoate-core/src/verdict/rules.rs"), as: UTF8.self)
        let table = try R3.slice(rules, from: "static RULES: &[Rule] = &[", to: "];")
        let verdicts = try captures(#"id: "([^"]+)",\s*level: Level::(\w+)"#, table).filter { $0[1] != "Ok" }.map { $0[0] }
        expect(services.count == 7 && verdicts.count == 7, "\(services) \(verdicts)")
        expect(DetailCopy.rules == Set(services + verdicts), "\(DetailCopy.rules.sorted())")
        expect(DetailCopy.rules.count == 14, "\(DetailCopy.rules.count)")
        expect(Set(Advice.catalog.keys.filter { $0.hasPrefix("system.") }) == Set(services), "the catalogue's system entries")
        for rule in Set(services + verdicts) {
            for index in 0..<4 {
                let zh = try part(rule, index, .zh), en = try part(rule, index, .en)
                expect(!trimmed(zh).isEmpty && !trimmed(en).isEmpty, "\(rule)[\(index)] empty")
                expect(zh != en, "\(rule)[\(index)] not translated: \(zh)")
            }
        }
    }

    // MARK: QA2

    static func qa2_coveredOwnersGetFourParts() throws {
        for rule in ownerRules {
            for language in languages {
                let source = json(rule, kind: rule.hasPrefix("system.") ? "system" : "app")
                let owner = try decodeValue(Owner.self, source)
                let cards = cards(owner, language)
                guard case .fixed(let copy) = try require(cards.first) else { fail("\(rule): not first"); continue }
                expect(copy.sections.map(\.title) == titles[language], "\(rule): \(copy.sections.map(\.title))")
                expect(copy.sections.allSatisfy { !trimmed($0.text).isEmpty }, rule)
                try expect(try header(source, language).verdict == nil, "\(rule): the header keeps the verdict")
                expect(DetailCopy.covers(owner), rule)
            }
        }
        try expect(!DetailCopy.covers(try owner("swarm-burst")) && !DetailCopy.covers(try owner("swarm-spread")), "group rules are for groups")
        let body = try R3.slice(try view(), from: "struct OwnerDetail", to: "struct OwnerActions")
        expect(body.contains("case .fixed(let copy):") && body.contains("FixedCopyView(copy: copy"), "OwnerDetail renders the parts")
    }

    // MARK: QA3

    static func qa3_evidenceFoldsTheVerdict() throws {
        let raw: [Language: String] = [
            .zh: "fseventsd: 5769265152 bytes; 产品启发式，非 Apple 常态基线. 文件事件服务长期高占用，可能累积内存。",
            .en: "fseventsd: 5769265152 bytes; Product heuristic, not an Apple baseline. File event service stays large.",
        ]
        for language in languages {
            let source = json("system.fseventsd", text: raw[language]!, kind: "system", cpu: 90)
            let copy = try copy(try decodeValue(Owner.self, source), language)
            expect(copy.evidence.contains("5769265152"), copy.evidence)
            expect(copy.evidenceTitle == (language == .zh ? "依据（原始判语）" : "Evidence (original verdict)"), copy.evidenceTitle)
            for section in copy.sections {
                expect(!section.text.contains("5769265152") && !(section.command ?? "").contains("5769265152"), section.text)
            }
            let head = try header(source, language)
            for text in [head.kindLine, head.title, head.subtitle, head.pill, head.verdict ?? "", head.memorySplit?.text ?? ""] {
                expect(!text.contains("5769265152"), text)
            }
        }
        // R21: the fold keeps the app's units and the label (QA63).
        try expect(try copy(try owner("orphan-heavy", text: "无人管理的开发进程，占 9.00 GiB", kind: "orphan")).evidence
            == "无人管理的开发进程，占用 9.0G")
        try expect(try copy(try owner("orphan-heavy", text: "Unmanaged development process; using 9.00 GiB", kind: "orphan"), .en).evidence
            == "Unmanaged development process; footprint 9.0G")
        let view = try fixedView()
        expect(view.contains("DisclosureGroup(") && !view.contains("isExpanded"), "folded by default, without outside state")
        let source = try Self.view()
        let ownerBody = try R3.slice(source, from: "struct OwnerDetail", to: "struct OwnerActions")
        let swarmBody = try R3.slice(source, from: "struct SwarmDetail", to: "struct FixedCopyView")
        expect(ownerBody.contains("FixedCopyView(copy: copy, language: language).id(owner.id)"), "the fold resets per owner")
        expect(swarmBody.contains("FixedCopyView(copy: copy, language: language).id(swarm.id)"), "the fold resets per group")
    }

    // MARK: QA4

    static func qa4_systemTextFollowsLevelAndCores() throws {
        let rule = "system.fseventsd", kernel = "system.kernel_task"
        func parts(_ rule: String, level: String, cpu: Double?, _ language: Language = .zh, extra: [String: Any] = [:]) throws -> [DetailCopy.Section] {
            try copy(try owner(rule, level: level, kind: "system", cpu: cpu, overrides: extra), language).sections
        }
        let impact = try part(rule, 1, .zh), action = try part(rule, 2, .zh)
        for level in ["act", "watch"] {
            let high = try parts(rule, level: level, cpu: 90)
            expect(high[1].text == "占用偏高，正在使用 0.9 核。" + impact, high[1].text)
            expect(high[2].text == action && high[2].command == "sudo killall fseventsd", high[2].text)
        }
        let enHigh = try parts(rule, level: "act", cpu: 90, .en)
        try expect(enHigh[1].text == "Footprint is high, and it is using 0.9 cores. " + (try part(rule, 1, .en)), enHigh[1].text)

        for level in ["ok", "unknown"] {
            let calm = try parts(rule, level: level, cpu: 90)
            expect(calm[1].text == "未达到这个服务的提醒条件，正在使用 0.9 核。条件包括占用，多数服务还包括运行时长，所以占用高也可能不提醒。", calm[1].text)
            expect(!calm[1].text.contains("偏高") && !calm[1].text.contains(impact), calm[1].text)
            expect(calm[2].text == "达到提醒条件，或需要释放内存时，可以：" + action && calm[2].command == "sudo killall fseventsd", calm[2].text)
        }
        let enCalm = try parts(rule, level: "ok", cpu: nil, .en)
        expect(enCalm[1].text == "This service has not reached its own alert level. Alerts look at footprint and, for most services, how long it has run, so a large footprint may not reach them.", enCalm[1].text)
        try expect(enCalm[2].text == "When it reaches the alert level, or you need to free memory: " + (try part(rule, 2, .en)), enCalm[2].text)

        // U-CTR-5: partly unreadable is a lower bound; nothing readable or a rounded 0 says no number.
        let partial = try parts(rule, level: "act", cpu: nil, extra: ["cpu_pct_readable": 50.0, "unknown_cpu_count": 2])
        expect(partial[1].text.hasPrefix("占用偏高，正在使用 ≥ 0.5 核。"), partial[1].text)
        let notCounted = try parts(rule, level: "act", cpu: nil, extra: ["cpu_pct_readable": 50.0, "unknown_cpu_count": 0])
        expect(notCounted[1].text == "占用偏高。" + impact, notCounted[1].text)
        let dark = try parts(rule, level: "act", cpu: nil, extra: ["unknown_cpu_count": 3])
        expect(dark[1].text == "占用偏高。" + impact, dark[1].text)
        let rounded = try parts(rule, level: "act", cpu: 0.04)
        expect(rounded[1].text == "占用偏高。" + impact, rounded[1].text)
        let roundedLowerBound = try parts(rule, level: "act", cpu: nil, extra: ["cpu_pct_readable": 0.04, "unknown_cpu_count": 2])
        expect(roundedLowerBound[1].text == "占用偏高。" + impact, roundedLowerBound[1].text)

        // Level ok with a large footprint is real when the uptime gate is not met (phase07_system.rs: uptime
        // boundary). The text must not call that footprint low, or say it has yet to grow.
        for language in languages {
            let large = try copy(try owner(rule, level: "ok", kind: "system", cpu: 90, overrides: ["mem_bytes": 5_769_265_152]), language).sections
            for claim in falseClaims {
                expect(!large[1].text.lowercased().contains(claim) && !large[2].text.lowercased().contains(claim), "\(claim): \(large[1].text) \(large[2].text)")
            }
        }
        try detailAgreesWithTheDiagnosis()

        // An unread footprint never reaches a gate (level ok): "below the alert level" would be a guess.
        let unreadable = try parts(rule, level: "ok", cpu: 90, extra: ["unknown_mem_count": 1])
        expect(unreadable[1].text == "部分进程读不到占用，无法判断是否达到提醒条件。正在使用 0.9 核。", unreadable[1].text)
        expect(unreadable[2].text == "无法判断是否需要处理。需要释放内存，或你认为它有问题时，可以：" + action, unreadable[2].text)
        let unreadableEn = try parts(rule, level: "ok", cpu: nil, .en, extra: ["unknown_mem_count": 1])
        expect(unreadableEn[1].text == "Some processes' footprint is unreadable, so whoate cannot tell whether it is at the alert level.", unreadableEn[1].text)
        let unreadableHigh = try parts(rule, level: "act", cpu: nil, extra: ["unknown_mem_count": 1])
        expect(unreadableHigh[1].text == "占用偏高。" + impact, "another process reached the gate: \(unreadableHigh[1].text)")

        // kernel_task is always ok and its text is its own.
        let busy = try parts(kernel, level: "ok", cpu: 150)
        try expect(busy[1].text == "正在使用 1.5 核。" + (try part(kernel, 1, .zh)), busy[1].text)
        try expect(busy[2].text == (try part(kernel, 2, .zh)) && busy[2].command == nil, busy[2].text)
        let quiet = try parts(kernel, level: "ok", cpu: nil)
        try expect(quiet[1].text == (try part(kernel, 1, .zh)), quiet[1].text)
        let busyEn = try parts(kernel, level: "ok", cpu: 150, .en)
        try expect(busyEn[1].text == "It is using 1.5 cores now. " + (try part(kernel, 1, .en)), busyEn[1].text)
        // A non-system rule's text never depends on the level or the cores.
        let orphan = try parts("orphan-heavy", level: "act", cpu: 90)
        try expect(orphan[1].text == (try part("orphan-heavy", 1, .zh)), orphan[1].text)
    }

    /// Claims no sentence may make: a level says nothing about the footprint's size, and the
    /// details cannot see the whole machine, so they never rule out what the diagnosis suggests.
    /// In lower case: compare against `text.lowercased()`, or a capital at the start of a sentence hides them.
    static let falseClaims = ["占用还没到", "涨上去", "不用处理", "不需要处理", "不用动", "现在不用", "below the alert", "grows later", "nothing to do", "no action needed"]

    /// One report, two views: the diagnosis suggests a restart whatever the service's level (U-BEH-4),
    /// and may suggest closing tabs of a growing browser. The details must not say the opposite.
    static func detailAgreesWithTheDiagnosis() throws {
        let short = WhySlowTests.host(pressure: "critical")
        for rule in ["system.fseventsd", "system.mds", "system.mds_stores"] {
            for mem in [5_769_265_152, 838_860_800] as [UInt64] {
                let source = ownerJSON("system:\(rule)", mem: mem, cpu: 90, level: "ok", rule: rule, kind: "system")
                for language in languages {
                    let report = try WhySlowTests.report([source], host: short)
                    let diagnosis = Diagnosis.make(report, language: language)
                    expect(diagnosis.state == .memoryShort, "\(diagnosis.state)")
                    guard case .restart(let command)? = diagnosis.suggestions.first?.kind else { fail("\(rule): no restart suggestion"); continue }
                    let sections = try copy(report.owners[0], language).sections
                    expect(sections[2].command == command, "both name the same command")
                    let room = language == .zh ? "需要释放内存" : "you need to free memory"
                    expect(sections[2].text.contains(room), "the restart is open when memory is short: \(sections[2].text)")
                    for section in sections {
                        for claim in falseClaims { expect(!section.text.lowercased().contains(claim), "\(rule) \(mem): \(section.text)") }
                    }
                }
            }
        }
        let tabs = ownerJSON("app:com.brave.Browser", mem: 2 << 30, level: "watch", rule: "fast-growth", overrides: [
            "parts": [["name": "标签页进程", "mem_bytes": 1 << 30, "process_count": 3, "pids": [1], "unknown_mem_count": 0]]])
        for language in languages {
            let report = try WhySlowTests.report([tabs], host: short)
            let diagnosis = Diagnosis.make(report, language: language)
            expect(diagnosis.suggestions.first?.kind == .browserTabs, "\(diagnosis.suggestions.map(\.id))")
            let sections = try copy(report.owners[0], language).sections
            expect(sections[2].text.contains(language == .zh ? "电脑已经变卡" : "the machine is already slow"), sections[2].text)
            for section in sections {
                for claim in ["没有代价", "costs nothing", "才值得处理", "only matters"] { expect(!section.text.contains(claim), section.text) }
            }
        }
    }

    // MARK: QA5

    static func qa5_commandsHaveOneSourceAndNeverRun() throws {
        try expect(try copy(try owner("system.fseventsd", kind: "system")).sections[2].command
            == Advice.catalog["system.fseventsd"]?.system?.command)
        expect(Advice.catalog["system.fseventsd"]?.system?.command == "sudo killall fseventsd")
        let spotlight = Advice.catalog["system.mds"]?.system?.command
        expect(spotlight != nil)
        for rule in ["system.mds", "system.mds_stores"] {
            let sections = try copy(try owner(rule, kind: "system")).sections
            expect(sections[2].command == spotlight, rule)
            expect(zip(sections.indices, sections).allSatisfy { $0 == 2 || $1.command == nil }, "the command is under what to do")
        }
        for rule in ["system.mdworker", "system.mdworker_shared", "system.WindowServer", "system.kernel_task", "orphan-heavy"] {
            try expect(try copy(try owner(rule, kind: "system")).sections.allSatisfy { $0.command == nil }, rule)
        }
        let words = ["sudo", "killall", "kickstart"]
        let own = String(decoding: try repoFile("app/Sources/WhoateKit/DetailCopy.swift"), as: UTF8.self)
        for word in words {
            expect(!own.contains(word), "DetailCopy.swift has a second copy: \(word)")
            for (key, pair) in L10n.table { expect(!pair.zh.contains(word) && !pair.en.contains(word), "\(key): \(word)") }
        }
        let view = try fixedView()
        expect(view.contains("Text(command)") && view.contains(".textSelection(.enabled)"), "selectable text")
        for runs in ["Button(", "Process(", "NSWorkspace", "NSAppleScript", "openApplication"] {
            expect(!view.contains(runs), "the parts only show text: \(runs)")
        }
    }

    // MARK: QA6

    static func qa6_everythingElseStaysAsItWas() throws {
        // Unknown rules show the verdict in the open.
        let unknown = json("my-rule", text: "我的规则原文")
        try expect(fixed(cards(try decodeValue(Owner.self, unknown))) == nil)
        try expect(try header(unknown, .zh).verdict == "我的规则原文")
        for rule in ["default", "system"] {
            let source = json(rule, level: "ok")
            try expect(fixed(cards(try decodeValue(Owner.self, source))) == nil, rule)
            try expect(try header(source, .zh).verdict == nil, rule)
        }
        // git's fsmonitor keeps its own line.
        let git = ownerJSON("service:git-fsmonitor:1", mem: 4 << 20, kind: "service", overrides: [
            "evidence": [R3.evidence("git_fsmonitor", "/x/.git")]])
        try expect(fixed(cards(try decodeValue(Owner.self, git))) == nil)
        try expect(try header(git, .zh).verdict == L10n.text(.gitMonitorAdvice, .zh))
        // D1: a user rule keeps a built-in rule id, so its fact decides; nothing folds.
        let facts: [[String: Any]] = [["key": "user_rule", "label": "用户规则", "value": 1], ["key": "user_advice", "label": "用户建议", "value": "可以关"]]
        let userRule = json("orphan-heavy", text: "无人管理的开发进程，占 9.00 GiB", kind: "orphan", overrides: ["facts": facts])
        let userOwner = try decodeValue(Owner.self, userRule)
        expect(!DetailCopy.covers(userOwner) && DetailCopy.make(userOwner, catalog: Advice.catalog, language: .zh) == nil)
        expect(fixed(cards(userOwner)) == nil)
        try expect(try header(userRule, .zh).verdict == "无人管理的开发进程，占用 9.0G", "the sentence, in the app's units, in the open")
        expect(cards(userOwner).contains { if case .facts = $0 { true } else { false } }, "the facts card stays")
        let userSystem = try owner("system.fseventsd", kind: "system", overrides: ["facts": facts])
        expect(fixed(cards(userSystem)) == nil && cards(userSystem).contains { if case .system = $0 { true } else { false } }, "and its system card")
        // D3: a future catalogue entry has no copy and keeps the old card.
        var entry = try require(Advice.catalog["system.fseventsd"])
        entry.id = "system.future"
        var catalog = Advice.catalog
        catalog[entry.id] = entry
        let future = try owner("system.future", kind: "system")
        let futureCards = cards(future, catalog: catalog)
        expect(fixed(futureCards) == nil)
        guard case .system(let card) = try require(futureCards.first) else { return fail("the old system card") }
        expect(card.command == entry.system?.command)
        // The same input under another rule id: the only difference is the copy.
        let same: [String: Any] = ["id": "owner:same", "label": "same", "facts": [["key": "x", "label": "x", "value": 1]], "parts": [Phase10DesignTests.appPart("Main", 1 << 30)],
                                   "evidence": [R3.evidence("pane_ancestor", "d")]]
        let plain = json("my-rule", text: "原文", overrides: same), covered = json("orphan-heavy", text: "原文", overrides: same)
        let plainCards = cards(try decodeValue(Owner.self, plain))
        let coveredCards = cards(try decodeValue(Owner.self, covered))
        expect(Array(coveredCards.dropFirst()) == plainCards && fixed(coveredCards) != nil, "\(coveredCards.count) \(plainCards.count)")
        var with = try header(covered, .zh), without = try header(plain, .zh)
        expect(with.verdict == nil && without.verdict == "原文")
        with.verdict = nil; without.verdict = nil
        expect(with == without, "\(with) \(without)")
    }

    // MARK: QA7

    static func burst(rule: String = "swarm-burst", shape: String = "burst", text: String) -> [String: Any] {
        var burst = swarmJSON("burst", mem: 1 << 30, count: 30, shape: shape)
        burst["verdict"] = ["level": "act", "rule": rule, "text": text]
        return burst
    }
    static func swarmHeader(_ source: [String: Any], _ language: Language = .zh) throws -> DetailHeader {
        let report = try decodeValue(Report.self, reportJSON(owners: [], swarms: [source]))
        return Detail.header(report.swarms[0], row: try require(Phase10Tests.rows(report, language).first), language: language)
    }
    static func qa7_groupRules() throws {
        let raw = "父进程 [1] 在 60s 内拉起了 30 个相同的 node，合计 104.0 MiB，疑似失控"
        let source = burst(text: raw)
        let swarm = try decodeValue(Swarm.self, source)
        for language in languages {
            let copy = try require(DetailCopy.make(swarm, owners: [:], language: language))
            expect(copy.sections.map(\.title) == titles[language])
            for (index, section) in copy.sections.enumerated() {
                try expect(section.text == (try part("swarm-burst", index, language)) && section.command == nil, section.text)
            }
            expect(copy.advice.isEmpty)
            try expect(try swarmHeader(source, language).verdict == nil)
        }
        try expect(try require(DetailCopy.make(swarm, owners: [:], language: .zh)).evidence.contains("合计 104M（占用）"))
        // The list below names who the copies belong to, not what started them (swarm.rs keeps their owners).
        let burstZh = try part("swarm-burst", 2, .zh), burstEn = try part("swarm-burst", 2, .en)
        expect(burstZh.contains("属于哪个程序") && !burstZh.contains("谁启动"), burstZh)
        expect(burstEn.contains("belong to") && !burstEn.contains("started them"), burstEn)
        expect(DetailCopy.covers(swarm))

        let report = try Phase10Round7Tests.webkitReport()
        let webkit = report.swarms[0]
        let owners = Dictionary(report.owners.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for language in languages {
            let users = Spread.users(webkit, owners: owners, language: language)
            let summary = Spread.summary(webkit, users: users, language: language)
            let advice = Spread.advice(users, owners: owners, language: language)
            let copy = try require(DetailCopy.make(webkit, owners: owners, language: language))
            let space = language == .zh ? "" : " "
            try expect(copy.sections[0].text == (try part("swarm-spread", 0, language)))
            try expect(copy.sections[1].text == summary + space + (try part("swarm-spread", 1, language)), copy.sections[1].text)
            try expect(copy.sections[2].text == (try part("swarm-spread", 2, language)) + space + advice, copy.sections[2].text)
            try expect(copy.sections[3].text == (try part("swarm-spread", 3, language)))
            expect(copy.evidence == MemoryWording.verdict(webkit.verdict.text, language), copy.evidence)
            let row = try require(Phase10Tests.rows(report, language).first { $0.id == webkit.id })
            expect(Detail.header(webkit, row: row, language: language).verdict == nil, "R19: nothing raw on top")
        }
        try expect(try require(DetailCopy.make(webkit, owners: owners, language: .zh)).evidence.contains("5.8G（占用）"))

        // Rule and shape must agree; anything else stays as it was.
        let burstAsSpread = burst(shape: "spread", text: raw)
        try expect(DetailCopy.make(try decodeValue(Swarm.self, burstAsSpread), owners: [:], language: .zh) == nil)
        try expect(try swarmHeader(burstAsSpread).verdict == nil, "R19 keeps a spread group's top free")
        let spreadAsBurst = burst(rule: "swarm-spread", text: raw)
        try expect(DetailCopy.make(try decodeValue(Swarm.self, spreadAsBurst), owners: [:], language: .zh) == nil)
        try expect(try swarmHeader(spreadAsBurst).verdict == MemoryWording.verdict(raw, .zh))
        let unknown = burst(rule: "my-rule", text: "我的规则原文")
        try expect(!DetailCopy.covers(try decodeValue(Swarm.self, unknown)))
        try expect(try swarmHeader(unknown).verdict == "我的规则原文")

        let view = try R3.slice(try view(), from: "struct SwarmDetail", to: "struct FixedCopyView")
        expect(view.contains("FixedCopyView(copy: copy"), "both shapes render the parts")
        expect(view.contains("distribution") && view.contains("ForEach(Array(users.enumerated())"), "the lists stay")
        expect(!view.contains("Text(Spread.summary") && !view.contains("Text(Spread.advice"), "no separate sentence next to the parts")
        // A spread group without copy keeps its two sentences; with copy they are only in the parts.
        expect(view.contains("spread(plain: copy == nil"), "plain means no copy")
        try expect(try captures(#"if plain \{\s*let summary = [^\n]*\n\s*(Text\(summary\))"#, view).count == 1, "the summary is gated")
        try expect(try captures(#"if plain \{\s*let advice = [^\n]*\n\s*(Text\(advice\))"#, view).count == 1, "the advice is gated")
        expect(view.components(separatedBy: "Text(summary)").count == 2 && view.components(separatedBy: "Text(advice)").count == 2, "nowhere else")
    }

    // MARK: QA8

    static func qa8_adviceMovesIntoTheEvidence() throws {
        let ids = ["brave.extensions", "no.such.id"]
        let covered = try owner("fast-growth", level: "watch", overrides: ["insights": ids])
        let coveredCards = cards(covered)
        expect(!coveredCards.contains { if case .advice = $0 { true } else { false } }, "no card of its own")
        let copy = try require(fixed(coveredCards))
        expect(copy.advice.map(\.id) == covered.insights)
        expect(copy.advice[0].source?.hasPrefix("http") == true && copy.advice[0].cause != nil, "the source link stays")
        let plain = try owner("my-rule", overrides: ["insights": ids])
        guard case .advice(let items)? = cards(plain).last else { return fail("the card stays without copy") }
        expect(items.map(\.id) == plain.insights)
        // One piece of view code renders both.
        let view = try Self.view()
        expect(view.components(separatedBy: "AdviceItems(items:").count - 1 == 2, "shared by the card and the evidence")
    }

    // MARK: QA9

    static let goldenInputs = [
        ("orphan:1", "orphan-heavy", "orphan", "无人管理的开发进程，占 9.00 GiB", "Unmanaged development process; using 9.00 GiB"),
        ("system:1", "system.fseventsd", "system",
         "fseventsd: 5769265152 bytes; 产品启发式，非 Apple 常态基线. 文件事件服务长期高占用，可能累积内存。",
         "fseventsd: 5769265152 bytes; Product heuristic, not an Apple baseline. File event service stays large."),
    ]
    /// Fixed from a clean d38d845 before any production change (see the phase's qa.md).
    static let golden: [String: [String]] = [
        "orphan-heavy zh": ["whoate 归属信息 ·  · 帮我判断保留还是关闭。不含对话内容。", "建议：无人管理的开发进程，占 9.00 GiB", "软件/会话：orphan:1", "种类：孤儿进程", "内存：9.0G", "CPU：1.0%",
                            "归属理由：启动它的程序已经退出，macOS 收养了这些进程。", "原始证据：", "进程（1 个）：", "  命令行不可用", "  100"],
        "orphan-heavy en": ["whoate owner info ·  · Help me decide whether to keep or close it. No conversation content.", "Suggestion: Unmanaged development process; using 9.00 GiB", "Software/session: orphan:1",
                            "Kind: Orphan", "Memory: 9.0G", "CPU: 1.0%",
                            "Why grouped here: The program that started it has exited; macOS adopted these processes.", "Raw evidence: ",
                            "Processes (1): ", "  Command lines unavailable", "  100"],
        "system.fseventsd zh": ["whoate 归属信息 ·  · 帮我判断保留还是关闭。不含对话内容。", "建议：fseventsd: 5769265152 bytes; 产品启发式，非 Apple 常态基线. 文件事件服务长期高占用，可能累积内存。", "软件/会话：system:1", "种类：系统", "内存：9.0G", "CPU：1.0%",
                                "归属理由：按进程的父子关系归到这里。", "原始证据：",
                                "进程（1 个）：", "  命令行不可用", "  100"],
        "system.fseventsd en": ["whoate owner info ·  · Help me decide whether to keep or close it. No conversation content.", "Suggestion: fseventsd: 5769265152 bytes; Product heuristic, not an Apple baseline. File event service stays large.", "Software/session: system:1",
                                "Kind: System", "Memory: 9.0G", "CPU: 1.0%", "Why grouped here: Grouped here by parent and child processes.", "Raw evidence: ",
                                "Processes (1): ", "  Command lines unavailable", "  100"],
    ]
    // Owner 2026-11-25 (review M7): the suggestion moved to the second line; the rest is unchanged.
    static func qa9_copiedTextIsUnchanged() throws {
        for (id, rule, kind, zh, en) in goldenInputs {
            for (language, text, name) in [(Language.zh, zh, "zh"), (Language.en, en, "en")] {
                let owner = try decodeValue(Owner.self, ownerJSON(id, mem: 9 << 30, level: "act", rule: rule, kind: kind,
                                                                  overrides: ["verdict": ["level": "act", "rule": rule, "text": text]]))
                let got = CopyInfo.text(owner: owner, procs: [], report: nil, language: language, home: "/Users/demo")
                let want = try require(golden["\(rule) \(name)"]).joined(separator: "\n")
                expect(got == want, "\(rule) \(name):\n\(got)")
            }
        }
    }

    // MARK: QA11

    /// Every sentence the parts can show: the dictionary alone does not prove what is assembled.
    static func generated() throws -> [(rule: String, language: Language, text: String)] {
        var all: [(rule: String, language: Language, text: String)] = []
        for language in languages {
            for rule in ownerRules {
                for level in ["ok", "watch", "act"] {
                    for cpu in [nil, 0.04, 90] as [Double?] {
                        for unread in [0, 1] {
                            let made = try copy(try owner(rule, level: level, kind: "system", cpu: cpu, overrides: ["unknown_mem_count": unread]), language)
                            all += made.sections.map { (rule, language, $0.title + " " + $0.text) }
                        }
                    }
                }
            }
            let burst = try decodeValue(Swarm.self, burst(text: "t"))
            all += try require(DetailCopy.make(burst, owners: [:], language: language)).sections.map { ("swarm-burst", language, $0.title + " " + $0.text) }
            let report = try Phase10Round7Tests.webkitReport()
            let owners = Dictionary(report.owners.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            all += try require(DetailCopy.make(report.swarms[0], owners: owners, language: language)).sections
                .map { ("swarm-spread", language, $0.title + " " + $0.text) }
        }
        return all
    }
    static func qa11_copyRules() throws {
        let internalWords = ["launchd", "launchctl", "swarm", "pane", "orphan", "bytes", "gib", "mib", "app_bundle", "certain", "inferred"]
        let keys = L10nKey.allCases.filter { $0.rawValue.hasPrefix("detail") }
        for rule in DetailCopy.rules { try expect(Set(try require(DetailCopy.keys(rule))).isSubset(of: keys), rule) }
        expect(keys.count > 14 * 4, "\(keys.count): the rules' text and the shared sentences")
        var shown: [(rule: String, language: Language, text: String)] = try generated()
        for key in keys {
            for language in languages {
                shown.append((key.rawValue, language, L10n.text(key, language)))
                expect(L10n.table[key] != nil, "\(key)")
            }
        }
        expect(shown.count > 1000, "the check saw the sentences: \(shown.count)")
        for (rule, language, text) in shown {
            for word in internalWords { expect(!text.lowercased().contains(word), "\(rule): \(word) in \(text)") }
            expect(Phase10Round7Tests.unlabelled([("", text)], language).isEmpty, "\(rule): \(text)")
            let forKernelTaskOnly = ["no action needed", "不需要处理"]
            for claim in falseClaims where !forKernelTaskOnly.contains(claim) { expect(!text.lowercased().contains(claim), "\(rule): \(text)") }
            // kernel_task alone costs nothing to leave and needs nothing done: it cannot be quit
            // (the diagnosis says the same). A service that can be restarted never gets these words.
            if !rule.contains("kernel") && !rule.contains("KernelTask") {
                for claim in ["没有代价", "costs nothing"] { expect(!text.contains(claim), "\(rule): \(text)") }
                for claim in forKernelTaskOnly { expect(!text.lowercased().contains(claim), "\(rule): \(text)") }
            }
        }
        for index in 0..<4 {
            for language in languages {
                let idle = try part("idle-agent", index, language).lowercased()
                for word in ["恢复", "resume", "recover"] { expect(!idle.contains(word), "idle-agent promises: \(idle)") }
                for rule in ["swarm-burst", "swarm-spread", "leak-suspect", "fast-growth"] {
                    let text = try part(rule, index, language).lowercased()
                    for word in ["关闭按钮", "close button"] { expect(!text.contains(word), "\(rule) has no such button: \(text)") }
                }
            }
        }
    }
}
