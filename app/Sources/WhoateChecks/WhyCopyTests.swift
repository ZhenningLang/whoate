// Owner 2026-11-07 (copy-review.md, screenshot 20261107_222013): the owner's own
// wording for the "why slow" page, and no full stop at the end of any line on it.
// Not calm and calm alike; the English follows the Chinese.
import Foundation
@testable import WhoateKit

enum WhyCopyTests {
    typealias R3 = Phase10Round3Tests
    static let owner: [(L10nKey, String)] = [
        (.whyCalm, "CPU 和内存正常"),
        (.whyCalmTight, "CPU 正常，内存偏紧"),
        (.whyTight, "内存偏紧，但没有明显换页"),
        (.whyTightUnknownPaging, "内存偏紧"),
        (.whyStillSlow, "卡顿？"),
        (.whyScope, "可能不是 CPU 和内存问题，需检查磁盘、网络等其他资源使用，点击打开“活动监视器”"),
        (.whyHeadingTry, "可尝试如下操作"),
        (.whySaveAndRecover, "记录会话 session 方便后续 resume"),
        (.whyCloseCost, "可能会丢失未保存的内容"),
        (.whySaveWork, "为了安全性请先保存"),
        (.whyTabsNote, "暂时无法对应进程和标签页，可以在浏览器任务管理器自行查看（Shift + Esc）"),
        (.whyRestartCost, "操作时系统可能会拒绝操作，操作后部分工具的文件监听要重开"),
        (.whySpotlightRestartCost, "操作时系统可能拒绝，操作后由于要重建索引，会造成潜在的性能问题"),
        (.whyRestartNote, "在终端运行这条命令，本软件为了安全不会自动执行任何关停指令"),
        (.whyEnough, "全部做完，占用最多减少 %@，剩 %@，不超过物理内存（实际减少量通常更少）"),
        (.whyIncompleteTail, "可读占用 %@，建议涉及 %@（部分进程读不到，无法算出剩余占用）"),
        (.whyNoAction, "很抱歉，暂时无法给出建议"),
        (.whySessionTotal, "当前 %@ 个 agent 会话共占用 %@，可以尝试关掉非活跃会话"),
        (.whyKernel, "kernel_task（%@ 核）是系统进程无法直接做出处理，但这通常意味着内存压力过大，应该优先优化内存使用"),
        (.whyOnlyOne, "仅一条建议"),
        (.whyCPUDetail, "共 %@ 核，使用 %@ 核"),
        (.whyCPUUnknownCores, "整机 CPU 使用率 %@（抱歉，无法读取核数）"),
        (.whyMemoryOK, "内存无压力"),
        (.whyCPUCost, "测试或构建停掉后要重跑"),
        (.whyChildren, "其中 %@ 核来自子进程，已计入上面的指标"),
        (.whyNoCulprit, "无明显 CPU 占用异常程序"),
        (.whyCulpritUnknown, "很遗憾，暂时无法读取核心数，无法给出有效建议"),
        (.whyCategory, "系统卡顿 Tips"),
        (.whyEyebrowName, "卡顿排查"),
        (.whyJudgingDetail, "正在积累足够的系统采样数据"),
        (.whyListCaption, "指标逻辑：物理内存 + 压缩 + SWAP"),
        (.whyPanelCPUAlso, "CPU 已满（%@ / %@ 核）"),
    ]

    static func ownerWordingIsUsed() {
        for (key, zh) in owner { expect(L10n.table[key]?.zh == zh, "\(key): \(L10n.table[key]?.zh ?? "missing")") }
    }

    static func calmSaysWhichOfCPUAndMemoryIsFine() throws {
        let normal = Diagnosis.make(try WhySlowTests.report(), language: .zh)
        expect(normal.headline == "CPU 和内存正常")
        expect(normal.explanation == "CPU 使用率 20%，内存压力正常，没有明显的换页", normal.explanation)
        let unknown = Diagnosis.make(try WhySlowTests.report(host: WhySlowTests.host(swapIn: nil)), language: .zh)
        expect(unknown.explanation == "CPU 使用率 20%，内存压力正常", "no paging claim without a rate: \(unknown.explanation)")
        let tight = Diagnosis.make(try WhySlowTests.report(host: WhySlowTests.host(pressure: "warn")), language: .zh)
        expect(tight.state == .calm(tight: true) && tight.headline == "CPU 正常，内存偏紧" && tight.explanation == "内存偏紧，但没有明显换页",
               "\(tight.headline) / \(tight.explanation)")
        let tightUnknown = Diagnosis.make(try WhySlowTests.report(host: WhySlowTests.host(pressure: "warn", swapIn: nil)), language: .zh)
        expect(tightUnknown.state == .calm(tight: true) && tightUnknown.explanation == "内存偏紧", tightUnknown.explanation)
        let en = Diagnosis.make(try WhySlowTests.report(host: WhySlowTests.host(pressure: "warn")), language: .en)
        expect(en.headline == "CPU is normal, memory is tight", en.headline)
    }

    /// The calm page's last line opens Activity Monitor from its name.
    static func scopeLineOpensActivityMonitor() throws {
        let app = URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
        for (language, name) in [(Language.zh, "活动监视器"), (.en, "Activity Monitor")] {
            let calm = Diagnosis.make(try WhySlowTests.report(), language: language)
            expect(calm.notes == [L10n.text(.whyScope, language)], "\(calm.notes)")
            let line = WhyPage.linked(L10n.text(.whyScope, language), language: language)
            let links = line.runs.compactMap { run in run.link.map { (String(line[run.range].characters), $0) } }
            expect(links.count == 1 && links.first?.0 == name && links.first?.1 == app, "\(links)")
            let plain = WhyPage.linked("没有链接", language: language)
            expect(plain.runs.allSatisfy { $0.link == nil })
        }
    }

    static func memoryAndCPUSentencesJoinWithoutAFinalStop() throws {
        let paging = Diagnosis.make(try WhySlowTests.report(host: WhySlowTests.host(pressure: "critical", swapIn: 146_800_640, usage: 96)), language: .zh)
        expect(paging.explanation == "程序共需 0B，物理内存 24.0G。已换到 SWAP 12.0G，已压缩 10.0G。磁盘换页约 140M/秒。CPU 高可能与此有关",
               paging.explanation)
        let cpu = Diagnosis.make(try WhySlowTests.report([WhySlowTests.cpuOwner()], host: WhySlowTests.host(usage: 96)), language: .zh)
        expect(cpu.explanation.hasPrefix("共 10 核，使用 9.6 核。内存无压力。可查看 "), cpu.explanation)
        for state in [MachineState.memoryShort, .cpuBusy] {
            for count in 1...3 { expect(WhyPage.heading(count: count, state: state, language: .zh)?.title == "可尝试如下操作") }
        }
        expect(WhyPage.heading(count: 3, state: .memoryShort, language: .zh)?.note == nil, "owner removed the sort note")
        expect(WhyPage.heading(count: 3, state: .cpuBusy, language: .zh)?.note == "按 CPU 占用排序")
        let eyebrow = WhyPage.eyebrow(try? WhySlowTests.report(), state: .memoryShort, interval: 2, language: .zh)
        expect(eyebrow.hasPrefix("卡顿排查 · "), eyebrow)
    }

    /// Owner 2026-11-07 (screenshot 20261107_231159): a calm machine is not under "slow".
    /// The entry and the page's small top line name the state; tight is still calm.
    static func entryNameFollowsTheState() throws {
        let report = try WhySlowTests.report()
        for state in [MachineState.calm(tight: false), .calm(tight: true)] {
            expect(WhyPage.name(state, language: .zh) == "系统正常" && WhyPage.name(state, language: .en) == "System normal")
            let eyebrow = WhyPage.eyebrow(report, state: state, interval: 2, language: .zh)
            expect(eyebrow.hasPrefix("系统正常 · "), eyebrow)
        }
        for state in [MachineState.memoryShort, .cpuBusy, .judging, nil] {
            expect(WhyPage.name(state, language: .zh) == "系统卡顿 Tips", "\(String(describing: state))")
            let eyebrow = WhyPage.eyebrow(report, state: state, interval: 2, language: .zh)
            expect(eyebrow.hasPrefix("卡顿排查 · "), eyebrow)
        }
        expect(WhyPage.eyebrow(nil, state: .calm(tight: false), interval: 2, language: .zh) == "系统正常")
        let sidebar = try R3.source("MainWindowView.swift")
        expect(sidebar.contains("Label(WhyPage.name(model.diagnosis?.state, language: language)"), "the entry reads the state")
        let page = try R3.source("WhySlowView.swift")
        expect(page.contains("WhyPage.eyebrow(model.report, state: model.diagnosis?.state"), "the top line reads the state")
    }

    /// Every line the page and the panel show, in both languages, for every state.
    static func noLineEndsInAFullStop() throws {
        let inputs = [try WhySlowTests.report(host: nil), try WhySlowTests.report(),
                      try WhySlowTests.report(host: WhySlowTests.host(pressure: "warn")),
                      try WhySlowTests.report(host: WhySlowTests.host(pressure: "warn", swapIn: nil)),
                      try WhySlowTests.report(host: WhySlowTests.host(swapIn: nil)),
                      try WhySlowTests.report([WhySlowTests.cpuOwner()], host: WhySlowTests.host(usage: 96)),
                      try WhySlowTests.report(host: WhySlowTests.host(system: 60, usage: 96)),
                      try WhySlowTests.report(host: WhySlowTests.host(usage: 96)),
                      try WhySlowTests.report(host: WhySlowTests.host(usage: 96, cores: nil)),
                      try WhySlowTests.report([WhySlowTests.session("a", mem: 7 * WhySlowTests.gib),
                                               ownerJSON("kernel", mem: WhySlowTests.gib, cpu: 240, rule: "system.kernel_task", kind: "system")],
                                              host: WhySlowTests.host(pressure: "critical", swapIn: 140_000_000, usage: 96)),
                      try WhySlowTests.report(host: WhySlowTests.host(pressure: "critical", swapIn: nil, swapOut: nil))]
        let fixed: [L10nKey] = [.whyRestartNote, .whyTabsNote, .whyListCaption, .whyMeterSwapNote, .whyJudgingDetail, .whyStillSlow,
                                .whyRestartCost, .whySpotlightRestartCost, .whyTabsCost, .whySaveAndRecover, .whySaveWork, .whyCloseCost,
                                .whyCPUCost, .whyRemaining, .whyEnough, .whyIncompleteTail, .whyNoAction, .whyNoCulprit, .whyCulpritUnknown]
        for language in [Language.zh, .en] {
            var shown = fixed.map { L10n.text($0, language) }
            for input in inputs {
                let d = Diagnosis.make(input, language: language)
                shown += [d.headline, d.explanation] + d.notes + [d.tail].compactMap { $0 }
                shown += d.suggestions.flatMap { [$0.title, $0.cost, $0.amount] + [$0.secondary].compactMap { $0 } }
                let rows = WhySlowUITests.rows(input, language)
                shown += [WhyPage.panelSentence(d, report: input, rows: rows, language: language),
                          WhyPage.panelCaption(d, language: language),
                          WhyPage.heading(count: max(1, d.suggestions.count), state: d.state, language: language)?.note].compactMap { $0 }
            }
            for line in shown {
                expect(!line.hasSuffix("。") && !line.hasSuffix("."), "\(language) ends in a full stop: \(line)")
            }
        }
    }
}
